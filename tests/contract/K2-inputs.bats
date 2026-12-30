#!/usr/bin/env bats
#
# K2: a declared input that changed runs the tool again, once, and the config
# gets the new output. Judged by the tool's own log, never by zache's word.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

# after WHAT GOT FORM: the tool runs once, and not at the start after.
after() {
    contract_is "$1" "ran=1 st=0 got=$2" "$3"
    contract_is "$1, the start after" "ran=0 st=0 got=$2" "$3"
}

# Later than the tick a file system's clock may have.
tick() { sleep 0.05; }

inputs() {
    local f=$1
    after 'the first start' 'v1 x1 i1' "$f"
    tick
    contract_tool v2
    after 'the tool upgraded' 'v2 x1 i1' "$f"
    tick
    contract_tool v3
    after 'the tool replaced by one of the same size' 'v3 x1 i1' "$f"

    # In place, its modification time put back: only the change time tells.
    tick
    cp -p "$h/bin/t" "$h/ref"
    sed 's/w=v3/w=v4/' "$h/ref" > "$h/text"
    cat "$h/text" > "$h/bin/t"
    touch -r "$h/ref" "$h/bin/t"
    after 'the tool rewritten in place, its size and time as before' 'v4 x1 i1' "$f"

    contract_tool v5 bin2
    after 'another tool of the name first on PATH' 'v5 x1 i1' "$f"
    rm "$h/bin2/t"
    after 'that tool removed' 'v4 x1 i1' "$f"

    echo i2 > "$h/in"
    after 'the file rewritten' 'v4 x1 i2' "$f"
    rm "$h/in"
    after 'the file removed' 'v4 x1 none' "$f"
    echo i3 > "$h/in"
    after 'the file made again' 'v4 x1 i3' "$f"

    in_env=(X=x2)
    after 'the variable changed' 'v4 x2 i3' "$f"
    in_env=(X=)
    after 'the variable empty' 'v4  i3' "$f"
    in_env=()
    after 'the variable unset' 'v4 none i3' "$f"

    bin_tool u ':'
    after 'the command installed' 'v4 none i3' "$f"
    rm "$h/bin/u"
    after 'the command removed' 'v4 none i3' "$f"
}

@test "run: each kind of change runs the tool again, once" { inputs run; }
@test "run without a key: each kind of change runs the tool again, once" { inputs implicit; }
@test "run --path: each kind of change runs the tool again, once" { inputs path; }
@test "run --source: each kind of change runs the tool again, once" { inputs source; }
@test "call: each kind of change runs the function again, once" { inputs call; }
@test "completion: each kind of change runs the tool again, once" { inputs completion; }
@test "completion --at: each kind of change runs the tool again, once" { inputs at; }
@test "a bundle's line: each kind of change runs the tool again, once" { inputs bundle; }

@test "other arguments, or a call's function edited, run it again" {
    local f
    for f in run implicit path source call completion at; do
        contract_setup
        after 'no argument' 'v1 x1 i1' "$f"
        : > "$h/arg"
        # The function reads it from a variable of the config's, which a call
        # does not see.
        [[ $f == call ]] || after 'an argument more' 'v1 x1 i1 more' "$f"
    done
    contract_setup
    contract_start call >/dev/null
    : > "$h/f2"
    after 'the function edited' 'v1 x1 i1 f2' call
    : > "$h/f3"
    after 'the function edited, as long as before' 'v1 x1 i1 f3' call
}

@test "a completion's file edited or removed is made again" {
    local f file
    for f in completion at bundle; do
        contract_setup
        after 'the first start' 'v1 x1 i1' "$f"
        file=$h/at/_t
        [[ $f == at ]] || file=$(contract_zsh "$f" 'print -r -- $ZACHE_COMPLETION_DIR/_t')
        rm "$file"
        after 'the file removed' 'v1 x1 i1' "$f"
    done
    contract_setup
    contract_start at >/dev/null
    printf '#compdef t\n# got edited\n' > "$h/at/_t"
    after 'the file edited' 'v1 x1 i1' at
}

@test "--force runs the tool whatever is kept, and later starts use its output" {
    contract_start run >/dev/null
    echo n1 > "$h/note"
    contract_is 'what no line declares' 'ran=0 st=0 got=v1 x1 i1' run
    contract_zsh run 'zache run --force $in k -- t init'
    assert_equal "$(contract_runs)" 1
    contract_is 'after --force' 'ran=0 st=0 got=n1 x1 i1' run
}

@test "a call of an autoloaded function sees an edit of its file, whatever options the config sets" {
    local o
    mkdir -p "$h/fn"
    for o in '' 'setopt ksh_arrays ksh_autoload' 'setopt err_exit' 'unsetopt aliases'; do
        rm -rf "$h/.cache"; mkdir -m 700 "$h/.cache"; : > "$h/log"
        w() { printf 'print run >> $HOME/log\nV=%s\n' "$1" > "$h/fn/probe"; }
        s() { zsh_run "$load_plugin; $o
            fpath=(\$HOME/fn \$fpath); autoload -Uz probe
            zache call -v V -- probe; print \"\$? \$V \$(grep -c . \$HOME/log)\""; }
        w a; run s; assert_output '0 a 1'
        run s; assert_output '0 a 1'
        w bb; run s; assert_output '0 bb 2'
        run s; assert_output '0 bb 2'
    done
}
