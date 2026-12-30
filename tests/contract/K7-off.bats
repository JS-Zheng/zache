#!/usr/bin/env bats
#
# K7: one switch turns zache off. Off, each line does its plain line's work,
# and the store is neither read nor written nor named.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

# The store, each file by its text, mode and times.
store() {
    (cd "$h/.cache/zache" && find . -exec ls -ldn {} + && find . -type f -exec cksum {} +)
}

@test "off, every form gives what the tool prints now, and leaves the store as it was" {
    local f before
    for f in $kept_forms $file_forms; do
        contract_setup
        [[ " $file_forms " == *" $f "* ]] || contract_start "$f" >/dev/null
        contract_start run >/dev/null
        before=$(store)
        # No line declares it, so only the store could still say v1.
        echo n1 > "$h/note"
        # The files of an earlier start on.
        rm -f "$h/at/_t" "$h/o"
        contract_is 'off' 'ran=1 st=0 got=n1 x1 i1' "$f" ZACHE_DISABLE=1
        assert_equal "$(cat "$h/err")" ''
        contract_is 'off, again' 'ran=1 st=0 got=n1 x1 i1' "$f" ZACHE_DISABLE=1
        assert_equal "$f: $(store)" "$f: $before"
    done
}

@test "off, a store that cannot be entered is not missed: no line tells of it" {
    skip_root 'root enters it'
    contract_start run >/dev/null
    chmod 0 "$h/.cache/zache"
    local f
    for f in $kept_forms; do
        rm -rf "$h/at/_t" "$h/.cache/zache-off"
        contract_is 'off' 'ran=1 st=0 got=v1 x1 i1' "$f" ZACHE_DISABLE=1
        assert_equal "$f: $(cat "$h/err")" "$f: "
    done
    chmod 700 "$h/.cache/zache"
}

@test "off, a failing tool does as on: nothing delivered, one line, each start tries again" {
    local f st
    for f in run path source call completion at keep; do
        contract_setup
        contract_tool fail
        case $f in (call) st=3 ;; (*) st=2 ;; esac
        contract_is 'off, failing' "ran=1 st=$st got=none" "$f" ZACHE_DISABLE=1
        contract_is 'off, failing again' "ran=1 st=$st got=none" "$f" ZACHE_DISABLE=1
    done
}

@test "off, nothing names the store, and compinit's dump is the config's" {
    run contract_zsh run 'line; print -r -- "${ZACHE_COMPLETION_DIR-unset} ${ZACHE_COMPDUMP-unset} ${(M)#fpath:#$HOME/.cache/zache/*}"' ZACHE_DISABLE=0
    assert_output 'unset unset 0'
    assert [ ! -e "$h/.cache/zache" ]
}

@test "off, the commands that report on the store say so, and return 2" {
    run contract_zsh run 'for c in status "explain run k" "clean run k" "clean --all" compile; do
            zache ${=c} >/dev/null 2>$HOME/err; print -r -- "$? $(grep -c "^zache: .*off" $HOME/err)"
        done
        zache which t; print -r -- "$? ${REPLY:t}"; zache --help >/dev/null; print -r -- $?' ZACHE_DISABLE=1
    assert_output '2 1
2 1
2 1
2 1
2 1
0 t
0'
}
