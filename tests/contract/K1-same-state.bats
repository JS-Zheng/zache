#!/usr/bin/env bats
#
# K1: with zache or without it the config ends in the same state. The plain
# line is `out=$(tool) && eval "$out"`; what each must give is also written
# out here, so a fault common to both is seen.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() {
    contract_setup
    # What startup scripts do: every kind of name, an option, a trap, a
    # local of the caller's, a status.
    cat > "$h/bin/t" <<'SH'
#!/bin/sh
cat <<'ZSH'
typeset -g S='two  words * $x' E= U=$'a\nb\\c é'
export X1=exported PATH="$PATH:/nowhere/bin"
typeset -gi N=7; typeset -ga L=(a '' 'b c'); typeset -gA H=(k1 v1 'k 2' '')
fn() { print -r -- "fn $1 $S"; }
alias ll='ls -l'
setopt auto_cd
unset GONE
trap 'print usr1' USR1
local_seen=$inner; inner=changed
false
ZSH
SH
    # snap: the shell, but for what zache is documented to add.
    cat > "$h/snap" <<'ZSH'
snap() {
    builtin setopt >| $HOME/opts
    emulate -L zsh -o extended_glob
    zmodload zsh/parameter
    local snap_n
    print -r -- "options ${(f)"$(<$HOME/opts)"}"
    for snap_n in ${(ok)parameters}; do
        case $snap_n:$parameters[$snap_n] in
            (snap_*|zache*|_zache*|form:*|out:*|REPLY:*) ;;
            (ZACHE_COMPLETION_DIR:*|ZACHE_COMPDUMP:*|ZSH_EXECUTION_STRING:*) ;;
            (PATH:*) print -r -- "PATH=$PATH" ;;
            (*special*|*autoload*|*undefined*) ;;
            (*) typeset -p -- $snap_n ;;
        esac
    done
    for snap_n in ${(ok)functions}; do
        [[ $snap_n == (snap|line|zache|zache-*|_zache*) ]] || print -r -- "$snap_n() $functions[$snap_n]"
    done
    print -r -- "aliases ${(kv)aliases}"
    trap
}
line() {
    case $form in
        (plain) out=$(t) && eval "$out" ;;
        (run) zache run k -- t && eval "$REPLY" ;;
        (implicit) zache run -- t && eval "$REPLY" ;;
        (var) zache run -v out k -- t && eval "$out" ;;
        (path) zache run --path k -- t && source "$REPLY" ;;
        (source) zache run --source k -- t && source "$REPLY" ;;
        (run-o) zache run -o $HOME/o -- t && source "$REPLY" ;;
    esac
}
ZSH
}

# whole FORM OPTIONS: the state one start ends in. The plain one loads no
# zache.
whole() {
    local load=$load_plugin
    [[ $1 != plain ]] || load=:
    zsh_run "form=$1; path=(\$HOME/bin \$path); GONE=1 inner=mine
$load; source \$HOME/snap
$2
line; print -r -- \"status \$?\"
snap; fn 1" LC_ALL="${utf:-C}" 2>&1
}

same_in_every_way() {
    local f n want
    want=$(whole plain "$1")
    for f in run implicit var path source run-o; do
        for n in miss hit; do
            assert_equal "$f $n
$(whole "$f" "$1")" "$f $n
$want"
        done
    done
    printf '%s\n' "$want" > "$h/want"
}

@test "a script leaves the shell as its plain line leaves it, at a miss and at a hit" {
    same_in_every_way :
    run cat "$h/want"
    assert_line 'status 1'
    assert_line --partial "S='two  words * \$x'"
    assert_line --partial 'X1=exported'
    assert_line --regexp '^typeset .*-i.* N=7$'
    assert_line --partial "L=( a '' 'b c' )"
    assert_line --regexp '^options .*autocd'
    assert_line --regexp '^PATH=.*:/nowhere/bin$'
    assert_line --regexp '^aliases .*ll ls -l'
    assert_line --partial 'local_seen=mine'
    assert_line --partial 'inner=changed'
    assert_line --partial 'print usr1'
    assert_line 'fn 1 two  words * $x'
    refute_line --partial 'GONE'
}

@test "the same under options that change how zsh reads code" {
    local o
    for o in 'setopt sh_word_split glob_subst' 'setopt no_unset extended_glob null_glob' \
        'setopt no_glob no_clobber' 'setopt posix_builtins'; do
        rm -rf "$h/.cache/zache" "$h/o"
        same_in_every_way "$o"
    done
}

@test "the same inside a function: the script sees and sets the caller's locals" {
    local f n
    for f in plain run path source; do
        for n in miss hit; do
            [[ $f != plain || $n != hit ]] || continue
            run whole "$f" 'inner=outer
                g() { local inner=mine; line; print -r -- "in: $inner $local_seen"; }
                g; print -r -- "out: $inner"; exit'
            assert_output 'in: changed mine
out: outer'
        done
    done
}

@test "the text arrives as \$(...) gives it, whatever bytes it holds" {
    # Trailing newlines, a backslash, a tab, bytes outside any encoding, a \r.
    printf '%s\n' '#!/bin/sh' "printf 'a\\nb\\tc \\377\\201 \\\\ d\\r\\n\\n\\n'" > "$h/bin/t"
    local n
    for n in miss hit; do
        run bash -c '"$@" | od -An -v -tx1 | tr -d " \n"' _ \
            env -i HOME="$h" PATH="$h/bin:/usr/bin:/bin" ZACHE_ROOT="$ZACHE_ROOT" \
            "$ZSH_TEST_BIN" -f -c "$load_plugin; zache run k -- t; print -rn -- \$REPLY"
        assert_output '610a620963''20ff8120''5c20640d'
    done
}

@test "a producer that is not installed: 1, silent, and nothing after && runs" {
    rm "$h/bin/t"
    run whole run 'line; print -r -- "status $? ${S-none}"; exit'
    assert_output 'status 1 none'
}

@test "a ZERR trap of the caller's fires once for a failing line, and never at a hit" {
    printf '#!/bin/sh\necho "[ -e $HOME/ok ] || exit 3" >/dev/null\n[ -e $HOME/ok ] || exit 3\necho Q=1\n' > "$h/bin/t"
    local s='fired=0; TRAPZERR() { (( ++fired )) }
        zache run k -- t 2>/dev/null; print -r -- "$? fired $fired"; exit'
    run whole run "$s"
    assert_output '2 fired 1'
    : > "$h/ok"
    run whole run "$s"
    assert_output '0 fired 0'
    run whole run "$s"
    assert_output '0 fired 0'
}
