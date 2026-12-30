#!/usr/bin/env bats
#
# The parts of zache's code: which may call which, and who sets what.

load '../lib/test_helper.bash'

@test "each part calls the parts the table says, no more and no less, alone sets its variables, and is in one place of a file" {
    run env -i "$ZSH_TEST_BIN" -f "$ZACHE_ROOT/tests/lib/layers.zsh" "$ZACHE_ROOT"
    assert_success
    assert_output ''
}

@test "the check of the parts reports each way to break its rules" {
    local d=$BATS_TEST_TMPDIR/n
    mkdir "$d"
    cp -R "$ZACHE_ROOT/lib" "$ZACHE_ROOT/functions" "$d/"
    # The first statement of a function of each part.
    sed -i.bak -e 's/^_zache_file_make() {$/&\
    _zache_miss a \&\& _zache_from zache-write _zache_put \
    : ${_zache_obs_x::=1}; _zache_rec_x+=("a")\
    local _zache_req_a=1/' \
        -e 's/^_zache_tell() {$/&\
    _zache_defs a/' \
        -e 's/^_zache_defs() {$/&\
    zache run k -- a/' \
        -e 's/^# part: produce$/# part: other/' "$d/lib/zache-command.zsh"
    sed -i.bak -e 's/^_zache_store_place() {$/&\
    _zache_init_root/' \
        -e 's/_zache_store_publish \$1/: $1/' \
        -e 's/^# part: record$/# part: files/' "$d/lib/zache-store.zsh"
    run env -i "$ZSH_TEST_BIN" -f "$ZACHE_ROOT/tests/lib/layers.zsh" "$d"
    assert_failure
    assert_line 'no such part: other'
    assert_line "files calls miss's _zache_miss"
    assert_line "files sets observe's _zache_obs_x"
    assert_line "files sets record's _zache_rec_x"
    assert_line "text calls load's _zache_defs"
    assert_line "load calls command's zache"
    assert_line "store calls start's _zache_init_root"
    assert_line 'record never calls store'
    assert_line 'lib/zache-store.zsh has files twice'
    refute_output --partial _zache_req_a
}
