# matrix.zsh run ROOT OPTIONS | matrix.zsh check ON OFF
#
# zache's invariants over every command and option. `run` prints a row a
# cell, `check` reads a run on and one off and prints each broken invariant:
# - a caller's ZERR fires once for a failing call, never for a success
# - bad usage is 3 with one line
# - off, a tool or a word that is no command is 2 with the off line
# - a removal says what it removed, or that it removed nothing
#
# Rows: CELL, STATUS, FIRED, LINES, FIRST, REPORTED, KINDS, by TABs: the
# stderr line count and first line, whether a removal reported, and what.
# OPTIONS is cli_options.zsh's output. Each place it names is run alone, with
# an unknown option, a bad operand and each of its options. A removal runs on
# a filled store and again on the empty one.
emulate -L zsh -o extended_glob -o no_unset

if [[ $1 == check ]]; then
    local -a on=("${(@f)$(<$2)}") off=("${(@f)$(<$3)}") f g want
    local -A offrow
    local row cell name kind
    (( $#on > 1 )) || { print -r -- 'no cells'; return 0 }
    for row in $off; do
        offrow[${row%%$'\t'*}]=$row
    done
    for row in $on $off; do
        f=("${(@ps:\t:)row}")
        cell=$f[1]
        (( f[3] == (f[2] != 0) )) ||
            print -r -- "$cell: status $f[2] fired ZERR $f[3] times"
        if (( f[2] == 3 )) && [[ $f[4] != 1 || $f[5] != 'zache: '* ]]; then
            print -r -- "$cell: bad usage with $f[4] lines: $f[5]"
        fi
        if [[ $f[6] == no ]] && (( f[2] == 0 )); then
            print -r -- "$cell: a removal returned 0 and said nothing"
        fi
        if [[ $cell == '[filled] '* ]] && (( f[2] == 0 )); then
            case ${cell#\[filled\] } in
                ('clean --all') want=(run call completion) ;;
                ('clean --others') want=(partition) ;;
                ('compile --clean') want=(:) ;;
                (clean\ *) want=(${${cell#\[filled\] clean }%% *}) ;;
            esac
            for kind in $want; do
                (( ${${(s: :)f[7]}[(Ie)$kind]} )) ||
                    print -r -- "$cell: names no removed $kind: $f[7]"
            done
        fi
    done
    for row in $on; do
        f=("${(@ps:\t:)row}")
        cell=$f[1] name=${${cell#\[*\] }%% *}
        if (( ! ${+offrow[$cell]} )); then
            print -r -- "$cell: no row off"
            continue
        fi
        g=("${(@ps:\t:)offrow[$cell]}")
        # Help and bad usage answer off as on.
        if [[ $name == (status|explain|clean|compile) && $f[2] != 3 &&
              " ${cell#\[*\] } " != *' '(-h|--help)' '* ]] &&
           { (( g[2] != 2 )) || [[ $g[5] != 'zache: '*': off: '* ]] }; then
            print -r -- "$cell: off $g[2] ($g[5]), not 2 with the off line"
        fi
    done
    return 0
fi

. $2/tests/lib/scratch_loaded.zsh
local root=$2 plug=$HOME/matrix line place o sub cell pass
local -a places words
local -A opts
integer fired st
for line in "${(@f)$(<$3)}"; do
    place=${line%%$'\t'*} o=${line#*$'\t'}
    (( ${places[(Ie)$place]} )) || places+=($place)
    opts[$place]+=" $o"
done

mkdir -p $plug/lib $plug/functions $HOME/matrix-bin || return 2
cp $root/zache.plugin.zsh $plug/ &&
    cp $root/lib/zache-command.zsh $root/lib/zache-store.zsh $plug/lib/ &&
    cp $root/functions/zache*~*.zwc $plug/functions/ || return 2
print -r '#!/bin/sh
printf "%s|" "$@"' > $HOME/matrix-bin/p
print -r '#!/bin/sh
printf "#compdef t\n"' > $HOME/matrix-bin/t
chmod +x $HOME/matrix-bin/p $HOME/matrix-bin/t
path=($HOME/matrix-bin $path)
. $plug/zache.plugin.zsh 2>$HOME/scratch-load.err || return 2
scratch_loaded matrix.zsh ${ZACHE_DISABLE:+off} || return 2
mk() { V=v }

# Something for each removal to remove; its own ZERR is not counted.
fill() {
    {
        zache compile; zache run k -- p a; zache run --path kp -- p b
        zache completion _t -- t; zache call -v V c -- mk
        if [[ -n ${_zache_part-} ]]; then
            print -n > $_zache_part/run_src/orphan
            local o=${_zache_part:h}/$_zache_format-other-x86_64-5.0
            mkdir -p $o/{run,run_src,comp,tmp} && chmod 700 $o
        fi
    } >/dev/null 2>&1
    return 0
}

# By (z), so `''` is an empty word.
one() {
    local label=$1 rep=- kinds= l
    integer n
    fired=0
    zache ${(Q)${(z)1#\[*\] }} </dev/null >$HOME/matrix.out 2>$HOME/matrix.err
    st=$? n=$fired
    local -a lines=("${(@f)$(<$HOME/matrix.err)}")
    [[ -s $HOME/matrix.err ]] || lines=()
    if [[ -n ${2-} ]]; then
        rep=no
        [[ $'\n'$(<$HOME/matrix.out) == *$'\n'(removed|matched nothing:)* ]] && rep=yes
        for l in "${(@f)$(<$HOME/matrix.out)}"; do
            [[ $l == (#b)removed(:|[ ]##([^ ]##))* ]] &&
                kinds+=" ${match[2]:-$match[1]}"
        done
    fi
    print -r -- "$label"$'\t'$st$'\t'$n$'\t'$#lines$'\t'${lines[1]-}$'\t'$rep$'\t'${kinds# }
}

TRAPZERR() { (( ++fired )) }
for place in $places; do
    # A place after a subcommand stands for each of the three.
    words=($place)
    [[ $place == *' '* ]] && words=(${place%% *}\ {run,call,completion})
    for cell in $words; do
        one "$cell"
        one "$cell --nope"
        one "$cell K" ${${(M)place:#clean *}:+removal}
    done
    # explain needs a valid key to get past its rules.
    if [[ $place == 'explain completion' ]]; then
        one 'explain run k'; one 'explain call c'; one 'explain completion _t'
    fi
    for o in ${=opts[$place]}; do
        if [[ $place == clean* && $o != (-h|--help) || "$place $o" == 'compile --clean' ]]; then
            for cell in $words; do
                for pass in filled again; do
                    [[ $pass == filled ]] && fill
                    one "[$pass] $cell $o" removal
                done
            done
        else
            one "$place $o"
        fi
    done
done
for sub in run call completion; do
    for pass in filled again; do
        [[ $pass == filled ]] && fill
        one "[$pass] clean $sub 'k*' '_t' c" removal
    done
done
# The dispatch's own words, among them the internal one.
for cell in '' "''" nope _zache_call -h --help --version '--version K' 'help a b'; do
    one "$cell"
done
unfunction TRAPZERR
return 0
