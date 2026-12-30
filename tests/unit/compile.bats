#!/usr/bin/env bats
#
# zache compile, on a copy of the plugin, so no .zwc lands in the checkout.

load '../lib/test_helper.bash'

setup() {
    z=$(cd "$BATS_TEST_TMPDIR" && pwd -P)/z
    copy_zache "$z"
    load_copy=". $z/zache.plugin.zsh"
}

# lines_of WORD: `WORD FILE.zwc` for each file compile must compile.
lines_of() {
    { printf '%s\n' lib/zache-command.zsh; "$ZACHE_ROOT/tests/stamp" --list; } |
        sed "s|.*|$1 $z/&.zwc|"
}

# The same, last first: the load judges all by the .zwc that comes last.
compiled_lines() { lines_of compiled: | sed '1!G;h;$!d'; }

@test "compile: the body and the CLI compiled beside their files, and read by the next start" {
    run zsh_run "$load_copy; zache compile"
    assert_success
    assert_output "$(compiled_lines)"
    run find "$z" -name '.zache-compile-*'
    assert_output ''
    # Changed but given back an old time, as `tar -x` and `cp -p` do.
    printf '%s\n' 'typeset -g _zache_t_lib=source' >> "$z/lib/zache-store.zsh"
    printf '%s\n' ': _zache_t_cli' >> "$z/functions/zache-status"
    touch -t 200001010000 "$z/lib/zache-store.zsh" "$z/functions/zache-status"
    run zsh_run "$load_copy
        builtin autoload -Uz +X $z/functions/zache-status
        print -r -- \${_zache_t_lib-zwc} \${\${functions[zache-status]:#*_zache_t_cli*}:+zwc}
        zache compile --check; print -r -- \$?"
    assert_output "zwc zwc
changed since compiled: $z/lib/zache-store.zsh
changed since compiled: $z/functions/zache-status
zache compile compiles them again
1"
}

@test "compile --check: 1 naming each .zwc missing, older than its file, or changed since compiled; 0 when all are current" {
    run zsh_run "$load_copy; zache compile --check"
    assert_failure 1
    assert_output "$(lines_of missing:)
zache compile compiles them again"
    zsh_run "$load_copy; zache compile >/dev/null"
    run zsh_run "$load_copy; zache compile --check"
    assert_success
    assert_output ''
    # The .zwc made older: a future time on the file would pass one day.
    touch -t 200001010000 "$z/functions/zache-explain.zwc"
    run zsh_run "$load_copy; zache compile --check"
    assert_failure 1
    assert_output "older than its file: $z/functions/zache-explain.zwc
zache compile compiles them again"
    touch "$z/functions/zache-explain"
    zsh_run "$load_copy; zache compile >/dev/null"
    touch -r "$z/functions/zache-clean" "$BATS_TEST_TMPDIR/ref"
    printf '%s\n' '# x' >> "$z/functions/zache-clean"
    touch -r "$BATS_TEST_TMPDIR/ref" "$z/functions/zache-clean"
    run zsh_run "$load_copy; zache compile --check"
    assert_failure 1
    assert_output "changed since compiled: $z/functions/zache-clean
zache compile compiles them again"
}

@test "status says a file every start reads has no .zwc or an older one, once; not where none can be written" {
    skip_root 'root writes a directory of mode 555'
    local said='zache status | sed "/^details:/q" | grep "^not compiled"'
    local line='not compiled, or updated since: zache compile makes each start faster'
    run zsh_run "$load_copy; $said"
    assert_output "$line"
    chmod 555 "$z/lib"
    run zsh_run "$load_copy; $said"
    chmod 755 "$z/lib"
    assert_output ''
    run zsh_run "$load_copy; zache compile >/dev/null; $said"
    assert_output ''
    # The .zwc made older: a future time on the file would pass one day.
    touch -t 200001010000 "$z/lib/zache-store.zsh.zwc"
    run zsh_run "$load_copy; $said"
    assert_output "$line"
}

@test "compile --check names a .zwc cut short or compiled by another zsh; compile never moves a cut one" {
    # The version is changed in place, as if another zsh had compiled it; its
    # text starts at byte 8.
    zsh_run "$load_copy; zache compile >/dev/null"
    # zcompile makes them read-only.
    chmod u+w "$z/functions/zache-explain.zwc" "$z/functions/zache-clean.zwc" \
        "$z/functions/zache-status.zwc"
    : > "$z/functions/zache-status.zwc"
    head -c 1000 "$z/functions/zache-explain.zwc" > "$BATS_TEST_TMPDIR/cut"
    cat "$BATS_TEST_TMPDIR/cut" > "$z/functions/zache-explain.zwc"
    printf 0 | dd of="$z/functions/zache-clean.zwc" bs=1 seek=8 conv=notrunc 2>/dev/null
    run zsh_run "$load_copy; zache compile --check; print -r -- \$?"
    assert_output "compiled by another zsh: $z/functions/zache-clean.zwc
cut short: $z/functions/zache-explain.zwc
cut short: $z/functions/zache-status.zwc
zache compile compiles them again
1"
    # The limit's signal fails zcompile; a full disk, on which it says nothing,
    # is tests/privileged's.
    zsh_run "$load_copy; zache compile >/dev/null"
    cp "$z/lib/zache-store.zsh.zwc" "$BATS_TEST_TMPDIR/whole"
    touch "$z/lib/zache-store.zsh"
    run zsh_run "$load_copy; ( trap '' XFSZ; ulimit -f 60; zache compile ) 2>&1 | command grep -v 'write failed'
        print -r -- \$pipestatus[1]"
    assert_line "zache: compile: cannot compile $z/lib/zache-store.zsh"
    assert_equal "${lines[${#lines[@]}-1]}" 2
    # A minimal image has no cmp.
    assert_equal "$(cksum < "$z/lib/zache-store.zsh.zwc")" "$(cksum < "$BATS_TEST_TMPDIR/whole")"
    run find "$z" -name '.zache-compile-*'
    assert_output ''
}

@test "compile --clean removes only the files it makes" {
    zsh_run "$load_copy; zache compile >/dev/null"
    printf x > "$z/lib/other.zwc"
    printf x > "$z/functions/mine.zwc"
    # Of a file an update dropped.
    cp "$z/functions/zache-status.zwc" "$z/functions/zache-zz.zwc"
    printf x > "$z/lib/.zache-compile-99-zache-store.zsh.zwc"
    printf x > "$z/.zache-compile-99-stamp"
    run zsh_run "$load_copy; zache compile --clean"
    assert_success
    assert_output "$(lines_of removed:)
removed: $z/functions/zache-zz.zwc
removed: $z/lib/.zache-compile-99-zache-store.zsh.zwc
removed: $z/.zache-compile-99-stamp
removed: $z/.zwc-stamp"
    run find "$z" -name '.zache-compile-*'
    assert_output ''
    run find "$z" -name '*.zwc'
    assert_output --regexp "^$z/(lib/other|functions/mine)\.zwc
$z/(lib/other|functions/mine)\.zwc$"
    ln -s "$z/nowhere" "$z/.zwc-stamp"
    run zsh_run "$load_copy; zache compile --clean"
    assert_line "removed: $z/.zwc-stamp"
    [[ ! -L $z/.zwc-stamp ]] || fail "the dangling stamp link is still there"
    run zsh_run "$load_copy; zache compile --clean"
    assert_success
    assert_output 'removed nothing: no file zache compile made'
    mkdir "$z/lib/zache-store.zsh.zwc"
    run zsh_run "$load_copy; zache compile --clean"
    assert_failure 2
    assert_output "zache: compile: cannot remove $z/lib/zache-store.zsh.zwc"
}

@test "compile: a directory it cannot write is 2, replacing no .zwc and leaving no temporary file" {
    # Owns the whole text of compile's cannot-write line.
    skip_root 'root ignores a mode that denies the owner'
    chmod 555 "$z/functions"
    run zsh_run "$load_copy; zache compile"
    chmod 755 "$z/functions"
    assert_failure 2
    assert_output "$(lines_of 'zache: compile: cannot write' | tail -n +3)
zache: compile: no .zwc is replaced"
    run find "$z" -name '.zache-compile-*' -o -name '*.zwc'
    assert_output ''
}

@test "compile: a link planted at the stamp's temporary name is passed over, never written through; a stamp it cannot rename is 2, leaving no temporary file" {
    # A link at the stamp's temporary name must not be written through.
    printf keep > "$BATS_TEST_TMPDIR/victim"
    run zsh_run "$load_copy
        ln -s $BATS_TEST_TMPDIR/victim $z/.zache-compile-\$\$-stamp
        ln -s $BATS_TEST_TMPDIR/victim $z/.zache-compile-\$\$-stamp1
        ln -s $BATS_TEST_TMPDIR/victim $z/lib/.zache-compile-\$\$-zache-store.zsh.zwc
        zache compile >/dev/null; print -r -- \$?"
    assert_output 0
    run cat "$BATS_TEST_TMPDIR/victim"
    assert_output keep
    [[ -f $z/.zwc-stamp && ! -L $z/.zwc-stamp ]] ||
        { echo "stamp: $(ls -ld "$z/.zwc-stamp" 2>&1)"; false; }
    run grep -c ' lib/zache-store.zsh$' "$z/.zwc-stamp"
    assert_output 1
    skip_root 'root ignores a mode that denies the owner'
    rm -f -- "$z/.zwc-stamp" "$z"/.zache-compile-*
    mkdir -m 555 "$z/.zwc-stamp"
    run zsh_run "$load_copy; zache compile >/dev/null"
    chmod 755 "$z/.zwc-stamp"
    assert_failure 2
    assert_output "zache: compile: cannot write $z/.zwc-stamp
zache: compile: no .zwc is replaced"
    run find "$z" -name '.zache-compile-*'
    assert_output ''
}

@test "compile: a directory at the stamp or at a .zwc is 2, the line naming it, nothing moved into it" {
    # A rename moves into a directory at its target and returns 0.
    mkdir "$z/.zwc-stamp" "$z/functions/zache-status.zwc"
    run zsh_run "$load_copy; zache compile"
    assert_failure 2
    assert_output "zache: compile: cannot write $z/functions/zache-status.zwc
zache: compile: cannot write $z/.zwc-stamp
zache: compile: no .zwc is replaced"
    run find "$z/.zwc-stamp" "$z/functions/zache-status.zwc" -mindepth 1
    assert_output ''
    run find "$z" -name '.zache-compile-*'
    assert_output ''
}

@test "compile: bad usage is 3" {
    run usage_run "$load_copy" '' 'compile --x' 'compile --check --clean' 'compile x'
    assert_output "3|1|zache: compile: unknown option: --x|
3|1|zache: compile: takes --check, --clean or nothing|
3|1|zache: compile: takes --check, --clean or nothing|"
}

@test "zsh/files that cannot load: clean and compile are 2 with one line, removing and writing nothing" {
    # The module_path is set after the load, as the features load at first use.
    ! built_in zsh/files b:zf_rm || skip 'zsh/files is built into this zsh'
    run zsh_run "$load_copy; zache run k -- echo hi"
    assert_success
    run zsh_run "$load_copy; module_path=(\$HOME/none)
        zache clean --all; print -r -- clean \$?
        zache compile; print -r -- compile \$?
        print -r -- left: \$_zache_part/run/*(N:t) $z/**/*.zwc(N:t)"
    assert_output "zache: clean: cannot load zf_rm (zsh/files)
clean 2
zache: compile: cannot load zf_mv, zf_rm (zsh/files), zstat (zsh/stat) or sysread (zsh/system)
compile 2
left: k"
}

@test "compile compiles tests/stamp's files of functions/: a stray copy beside them gets no .zwc" {
    cp "$z/functions/zache-status" "$z/functions/zache-status.orig"
    run zsh_run "$load_copy; zache compile >/dev/null"
    assert_success
    run find "$z/functions" "$z/lib/zache-store.zsh.zwc" -name '*.zwc'
    assert_equal "$(printf '%s\n' "${lines[@]##*/}" | sed 's/\.zwc$//' | sort)" \
        "$("$ZACHE_ROOT/tests/stamp" --list | sed 's|.*/||' | sort)"
}

# old_time_update: the copy becomes the next build, its files' times older than
# their .zwc, as `tar -x`, `cp -p` and `rsync -a` leave them.
old_time_update() {
    local f have
    have=$(sed -n 's/^typeset -g _zache_build=//p' "$z/lib/zache-command.zsh")
    for f in "$z"/zache.plugin.zsh "$z"/lib/*.zsh "$z"/functions/zache-*; do
        [[ $f != *.zwc ]] || continue
        sed "s/$have/1/g" "$f" > "$f.new" && mv "$f.new" "$f"
        touch -t 200001010000 "$f"
    done
}

@test "compiled, then updated by files of older times: the next start serves the new build; where it may remove no .zwc, the old one whole, until compile" {
    zsh_run "$load_copy; zache compile >/dev/null"
    old_time_update
    bin_tool t 'echo "#compdef t"'
    local line="path=(\$HOME/bin \$path); $load_copy
        zache completion --at \$HOME/at/_t -- t 2>/dev/null; print -r -- \$_zache_build \${_zache_off:-on}"
    mkdir -p "$BATS_TEST_TMPDIR/home/at"
    if [[ $(id -u) != 0 ]]; then
        chmod a-w "$z/lib"
        run zsh_run "$line"
        chmod u+w "$z/lib"
        assert_output --regexp '^[0-9]{2,} on$'
    fi
    run zsh_run "$line; zache compile >/dev/null; print -r -- \$?"
    assert_output '1 on
0'
    run zsh_run "$line"
    assert_output '1 on'
}

@test "compile mends .zwc files of two builds, which stop every other tool" {
    zsh_run "$load_copy; zache compile >/dev/null"
    cp -p "$z/functions/zache-status.zwc" "$BATS_TEST_TMPDIR/old.zwc"
    old_time_update
    zsh_run "$load_copy; zache compile >/dev/null"
    # A tool of the old build, the rest of the new, as a copy cut short leaves.
    rm -f "$z/functions/zache-status.zwc"
    cp "$BATS_TEST_TMPDIR/old.zwc" "$z/functions/zache-status.zwc"
    run zsh_run "$load_copy; zache status; zache status; print -r -- \$?"
    assert_stale_line --index 0
    assert_stale_line --index 1
    assert_line --index 2 2
    run zsh_run "$load_copy; zache status; zache compile >/dev/null; print -r -- \$?" 2>/dev/null
    assert_line 0
    run zsh_run "$load_copy; zache compile --check; print -r -- \$? \$_zache_build; zache status | head -1"
    assert_output '0 1
zache: on'
}

@test "compile killed once the first new .zwc is in leaves none of the build before" {
    zsh_run "$load_copy; zache compile >/dev/null"
    old_time_update
    zsh_run "$load_copy; zache compile | { read -r; kill -9 \$\$ }" >/dev/null 2>&1 || true
    run zsh_run "$load_copy; print -r -- \$_zache_build; zache status | head -1"
    assert_output '1
zache: on'
}

@test "compile: its own file empty or cut short runs nothing, 2; no function of it stays" {
    local n
    run zsh_run "$load_copy; setopt extended_glob; zache compile --check >/dev/null; print -r -- \${(k)functions[(I)_zache_compile_^load]}"
    assert_output ''
    cp "$z/functions/zache-compile" "$BATS_TEST_TMPDIR/whole"
    for n in 1 900 4000; do
        head -c "$n" "$BATS_TEST_TMPDIR/whole" > "$z/functions/zache-compile"
        run zsh_run "$load_copy; zache compile"
        assert_failure 2
        assert_output "zache: compile: cannot read zache's own file: $z/functions/zache-compile"
    done
}
