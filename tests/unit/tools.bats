#!/usr/bin/env bats
#
# tests/run, tests/stamp and the helpers of tests/lib: a tool that reports a
# pass it did not see makes every other result doubtful.

load '../lib/test_helper.bash'

@test "tests/run: a path naming no tests is 2, naming it, beside paths that do too" {
    local none=$BATS_TEST_TMPDIR/none
    mkdir "$none"
    run "$ZACHE_ROOT/tests/run" "$none"
    assert_failure 2
    assert_output "tests/run: no .bats file in: $none"
    run "$ZACHE_ROOT/tests/run" "$none" "$ZACHE_ROOT/tests/unit/off.bats" "$none.bats"
    assert_failure 2
    assert_output "tests/run: no .bats file in: $none $none.bats"
}

@test "tests/run: a file that ran no test fails, naming it, beside one that passed" {
    local d=$BATS_TEST_TMPDIR/r
    mkdir "$d"
    printf '%s\n' '# no test here' 'helper() { true; }' > "$d/empty.bats"
    printf '%s\n' '@test "holds" { true; }' > "$d/one.bats"
    # Without a countdown of its own: ended before that listens, a test this
    # short can leave it running.
    BATS_TEST_TIMEOUT='' run "$ZACHE_ROOT/tests/run" "$d/empty.bats" "$d/one.bats"
    assert_failure 1
    assert_line "tests/run: no test ran in $d/empty.bats"
    assert_line "# failed: $d/empty.bats"
}

@test "tests/lib/zsh_test_bin: the zsh under test as an absolute path; a name that is no file is 2" {
    local d=$BATS_TEST_TMPDIR/zb
    mkdir "$d"
    ln -s "$ZSH_TEST_BIN" "$d/zsh"
    ln -s "$ZSH_TEST_BIN" "$d/zz"
    zb() {
        run env -i PATH="$d:/usr/bin:/bin" "$@" "$ZACHE_ROOT/tests/lib/zsh_test_bin"
    }
    zb
    assert_success
    assert_output "$d/zsh"
    zb ZSH_TEST_BIN=zz
    assert_output "$d/zz"
    run sh -c 'cd "$1" && ZSH_TEST_BIN=zb/zz "$2"' sh "$BATS_TEST_TMPDIR" "$ZACHE_ROOT/tests/lib/zsh_test_bin"
    assert_output "$(cd "$BATS_TEST_TMPDIR" && pwd)/zb/zz"
    for z in nosuch echo "$d" "$d/none"; do
        zb ZSH_TEST_BIN="$z"
        assert_failure 2
        assert_output "tests/lib/zsh_test_bin: no executable zsh: $z"
    done
    # A builtin's name is no file, even beside an executable of that name.
    ln -s "$ZSH_TEST_BIN" "$BATS_TEST_TMPDIR/echo"
    run sh -c 'cd "$1" && ZSH_TEST_BIN=echo "$2"' sh "$BATS_TEST_TMPDIR" "$ZACHE_ROOT/tests/lib/zsh_test_bin"
    assert_failure 2
}

@test "tests/lib/scratch_loaded.zsh: a copy that went off is 2, so no probe answers off for every cell" {
    # A HOME holding `..` turns the store off.
    local t=$BATS_TEST_TMPDIR
    scratch_home "$t/h"
    run --separate-stderr env -i HOME="$t/h/../h" TMPDIR="$t" PATH=/usr/bin:/bin \
        "$ZSH_TEST_BIN" -fc '. "$@"' zsh "$ZACHE_ROOT/tests/lib/cli_options.zsh" "$ZACHE_ROOT"
    assert_failure 2
    assert_output ''
    [[ $stderr == "cli_options.zsh: the copy did not load as asked: zache: off: the store's root must be absolute"* ]] ||
        { echo "stderr: $stderr"; false; }
}

