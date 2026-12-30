#!/usr/bin/env bats
#
# K6: nothing another user could have put there is run. A real second user is
# in tests/privileged; here, the modes that would let one in.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

# What is kept says v1, what the tool says now n1, and no line declares that:
# so v1 is the store read, n1 the store refused.
kept_v1() {
    contract_setup
    contract_start run >/dev/null
    contract_start completion >/dev/null
    echo n1 > "$h/note"
    contract_is 'what no line declares' 'ran=0 st=0 got=v1 x1 i1' run
}

# refused WHAT: the store is not read, and each line does its plain line's
# work, told once.
refused() {
    contract_is "$1" 'ran=1 st=0 got=n1 x1 i1' run
    assert_equal "$(grep -c '^zache: off: ' "$h/err")" 1
    contract_is "$1" 'ran=1 st=0 got=n1 x1 i1' completion
}

@test "a store others may write, or whose partition they may enter, is not read" {
    local part
    kept_v1
    chmod 777 "$h/.cache/zache"
    refused 'the root writable by all'
    kept_v1
    part=$(contract_zsh run 'print -r -- $ZACHE_COMPLETION_DIR:h')
    chmod 755 "$part"
    refused 'the partition open to all'
    kept_v1
    chmod 777 "$h/.cache"
    refused 'the directory above writable by all'
}

@test "a sticky directory above, as /tmp is, holds a store" {
    kept_v1
    chmod 1777 "$h/.cache"
    contract_is 'a sticky directory above' 'ran=0 st=0 got=v1 x1 i1' run
}

@test "what zache keeps is closed to other users, whatever the umask" {
    local f part
    for f in $kept_forms; do
        zsh_run "umask 0; form=$f; path=(\$HOME/bin \$path); $load_plugin
            source \$HOME/rc; line" "${in_env[@]}" 2>/dev/null
    done
    part=$(contract_zsh run 'print -r -- $ZACHE_COMPLETION_DIR:h')
    assert_equal "$(find "$part" -maxdepth 0 -perm 0700)" "$part"
    assert_equal "$(find "$h/.cache/zache" -maxdepth 0 -perm -002)" ''
}

@test "a tool is run from PATH's absolute directories only, never the current one" {
    mkdir "$h/here" "$h/here/sub"
    printf '#!/bin/sh\necho planted >> "$HOME/log"; echo A=planted\n' > "$h/here/evil"
    chmod +x "$h/here/evil"
    cp "$h/here/evil" "$h/here/sub/evil"
    run contract_zsh run 'cd $HOME/here
        for p in . "" sub; do
            path=("$p" /usr/bin /bin)
            zache run k -- evil; print -r -- "$? $REPLY"
            zache which evil; print -r -- "$? $REPLY"
        done
        zache run k -- ./evil 2>/dev/null; print -r -- $?'
    assert_output '1 before
1 before
1 before
1 before
1 before
1 before
3'
    assert_equal "$(contract_runs)" 0
}

@test "a bundle's file that others may write runs nothing" {
    chmod 666 "$h/b.zache"
    contract_is 'a bundle writable by all' 'ran=0 st=2 got=none' bundle
}
