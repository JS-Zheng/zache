#!/usr/bin/env bats
#
# The compile an interactive start makes of zache itself. Its files must be some
# seconds old, by a time nothing can set back, so every copy of this file is made
# here, and waited for once.

load '../lib/test_helper.bash'

token() { sed -n 's/^typeset -g _zache_build=//p' "$1/lib/zache-command.zsh"; }

# build DIR TOKEN: makes it another build, whose `zache --version` says so.
build() {
    local f have
    have=$(token "$1")
    for f in "$1"/zache.plugin.zsh "$1"/lib/*.zsh "$1"/functions/zache-*[a-z]; do
        [[ $f != *.zwc ]] || continue
        sed "s/$have/$2/" "$f" > "$f.new" && mv "$f.new" "$f"
    done
}

copies=(plain script style read-only future mixed update entry many killed full other no-fork)

setup() { skip_root "root's starts compile nothing"; }

setup_file() {
    [[ $(id -u) != 0 ]] || return 0
    local c
    for c in "${copies[@]}"; do copy_zache "$BATS_FILE_TMPDIR/$c"; done
    touch -t 203801010000 "$BATS_FILE_TMPDIR/future/lib/zache-store.zsh"
    other_build "$BATS_FILE_TMPDIR/mixed/functions/zache-clean"
    printf junk > "$BATS_FILE_TMPDIR/other/lib/zache-command.zsh.zwc"
    # The same length as the build after it, all of older times.
    build "$BATS_FILE_TMPDIR/update" 1111111111
    find "$BATS_FILE_TMPDIR/update" -type f -exec touch -t 202001010000 {} +
    copy_zache "$BATS_FILE_TMPDIR/entry"
    build "$BATS_FILE_TMPDIR/entry" 1111111111
    BATS_TEST_TMPDIR=$BATS_FILE_TMPDIR zsh_test_env "$ZSH_TEST_BIN" -fc "zcompile $BATS_FILE_TMPDIR/entry/zache.plugin.zsh"
    touch -t 203801010000 "$BATS_FILE_TMPDIR/entry/zache.plugin.zsh.zwc"
    copy_zache "$BATS_FILE_TMPDIR/entry"
    sleep 12
}

# start COPY [SCRIPT] [OPTION]: an interactive start; its output and zsh's.
start() {
    z=$(cd "$BATS_FILE_TMPDIR/$1" && pwd -P)
    zsh_test_env "$ZSH_TEST_BIN" "${3:--fi}" -c ". $z/zache.plugin.zsh; ${2:-:}" </dev/null 2>&1
}

# The files compiled, and what a compile leaves by the way.
made() { find "$BATS_FILE_TMPDIR/$1" \( -name '*.zwc' -o -name '.z*' \) | wc -l | tr -d ' '; }

@test "the first interactive start compiles every file, silently; the next compiles nothing and reads them" {
    run start plain
    assert_success
    assert_output ''
    run start plain 'zache compile --check; print -r -- checked $?'
    assert_output 'checked 0'
    find "$BATS_FILE_TMPDIR/plain" -name '*.zwc' -exec ls -li {} + > "$BATS_TEST_TMPDIR/a"
    start plain
    find "$BATS_FILE_TMPDIR/plain" -name '*.zwc' -exec ls -li {} + > "$BATS_TEST_TMPDIR/b"
    run cmp "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b"
    assert_success
    # Read: a source of an older time that says otherwise is not.
    printf '\nprint -r -- source read\n' >> "$z/lib/zache-store.zsh"
    touch -t 200001010000 "$z/lib/zache-store.zsh"
    run start plain
    assert_output ''
}

@test "a script's start, off, a style that says no, files changed just now, or of two builds, or dated ahead: none is compiled" {
    copy_zache "$BATS_FILE_TMPDIR/now"
    start script : -f
    start script : -f
    zsh_test_env ZACHE_DISABLE=1 "$ZSH_TEST_BIN" -fic ". $BATS_FILE_TMPDIR/script/zache.plugin.zsh" </dev/null
    zsh_test_env "$ZSH_TEST_BIN" -fic "zstyle ':zache:' auto-compile no
        . $BATS_FILE_TMPDIR/style/zache.plugin.zsh" </dev/null
    local c
    for c in now mixed future; do start "$c"; done
    for c in script style now mixed future; do
        assert_equal "$c $(made "$c")" "$c 0"
    done
    # The same copy, its style yes.
    zsh_test_env "$ZSH_TEST_BIN" -fic "zstyle ':zache:' auto-compile yes
        . $BATS_FILE_TMPDIR/style/zache.plugin.zsh" </dev/null
    run made style
    refute_output 0
}

@test "a directory that cannot be written is left alone, silently" {
    skip_root 'root writes any directory'
    chmod a-w "$BATS_FILE_TMPDIR/read-only"/{,lib,functions}
    run start read-only 'zache which sh; print -r -- $?'
    chmod u+w "$BATS_FILE_TMPDIR/read-only"/{,lib,functions}
    assert_output 0
    run made read-only
    assert_output 0
}

@test "a .zwc of another zsh, newer than its file, is not fought over" {
    run start other 'zache which sh; print -r -- $?'
    assert_output 0
    run made other
    assert_output 1
}

@test "an update, or a downgrade, that keeps files of older times is loaded at the next start, and compiled once it is some seconds old" {
    start update
    run start update 'print -r -- $_zache_build; zache compile --check'
    assert_output 1111111111
    build "$BATS_FILE_TMPDIR/update" 2222222222
    find "$BATS_FILE_TMPDIR/update" -type f ! -name '*.zwc' ! -name '.z*' -exec touch -t 201901010000 {} +
    run start update 'print -r -- $_zache_build; zache status | head -1'
    assert_output '2222222222
zache: on'
    # A script's start too, with the .zwc as they were; none is there now.
    run find "$BATS_FILE_TMPDIR/update" -name '*.zwc'
    assert_output ''
    sleep 11
    start update
    run start update 'print -r -- $_zache_build; zache compile --check'
    assert_output 2222222222
}

@test "an entry a manager compiled and left behind: the build beside it loads, and no start compiles in vain" {
    local i
    for i in 1 2; do
        run start entry 'print -r -- $_zache_build; zache which sh; print -r -- $?'
        assert_output "$(token "$ZACHE_ROOT")
0"
    done
    run find "$BATS_FILE_TMPDIR/entry/lib" "$BATS_FILE_TMPDIR/entry/functions" -name '*.zwc'
    assert_output ''
}

@test "many starts at once: each loads, and what they leave is whole" {
    local i pids=()
    for i in {1..12}; do
        start many 'zache which sh; print -r -- $?' > "$BATS_TEST_TMPDIR/$i" &
        pids+=("$!")
    done
    wait "${pids[@]}"
    run cat "$BATS_TEST_TMPDIR"/{1..12}
    assert_output "$(printf '0\n%.0s' {1..12})"
    run start many 'zache compile --check; print -r -- checked $?'
    assert_output 'checked 0'
    run find "$BATS_FILE_TMPDIR/many" -name '.zache-compile-*'
    assert_output ''
}

@test "a start killed while it compiles leaves nothing that a later one reads wrong, and that one ends the work" {
    local i pid
    z=$BATS_FILE_TMPDIR/killed
    for i in {0..14}; do
        rm -f "$z"/lib/*.zwc
        zsh_test_env "$ZSH_TEST_BIN" -fic ". $z/zache.plugin.zsh; sleep 5" </dev/null >/dev/null 2>&1 3>&- &
        pid=$!
        sleep "0.0$((i % 10))"
        # The zsh itself: the subshell's one child, or what it became.
        pkill -9 -P "$pid" 2>/dev/null || :
        kill -9 "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
        run start killed 'zache which sh; print -r -- $?'
        assert_output 0
    done
    run start killed 'zache compile --check; print -r -- checked $?'
    assert_output 'checked 0'
}

@test "no room to write: the start is silent and whole, and no .zwc is left cut" {
    z=$BATS_FILE_TMPDIR/full
    run zsh_test_env "$ZSH_TEST_BIN" -fic "ulimit -f 8; . $z/zache.plugin.zsh; zache which sh; print -r -- \$?" </dev/null
    assert_output 0
    run made full
    assert_output 0
}

@test "no process to be had: the start is silent, the load 0 and whole" {
    z=$(cd "$BATS_FILE_TMPDIR/no-fork" && pwd -P)
    local start="ulimit -u 1; . $z/zache.plugin.zsh; print -r -- \$? \${fpath[(r)$z]:+in} \${_zache_part:+on}"
    run zsh_test_env "$ZSH_TEST_BIN" -fic "$start" </dev/null
    assert_output '0 in on'
    # The old .zwc cannot be removed either: that start is on the old build.
    zsh_test_env "$ZSH_TEST_BIN" -fc ". $z/zache.plugin.zsh; zache compile >/dev/null"
    build "$z" 2222222222
    find "$z" -type f ! -name '*.zwc' ! -name '.z*' -exec touch -t 201901010000 {} +
    run zsh_test_env "$ZSH_TEST_BIN" -fic "$start" </dev/null
    assert_output '0 in on'
}
