#!/usr/bin/env bats
#
# The check of the root's parent, the root and the partition at load, and of
# each store directory where it is used. A root-owned directory stands for
# another user's; tests/privileged has real accounts.

load '../lib/test_helper.bash'

show='print -r -- "part=[${_zache_part:+set}] comp=[${ZACHE_COMPLETION_DIR-unset}]"'

setup() {
    h=$BATS_TEST_TMPDIR/home
    scratch_home "$h"
}

# Off with one line naming CAUSE, no partition and comp/ unset.
assert_off_comp_unset() {
    assert_success
    assert_equal "${#lines[@]}" 2
    assert_line --index 0 --regexp "^zache: off: .*$1"
    assert_line --index 1 'part=[] comp=[unset]'
}

@test "a missing root and partition are made 0700, and comp/ goes on fpath" {
    run zsh_run "$load_plugin
        zmodload -F zsh/stat b:zstat
        print -r -- \$(zstat -L +mode -o -- \$_zache_part:h) \
            \$(zstat -L +mode -o -- \$_zache_part)
        [[ \$ZACHE_COMPLETION_DIR == \$_zache_part/comp ]] && print comp
        print -r -- \${fpath[(ie)\$ZACHE_COMPLETION_DIR]}"
    assert_success
    assert_output "040700 040700
comp
1"
}

@test "a root of 0755 or 0775 is trusted, one others may write refused" {
    local m
    mkdir "$h/.cache/zache"
    for m in 755 775; do
        chmod "$m" "$h/.cache/zache"
        run zsh_run "$load_plugin
            print -r -- \${_zache_part:+on}"
        assert_output on
    done
    chmod 757 "$h/.cache/zache"
    run zsh_run "$load_plugin
        $show"
    assert_off_comp_unset "store's root must be yours and writable by no other user outside its group: .*; chmod o-w it if yours, else remove it, or set zstyle ':zache:' dir to your own directory$"
    run zsh_run "zstyle ':zache:' trust-others yes; $load_plugin
        $show"
    assert_off_comp_unset "store's root must be yours and writable by no other user outside its group: "
}

