#!/usr/bin/env bats
#
# K4: a tool that fails delivers nothing, replaces nothing and is told; the
# next start tries again, unless the config asked to remember.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

# told FORM: the one line of a failure; a call is as silent as its function.
told() {
    local n
    n=$(grep -c . "$h/err" || true)
    if [[ $1 == call ]]; then assert_equal "$1: $n" "$1: 0"; else assert_equal "$1: $n" "$1: 1"; fi
}

@test "half an output and a failure: nothing is delivered, one line tells it, and each start tries again" {
    local f st
    for f in $kept_forms; do
        contract_setup
        contract_tool fail
        # A call returns its function's status; a bundle's line fails alone.
        case $f in (call) st=3 ;; (bundle) st=0 ;; (*) st=2 ;; esac
        contract_is 'the first start' "ran=1 st=$st got=none" "$f"
        told "$f"
        contract_is 'the second' "ran=1 st=$st got=none" "$f"
        told "$f"
        contract_tool v2
        contract_is 'the tool mended' 'ran=1 st=0 got=v2 x1 i1' "$f"
    done
}

@test "an upgrade that broke the tool: no old text runs, and an earlier completion stays" {
    local f
    for f in $kept_forms; do
        contract_setup
        contract_start "$f" >/dev/null
        contract_tool fail
        case $f in
            (call) contract_is 'broken' 'ran=1 st=3 got=none' "$f" ;;
            (run|implicit|path|source) contract_is 'broken' 'ran=1 st=2 got=none' "$f" ;;
            (bundle) contract_is 'broken' 'ran=1 st=0 got=v1 x1 i1' "$f" ;;
            (*) contract_is 'broken' 'ran=1 st=2 got=v1 x1 i1' "$f" ;;
        esac
        told "$f"
    done
}

@test "a failure leaves REPLY and the -v variable as they were" {
    contract_tool fail
    run contract_zsh run 'V=mine
        zache run k -- t init 2>/dev/null; print -r -- $? $REPLY
        zache run -v V k -- t init 2>/dev/null; print -r -- $? $V
        zache run --path k -- t init 2>/dev/null; print -r -- $? $REPLY
        zache run --source k -- t init 2>/dev/null; print -r -- $? $REPLY
        zache run -o $HOME/o -- t init 2>/dev/null; print -r -- $? $REPLY
        zache run k -- nosuch; print -r -- $? $REPLY'
    assert_output '2 before
2 mine
2 before
2 before
2 before
1 before'
}

@test "-o: a failure leaves the file as it was" {
    local f
    for f in $file_forms; do contract_start "$f" >/dev/null; done
    contract_tool fail
    contract_is 'broken' 'ran=1 st=2 got=v1 x1 i1' completion-o
    contract_is 'broken' 'ran=1 st=2 got=none' run-o
    contract_is 'broken' 'ran=1 st=3 got=none' call-o
    run cat "$h/o"
    refute_output --partial half
    assert_output --partial 'v1 x1 i1'
}

@test "--force that fails keeps what an earlier start kept" {
    contract_start run >/dev/null
    contract_start at >/dev/null
    : > "$h/broken"
    run contract_zsh run 'zache run --force $in k -- t init 2>/dev/null; print -r -- $? $REPLY
        zache completion --force --at $HOME/at/_t $in -- t comp 2>/dev/null; print -r -- $?'
    assert_output '2 before
2'
    contract_is 'after it' 'ran=0 st=0 got=v1 x1 i1' run
    contract_is 'after it' 'ran=0 st=0 got=v1 x1 i1' at
}

@test "a completion whose output does not start with #compdef is a failure" {
    contract_start completion >/dev/null
    contract_start at >/dev/null
    bin_tool t 'echo t >> $HOME/log' 'echo "# got no-compdef"'
    contract_is 'no #compdef' 'ran=1 st=2 got=v1 x1 i1' completion
    contract_is 'no #compdef' 'ran=1 st=2 got=v1 x1 i1' at
}

@test "--keep-failure: told once, then silent and not run until an input changes" {
    local f
    for f in keep keep-completion; do
        contract_setup
        contract_tool fail
        contract_is 'the first start' 'ran=1 st=2 got=none' "$f"
        told "$f"
        run cat "$h/err"
        assert_output --partial 'retry: zache clean '
        contract_is 'the second' 'ran=0 st=2 got=none' "$f"
        assert_equal "$(cat "$h/err")" ''
        echo i2 > "$h/in"
        contract_is 'another input' 'ran=1 st=2 got=none' "$f"
        contract_tool v2
        contract_is 'the tool mended' 'ran=1 st=0 got=v2 x1 i2' "$f"
        contract_is 'the start after' 'ran=0 st=0 got=v2 x1 i2' "$f"
    done
}

@test "--keep-failure remembers no status of 126 or more" {
    local s
    for s in 126 127 130; do
        contract_tool "exit$s"
        contract_is "status $s" 'ran=1 st=2 got=none' keep
        contract_is "status $s again" 'ran=1 st=2 got=none' keep
    done
    contract_tool exit125
    contract_is 'status 125' 'ran=1 st=2 got=none' keep
    contract_is 'status 125 again' 'ran=0 st=2 got=none' keep
}
