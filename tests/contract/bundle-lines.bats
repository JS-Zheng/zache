#!/usr/bin/env bats
#
# A bundle: which of its lines run, and what each leaves. Every pair of what a
# line gave last and what happened since is a row, written from the reference's
# rules on bundles and never from what zache does. All rows go through their
# starts together, as a file changed in the current second is not yet held.

load '../lib/test_helper.bash'

# In a row's HOME: tool WORD [NAME [DIR]] puts a tool there as an upgrade does.
# Its completion holds WORD and its arguments. `fail` prints half and fails;
# `plain` prints no completion.
tool() {
    local f=${3:-bin}/${2:-t}
    {
        printf '%s\n' '#!/bin/sh' "echo ${2:-t} >> \"\$HOME/log\""
        case $1 in
            (fail) printf '%s\n' 'echo "#compdef t"' 'exit 3' ;;
            (plain) printf '%s\n' 'echo no completion' ;;
            (*) printf '%s\n' "echo '#compdef ${2:-t}'" "echo \"# got $1\${1:+ \$*}\"" ;;
        esac
    } > "$f.new"
    chmod 755 "$f.new"
    mv "$f.new" "$f"
}

# def [OPTIONS]: the bundle's file: the row's line, one that always holds, and
# one that fails at every start, after both.
def() {
    printf '%s\n' "completion ${1:---file ~/in --var X --cmd u} _t -- t" 'completion _o -- o' \
        'completion _s -- s' > .config/zache/bundles/b.zache
}

# during CMD: the next start runs CMD once, while its last line does.
during() { printf '%s\n' "$1" > during; }

# in_zsh CMD: CMD in a shell of its own with zache.
in_zsh() {
    zsh_run "path=(\$HOME/bin \$path); $load_plugin
        $1" HOME="$PWD" </dev/null >/dev/null 2>&1
}
upd() { in_zsh "zache bundle update $*"; }
comp() { in_zsh "$1 \$ZACHE_COMPLETION_DIR/_t"; }
switch() { if [[ $(cat mode) == auto ]]; then echo manual; else echo auto; fi > new; mv new mode; }