@test "tests/stamp: a file not holding its token line exactly once is 1, writing nothing" {
    local s=$BATS_TEST_TMPDIR/s
    mkdir -p "$s/tests" "$s/lib"
    cp "$ZACHE_ROOT/tests/stamp" "$s/tests/"
    cp -R "$ZACHE_ROOT/functions" "$ZACHE_ROOT/zache.plugin.zsh" "$s/"
    grep -v '_zache_build=' "$ZACHE_ROOT/lib/zache-command.zsh" > "$s/lib/zache-command.zsh"
    cp "$ZACHE_ROOT/lib/zache-store.zsh" "$s/lib/"
    run "$s/tests/stamp"
    assert_failure 1
    assert_output 'tests/stamp: lib/zache-command.zsh does not hold its token line once'
    run "$s/tests/stamp" --check
    assert_failure 1
    assert_output 'tests/stamp: lib/zache-command.zsh does not hold its token line once'
    cmp -s "$ZACHE_ROOT/functions/zache-usage" "$s/functions/zache-usage" || false
    cp "$ZACHE_ROOT/lib/zache-command.zsh" "$s/lib/"
    grep -v '^\[\[ ${_zache_build-} == ' "$ZACHE_ROOT/lib/zache-store.zsh" > "$s/lib/zache-store.zsh"
    run "$s/tests/stamp"
    assert_failure 1
    assert_output 'tests/stamp: lib/zache-store.zsh does not hold its token line once'
    cmp -s "$ZACHE_ROOT/lib/zache-command.zsh" "$s/lib/zache-command.zsh" || false
    cp "$ZACHE_ROOT/lib/zache-store.zsh" "$s/lib/"
    grep '^\[\[ ${_zache_build-} == ' "$ZACHE_ROOT/functions/zache-status" >> "$s/functions/zache-status"
    run "$s/tests/stamp"
    assert_failure 1
    assert_output 'tests/stamp: functions/zache-status does not hold its token line once'
    grep -v '^\[\[ ${_zache_build-} == ' "$ZACHE_ROOT/functions/zache-status" > "$s/functions/zache-status"
    run "$s/tests/stamp" --check
    assert_failure 1
    assert_output 'tests/stamp: functions/zache-status does not hold its token line once'
    cmp -s "$ZACHE_ROOT/lib/zache-command.zsh" "$s/lib/zache-command.zsh" || false
    cp "$ZACHE_ROOT/functions/zache-status" "$s/functions/"
    grep -v '_zache_build == ' "$ZACHE_ROOT/zache.plugin.zsh" > "$s/zache.plugin.zsh"
    run "$s/tests/stamp"
    assert_failure 1
    assert_output 'tests/stamp: zache.plugin.zsh does not hold its token line once'
    cp "$ZACHE_ROOT/zache.plugin.zsh" "$s/"
    run "$s/tests/stamp"
    assert_success
    run "$s/tests/stamp" --check
    assert_success
}

lib_token() {
    sed -n 's/^typeset -g _zache_build=\([0-9]*\)$/\1/p' "$1/lib/zache-command.zsh"
}

