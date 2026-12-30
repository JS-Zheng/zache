#!/usr/bin/env bats
#
# What one `source` of the plugin decides. `_zache_part` is the partition,
# empty when off.

load '../lib/test_helper.bash'

# The partition for comparison: HOME for the home, HOST for this host, the
# architecture and version taken off.
shown_part='${${${_zache_part/#${HOME:P}/HOME}%-$CPUTYPE-$ZSH_VERSION}/%-${HOST%%.*}/-HOST}'

@test "loading prints nothing and names the default partition" {
    run zsh_run "$load_plugin
        print -r -- $shown_part"
    assert_success
    assert_output "HOME/.cache/zache/$zache_format-HOST"
}

@test "the loader puts its own directory, which holds _zache, at fpath's end once, on and off" {
    run zsh_run "fpath=(/a)
        $load_plugin; $load_plugin
        print -rl -- \${fpath:#\$_zache_part/comp}
        fpath=(/b); ZACHE_DISABLE=1 $load_plugin
        print -rl -- \$fpath"
    assert_success
    assert_output "/a
$ZACHE_ROOT
/b
$ZACHE_ROOT"
}

@test "zache loads from a directory of any name, printable in the locale or not, on and off" {
    # Prompt expansion (%x) gives such a path back changed.
    local d lc off utf
    utf8_locale
    for d in 文檔 $'t\tb' $'n\nl' 'a:b' '50%n'; do
        copy_zache "$BATS_TEST_TMPDIR/$d"
        for lc in C "$utf"; do
            for off in '' 1; do
                # shellcheck disable=SC2016
                run zsh_run '. $D/zache.plugin.zsh && zache run k -- echo out
                    print -r -- $? $REPLY; f() { V=v }; zache call -v V -- f; print -r -- $V
                    [[ $fpath[-1] == ${D:A} ]] && print last' \
                    D="$BATS_TEST_TMPDIR/$d" LC_ALL="$lc" ZACHE_DISABLE="$off"
                assert_line --index 0 "0 out"
                assert_line --index 1 "v"
                assert_line "last"
            done
        done
    done
}

@test "a load with no style leaves zsh/zutil unloaded, on and off" {
    run zsh_run "$load_plugin
        zmodload -e zsh/zutil || print -r -- on unloaded \${_zache_part:+on}
        ZACHE_DISABLE=1 $load_plugin
        zmodload -e zsh/zutil || print -r -- off unloaded"
    assert_success
    assert_output 'on unloaded on
off unloaded'
}

@test "the reference's styles block, as written but its dir, sets the root, the host and the lookup" {
    # Its dir is /tmp/zache-$UID, a real directory outside the test.
    run zsh_run "$(readme_block 'block: styles' docs/reference.md | sed "s|^zstyle ':zache:' dir [^ ]*|zstyle ':zache:' dir \$HOME/zr|")
        $load_plugin
        print -r -- $shown_part
        zache status | grep '^lookup:'"
    assert_success
    assert_output "HOME/zr/$zache_format-cluster1
lookup: hash"
}

@test "each style is read: dir names the root, host the partition" {
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/home/z'
        zstyle ':zache:' host a1
        $load_plugin
        print -r -- $shown_part"
    assert_success
    assert_output "HOME/z/$zache_format-a1"
    run zsh_run "zstyle ':zache:' dir ''; zstyle ':zache:' host ''
        $load_plugin
        print -r -- $shown_part"
    assert_output "HOME/.cache/zache/$zache_format-HOST"
}

@test "dir or host with more than one string is off, with one line" {
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/a' '$BATS_TEST_TMPDIR/b'
        $load_plugin
        print -r -- \"part=[\$_zache_part]\""
    assert_off_part_empty
    assert_line --index 0 "zache: off: the dir style takes one value: $BATS_TEST_TMPDIR/a $BATS_TEST_TMPDIR/b"
    run zsh_run "zstyle ':zache:' host h1 h2
        $load_plugin
        print -r -- \"part=[\$_zache_part]\""
    assert_off_part_empty
    assert_line --index 0 "zache: off: the host style takes one value: h1 h2"
    run zsh_run "zstyle ':zache:' host h1 h2
        $load_plugin
        print -r -- \"part=[\$_zache_part]\"" ZACHE_DISABLE=1
    assert_output 'part=[]'
}

@test "a style set after the load waits for the next load" {
    run zsh_run "$load_plugin
        zstyle ':zache:' host a1
        show() { print -r -- \${\${\${_zache_part:t}#${zache_format}-}%%-*} }
        show
        $load_plugin; show
        zstyle -d ':zache:' host
        $load_plugin; show" HOST=box
    assert_success
    assert_output 'box
a1
box'
}

@test "a style set by zstyle -e is evaluated at the load, inside zache's function and under its options" {
    # An anonymous function: a sourced file is a frame of funcstack too.
    run zsh_run "setopt ksh_arrays
        zstyle -e ':zache:' host 'if [[ -o ksharrays ]]; then reply=(caller); elif [[ \$funcstack[1] == \\(anon\\) ]]; then reply=(f\$H); else reply=(other); fi'
        H=a1; $load_plugin
        show() { print -r -- \${\${\${_zache_part:t}#${zache_format}-}%%-*} }
        show; H=b2; show
        $load_plugin; show"
    assert_success
    assert_output 'fa1
fa1
fb2'
}

@test "an absolute XDG_CACHE_HOME is used, a relative one ignored" {
    mkdir -p "$BATS_TEST_TMPDIR/home/xc"
    run zsh_run "$load_plugin
        print -r -- \${\${_zache_part%/*}/#\${HOME:P}/HOME}" \
        XDG_CACHE_HOME="$BATS_TEST_TMPDIR/home/xc"
    assert_output HOME/xc/zache
    run zsh_run "$load_plugin
        print -r -- \${\${_zache_part%/*}/#\${HOME:P}/HOME}" \
        XDG_CACHE_HOME=rel/cache
    assert_output HOME/.cache/zache
}

assert_off_part_empty() {
    assert_success
    assert_equal "${#lines[@]}" 2
    assert_line --index 0 --regexp '^zache: '
    assert_line --index 1 'part=[]'
}

@test "a root that is relative or has . or .. is off, with one line" {
    local dir h=$BATS_TEST_TMPDIR/home
    for dir in rel/z $h/../z $h/./z $h/.cache/..; do
        run zsh_run "zstyle ':zache:' dir '$dir'
            $load_plugin
            print -r -- \"part=[\$_zache_part]\""
        assert_off_part_empty
    done
    run zsh_run "zstyle ':zache:' dir
        $load_plugin
        print -r -- \${\${_zache_part%/*}/#\${HOME:P}/HOME}"
    assert_output HOME/.cache/zache
}

@test "a root of / is off, with one line" {
    # `/` is its own parent.
    local value
    for value in / //; do
        run zsh_run "zstyle ':zache:' dir '$value'
            $load_plugin
            print -r -- \"part=[\$_zache_part]\""
        assert_success
        assert_output "zache: off: the store's root cannot be /
part=[]"
    done
}

@test "a default root from an empty or relative HOME is off, with one line" {
    run env -i HOME= PATH=/usr/bin:/bin ZACHE_ROOT="$ZACHE_ROOT" \
        "$ZSH_TEST_BIN" -f -c "$load_plugin
            print -r -- \"part=[\$_zache_part]\""
    assert_off_part_empty
    run env -i HOME=rel/home PATH=/usr/bin:/bin ZACHE_ROOT="$ZACHE_ROOT" \
        "$ZSH_TEST_BIN" -f -c "$load_plugin
            print -r -- \"part=[\$_zache_part]\""
    assert_off_part_empty
}

@test "the host is the host style, or HOST up to its first dot" {
    run zsh_run "HOST=box.example.org
        $load_plugin
        print -r -- \${\${_zache_part:t}#${zache_format}-}"
    assert_output --regexp '^box-'
    run zsh_run "zstyle ':zache:' host a_b+c-1
        $load_plugin
        print -r -- \${\${_zache_part:t}#${zache_format}-}"
    assert_output --regexp '^a_b\+c-1-'
}

@test "a host name outside letters, digits and _ . + -, or starting with - or ., is off" {
    # Owns the whole text of the host name's line. Quoted by zsh in the same
    # locale, for é.
    run zsh_run "for host in -x .x .. a/b 'a b' é; do
            print -r -- \${(q+)host}
            zstyle ':zache:' host \$host
            $load_plugin
            print -r -- \"part=[\$_zache_part]\"
        done"
    assert_success
    assert_equal "${#lines[@]}" 18
    local -i i
    for (( i = 0; i < 18; i += 3 )); do
        assert_line --index $(( i + 1 )) "zache: off: the host name has characters zache cannot use in a directory name: ${lines[i]}; set zstyle ':zache:' host to letters, digits or _ . + -, not starting with - or ."
        assert_line --index $(( i + 2 )) 'part=[]'
    done
    run zsh_run "HOST=
        $load_plugin
        print -r -- \"part=[\$_zache_part]\""
    assert_off_part_empty
    run zsh_run "zstyle ':zache:' host a.b
        $load_plugin
        print -r -- \${\${_zache_part:t}#${zache_format}-}"
    assert_output --regexp '^a\.b-'
}

@test "a ZSH_VERSION that is not one name component is off, making nothing" {
    # ZSH_VERSION can be assigned before the load, and must not name a path
    # outside the root.
    local h=$BATS_TEST_TMPDIR/home what part value
    mkdir -p "$h/.cache/zache/${zache_format}-h1-m"
    while read -r what part value; do
        run zsh_run "$what=$value
            $load_plugin
            print -r -- \"part=[\$_zache_part]\""
        assert_off_part_empty
        assert_line --index 0 --regexp "^zache: off: the zsh $part has characters zache cannot use in a directory name"
    done <<'EOF'
ZSH_VERSION version 5.9/../x
ZSH_VERSION version ''
EOF
    for value in ../5.9 x; do
        run zsh_run "ZSH_VERSION=$value
            $load_plugin
            print -r -- \"part=[\${_zache_part-}]\""
        assert_off_part_empty
        assert_line --index 0 --regexp "^zache: off: zsh .* is older than 5.8"
    done
    run find "$h/.cache" -mindepth 1 -not -path "$h/.cache/zache" -not -path "$h/.cache/zache/${zache_format}-h1-m"
    assert_output ''
}

@test "the architecture is CPUTYPE, else MACHTYPE, spelled into one name" {
    local h=$BATS_TEST_TMPDIR/home cpu mach want
    while IFS='|' read -r cpu mach want; do
        run zsh_run "zstyle ':zache:' host h1
            CPUTYPE='$cpu' MACHTYPE='$mach'
            $load_plugin
            [[ \${_zache_part:h} == \${HOME:P}/.cache/zache ]] && print inside
            print -r -- \"\${\${_zache_part:t}#${zache_format}-h1-}\""
        assert_success
        assert_output "inside
$want-$(env -i "$ZSH_TEST_BIN" -fc 'print -r -- $ZSH_VERSION')"
    done <<'EOF'
arm64|x86_64|arm64
unknown|x86_64|x86_64
|aarch64|aarch64
||unknown
unknown||unknown
9000/800|hppa|9000_800
m/../../outside|x|m_.._.._outside
.hidden|x|_.hidden
-dash|x|_-dash
a b|x|a_b
EOF
    run zsh_run "zstyle ':zache:' host h1
        unset CPUTYPE; MACHTYPE=sparc
        $load_plugin
        print -r -- \"\${\${\${_zache_part:t}#${zache_format}-h1-}%%-*}\""
    assert_output sparc
    run find "$h" -mindepth 1 -maxdepth 1 -not -name .cache
    refute_output --partial outside
}

# CPUTYPE is read at load only.
@test "the architecture is read at load, as the host is" {
    run zsh_run "zstyle ':zache:' host h1
        CPUTYPE=arm64
        $load_plugin
        CPUTYPE=sparc
        zache init
        print -r -- \"\${\${\${_zache_part:t}#${zache_format}-h1-}%%-*}\""
    assert_success
    assert_output arm64
}

# Read at load: a caller's local at a later call must change nothing.
@test "the host, the version and the root's defaults are read at load: a caller's local at a later call, or a change before a later init, changes nothing" {
    local h=$BATS_TEST_TMPDIR/home what
    for what in HOST=other HOST=../x HOST= ZSH_VERSION=9.9 ZSH_VERSION=../x ZSH_VERSION=5.7 \
        "XDG_CACHE_HOME=$h/xdg" "HOME=$h/other" HOME=rel; do
        run zsh_run "HOST=box.example.org; unset XDG_CACHE_HOME
            $load_plugin
            mk() { V=1 }
            f() { local $what; zache call -v V k -- mk; print -r -- \"call \$?\" }
            f
            [[ \${_zache_part:h} == \${HOME:P}/.cache/zache ]] && print -r -- inside
            [[ \${_zache_part:t} == ${zache_format}-box-*-\$ZSH_VERSION ]] && print -r -- box" </dev/null
        assert_output "call 0
inside
box"
    done
    run zsh_run "XDG_CACHE_HOME=$h/xdg; $load_plugin
        mk() { V=1 }
        f() { local XDG_CACHE_HOME=$h/xdg2; zache call -v V k -- mk }
        f; print -r -- \${_zache_part:h:h:t}" </dev/null
    assert_output xdg
    run zsh_run "HOST=h2; XDG_CACHE_HOME=$h/xdg
        $load_plugin
        print -r -- \${\${\${_zache_part#\${XDG_CACHE_HOME:P}/zache/}#${zache_format}-}%%-*}
        HOST=h3; XDG_CACHE_HOME=$h/xdg2; $load_plugin
        print -r -- \${\${\${_zache_part#\${XDG_CACHE_HOME:P}/zache/}#${zache_format}-}%%-*}" </dev/null
    assert_output 'h2
h3'
    run zsh_run "$load_plugin; HOME=rel; zache init
        [[ \${_zache_part:h} == \$H/.cache/zache ]] && print -r -- inside" \
        H="$(cd "$h" && pwd -P)" </dev/null
    assert_output inside
}

@test "ZACHE_DISABLE with any value is off, silently; empty is on" {
    local value
    for value in 1 0 yes; do
        run zsh_run "$load_plugin
            print -r -- \"part=[\$_zache_part]\"" \
            ZACHE_DISABLE="$value"
        assert_success
        assert_output 'part=[]'
    done
    run zsh_run "$load_plugin
        [[ -n \$_zache_part ]] && print on" ZACHE_DISABLE=
    assert_output on
}

@test "a zsh older than 5.8 is off, told once; run still runs its producer, the store untouched" {
    bin_tool tool 'echo "typeset -g V=1"'
    local v
    for v in 5.7.1 4.3.17; do
        run zsh_run "ZSH_VERSION=$v; path=(\$HOME/bin \$path)
            $load_plugin
            zache run k -- tool && eval \"\$REPLY\"; print -r -- \"run \$? V=\${V-}\"
            zache status; print -r -- \"status \$?\"
            s=(\$HOME/.cache/*(N)); print -r -- \"store \$#s\"" 2>&1
        assert_output "zache: off: zsh $v is older than 5.8, the oldest zache keeps its promises on
run 0 V=1
zache: status: off: zsh $v is older than 5.8, the oldest zache keeps its promises on
status 2
store 0"
    done
}

@test "zsh 5.8 and later, a suffix included, is on" {
    local v
    for v in 5.8 5.9.0.1-dev 6.0; do
        run zsh_run "ZSH_VERSION=$v; $load_plugin; [[ -n \$_zache_part ]] && print on" 2>&1
        assert_output on
    done
}

@test "ZACHE_DISABLE below 5.8 is off silently, and status names ZACHE_DISABLE" {
    run zsh_run "ZSH_VERSION=5.7.1; $load_plugin; print loaded; zache status" ZACHE_DISABLE=1 2>&1
    assert_line --index 0 loaded
    assert_line --index 1 --regexp '^zache: status: off: ZACHE_DISABLE'
    assert_equal "${#lines[@]}" 2
}

@test "below 5.8, call's function runs under the caller's options, run takes a record's options, and bad usage is 3" {
    # ZSH_VERSION stands for an older zsh.
    bin_tool gen 'echo x=1'
    run zsh_run "ZSH_VERSION=5.7.1; path=(\$HOME/bin \$path)
        $load_plugin 2>/dev/null
        setopt ksh_arrays
        f() { [[ -o ksh_arrays ]] && V=ksh; return 4 }
        zache call -v V --cmd gen c -- f; print -r -- \"call \$? \$V\"
        unsetopt ksh_arrays
        zache run --var X --file /etc/hosts k -- gen && eval \"\$REPLY\"; print -r -- \"run \$? \$x\"
        zache run k; print -r -- \"usage \$?\"" 2>&1
    assert_line --index 0 'call 4 ksh'
    assert_line --index 1 'run 0 1'
    assert_line --index 2 --regexp '^zache: run: '
    assert_line --index 3 'usage 3'
    assert_equal "${#lines[@]}" 4
}

@test "the load returns 0 in every mode, so \`source plugin && ...\` goes on" {
    mkdir -m 777 "$BATS_TEST_TMPDIR/gw"
    chmod 777 "$BATS_TEST_TMPDIR/gw"
    run zsh_run "$load_plugin && print on
        ZACHE_DISABLE=1 $load_plugin && print asked
        zstyle ':zache:' dir rel; $load_plugin 2>/dev/null && print told
        zstyle ':zache:' dir \$GW; $load_plugin 2>/dev/null && print refused" \
        GW="$BATS_TEST_TMPDIR/gw"
    assert_output 'on
asked
told
refused'
}

@test "zache init returns 0 in every mode, firing no ZERR: a store refused by the trust check, and off asked for, too" {
    # The root is made writable by others after the load.
    mkdir -m 755 "$BATS_TEST_TMPDIR/gw"
    run zsh_run "integer fired
        TRAPZERR() { fired+=1 }
        zstyle ':zache:' dir \$GW
        $load_plugin
        zache init; print -r -- on \$? \$fired
        chmod 777 \$GW
        zache init 2>/dev/null; print -r -- refused \$? \$fired \${_zache_part:-off}
        chmod 755 \$GW
        $load_plugin
        ZACHE_DISABLE=1
        zache init; print -r -- asked \$? \$fired \${_zache_part:-off}" \
        GW="$BATS_TEST_TMPDIR/gw"
    assert_output 'on 0 0
refused 0 0 off
asked 0 0 off'
}

@test "a load adds only zstat and sysread, so no command is hidden" {
    # The whole modules would add `stat` and more.
    run zsh_run "mkdir -p \$HOME/.cache/zache
        before=\$(whence -w stat syserror)
        $load_plugin
        after=\$(whence -w stat syserror)
        [[ \$before == \$after ]] || print -r -- \"before: \$before\" \"after: \$after\"
        whence -w zstat sysread"
    assert_output "zstat: builtin
sysread: builtin"
}

@test "a config that still sets the mapfile style loads and reads records as without it" {
    run zsh_run "zstyle ':zache:' mapfile yes
        $load_plugin
        integer n=0; m() { (( ++n )); typeset -g V=x }
        zache call -v V k -- m; print -r -- \$? \$V \$n
        unset V; zache call -v V k -- m; print -r -- \$? \$V \$n \${_zache_part:+on}"
    assert_success
    assert_output "0 x 1
0 x 1 on"
}

@test "a module that cannot load is off, with one line" {
    ! built_in zsh/stat b:zstat || skip 'zsh/stat is built into this zsh'
    run zsh_run "module_path=(\$HOME/none)
        $load_plugin
        print -r -- \"part=[\$_zache_part]\""
    assert_off_part_empty
}

@test "a module that cannot load is off silently when off was asked for" {
    run zsh_run "module_path=(\$HOME/none)
        $load_plugin
        print -r -- \"part=[\$_zache_part]\"" ZACHE_DISABLE=1
    assert_success
    assert_output 'part=[]'
}

@test "a plugin path with a space and glob characters, under SH_WORD_SPLIT and GLOB_SUBST" {
    # Loading twice, from a path holding a space and a pattern.
    local dir="$BATS_TEST_TMPDIR/home/a b[1]"
    mkdir -p "$dir"
    copy_zache "$dir"
    run zsh_run "setopt SH_WORD_SPLIT GLOB_SUBST
        . \$HOME/'a b[1]'/zache.plugin.zsh
        . \$HOME/'a b[1]'/zache.plugin.zsh
        unsetopt SH_WORD_SPLIT GLOB_SUBST     # for the checks below
        dir=\${\${:-\$HOME/'a b[1]'}:A}/functions
        zache status >/dev/null
        [[ \${functions_source[zache-status]} == \$dir/zache-status ]] && print cli
        print -r -- \${fpath[(ie)\$ZACHE_COMPLETION_DIR]} \${(M)#fpath:#\$ZACHE_COMPLETION_DIR}"
    assert_success
    assert_output 'cli
1 1'
}

@test "zache is a function, and its CLI directory is not on fpath" {
    run zsh_run "$load_plugin
        $load_plugin
        whence -w zache
        print -r -- \${(M)#fpath:#\$ZACHE_ROOT/functions}"
    assert_output "zache: function
0"
}

@test "a plugin manager's autoload function that takes one path leaves every tool callable" {
    # As zinit sets while it loads a plugin.
    run zsh_run "autoload() { builtin autoload \"\$1\"; return }
        $load_plugin
        { zache status; zache explain run k; zache clean run k; zache compile --check
          zache help } >/dev/null 2>&1
        unfunction autoload
        whence -w zache-status zache-explain zache-clean zache-help"
    assert_output "zache-status: function
zache-explain: function
zache-clean: function
zache-help: function"
}

@test "a caller's xtrace traces its own lines and its call's function, not zache's statements" {
    # The caller's XTRACE shows a fixed few lines of zache's.
    bin_tool p 'echo "$@"'
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        mk() { V=v }; mk10() { typeset -g V{0..9}=v }
        zache run k -- p a; zache call -v V c -- mk
        PS4='+%N> '
        { setopt xtrace
          zache run k -- p a; unset V; zache call -v V c -- mk; unset V; zache call -v V c2 -- mk
          unsetopt xtrace } 2>\$HOME/trace
        t=(\${(f)\"\$(<\$HOME/trace)\"})
        print -r -- mk \${#\${(M)t:#+mk> V=v*}}
        print -r -- helpers \${#\${(M)t:#+_zache*}} \${#\${(M)t:#+_zache*> emulate *}}
        n() {
            local l=\$1; shift
            { setopt xtrace; zache \"\$@\"; unsetopt xtrace } 2>\$HOME/trace >/dev/null
            t=(\${(f)\"\$(<\$HOME/trace)\"})
            print -r -- \$l \${#\${(M)t:#+zache> *}}
        }
        n run-miss run r -- p a; n run-hit run r -- p a
        n run-miss-long run --var X --file /etc/hosts r2 -- p a b c d e f g h
        n call-miss call -v V c3 -- mk
        n call-miss-ten call -v V0 -v V1 -v V2 -v V3 -v V4 -v V5 -v V6 -v V7 -v V8 -v V9 c10 -- mk10 a b c" </dev/null
    assert_line --index 0 'mk 1'
    assert_line --index 1 'helpers 1 1'
    assert_line --index 2 --regexp '^run-miss [1-9][0-9]*$'
    assert_line --index 3 "run-hit ${lines[2]##* }"
    assert_line --index 4 "run-miss-long ${lines[2]##* }"
    assert_line --index 5 --regexp '^call-miss [1-9][0-9]*$'
    assert_line --index 6 "call-miss-ten ${lines[5]##* }"
    assert_equal "${#lines[@]}" 7
}

@test "loading again with ZACHE_DISABLE set turns the shell off" {
    run zsh_run "$load_plugin
        [[ -n \$_zache_part ]] && print on
        ZACHE_DISABLE=1
        $load_plugin
        print -r -- \"part=[\$_zache_part]\""
    assert_success
    assert_output "on
part=[]"
}

@test "the caller's options do not change loading" {
    run zsh_run "setopt KSH_ARRAYS NO_UNSET GLOB_SUBST SH_WORD_SPLIT \
            RC_EXPAND_PARAM WARN_CREATE_GLOBAL NO_EQUALS NO_GLOB
        $load_plugin
        print -r -- $shown_part"
    assert_success
    assert_output "HOME/.cache/zache/$zache_format-HOST"
}

@test "zache with no command, or an unknown one, returns 3 with one line" {
    run zsh_run "$load_plugin
        zache; print \$?
        zache nosuch; print \$?"
    assert_equal "${#lines[@]}" 4
    assert_line --index 0 --regexp '^zache: '
    assert_line --index 1 3
    assert_line --index 2 --regexp '^zache: nosuch: '
    assert_line --index 3 3
}

@test "a prefix is not a name: a command's, explain's and clean's subcommand's, help's word; each 3 with its one line, nothing run" {
    run zsh_run "$load_plugin
        for c in 'ru k -- touch \$HOME/ran' 'stat' 'expl run k' 'ex ru k' 'clean ru k' 'help ru'; do
            zache \${(z)c}; print -r -- \"[\$c] \$?\"
        done
        [[ -e \$HOME/ran ]] && print ran"
    assert_equal "${#lines[@]}" 12
    assert_line --index 0 --regexp '^zache: ru: no such command; '
    assert_line --index 1 "[ru k -- touch \$HOME/ran] 3"
    assert_line --index 2 --regexp '^zache: stat: no such command; '
    assert_line --index 3 '[stat] 3'
    assert_line --index 4 --regexp '^zache: expl: no such command; '
    assert_line --index 5 '[expl run k] 3'
    assert_line --index 6 --partial 'zache: explain: unknown subcommand: ru; '
    assert_line --index 7 '[ex ru k] 3'
    assert_line --index 8 'zache: clean: unknown subcommand: ru'
    assert_line --index 9 '[clean ru k] 3'
    assert_line --index 10 --regexp '^zache: help: ru: no such command; '
    assert_line --index 11 '[help ru] 3'
}

@test "zache runs nothing at a prompt: no hook, widget, sched entry, trap or PERIOD after a load, init, a call of each kind and each tool" {
    # What zsh runs between commands: hooks, widgets, sched, traps, PERIOD.
    local z="$BATS_TEST_TMPDIR/home/z"
    copy_zache "$z"
    bin_tool p 'echo x=1'
    bin_tool t 'printf "#compdef t\n"'
    run zsh_run "zmodload zsh/zle zsh/sched
        # Into a file: a subshell lists no trap.
        snap() {
            local -a hooks=(\${(ok)parameters[(I)(precmd|preexec|chpwd|periodic|zshexit|zshaddhistory)_functions]})
            {
                print -rl -- \${(ok)functions[(I)(precmd|preexec|chpwd|periodic|zshexit|zshaddhistory|TRAP*)]} \${PERIOD-unset}
                (( ! \$#hooks )) || typeset -p \$hooks
                zle -l; sched; trap
            } > \$1
        }
        path=(\$HOME/bin \$path)
        snap \$HOME/before
        . \$HOME/z/zache.plugin.zsh
        zache init
        mk() { x=2 }
        zache run k -- p; zache run --source ks -- p; zache run --path kp -- p
        zache call -v x kc -- mk; zache call -o \$HOME/c.zsh -v x -- mk
        zache run -o \$HOME/o -- p; zache completion _t -- t
        zache completion --at \$HOME/_a -- t 2>/dev/null; zache which p >/dev/null
        local -a st
        for t in 'status' 'explain run k' 'compile' 'compile --check' 'compile --clean' 'clean run k'; do
            zache \${(z)t} >/dev/null 2>&1; st+=\$?
        done
        snap \$HOME/after
        print -r -- \$st
        cmp -s \$HOME/before \$HOME/after && print same || diff \$HOME/before \$HOME/after" </dev/null
    assert_output "0 0 0 0 0 0
same"
}

@test "zache init puts comp/ on fpath once, again is safe, and takes no arguments" {
    run zsh_run "$load_plugin
        zache init; zache init; print -r -- \$?
        print -r -- \${fpath[(ie)\$ZACHE_COMPLETION_DIR]} \${(M)#fpath:#\$ZACHE_COMPLETION_DIR} \${_zache_part:+on}
        zache init x; print -r -- \$?" 2>&1
    assert_output '0
1 1 on
zache: init: takes no arguments
3'
}

@test "off leaves no comp/ on fpath and no ZACHE_COMPLETION_DIR" {
    run zsh_run "$load_plugin
        dir=\$ZACHE_COMPLETION_DIR
        ZACHE_DISABLE=1
        $load_plugin
        print -r -- \${#fpath[(r)\$dir]} \${ZACHE_COMPLETION_DIR-unset}"
    assert_output '0 unset'
}

@test "a load takes the earlier comp/ off fpath by its partition, whatever ZACHE_COMPLETION_DIR became" {
    run zsh_run "$load_plugin
        dir=\$ZACHE_COMPLETION_DIR
        unset ZACHE_COMPLETION_DIR
        $load_plugin
        print -r -- \${(M)#fpath:#\$dir}
        ZACHE_COMPLETION_DIR=/elsewhere ZACHE_DISABLE=1
        $load_plugin
        print -r -- \${(M)#fpath:#\$dir}"
    assert_output '1
0'
}

@test "a changed dir style takes the earlier comp/ off fpath" {
    run zsh_run "$load_plugin
        old=\$ZACHE_COMPLETION_DIR
        zstyle ':zache:' dir \$HOME/.cache/other
        $load_plugin
        print -r -- \${(M)#fpath:#\$old} \${(M)#fpath:#\$ZACHE_COMPLETION_DIR}"
    assert_output '0 1'
}

@test "init in a shell started with an exported FPATH holding comp/ puts it on fpath once" {
    run zsh_run "$load_plugin
        export FPATH
        \$ZSH_BIN -fc '. \$ZACHE_ROOT/zache.plugin.zsh
            print -r -- \${fpath[(ie)\$ZACHE_COMPLETION_DIR]} \${(M)#fpath:#\$ZACHE_COMPLETION_DIR}'" \
        ZSH_BIN="$ZSH_TEST_BIN"
    assert_success
    assert_output '1 1'
}

@test "a shell started with an exported FPATH holding another zsh's comp/ takes it off, on and off" {
    run zsh_run "$load_plugin
        other=\${ZACHE_COMPLETION_DIR:h:h}/24-h-x86_64-5.9.1/comp
        fpath+=(\$other \${other/24-h/$zache_format-h} /u/comp /2026-12-23-x-1.0/comp /2-a/b-c/x-1.2/comp); export FPATH
        for ZACHE_DISABLE in '' 1; do
            export ZACHE_DISABLE
            \$ZSH_BIN -fc '. \$ZACHE_ROOT/zache.plugin.zsh
                print -r -- \${#\${(M)fpath:#*/.cache/zache/*}} \${(M)fpath:#/[u2]*/comp}'
        done" ZSH_BIN="$ZSH_TEST_BIN"
    assert_output '1 /u/comp /2026-12-23-x-1.0/comp /2-a/b-c/x-1.2/comp
0 /u/comp /2026-12-23-x-1.0/comp /2-a/b-c/x-1.2/comp'
}

@test "an exported name of zache's own turns no hit into a miss" {
    bin_tool "$BATS_TEST_TMPDIR/home/bin/t" 'echo run >> "$HOME/log"; echo x'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        zache run k -- t; zache run k -- t; print -r -- \$(wc -l < \$HOME/log)" _zache_force=1
    assert_output 1
}

@test "lib/zache-store.zsh of another build, or gone, leaves zache off, told: the plain line's work, the store not touched; of another build, zache compile still runs, and gone, the other files too" {
    local h=$BATS_TEST_TMPDIR/home z=$BATS_TEST_TMPDIR/home/z how
    bin_tool p 'printf "%s|" "$@"'
    bin_tool t 'echo "#compdef t"'
    mkdir -p "$z"
    for how in stale gone; do
        copy_zache "$z"
        if [[ $how == stale ]]; then
            zsh_run "$other_build_fn; other_build \$HOME/z/lib/zache-store.zsh"
        else
            rm "$z/lib/zache-store.zsh"
        fi
        run zsh_run "path=(\$HOME/bin \$path)
            . \$HOME/z/zache.plugin.zsh 2>&1 | grep -v -i 'no such file'
            . \$HOME/z/zache.plugin.zsh 2>/dev/null
            zache run k -- p a; print -r -- \"run \$? \$REPLY [\$_zache_part]\"
            f() { typeset -g V=1 }; zache call -v V c -- f; print -r -- \"call \$? \${V-unset}\"
            zache status 2>/dev/null; print -r -- \"status \$?\"
            zache compile --check >/dev/null 2>&1; print -r -- \"compile \$?\"
            print -rl -- \$HOME/.cache/zache*(N)
            zache completion _t -- t 2>/dev/null; print -r -- \"completion \$?\"" </dev/null 2>&1
        assert_line -n 1 'run 0 a| []'
        assert_line -n 2 'call 0 1'
        assert_line -n 3 'status 2'
        if [[ $how == stale ]]; then
            assert_stale_line -n 0
            assert_line -n 4 'compile 1'
            assert_line -n 5 'completion 2'
        else
            assert_line -n 0 --regexp "^zache: off: cannot read zache's own file: .*/z/lib/zache-store.zsh\$"
            assert_line -n 4 'compile 2'
            assert_line -n 5 'completion 0'
        fi
        assert_equal "${#lines[@]}" 6
    done
}