# One start: `RAN TOLD GOT`, the runs of t, the lines told, and what _t holds;
# with `other`, when the line beside it ran again or is gone.
start() {
    local m=
    [[ $(cat mode) == auto ]] || m=--manual
    : > log
    zsh_run "path=(\$HOME/bin2 \$HOME/bin \$path); X=\$(<\$HOME/x); export X; $load_plugin
        zache bundle $m b" HOME="$PWD" ZSH_TEST_BIN="$ZSH_TEST_BIN" </dev/null >out 2>err
    in_zsh 'for f in _t _o; do
        l=(${(f)"$(<$ZACHE_COMPLETION_DIR/$f)"}); print -r -- ${${(M)l:#"# got "*}[1]#"# got "}; done > $HOME/got'
    {
        printf '%s %s ' "$(grep -c '^t$' log)" "$(grep -vc ' _s: ' err)"
        sed -n '1s/^$/none/p;1s/^..*/&/p' got | sed 1q
    } | tr '\n' ' '
    if [[ $(sed -n 2p got) != v1 ]] || grep -q '^o$' log; then printf 'other '; fi
}

# table MODE: each row's starts, against its column for MODE.
table() {
    local mode=$1 n=0 i j name prep event between auto manual want
    local -a pids=()
    : > "$BATS_TEST_TMPDIR/want"
    while IFS='|' read -r name prep event between auto manual; do
        [[ -n ${name// /} && $name != '#'* ]] || continue
        n=$((n + 1))
        mkdir -p "$BATS_TEST_TMPDIR/r$n"/{bin,bin2,.config/zache/bundles}
        scratch_home "$BATS_TEST_TMPDIR/r$n"
        (
            cd "$BATS_TEST_TMPDIR/r$n"
            echo "$mode" > mode; echo x1 > x; echo i1 > in
            tool v1; tool v1 o; tool v1 u
            printf '%s\n' '#!/bin/sh' 'cd; [ ! -e during ] || { mv during now; '"$BASH"' ./act; }' \
                'exit 3' > bin/s
            chmod 755 bin/s
            def
            printf '%s\n' "$event" > event; printf '%s\n' "$between" > between
            eval "$prep"
        )
        want=$auto
        [[ $mode == auto ]] || want=${manual:-$auto}
        [[ ${want// /} != same ]] || want=$auto
        echo "$name: $want" | tr -s ' ' | sed 's/ $//; s/ :/:/' >> "$BATS_TEST_TMPDIR/want"
        echo "$name" | tr -s ' ' | sed 's/ $//' > "$BATS_TEST_TMPDIR/r$n/name"
    done
    # What a tool runs under a start needs this file's functions.
    for i in 1 2 3 A B; do
        sleep 1.1
        for ((j = 1; j <= n; j++)); do
            (
                cd "$BATS_TEST_TMPDIR/r$j"
                case $i in
                    (A) eval "$(cat event)" ;;
                    (B) eval "$(cat between)" ;;
                esac
                {
                    declare -f tool def in_zsh upd comp zsh_run zsh_test_env scratch_home
                    declare -p ZACHE_ROOT ZSH_TEST_BIN BATS_TEST_TMPDIR load_plugin no_real_home
                    echo 'eval "$(cat now)"'
                } > act
                start > "s$i"
            ) &
            # Only these: bats has a timer of its own among the jobs.
            pids+=("$!")
            ((j % 6 && j < n)) || { wait "${pids[@]}"; pids=(); }
        done
    done
    for ((j = 1; j <= n; j++)); do
        (cd "$BATS_TEST_TMPDIR/r$j" && echo "$(cat name): $(cat sA); $(cat sB)" | tr -s ' ' | sed 's/ $//; s/ ;/;/')
    done > "$BATS_TEST_TMPDIR/have"
    ((n > 40)) || fail 'the table was not read'
    diff "$BATS_TEST_TMPDIR/want" "$BATS_TEST_TMPDIR/have" ||
        fail 'expected < and actual >, each start as RUNS LINES-TOLD COMPLETION'
}

# Three starts under PREP, then EVENT, a start, BETWEEN, a start. `same`: a
# manual bundle does as an auto one.
rows() {
    cat <<'ROWS'
# WHAT                      | PREP            | EVENT                    | BETWEEN  | AUTO              | MANUAL
nothing                     | :               | :                        | :        | 0 0 v1; 0 0 v1    | same
# It gave a completion.
upgraded                    | :               | tool v2                  | :        | 1 0 v2; 0 0 v2    | 0 0 v1; 0 0 v1
upgraded, then update       | :               | tool v2                  | upd      | 1 0 v2; 0 0 v2    | 0 0 v1; 1 0 v2
upgraded and update NAME    | :               | tool v2; upd b           | :        | 1 0 v2; 0 0 v2    | same
upgraded, another's update  | :               | tool v2; upd c           | :        | 1 0 v2; 0 0 v2    | 0 0 v1; 0 0 v1
update alone                | :               | upd                      | :        | 0 0 v1; 0 0 v1    | same
found elsewhere on PATH     | :               | tool v2 t bin2           | :        | 1 0 v2; 0 0 v2    | 0 0 v1; 0 0 v1
its file changed            | :               | echo i2 > in             | :        | 1 0 v1; 0 0 v1    | 0 0 v1; 0 0 v1
its file absent, then there | rm in           | echo i1 > in             | :        | 1 0 v1; 0 0 v1    | 0 0 v1; 0 0 v1
its variable changed        | :               | echo x2 > x              | :        | 1 0 v1; 0 0 v1    | 0 0 v1; 0 0 v1
its --cmd changed           | :               | tool v2 u                | :        | 1 0 v1; 0 0 v1    | 0 0 v1; 0 0 v1
its file changed, update    | :               | echo i2 > in; upd        | :        | 1 0 v1; 0 0 v1    | same
the tool left               | :               | rm bin/t                 | :        | 0 0 v1; 0 0 v1    | same
left, then came back        | :               | rm bin/t                 | tool v2  | 0 0 v1; 1 0 v2    | 0 0 v1; 0 0 v1
left and update, came back  | :               | rm bin/t; upd            | tool v2  | 0 0 v1; 1 0 v2    | same
completion removed          | :               | comp 'rm'                | :        | 1 0 v1; 0 0 v1    | same
completion cleaned          | :               | in_zsh 'zache clean completion _t' | : | 1 0 v1; 0 0 v1 | same
completion replaced         | :               | in_zsh 'zache completion _t -- t z' | : | 1 0 v1; 0 0 v1 | same
completion edited in place  | :               | comp 'print x >>'        | :        | 1 0 v1; 0 0 v1    | 0 0 v1; 0 0 v1
removed, the tool gone      | :               | comp 'rm'; rm bin/t      | tool v1  | 0 0 none; 1 0 v1  | same
removed twice               | :               | comp 'rm'                | comp 'rm' | 1 0 v1; 1 0 v1   | same
the tool now fails          | :               | tool fail                | :        | 1 1 v1; 1 1 v1    | 0 0 v1; 0 0 v1
now fails, update           | :               | tool fail; upd           | :        | 1 1 v1; 1 1 v1    | same
now fails, update, mended   | :               | tool fail; upd           | tool v2  | 1 1 v1; 1 0 v2    | same
now no completion, update   | :               | tool plain; upd          | :        | 1 1 v1; 1 1 v1    | same
the file edited             | :               | echo >> .config/zache/bundles/b.zache | : | 0 0 v1; 0 0 v1 | same
upgraded, the file edited   | :               | tool v2; echo >> .config/zache/bundles/b.zache | : | 1 0 v2; 0 0 v2 | same
upgraded, the mode switched | :               | tool v2; switch          | :        | 1 0 v2; 0 0 v2    | same
switched and back           | :               | tool v2; switch          | switch   | 1 0 v2; 0 0 v2    | same
all cleaned                 | :               | in_zsh 'zache clean --all' | :      | 1 0 v1 other; 0 0 v1 | same
# While a start runs, after the line was judged.
upgraded meanwhile          | :               | during 'tool v2'         | :        | 0 0 v1; 1 0 v2    | 0 0 v1; 0 0 v1
upgraded, update meanwhile  | :               | during 'tool v2; upd'    | :        | 0 0 v1; 1 0 v2    | same
update b meanwhile          | :               | during 'tool v2; upd b'  | :        | 0 0 v1; 1 0 v2    | same
update meanwhile, in a miss | :               | tool v2; upd; during 'tool v3; upd' | : | 1 0 v2; 1 0 v3 | same
cleaned meanwhile           | :               | during "in_zsh 'zache clean completion _t'" | : | 0 0 none; 1 0 v1 | same
the tool left meanwhile     | rm bin/t        | tool v1; during 'rm bin/t' | tool v2 | 1 0 v1; 1 0 v2   | same
arrived meanwhile           | rm bin/t        | during 'tool v1'         | :        | 0 0 none; 1 0 v1  | same
# Its tool was not found.
absent                      | rm bin/t        | :                        | :        | 0 0 none; 0 0 none | same
absent, arrives             | rm bin/t        | tool v1                  | :        | 1 0 v1; 0 0 v1    | same
absent, update, arrives     | rm bin/t        | upd                      | tool v1  | 0 0 none; 1 0 v1  | same
absent, arrives failing     | rm bin/t        | tool fail                | :        | 1 1 none; 1 1 none | same
its --cmd arrives           | rm bin/u        | tool v1 u                | :        | 1 0 v1; 0 0 v1    | same
arrives as its --cmd leaves | rm bin/t        | tool v1; rm bin/u        | tool v1 u | 1 0 v1; 1 0 v1   | same
both absent, one by one     | rm bin/t bin/u  | tool v1 u                | tool v1  | 0 0 none; 1 0 v1  | same
left as its --cmd is absent | rm bin/u        | rm bin/t                 | tool v2  | 0 0 v1; 1 0 v2    | 0 0 v1; 0 0 v1
# Its tool failed, or the call refused it.
fails                       | tool fail       | :                        | :        | 1 1 none; 1 1 none | same
fails, mended               | tool fail       | tool v2                  | :        | 1 0 v2; 0 0 v2    | same
fails, gone                 | tool fail       | rm bin/t                 | tool v2  | 0 0 none; 1 0 v2  | same
failure kept                | tool fail; def --keep-failure | :          | :        | 0 0 none; 0 0 none | same
failure kept, mended        | tool fail; def --keep-failure | tool v2    | :        | 1 0 v2; 0 0 v2    | same
failure kept, fails anew    | tool fail; def --keep-failure | tool fail  | :        | 1 1 none; 0 0 none | same
failure kept, input changed | tool fail; def '--keep-failure --file ~/in' | echo i2 > in | : | 1 1 none; 0 0 none | same
no completion               | tool plain      | :                        | :        | 1 1 none; 1 1 none | same
refused                     | def '--cmd --'  | :                        | def      | 0 1 none; 1 0 v1  | same
ROWS
}

@test "auto: each line runs when something it depends on changed, and then alone" { table auto < <(rows); }
@test "manual: each line runs after an update, or when its tool arrives or its completion goes, and then alone" { table manual < <(rows); }