@test "tests/stamp: the token covers lib/ and every file of functions/ zache loads, and is written into each" {
    # The checkout's token may be stale, so the copy is stamped first.
    local s=$BATS_TEST_TMPDIR/s b=$BATS_TEST_TMPDIR/b f g was now
    mkdir -p "$s/tests" "$b"
    cp "$ZACHE_ROOT/tests/stamp" "$s/tests/"
    cp -R "$ZACHE_ROOT/lib" "$ZACHE_ROOT/functions" "$ZACHE_ROOT/zache.plugin.zsh" "$s/"
    "$s/tests/stamp" >/dev/null
    cp -R "$s/lib" "$s/functions" "$b/"
    was=$(lib_token "$s")
    printf '# x\n' >> "$s/functions/zache"
    printf 'x\n' > "$s/functions/zache-status.zwc"
    # A stray copy beside them is neither read nor written.
    printf '# x\n' | cat "$ZACHE_ROOT/functions/zache-status" - > "$s/functions/zache-status.orig"
    cp "$s/functions/zache-status.orig" "$s/stray"
    run "$s/tests/stamp" --check
    assert_success
    run "$s/tests/stamp" --list
    assert_line functions/zache-usage
    refute_line functions/zache
    refute_output --partial .zwc
    refute_output --partial .orig
    for f in $("$ZACHE_ROOT/tests/stamp" --list); do
        cp "$b"/functions/zache-* "$s/functions/"
        cp "$b"/lib/zache*.zsh "$s/lib/"
        printf '# x\n' >> "$s/$f"
        run "$s/tests/stamp" --check
        assert_failure 1
        assert_output --regexp "^stale build token \($was, want [0-9]+\): run tests/stamp\$"
        [[ $output != *"want $was)"* ]] || fail "${f##*/}: the token did not change"
    done
    # With the last one changed: the new token goes into each file.
    run "$s/tests/stamp"
    assert_success
    now=$(lib_token "$s")
    assert_output "build token $now"
    [[ $now != "$was" ]] || fail 'the token did not change'
    for g in $("$s/tests/stamp" --list); do
        grep -qxF "[[ \${_zache_build-} == $now ]] || { _zache_stale=1; return 2 }" "$s/$g" ||
            fail "$g does not hold the new token"
    done
    run "$s/tests/stamp" --check
    assert_success
    cmp -s "$s/stray" "$s/functions/zache-status.orig" || fail 'the stray copy was written'
    cp "$b/lib/zache-command.zsh" "$b/lib/zache-store.zsh" "$s/lib/"
    cp "$b"/functions/zache-* "$s/functions/"
    printf '# x\n' >> "$s/lib/zache-command.zsh"
    run "$s/tests/stamp" --check
    assert_failure 1
    run "$s/tests/stamp"
    assert_success
    now=$(lib_token "$s")
    [[ $now != "$was" ]] || fail "zache-command.zsh: the token did not change"
    grep -q "_zache_build == $now " "$s/zache.plugin.zsh" || fail 'zache.plugin.zsh does not hold the new token'
    was=$now
    printf '# x\n' >> "$s/zache.plugin.zsh"
    run "$s/tests/stamp" --check
    assert_failure 1
    "$s/tests/stamp" >/dev/null
    [[ $(lib_token "$s") != "$was" ]] || fail "zache.plugin.zsh: the token did not change"
}

@test "tests/stamp --agree: 0 when every file holds the base's token, fresh or stale; 1 naming a file that holds another" {
    # A stale but shared token passes --agree and fails --check.
    local s=$BATS_TEST_TMPDIR/s
    mkdir -p "$s/tests"
    cp "$ZACHE_ROOT/tests/stamp" "$s/tests/"
    cp -R "$ZACHE_ROOT/lib" "$ZACHE_ROOT/functions" "$ZACHE_ROOT/zache.plugin.zsh" "$s/"
    "$s/tests/stamp" >/dev/null
    printf '# x\n' >> "$s/functions/zache-status"
    run "$s/tests/stamp" --agree
    assert_success
    assert_output ''
    run "$s/tests/stamp" --check
    assert_failure 1
    sed 's/^\[\[ ${_zache_build-} == [0-9]* /[[ ${_zache_build-} == 1 /' "$s/functions/zache-clean" > "$s/x"
    mv "$s/x" "$s/functions/zache-clean"
    run "$s/tests/stamp" --agree
    assert_failure 1
    assert_output --regexp "^tests/stamp: functions/zache-clean does not hold lib/zache-command.zsh's token [0-9]+\$"
    "$s/tests/stamp" >/dev/null
    sed 's/_zache_build == [0-9]* /_zache_build == 1 /' "$s/zache.plugin.zsh" > "$s/x"
    mv "$s/x" "$s/zache.plugin.zsh"
    run "$s/tests/stamp" --agree
    assert_failure 1
    assert_output --regexp "^tests/stamp: zache.plugin.zsh does not hold lib/zache-command.zsh's token [0-9]+\$"
}

@test "tests/stamp: an unknown argument is 2 with its usage, writing nothing" {
    local s=$BATS_TEST_TMPDIR/s
    mkdir -p "$s/tests"
    cp "$ZACHE_ROOT/tests/stamp" "$s/tests/"
    cp -R "$ZACHE_ROOT/lib" "$ZACHE_ROOT/functions" "$ZACHE_ROOT/zache.plugin.zsh" "$s/"
    printf '# x\n' >> "$s/functions/zache-status"
    cp "$s/lib/zache-store.zsh" "$s/lib.before"
    run "$s/tests/stamp" --agre
    assert_failure 2
    assert_output 'usage: tests/stamp [--check | --agree | --list]'
    cmp -s "$s/lib.before" "$s/lib/zache-store.zsh" || fail 'the lib was written'
}
