#!/usr/bin/env bats
#
# What a call is refused for before anything runs, as tables, each in one zsh:
# no store is read and no producer runs.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin" "$h/d2" "$h/cwd"
    # These log a run: a case that ran one shows `runs 1`.
    bin_tool tool 'echo run >> "$HOME/log"' 'echo "$@"'
    bin_tool t 'echo run >> "$HOME/log"' 'echo "#compdef t"'
    bin_tool "$h/d2/t" 'echo v1'
}

# key KEY: explain's answer to KEY, for the tools' copy of the rule.
key='key() {
        local o
        o=$(zache explain run "$1") || return
        print -r -- "${o%%: *}"
    }'

@test "a given key is its own name: lower-case letters, digits and : _ . -" {
    run store_run "$key"'
        key fzf:can-1_x.y; print -r -- $?
        o=$(key ${(l:255::a:)}); print -r -- $? ${#o}
        key +0123abcd; print -r -- $?'
    assert_output "run fzf:can-1_x.y
0
0 259
run +0123abcd
0"
}

@test "a key outside the rule is bad usage, one line each: case, a byte outside it, a leading . or -, empty" {
    # Owns the whole text of the key rule's lines.
    run usage_run "$load_plugin" '' \
        'explain run CI_KEY' 'explain run é' 'explain run a/b' 'explain run a@b' \
        'explain run a+b' 'explain run .' 'explain run ..' 'explain run .k' \
        'explain run -k' "explain run ''" "explain run \$'a\\nb'" \
        'explain run +0123ABCD' 'explain run +0123abc'
    assert_equal "${#lines[@]}" 13
    local l
    for l in "${lines[@]}"; do
        assert_regex "$l" '^3\|1\|zache: explain: '
    done
    assert_line --index 0 '3|1|zache: explain: a key is lower-case letters, digits and : _ . -, not starting with . or -, or a hashed name from status: CI_KEY|'
}

@test "run: bad usage returns 3 with one line" {
    local -a cases=('k' 'k tool' 'k -- ' '--' "'' -- tool" 'K -- tool' '.k -- tool'
        'a@b -- tool' 'a+b -- tool' 'k -- ./tool' '-- ./tool'
        'k -- bin/tool' '--cmd bin/x k -- tool' '--file rel k -- tool'
        '--var 1x k -- tool' '--var _zache_x k -- tool' '--env X k -- tool'
        '-x k -- tool' '-v _zache_o k -- tool'
        '-v a -v b k -- tool' '--this k -- tool')
    run usage_run "cd \$HOME/cwd
        path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn
        REPLY=kept" '$REPLY $(runs)' "${cases[@]/#/run }"
    # Owns the whole text of the variable, command and file lines.
    assert_line --index 0 "3|1|zache: run: takes [<key>] -- <command> [args...]|kept runs 0"
    assert_line --index 1 "3|1|zache: run: takes [<key>] -- <command> [args...]|kept runs 0"
    assert_line --index 2 "3|1|zache: run: takes [<key>] -- <command> [args...]|kept runs 0"
    assert_line --index 3 "3|1|zache: run: takes [<key>] -- <command> [args...]|kept runs 0"
    assert_line --index 4 --partial "3|1|zache: run: a key "
    assert_line --index 4 --partial ": ''|kept runs 0"
    assert_line --index 5 --partial "3|1|zache: run: a key "
    assert_line --index 5 --partial ": K|kept runs 0"
    assert_line --index 6 --partial "3|1|zache: run: a key "
    assert_line --index 6 --partial ": .k|kept runs 0"
    assert_line --index 7 --partial "3|1|zache: run: a key "
    assert_line --index 7 --partial ": a@b|kept runs 0"
    assert_line --index 8 --partial "3|1|zache: run: a key "
    assert_line --index 8 --partial ": a+b|kept runs 0"
    assert_line --index 9 "3|1|zache: run: a command is a name (no /) or an absolute path: ./tool|kept runs 0"
    assert_line --index 10 "3|1|zache: run: a command is a name (no /) or an absolute path: ./tool|kept runs 0"
    assert_line --index 11 "3|1|zache: run: a command is a name (no /) or an absolute path: bin/tool|kept runs 0"
    assert_line --index 12 "3|1|zache: run: a command is a name (no /) or an absolute path: bin/x|kept runs 0"
    assert_line --index 13 "3|1|zache: run: a file is an absolute path: rel|kept runs 0"
    assert_line --index 14 "3|1|zache: run: not a variable name, or one starting with _zache: 1x|kept runs 0"
    assert_line --index 15 "3|1|zache: run: not a variable name, or one starting with _zache: _zache_x|kept runs 0"
    assert_line --index 16 "3|1|zache: run: unknown option: --env|kept runs 0"
    assert_line --index 17 "3|1|zache: run: unknown option: -x|kept runs 0"
    assert_line --index 18 "3|1|zache: run: not a variable name, or one starting with _zache: _zache_o|kept runs 0"
    assert_line --index 19 "3|1|zache: run: -v is given once at most|kept runs 0"
    assert_line --index 20 "3|1|zache: run: unknown option: --this|kept runs 0"
    assert_equal "${#lines[@]}" 21
}

@test "call: bad usage is 3 with one line naming the rule, and runs nothing" {
    local -a cases=('' 'k --' '-v X k f' 'k -v X -- cnt' '-v X --' '-v X -k -- cnt'
        '-v X K -- cnt' '-v X a/b -- cnt' 'k -- cnt' '-v X k -- nofn' '-v X k -- t'
        '-v X -v X k -- cnt' '-v 1x k -- cnt' '-v _zache_x k -- cnt'
        '-v X --cmd bin/t k -- cnt' '-v X --file rel k -- cnt' '-v X --var 1x k -- cnt'
        '-v X --source k -- cnt' '-v X --path k -- cnt' '-v X --this k -- cnt'
        "-v X '' -- cnt" '-v X -t k -- cnt')
    run usage_run "path=(\$HOME/d2 \$path)
        $load_plugin
        n=0; cnt() { (( ++n )); X=\$n }" '$n' "${cases[@]/#/call }"
    assert_line --index 0 "3|1|zache: call: takes [<key>] -- <function> [args...]|0"
    assert_line --index 1 "3|1|zache: call: takes [<key>] -- <function> [args...]|0"
    assert_line --index 2 "3|1|zache: call: takes [<key>] -- <function> [args...]|0"
    assert_line --index 3 "3|1|zache: call: options come before the key: -v|0"
    assert_line --index 4 "3|1|zache: call: takes [<key>] -- <function> [args...]|0"
    assert_line --index 5 "3|1|zache: call: unknown option: -k|0"
    assert_line --index 6 --partial "3|1|zache: call: a key "
    assert_line --index 6 --partial ": K|0"
    assert_line --index 7 --partial "3|1|zache: call: a key "
    assert_line --index 7 --partial ": a/b|0"
    assert_line --index 8 "3|1|zache: call: needs -v NAME, the variables to keep, one or more|0"
    assert_line --index 9 "3|1|zache: call: not a function: nofn|0"
    assert_line --index 10 "3|1|zache: call: not a function: t|0"
    assert_line --index 11 "3|1|zache: call: -v X is given twice|0"
    assert_line --index 12 --partial "3|1|zache: call: "
    assert_line --index 12 --partial "variable name"
    assert_line --index 12 --partial "1x|0"
    assert_line --index 13 --partial "3|1|zache: call: "
    assert_line --index 13 --partial "variable name"
    assert_line --index 13 --partial "_zache_x|0"
    assert_line --index 14 --partial "3|1|zache: call: "
    assert_line --index 14 --partial "a command"
    assert_line --index 14 --partial "bin/t|0"
    assert_line --index 15 --partial "3|1|zache: call: "
    assert_line --index 15 --partial "a file"
    assert_line --index 15 --partial "rel|0"
    assert_line --index 16 --partial "3|1|zache: call: "
    assert_line --index 16 --partial "variable name"
    assert_line --index 16 --partial "1x|0"
    assert_line --index 17 "3|1|zache: call: unknown option: --source|0"
    assert_line --index 18 "3|1|zache: call: unknown option: --path|0"
    assert_line --index 19 "3|1|zache: call: unknown option: --this|0"
    assert_line --index 20 --partial "3|1|zache: call: a key "
    assert_line --index 20 --partial ": ''|0"
    assert_line --index 21 "3|1|zache: call: unknown option: -t|0"
    assert_equal "${#lines[@]}" 22
}

@test "which: bad usage returns 3 with one line and writes nothing" {
    local -a cases=('' 't t' 'bin/t' "''" '-x t' '-v' '-v 1x t' '-v _zache_p t'
        '-v a-b t' '-v R t' '-v A t' '-v I t' '-v F t' '-v U t' '-v PS4 t' '-v WORDCHARS t')
    run usage_run "path=(\$HOME/d2 \$path)
        $load_plugin
        typeset -r R=r; typeset -a A=(a); typeset -i I=1; typeset -F F=1; typeset -u U=u
        unset WORDCHARS; REPLY=kept" '$REPLY $R $A $I' "${cases[@]/#/which }"
    assert_line --index 0 "3|1|zache: which: takes one name|kept r a 1"
    assert_line --index 1 "3|1|zache: which: takes one name|kept r a 1"
    assert_line --index 2 --partial "3|1|zache: which"
    assert_line --index 2 --partial "bin/t|kept r a 1"
    assert_line --index 3 --partial "3|1|zache: which"
    assert_line --index 3 --partial "''|kept r a 1"
    assert_line --index 4 "3|1|zache: which: unknown option: -x|kept r a 1"
    assert_line --index 5 "3|1|zache: which: -v needs a value|kept r a 1"
    assert_line --index 6 --partial "3|1|zache: which"
    assert_line --index 6 --partial "1x|kept r a 1"
    assert_line --index 7 --partial "3|1|zache: which"
    assert_line --index 7 --partial "_zache_p|kept r a 1"
    assert_line --index 8 --partial "3|1|zache: which"
    assert_line --index 8 --partial "a-b|kept r a 1"
    assert_line --index 9 "3|1|zache: which: -v R is a scalar-readonly, not a plain scalar|kept r a 1"
    assert_line --index 10 "3|1|zache: which: -v A is an array, not a plain scalar|kept r a 1"
    assert_line --index 11 "3|1|zache: which: -v I is an integer, not a plain scalar|kept r a 1"
    assert_line --index 12 "3|1|zache: which: -v F is a float, not a plain scalar|kept r a 1"
    assert_line --index 13 "3|1|zache: which: -v U is a scalar-upper, not a plain scalar|kept r a 1"
    assert_line --index 14 "3|1|zache: which: -v PS4 is a scalar-special, not a plain scalar|kept r a 1"
    assert_line --index 15 "3|1|zache: which: -v WORDCHARS: zache delivers into no special variable|kept r a 1"
    assert_equal "${#lines[@]}" 16
}

@test "completion --at: bad usage is 3" {
    # Owns the whole text of --at's usage lines.
    run usage_run "path=(\$HOME/bin \$path); $load_plugin" '' \
        'completion --at rel/_t -- t' 'completion --at /x/_t _t -- t' 'completion --at /a/_t --at /b/_t -- t' \
        'completion --at /x/_t --' 'completion --at /x/_t' 'completion -o /x/_t --'
    assert_output "3|1|zache: completion: --at takes an absolute path: rel/_t|
3|1|zache: completion: with --at the name is the file's: takes -- <command> [args...], no _name|
3|1|zache: completion: --at is given twice|
3|1|zache: completion: with --at takes -- <command> [args...]|
3|1|zache: completion: with --at takes -- <command> [args...]|
3|1|zache: completion: with -o takes -- <command> [args...]|"
}

@test "a _name is the function's: lower case, digits, _ + -, starting with _" {
    # Owns the whole text of the _name rule's line.
    local -a names=(t _T _a.zwc _a/b . .. _ä "'_a b'")
    names=("${names[@]/%/ -- t}")
    run usage_run "path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn" \
        '$(runs)' "${names[@]/#/completion }"
    local rule='3|1|zache: completion: a _name is lower-case letters, digits and _ + -, starting with _:'
    local uml
    # As zsh quotes it in the same locale.
    uml=$(zsh_run 'x=_ä; print -r -- ${(q+)x}')
    assert_output "$rule t|runs 0
$rule _T|runs 0
$rule _a.zwc|runs 0
$rule _a/b|runs 0
$rule .|runs 0
$rule ..|runs 0
$rule $uml|runs 0
$rule '_a b'|runs 0"
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        zache completion _a-b+c_1 -- t; print -r -- \$?" </dev/null
    assert_output 0
}

@test "a bad key or _name is shown whole: a bad character past byte 40 is named, and nothing is cut" {
    local a44
    a44=$(printf 'a%.0s' {1..44})
    run usage_run "path=(\$HOME/bin \$path); $load_plugin" '' \
        "run ${a44}K -- tool" "explain run ${a44}K" "explain completion _${a44}T"
    assert_line --index 0 --partial "3|1|zache: run"
    assert_line --index 0 --partial "${a44}K|"
    assert_line --index 1 --partial "3|1|zache: explain"
    assert_line --index 1 --partial "${a44}K|"
    assert_line --index 2 --partial "3|1|zache: explain"
    assert_line --index 2 --partial "_${a44}T|"
    assert_equal "${#lines[@]}" 3
}

@test "a value holding a newline or a quote is shown as zsh would read it, and the bad usage stays one line" {
    run usage_run "$load_plugin; f() { : }" '' \
        "run --\$'a\\nb' k -- x" "run \$'K\\ny' -- x" "completion --at \$'r\\nx' -- t" \
        "call -v \$'a\\nb' -- f" "clean \$'bo\\ngus'" "explain \$'x\\ny' k" \
        "\$'no\\npe'" "help \$'a\\nb'" "run \"it's\" -- x" \
        "explain run \$'k\\ny'" "explain completion \$'_a\\nb'"
    assert_line --index 0 "3|1|zache: run: unknown option: \$'--a\\nb'|"
    assert_line --index 1 --partial "3|1|zache: run"
    assert_line --index 1 --partial "\$'K\\ny'|"
    assert_line --index 2 --partial "3|1|zache: completion"
    assert_line --index 2 --partial "\$'r\\nx'|"
    assert_line --index 3 --partial "3|1|zache: call"
    assert_line --index 3 --partial "\$'a\\nb'|"
    assert_line --index 4 "3|1|zache: clean: unknown subcommand: \$'bo\\ngus'|"
    assert_line --index 5 --partial "3|1|zache: explain: unknown subcommand: \$'x\\ny'; "
    assert_line --index 6 --partial "3|1|zache: \$'no\\npe': no such command; "
    assert_line --index 7 --partial "3|1|zache: help: \$'a\\nb': no such command; "
    assert_line --index 8 --partial "3|1|zache: run"
    assert_line --index 8 --partial "'it'\\''s'|"
    assert_line --index 9 --partial "3|1|zache: explain"
    assert_line --index 9 --partial "\$'k\\ny'|"
    assert_line --index 10 --partial "3|1|zache: explain"
    assert_line --index 10 --partial "\$'_a\\nb'|"
    assert_equal "${#lines[@]}" 11
}
