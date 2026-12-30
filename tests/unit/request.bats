#!/usr/bin/env bats
#
# What a call's words are made into, by `_zache_request`, which the tools and a
# bundle ask too; and what each kind of record then does for a call.

load '../lib/test_helper.bash'

setup() { h=$BATS_TEST_TMPDIR/home; scratch_home "$h"; }

# req COMMAND WORDS...: each result set, or the status and the line told.
req='req() {
    emulate -L -R zsh -o no_multibyte -o no_aliases
    local _zache_req_key= _zache_req_name= _zache_req_var= _zache_req_form= \
        _zache_req_dest= _zache_req_at= _zache_req_at_path= _zache_req_force= \
        _zache_req_keep= _zache_cmd=$1 st x v out=
    local -a _zache_req_in _zache_req_words _zache_req_vars
    shift
    _zache_request "$@" 2>$HOME/err; st=$?
    if (( st )); then print -r -- "$st $(<$HOME/err)"; return; fi
    for x in in words vars key name form dest at at_path force keep; do
        v=_zache_req_$x
        [[ -z ${(j:,:)${(@P)v}} ]] || out+=" $x=${(j:,:)${(@P)v}}"
    done
    print -r -- "var=$_zache_req_var$out"
}
mk() { :; }'

@test "the inputs keep the call's order, the producer or the function first; --at's file is the last" {
    run zsh_run "$load_plugin; $req"'
        mkdir $HOME/at
        req run k -- t a b
        req run --file /f -V X -c u --cmd /b/w -v out --keep-failure --force k:1 -- t --force
        req run -f "/a b" --var Y --path k -- t
        req run --source --path k -- t
        req run -- t a
        req run -- t A
        req which t
        req which -v V -- /b/t
        req completion --var X _t -- t
        req completion --var X -- /b/t y
        req completion --at $HOME/at/_t --file /f -- t a
        req completion -o $HOME/at/_t -v V -- t
        req call -v a --file /f -v b k -- mk x' HOME="$h"
    # The --at's file by its real path: macOS's TMPDIR is behind a link.
    local r
    r=$(cd "$h" && pwd -P)
    assert_output "var=REPLY in=c,t words=t,a,b key=k name=k form=r
var=out in=c,t,f,/f,V,X,c,u,c,/b/w words=t,--force vars=out key=k:1 name=k:1 form=r force=5 keep=1
var=REPLY in=c,t,f,/a b,V,Y words=t key=k name=k form=p
var=REPLY in=c,t words=t key=k name=k form=f
var=REPLY in=c,t words=t,a key=t:a name=t:a form=r
var=REPLY in=c,t words=t,A key=+9fab5908 name=+9fab5908 form=r
var=REPLY in=c,t words=t
var=V in=c,/b/t words=/b/t vars=V
var=REPLY in=c,t,V,X words=t key=_t name=_t form=c
var=REPLY in=c,/b/t,V,X words=/b/t,y key=_t name=_t form=c
var=REPLY in=c,t,f,/f,a,$r/at/_t words=t,a key=_t name=+${r//\//+s}+sat+s_t form=c at=$h/at/_t at_path=$r/at/_t
var=V in=c,t words=t vars=V key=_t form=c dest=$h/at/_t
var=a in=F,mk,f,/f words=mk,x vars=a,b key=k name=k form=v"
}

@test "words that are no call are 3 with one line" {
    run zsh_run "$load_plugin; $req"'
        req run k
        req run --
        req run k --file /f -- t
        req run --file f k -- t
        req run --file -- t
        req run --file
        req run --file $'\''/a\0b'\'' k -- t
        req run --var 1X k -- t
        req run --var _zache_x k -- t
        req run --cmd a/b k -- t
        req run -v a -v b k -- t
        req run -v a -v a k -- t
        req run -v "a b" k -- t
        req run -v IFS k -- t
        req run --force --force k -- t
        req run --keep-failure --keep-failure k -- t
        req run --path --path k -- t
        req run --nope k -- t
        req run A -- t
        req run .a -- t
        req run k -- command t
        req run k -- ./t
        req run k -- ""
        req run --at /x/_t -- t
        req which a b
        req call k -- mk
        req call -v a k -- nofn
        req call -v a -v a k -- mk
        req completion t -- t
        req completion -v a _t -- t
        req completion --at x/_t -- t
        req completion --at /x/_t/ -- t
        req completion --at /x/t -- t
        req completion --at /x/_t --at /x/_t -- t
        req completion --at /x/_t -o /x/_t -- t
        req completion --at /x/_t _t -- t'
    assert_output "3 zache: run: takes [<key>] -- <command> [args...]
3 zache: run: takes [<key>] -- <command> [args...]
3 zache: run: options come before the key: --file
3 zache: run: a file is an absolute path: f
3 zache: run: --file needs a value: it took '--' as one
3 zache: run: --file needs a value
3 zache: run: --file holds a NUL byte, which no path can: \$'/a\\C-@b'
3 zache: run: not a variable name, or one starting with _zache: 1X
3 zache: run: not a variable name, or one starting with _zache: _zache_x
3 zache: run: a command is a name (no /) or an absolute path: a/b
3 zache: run: -v is given once at most
3 zache: run: -v a is given twice
3 zache: run: not a variable name, or one starting with _zache: 'a b'
3 zache: run: -v IFS: zache delivers into no special variable
3 zache: run: --force is given twice
3 zache: run: --keep-failure is given twice
3 zache: run: --path is given twice
3 zache: run: unknown option: --nope
3 zache: run: a key is lower-case letters, digits and : _ . -, not starting with . or -; or leave it out (run -- ...): A
3 zache: run: a key is lower-case letters, digits and : _ . -, not starting with . or -; or leave it out (run -- ...): .a
3 zache: run: command is a precommand word; name the tool itself
3 zache: run: a command is a name (no /) or an absolute path: ./t
3 zache: run: a command is a name (no /) or an absolute path: ''
3 zache: run: unknown option: --at
3 zache: which: takes one name
3 zache: call: needs -v NAME, the variables to keep, one or more
3 zache: call: not a function: nofn
3 zache: call: -v a is given twice
3 zache: completion: a _name is lower-case letters, digits and _ + -, starting with _: t
3 zache: completion: -v names the file -o writes: it needs -o
3 zache: completion: --at takes an absolute path: x/_t
3 zache: completion: --at names a file: /x/_t/
3 zache: completion: with --at the file's name is the _name: lower-case letters, digits and _ + -, starting with _: t
3 zache: completion: --at is given twice
3 zache: completion: --at and -o are two places: give one
3 zache: completion: with --at the name is the file's: takes -- <command> [args...], no _name"
}

@test "every record, state, --force and --keep-failure: a hit runs nothing, a kept failure is 2, all else runs the tool once" {
    bin_tool gen 'echo run >> "$HOME/log"' '[ ! -e "$HOME/fail" ] || exit 3' 'echo "#compdef gen"'
    # LINE: its status and how often the tool ran.
    run zsh_run 'path=($HOME/bin $path); '"$load_plugin"'
        for cmd in run completion; do
            key=k dir=run; [[ $cmd == run ]] || key=_k dir=comp
            for rec in none good failed bad; do for state in same other; do
                for force in "" --force; do for keep in "" --keep-failure; do
                    command rm -f $_zache_part/$dir/(.|)$key(N) $HOME/fail $HOME/log
                    export V=1
                    case $rec in
                        (good) zache $cmd --var V $key -- gen ;;
                        (failed)
                            : > $HOME/fail
                            zache $cmd --keep-failure --var V $key -- gen
                            ;;
                        (bad)
                            zache $cmd --var V $key -- gen
                            print x > $_zache_part/$dir/$key
                            ;;
                    esac
                    command rm -f $HOME/log
                    [[ $state == same ]] || V=2
                    zache $cmd $force $keep --var V $key -- gen
                    st=$? log=(${(f)"$(cat $HOME/log 2>/dev/null)"})
                    case $rec,$state,$force,$keep in
                        (good,same,,*) want="0 0" ;;
                        (failed,same,,--keep-failure) want="2 0" ;;
                        (failed,*) want="2 1" ;;
                        (*) want="0 1" ;;
                    esac
                    n=$((n + 1))
                    [[ "$st $#log" == $want ]] ||
                        print -r -- "$cmd $rec $state $force $keep: $st $#log, not $want"
                done; done
            done; done
        done 2>/dev/null
        print -r -- $n cases'
    assert_output '64 cases'
}