@test "a partition reachable by another user, by its group or by others, is refused" {
    local m part
    part=$(zsh_run "$load_plugin
        print -r -- \$_zache_part")
    for m in 750 705; do
        chmod "$m" "$part"
        run zsh_run "$load_plugin
            $show"
        assert_off_comp_unset "directory for this host and zsh must be .*; chmod 700 it if yours, else remove it$"
    done
}

@test "a symlink at the partition is refused, whatever it names; so is a file" {
    # Owns the whole text of the load's line of a partition that is not a real
    # directory.
    mkdir -m 700 "$h/.cache/zache" "$h/elsewhere"
    run zsh_run "ln -s \$HOME/elsewhere \$HOME/.cache/zache/${zache_format}-\${HOST%%.*}-\$CPUTYPE-\$ZSH_VERSION
        $load_plugin
        $show"
    assert_off_comp_unset "the store's directory for this host and zsh is a symlink or not a directory: .*; remove it, and zache makes the directory again$"
    rm "$h/.cache/zache/"*
    run zsh_run ": > \$HOME/.cache/zache/${zache_format}-\${HOST%%.*}-\$CPUTYPE-\$ZSH_VERSION
        $load_plugin
        $show"
    assert_off_comp_unset "the store's directory for this host and zsh is a symlink or not a directory: .*; remove it, and zache makes the directory again$"
}

@test "a dir style's missing parent is never made, and is off" {
    # Owns the whole text of the missing parent's line.
    run zsh_run "zstyle ':zache:' dir '$h/none/zache'; $load_plugin
        $show"
    assert_off_comp_unset "is missing: .*/home/none; make it, or set zstyle ':zache:' dir to your own directory$"
    run ls -A "$h"
    assert_output .cache
}

@test "the default root's missing XDG cache directory is made 0700 in a directory of the user's" {
    mkdir "$h/fresh"
    run zsh_run "$load_plugin
        zmodload -F zsh/stat b:zstat
        print -r -- \${_zache_part:+on} \$(zstat -L +mode -o -- \$HOME/.cache)" \
        HOME="$h/fresh"
    assert_output 'on 040700'
    run zsh_run "$load_plugin
        zmodload -F zsh/stat b:zstat
        print -r -- \${_zache_part:+on} \$(zstat -L +mode -o -- \$XDG_CACHE_HOME)" \
        XDG_CACHE_HOME="$h/xdg"
    assert_output 'on 040700'
}

@test "an XDG cache directory whose parent is another's is not made, and is off" {
    skip_root 'root owns /usr'
    run zsh_run "$load_plugin
        $show" XDG_CACHE_HOME=/usr/zache-test-none
    assert_off_comp_unset "is missing: /usr/zache-test-none"
    [[ ! -e /usr/zache-test-none ]] ||
        { echo "exists: /usr/zache-test-none"; false; }
}

@test "a parent of the user's that others may write is refused, unless sticky" {
    # Owns the whole text of the line of a parent others may write.
    mkdir "$h/p"
    chmod 777 "$h/p"
    run zsh_run "zstyle ':zache:' dir '$h/p/zache'; $load_plugin
        $show"
    assert_off_comp_unset "the store's parent directory may let another user replace the store: .*/p; set zstyle ':zache:' dir to your own directory$"
    chmod 1777 "$h/p"
    run zsh_run "zstyle ':zache:' dir '$h/p/zache'; $load_plugin
        print -r -- \${_zache_part:+on}"
    assert_output on
}

@test "a parent of the user's that the group may write is trusted" {
    # A user-private group's ~/.cache under umask 002.
    skip_root "as root the user's directory is root's"
    chmod 775 "$h/.cache"
    run zsh_run "$load_plugin
        print -r -- \${_zache_part:+on}"
    assert_output on
}

@test "a root another user owns is refused" {
    skip_root 'run as root'
    run zsh_run "zstyle ':zache:' dir '/usr'; $load_plugin
        $show"
    assert_off_comp_unset "store's root"
}

@test "a root that cannot be made is off" {
    skip_root 'root ignores a mode that denies the owner'
    mkdir "$h/ro"
    chmod 555 "$h/ro"
    run zsh_run "zstyle ':zache:' dir '$h/ro/zache'; $load_plugin
        $show"
    chmod 755 "$h/ro"
    assert_off_comp_unset 'cannot be made: .*; make it'
}

@test "a store level missing in a zsh whose zf_mkdir cannot load is off naming the module, at each level; one made meanwhile is taken" {
    # Owns the line's whole text. The module_path is set after the modules a
    # load needs.
    ! built_in zsh/files b:zf_rm || skip 'zsh/files is built into this zsh'
    local nofiles='zmodload -F zsh/stat b:zstat; zmodload -F zsh/system b:sysread
        module_path=($HOME/none)'
    mkdir -m 700 "$h/st" "$h/st2"
    run zsh_run "$nofiles; $load_plugin; $show" XDG_CACHE_HOME="$h/xdg"
    assert_off_comp_unset "the store's parent directory is missing, and zache cannot load zf_mkdir \\(zsh/files\\) to make it: .*/home/xdg; use a zsh with its standard modules\$"
    run zsh_run "zstyle ':zache:' dir '$h/st/zache'; $nofiles; $load_plugin; $show"
    assert_off_comp_unset "the store's root is missing, and zache cannot load zf_mkdir"
    run zsh_run "zstyle ':zache:' dir '$h/st2'; $nofiles; $load_plugin; $show"
    assert_off_comp_unset "the store's directory for this host and zsh is missing, and zache cannot load zf_mkdir"
    # Another shell makes the root between the look and the mkdir.
    run zsh_run "zstyle ':zache:' dir '$h/st/zache'; $nofiles
        zmodload() { [[ \$* == *zsh/files* ]] && { command mkdir -m 700 $h/st/zache 2>/dev/null; return 1 }; builtin zmodload \"\$@\" }
        $load_plugin; $show"
    assert_off_comp_unset "the store's directory for this host and zsh is missing, and zache cannot load zf_mkdir"
    assert [ -d "$h/st/zache" ]
}

@test "the root is used by its physical path" {
    mkdir -m 700 "$h/real"
    ln -s real "$h/link"
    run zsh_run "zstyle ':zache:' dir '$h/link/zache'; $load_plugin
        [[ \$_zache_part == \${HOME:P}/real/zache/* ]] && print physical"
    assert_output physical
}

@test "twenty shells making a new store at once print nothing, and all are on" {
    # A bare `wait` would also wait for Bats' watchdog.
    local i
    local -a pids=()
    for i in {1..20}; do
        zsh_run "$load_plugin
            print -r -- \${_zache_part:+on}" \
            >"$BATS_TEST_TMPDIR/out$i" 2>&1 &
        pids+=($!)
    done
    wait "${pids[@]}"
    run cat "$BATS_TEST_TMPDIR"/out*
    assert_output "$(printf 'on\n%.0s' {1..20})"
}

@test "a root through a symlink is the directory it names, judged as a root; one naming nothing is off in every zsh; one into a directory not the user's off" {
    mkdir -m 700 "$h/own"
    ln -s "$h/nowhere" "$h/.cache/dangling"
    ln -s "$h/own" "$h/.cache/toown"
    ln -s /dev "$h/.cache/todev"
    ln -s / "$h/.cache/toroot"
    local root real
    real=$(cd "$h" && pwd -P)
    run zsh_run "zstyle ':zache:' dir '$h/.cache/dangling'; $load_plugin
        print -r -- \${_zache_part:-off}" </dev/null
    assert_output "zache: off: the store's root is a symlink to nothing: $h/.cache/dangling; make the directory it names
off"
    [[ ! -e $h/nowhere ]] || { echo "exists: $h/nowhere"; false; }
    for root in toown toown/; do
        run zsh_run "zstyle ':zache:' dir '$h/.cache/$root'; $load_plugin
            print -r -- \${_zache_part:-off}" </dev/null
        [[ $output == "$real"/own/[0-9]* && $output != *$'\n'* ]] ||
            { echo "not in own: $output"; false; }
    done
    # Every system has /dev, owned by root (Termux has no /usr).
    skip_root 'root may write /dev and /'
    run zsh_run "zstyle ':zache:' dir '$h/.cache/todev/zache'; $load_plugin
        print -r -- \${_zache_part:-off}" </dev/null
    assert_line --index 0 --partial "is missing and cannot be made: /dev/zache"
    assert_line --index 1 off
    run zsh_run "zstyle ':zache:' dir '$h/.cache/toroot/zache'; $load_plugin
        print -r -- \${_zache_part:-off}" </dev/null
    assert_line --index 0 --partial "is missing and cannot be made: /zache"
    assert_line --index 1 off
}

@test "a store directory that is a symlink is the directory it names: the calls write there, the tools list and clean there" {
    bin_tool p 'echo x=1'
    bin_tool t false
    bin_tool c 'echo "#compdef c"'
    local d
    for d in tmp run run_src call; do
        mkdir -p "$BATS_TEST_TMPDIR/home/m$d"
        run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/s$d'; $load_plugin; p=\$_zache_part; rmdir \$p/$d 2>/dev/null; ln -s \$HOME/m$d \$p/$d" </dev/null
        assert_success
        run zsh_run "path=(\$HOME/bin \$path); zstyle ':zache:' dir '$BATS_TEST_TMPDIR/s$d'; $load_plugin
            f() { typeset -g y=1 }
            zache run k -- p; zache run --source ks -- p; zache call -v y kc -- f
            zache completion --keep-failure _t -- t 2>/dev/null; zache completion _c -- c
            print -r -- \"in [\${(j: :)\${:-\$(cd \$HOME/m$d && print -r -- *(N))}}]\"
            zache status | grep -E '^(records|not listed|writes)'; print -r -- \"status \$?\"
            zache clean --all >/dev/null; print -r -- \"clean \$?\"
            print -r -- \"left [\$(cd \$HOME/m$d && print -r -- *(N))]\"" </dev/null 2>&1
        refute_line --partial 'zache: store'
        assert_line 'records: runs 2, calls 1, completions 1'
        refute_line --partial 'not listed'
        refute_line --partial 'writes: refused'
        assert_line 'clean 0'
        assert_line 'left []'
        [[ $d == tmp ]] || refute_line 'in []'
    done
}

@test "with zstat unloaded by the config, a store directory is judged by the shell's tests alike: a symlink to a directory taken, a file refused" {
    # With zsh/stat unloaded the judge falls to `-d`; zsh's own lines for it
    # are not asserted.
    mkdir -p "$BATS_TEST_TMPDIR/home/mine"
    run zsh_run "$load_plugin; f() { typeset -g y=1 }; zache call -v y kc -- f
        mv \$_zache_part/call/kc \$HOME/mine/kc; rmdir \$_zache_part/call; ln -s \$HOME/mine \$_zache_part/call
        zmodload -u zsh/stat; zache clean call kc; print -r -- \"clean \$?\"
        print -r -- \"mine: \$(cd \$HOME/mine && print -r -- *(N))\"
        rm \$_zache_part/call; print x > \$_zache_part/call
        zache clean call kc; print -r -- \"clean \$?\"" </dev/null 2>&1
    assert_line 'removed call kc'
    assert_line 'clean 0'
    assert_line 'mine: '
    assert_line --regexp "^zache: clean: the store's call directory is not a directory: "
    assert_line 'clean 2'
}

@test "comp/ that is a symlink is the directory it names, for zache and compinit alike" {
    mkdir -p "$h/mine"
    bin_tool p 'echo x=1'
    bin_tool t 'printf "#compdef t\n"'
    printf x > "$h/mine/old"
    printf x > "$h/mine/_t"
    printf x > "$h/mine/k.h1.1.1"
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/scomp'; $load_plugin; p=\$_zache_part; mv \$p/comp \$p/comp.real; ln -s \$HOME/mine \$p/comp" </dev/null
    assert_success
    run zsh_run "path=(\$HOME/bin \$path); zstyle ':zache:' dir '$BATS_TEST_TMPDIR/scomp'; $load_plugin
        print -r -- \"part [\${_zache_part:+on}] dir [\${ZACHE_COMPLETION_DIR:+set}] \${\${fpath[(r)\$ZACHE_COMPLETION_DIR]}:+fpath}\"
        zache completion _u -- t; print -r -- \"completion \$?\"
        zache run k -- p; print -r -- \"run \$? \$REPLY\"
        print -r -- \$HOME/mine/*(N:t)" </dev/null 2>&1
    assert_output 'part [on] dir [set] fpath
completion 0
run 0 x=1
_t _u k.h1.1.1 old'
}

@test "a missing dump/ is made at the load, beside a comp/ that is a symlink" {
    # compinit writes no dump in a missing directory.
    mkdir -p "$h/mine"
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/scomp'; $load_plugin; p=\$_zache_part; mv \$p/comp \$p/comp.real; ln -s \$HOME/mine \$p/comp; rmdir \$p/dump" </dev/null
    assert_success
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/scomp'; $load_plugin
        [[ -d \${ZACHE_COMPDUMP:h} && ! -L \${ZACHE_COMPDUMP:h} ]] && print dump made" </dev/null 2>&1
    assert_output 'dump made'
}

@test "a file at comp/ leaves the start on; the store line tells it, and the completion is 2" {
    bin_tool t 'printf "#compdef t\n"'
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/sf'; $load_plugin; mv \$_zache_part/comp \$_zache_part/comp.real; print x > \$_zache_part/comp" </dev/null
    assert_success
    run zsh_run "path=(\$HOME/bin \$path); zstyle ':zache:' dir '$BATS_TEST_TMPDIR/sf'; $load_plugin; print -r -- \"part [\${_zache_part:+on}]\"
        zache completion _u -- t; print -r -- \"completion \$?\" \$HOME/.cache/zache-off(N)" </dev/null 2>&1
    assert_line --index 0 'part [on]'
    assert_line --index 1 --regexp "^zache: store write failed: .*/sf/${zache_format}-[^/]*/comp; "
    assert_line --index 2 'zache: completion: _u: not written'
    assert_line --index 3 'completion 2'
    assert_equal "${#lines[@]}" 4
}

@test "dump/ that is a symlink is named to compinit, and zache removes the dump there at a completion it writes" {
    mkdir -p "$h/mine"
    bin_tool t 'printf "#compdef t\n"'
    printf x > "$h/mine/zcompdump"
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/sd'; $load_plugin; p=\$_zache_part; mv \$p/dump \$p/dump.real; ln -s \$HOME/mine \$p/dump" </dev/null
    assert_success
    run zsh_run "path=(\$HOME/bin \$path); zstyle ':zache:' dir '$BATS_TEST_TMPDIR/sd'; $load_plugin; print -r -- \"part [\${_zache_part:+on}] dump [\${ZACHE_COMPDUMP:t}]\"
        zache completion _u -- t; print -r -- \"completion \$?\" \$HOME/mine/zcompdump(N:t)" </dev/null 2>&1
    assert_output 'part [on] dump [zcompdump]
completion 0'
}

@test "a file at run/ leaves the start on; the store line tells it, and run delivers" {
    bin_tool p 'echo x=1'
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/sr'; $load_plugin; print x > \$_zache_part/run" </dev/null
    assert_success
    run zsh_run "path=(\$HOME/bin \$path); zstyle ':zache:' dir '$BATS_TEST_TMPDIR/sr'; $load_plugin; zache run k -- p; print -r -- \"\$REPLY [\${_zache_part:+on}]\"" </dev/null 2>&1
    assert_store_line
    assert_line 'x=1 [on]'
}

@test "a store refused at init leaves no ZACHE_COMPLETION_DIR, one a parent shell exported too" {
    run zsh_run "zstyle ':zache:' dir \$HOME/missing/zache; $load_plugin
        print -r -- \"comp=[\${ZACHE_COMPLETION_DIR-unset}]\"" ZACHE_COMPLETION_DIR=/parent/comp
    assert_line --index 0 --regexp '^zache: off: '
    assert_line --index 1 'comp=[unset]'
}
