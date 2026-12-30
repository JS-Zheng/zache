#!/usr/bin/env bats
#
# Off: each command does its plain line, and an existing store is neither read
# nor written.

load '../lib/test_helper.bash'

# Every entry under DIR with its inode, size and mtime.
snapshot() {
    zsh_run 'zmodload -F zsh/stat b:zstat
        for f in $DIR/**/*(DN); do
            print -r -- $f $(zstat +inode -- $f) $(zstat +size -- $f) $(zstat -F %s.%N +mtime -- $f)
        done' DIR="$1"
}

@test "off never reads or writes a store that exists" {
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/p" 'echo run >> "$HOME/log"' 'echo out'
    zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        mk() { typeset -g x=on }
        zache call -v x k -- mk; zache run r -- p
        print -r -- \$_zache_part > \$HOME/part"
    local part
    part=$(cat "$BATS_TEST_TMPDIR/home/part")
    run snapshot "$part"
    assert_success
    assert_line --partial /call/k
    local before=$output
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        mk() { typeset -g x=off }
        zache call -v x k -- mk; print -r -- \$? \$x
        zache call -v x k2 -- mk; print -r -- \$? \$x
        zache run r -- p; print -r -- \$? \$REPLY \$(( \$(wc -l < \$HOME/log) ))
        zache clean call k 2>/dev/null; print -r -- \$?" ZACHE_DISABLE=1
    assert_output "0 off
0 off
0 out 2
2"
    run snapshot "$part"
    assert_equal "$output" "$before"
}

@test "off without zstat states nothing: run and call run their producer or function at every call" {
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/p" 'echo run >> "$HOME/log"' 'echo out'
    # No module can load now, as on a zsh built without zsh/stat.
    ! built_in zsh/stat b:zstat || skip 'zsh/stat is built into this zsh'
    run zsh_run "path=(\$HOME/bin \$path)
        zmodload zsh/parameter; module_path=(/nonexistent)
        $load_plugin
        zache run k -- p; print -r -- \$? \$REPLY
        zache run k -- p; print -r -- \$? \$REPLY \$(( \$(wc -l < \$HOME/log) ))
        zache run k -- nothere; print -r -- \$?
        n() { typeset -g x=\$(( x + 1 )) }
        zache call -v x c -- n; zache call -v x c -- n; print -r -- \$? \$x" </dev/null
    assert_output "zache: off: cannot load zstat (zsh/stat) or sysread (zsh/system)
0 out
0 out 2
1
0 2"
}

# What off gives that the plain lines do not: its statuses, -o's REPLY, the
# directory.
off_lines() {
    cat <<'EOS'
path=($HOME/bin $path)
zache run -v O -- gen; print -r -- "run-v $? $O"
zache run --path p -- gen; print -r -- "path $?"
REPLY=; zache run b -- bad; print -r -- "bad $? [$REPLY]"
zache run --path pb -- bad; print -r -- "path-bad $?"
zache run n -- nosuch; print -r -- "absent $?"
zache run -o $HOME/o -- gen; print -r -- "o $? ${REPLY:t}"
zache init; print -r -- "init $?"
d=($HOME/.cache/zache-off(N/f700) $HOME/.cache/zache-off/run(N/f700)); print -r -- "0700 $#d"
s=($HOME/.cache/zache/*(N)); print -r -- "store $#s"
EOS
}

@test "off, for each reason, tells its line once, then gives off's own statuses: a failure 2 with its line, an absent producer 1; -o names its file, its directory is 0700, no store is made" {
    local h=$BATS_TEST_TMPDIR/home
    bin_tool gen 'echo x=1; echo y=2'
    bin_tool bad 'echo out; exit 3'
    local want="run-v 0 x=1
y=2
path 0
zache: run: b: failed (status 3)
bad 2 []
zache: run: pb: failed (status 3)
path-bad 2
absent 1
o 0 o
init 0
0700 2
store 0"
    run zsh_run "$load_plugin; $(off_lines)" ZACHE_DISABLE=1
    assert_output "$want"
    run zsh_run "ZSH_VERSION=5.7.1; $load_plugin; $(off_lines)" 2>&1
    assert_output "zache: off: zsh 5.7.1 is older than 5.8, the oldest zache keeps its promises on
$want"
    run zsh_run "zstyle ':zache:' dir rel; $load_plugin; $(off_lines)" 2>&1
    assert_output "zache: off: the store's root must be absolute, without . or ..: rel
$want"
}

# side_lines MODE: each command's line, zache's or the plain one it stands
# for, then the state it leaves.
side_lines() {
    cat <<EOS
path=(\$HOME/bin \$path); M=$1; t=\$(mktemp -d)
mkdir \$t/old; print -r -- 'print -r -- old' > \$t/old/_cg; fpath=(\$t/old \$fpath)
if [[ \$M == plain ]]; then out=\$(gen) && eval "\$out"
else zache run k -- gen && eval "\$REPLY"; fi; print -r -- "run \$? x=\$x y=\$y"
unset x y
if [[ \$M == plain ]]; then gen > \$t/s && source \$t/s
else zache run --source s -- gen && source "\$REPLY"; fi; print -r -- "source \$? x=\$x y=\$y"
if [[ \$M == plain ]]; then nl > \$t/p && v=\$(command cat \$t/p; print -n .)
else zache run --path p -- nl && v=\$(command cat \$REPLY; print -n .); fi; print -r -- "path \$? \${(q+)v}"
unset x; if [[ \$M == plain ]]; then out=\$(bad) && eval "\$out"
else zache run b -- bad 2>/dev/null && eval "\$REPLY"; fi; print -r -- "bad x=\$x"
if [[ \$M == plain ]]; then cg > \$t/_cg && fpath=(\$t \$fpath)
else zache completion _cg -- cg; fi; print -r -- "completion \$?"
autoload -Uz +X _cg; print -r -- "\$(whence -w _cg) \${functions[_cg]}"
if [[ \$M == plain ]]; then gen > \$HOME/o
else zache run -o \$HOME/o -- gen; fi; print -r -- "o \$? \$(<\$HOME/o)"
if [[ \$M == plain ]]; then cg > \$HOME/at/_ca
else zache completion --at \$HOME/at/_ca -- cg; fi; print -r -- "at \$? \$(<\$HOME/at/_ca)"
f() { typeset -gA V=(k v); typeset -gi I=7; return 4 }
if [[ \$M == plain ]]; then f; else zache call -v V -v I c -- f; fi
print -r -- "call \$? \$(typeset -p V I)"; unset V I
if [[ \$M == plain ]]; then W=\${commands[gen]}; else zache which -v W gen; fi
print -r -- "which \$? \$W"
EOS
}

@test "off equals the plain line: each command's zache line, for each reason, leaves the state its && line leaves; off at load loads no lib" {
    # Run side by side. A failing producer's status differs by design.
    local h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin" "$h/at"
    bin_tool gen 'echo x=1; echo y=2'
    bin_tool nl 'printf "a\n\n"'
    bin_tool bad 'echo x=9; exit 3'
    bin_tool cg 'printf "#compdef cg\nprint -r -- comp\n"'
    local co='g() { typeset -g G=$1; typeset -ga GA=(a "b c") }
        if [[ $M == plain ]]; then g x; else zache call -o $HOME/c.zsh -v G -v GA -- g x
            unset G GA; source $HOME/c.zsh; fi
        print -r -- "call-o $(typeset -p G GA)"'
    local lib='print -r -- "lib ${+functions[_zache_store_publish]}"'
    run zsh_run "$(side_lines plain)
        $co"
    local want=$output
    [[ $want == *'call-o typeset G=x'* ]] || fail "plain: $want"
    run zsh_run "$load_plugin; $(side_lines zache)
        $co; $lib" ZACHE_DISABLE=1
    assert_output "$want
lib 0"
    run zsh_run "ZSH_VERSION=5.7.1; $load_plugin 2>/dev/null; $(side_lines zache)
        $lib"
    assert_output "${want%$'\n'call-o*}
lib 0"
    run zsh_run "zstyle ':zache:' dir rel; $load_plugin 2>/dev/null; $(side_lines zache)
        $co"
    assert_output "$want"
}

gen_tool() {
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/gen" 'echo x=1'
}

@test "off, a completion is one file in the cache home, shared by every shell, its directory made at the first; an unchanged one is not written again" {
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" 'printf "#compdef cg\n# $V\n"'
    local d=$BATS_TEST_TMPDIR/home/.cache/zache-off was
    local script="path=(\$HOME/bin \$path); $load_plugin; zmodload -F zsh/stat b:zstat
        print -r -- before \$HOME/.cache/zache-off(N:t)
        zache completion _cg -- cg; f=\$fpath[1]/_cg
        [[ \$(zstat +inode \$f) == \$WAS ]] && kept=kept
        print -r -- \$f \$(tail -1 \$f) \$kept"
    run zsh_run "$script" ZACHE_DISABLE=1 V=1
    assert_output "before
$d/comp/_cg # 1"
    was=$(zsh_run 'zmodload -F zsh/stat b:zstat; zstat +inode $F' F="$d/comp/_cg")
    run zsh_run "$script" ZACHE_DISABLE=1 V=1 WAS="$was"
    assert_output "before zache-off
$d/comp/_cg # 1 kept"
    run zsh_run "$script" ZACHE_DISABLE=1 V=2 WAS="$was"
    assert_output "before zache-off
$d/comp/_cg # 2"
    run ls -A "$d/comp"
    assert_output _cg
}

@test "off, a completion ending in any number of newlines is written once, with one" {
    # shellcheck disable=SC2016
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" 'printf "#compdef cg\nx$E"'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin; zmodload -F zsh/stat b:zstat
        for n in 0 1 2 5; do
            export E=\${(pl:n::\n:)}; f=\$HOME/.cache/zache-off/comp/_c\$n
            zache completion _c\$n -- cg; a=(\$(zstat +inode \$f) \$(zstat +size \$f))
            zache completion _c\$n -- cg; b=\$(zstat +inode \$f)
            print -r -- \$(( a[2] - 13 )) \${\${b:#\$a[1]}:+again}
        done" ZACHE_DISABLE=1
    assert_output "1
1
1
1"
}

@test "on and off, no producer runs the shell's exit hooks, nor holds what they print" {
    local off
    # shellcheck disable=SC2016
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" 'printf "#compdef cg\nend\n\n"'
    for off in '' 1; do
        run zsh_run "path=(\$HOME/bin \$path)
            zshexit() { print HOOK; print HOOK >> \$HOME/hook }
            $load_plugin
            mkdir -p \$HOME/at
            zache completion _cg -- cg; cat \$^fpath/_cg(N)
            zache completion --at \$HOME/at/_ca -- cg 2>/dev/null; cat \$HOME/at/_ca
            zache run --path p -- cg; cat \$REPLY
            zache run --source s -- cg; cat \$REPLY
            zache run k -- cg; print -r -- \$REPLY
            [[ ! -e \$HOME/hook ]] || print ran; unfunction zshexit" ZACHE_DISABLE="$off"
        assert_equal "$(grep -c '^end$' <<<"$output")" 5
        refute_line --partial HOOK
        refute_line ran
    done
}

@test "on and off, a completion whose tool leaves a child writing last is held whole" {
    local off
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" '(sleep 0.2; echo late) &' 'echo "#compdef cg"'
    for off in '' 1; do
        run zsh_run "path=(\$HOME/bin \$path); $load_plugin
            zache completion _cg -- cg; print \$?; grep -v '^# zache' \$^fpath/_cg(N)" ZACHE_DISABLE="$off"
        assert_output "0
#compdef cg
late"
    done
}

@test "off, a -v word that is no variable name is 3, told as on, and never evaluated" {
    local c off
    for c in run which; do
        for off in '' 1; do
            run zsh_run "$load_plugin
                zache $c -v 'x;print RAN;y' \${\${(M)\${:-$c}:#run}:+k} -- sh; print -r -- \$?" ZACHE_DISABLE="$off"
            assert_output "zache: $c: not a variable name, or one starting with _zache: 'x;print RAN;y'
3"
        done
    done
}

@test "off as on, a second completion leaves a directory the config put in front of zache's where it is" {
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" 'printf "#compdef cg\n"'
    local off script="path=(\$HOME/bin \$path); $load_plugin
        zache completion _a -- cg; fpath=(/mine \$fpath)
        zache completion _b -- cg; print -r -- \$fpath[1]
        for f in _a _b; do autoload -Uz +X \$f && print -r -- \$f; done"
    for off in '' 1; do
        run zsh_run "$script" ZACHE_DISABLE=$off
        assert_output "/mine
_a
_b"
    done
}

@test "off, a run's file goes when its shell is gone, by the rm program, never a user's rm function; another host's stays" {
    gen_tool
    # A pid above every system's pid_max.
    local gone=2147483646 d=$BATS_TEST_TMPDIR/home/.cache/zache-off
    mkdir -p "$d/run"
    chmod 700 "$d" "$d/run"
    : > "$d/run/h_x.$gone.1"
    : > "$d/run/other.$gone.1"
    run zsh_run "HOST=h.x; path=(\$HOME/bin \$path); $load_plugin
        : > $d/run/h_x.\$\$.9
        rm() { print -r -- user rm \"\$@\" }
        zache run --path p -- gen; print -r -- \${REPLY#$d/}
        left=($d/run/*(N:t)); print -rl -- \${left/\$\$/me}" ZACHE_DISABLE=1
    assert_output --regexp '^run/h_x\.[0-9]+\.1
h_x\.me\.1
h_x\.me\.9
other\.2147483646\.1$'
}

@test "off, names others take in a TMPDIR open to all break nothing: files go to the cache home" {
    gen_tool
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" 'printf "#compdef cg\n"'
    local t=$BATS_TEST_TMPDIR/open
    mkdir "$t"
    chmod 1777 "$t"
    ln -s / "$t/zache-off"
    ln -s / "$t/zache-off-$(id -u)"
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        zache run --path p -- gen; print -r -- \$? \$(<\$REPLY)
        zache completion _cg -- cg; print -r -- \$?" ZACHE_DISABLE=1 TMPDIR="$t"
    assert_output "0 x=1
0"
}

@test "off, with no home of the user's own, a run's file goes to TMPDIR; a completion only to one no other user may write, else 2 with one line" {
    gen_tool
    bin_tool "$BATS_TEST_TMPDIR/home/bin/cg" 'printf "#compdef cg\n"'
    # Another user could replace what is in a cache home open to all. `hash -d`
    # stands in for the home the system knows.
    local c=$BATS_TEST_TMPDIR/open t=$BATS_TEST_TMPDIR/t script
    mkdir "$c" "$t"
    chmod 777 "$c"
    script="path=(\$HOME/bin \$path); $load_plugin; hash -d \$USERNAME=$c/none
        zache run --path p -- gen; print -r -- \$? \${REPLY#$t/}
        zache completion _cg -- cg; print -r -- \$? \${fpath[1]#$t/}"
    chmod 1777 "$t"
    run zsh_run "$script" ZACHE_DISABLE=1 XDG_CACHE_HOME="$c" TMPDIR="$t"
    assert_line -n 0 --regexp "^0 zache-off-$(id -u)/run/[^/]*\.[0-9]+\.1\$"
    assert_line -n 1 "zache: off: no directory of yours for a file: cannot make zache-off in $c, nor use $t"
    assert_line -n 2 --regexp '^2 '
    # The name another user took: a link, or a directory others may write.
    rm -rf "$t/zache-off-$(id -u)"
    mkdir "$BATS_TEST_TMPDIR/theirs"
    ln -s "$BATS_TEST_TMPDIR/theirs" "$t/zache-off-$(id -u)"
    run zsh_run "$script" ZACHE_DISABLE=1 XDG_CACHE_HOME="$c" TMPDIR="$t"
    assert_line -n 1 2
    rm "$t/zache-off-$(id -u)"
    mkdir "$t/zache-off-$(id -u)"
    chmod 777 "$t/zache-off-$(id -u)"
    run zsh_run "$script" ZACHE_DISABLE=1 XDG_CACHE_HOME="$c" TMPDIR="$t"
    assert_line -n 1 2
    chmod 700 "$t"
    run zsh_run "$script" ZACHE_DISABLE=1 XDG_CACHE_HOME="$c" TMPDIR="$t"
    assert_line -n 0 --regexp '^0 zache-off/run/[^/]*\.[0-9]+\.1$'
    assert_line -n 1 '0 zache-off/comp'
    run ls -A "$c"
    assert_output ''
}

@test "off, a HOME with no .cache yet gets one, 0700, and not the account's home" {
    bin_tool cg 'printf "#compdef cg\n"'
    run zsh_run "path=(\$HOME/bin \$path); mkdir -p \$HOME/new \$HOME/acct; hash -d \$USERNAME=\$HOME/acct
        HOME=\$HOME/new; $load_plugin
        zache completion _cg -- cg; print -r -- \"\$? \${fpath[1]#\$HOME/}\"
        zmodload zsh/stat; zstat +mode -o -- \$HOME/.cache" ZACHE_DISABLE=1
    assert_output '0 .cache/zache-off/comp
040700'
}

@test "off, a relative XDG_CACHE_HOME is ignored, as on: HOME's own .cache takes the completion" {
    # HOME differs from the account's home, as under a tool that sets HOME.
    bin_tool cg 'printf "#compdef cg\n"'
    run zsh_run "path=(\$HOME/bin \$path); hash -d \$USERNAME=\$HOME/acct; mkdir -p \$HOME/acct; cd \$HOME
        $load_plugin
        zache completion _cg -- cg; print -r -- \"\$? \${fpath[1]#\$HOME/}\"" ZACHE_DISABLE=1 XDG_CACHE_HOME=rel/cache
    assert_output '0 .cache/zache-off/comp'
}

@test "off, run and which find a command as on does, by PATH's directories: one added after zsh's hash table was filled is found, a stale hash entry is not" {
    local h=$BATS_TEST_TMPDIR/home
    bin_tool gen 'echo x=1'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        : \${+commands[gen]} \${#commands}
        printf '#!/bin/sh\necho late=ok\n' > \$HOME/bin/late; chmod +x \$HOME/bin/late
        zache run k -- late; print -r -- \"run \$? \$REPLY\"
        zache which late; print -r -- \"which \$? \${REPLY:t}\"
        zache run --path p -- late; print -r -- \"path \$?\"
        hash gone=/nonexistent/gone
        REPLY=; zache which gone; print -r -- \"gone \$? [\$REPLY]\"
        zache run g -- gone; print -r -- \"rungone \$?\"" ZACHE_DISABLE=1
    assert_output "run 0 late=ok
which 0 late
path 0
gone 1 []
rungone 1"
}

@test "off words bad usage as on does, the value quoted: a run's key, a completion's _name" {
    mkdir -p "$BATS_TEST_TMPDIR/home/a b"
    bin_tool "$BATS_TEST_TMPDIR/home/a b/bad" 'exit 3'
    local script="$load_plugin
        zache completion 'x y' -- \$HOME/a\\ b/bad 2>&1
        zache run 'x y' -- \$HOME/a\\ b/bad 2>&1"
    run zsh_run "$script" ZACHE_DISABLE=1
    assert_output "$(zsh_run "$script")"
    assert_line --index 0 --regexp "^zache: completion: a _name is .*: 'x y'\$"
    assert_line --index 1 --regexp "^zache: run: a key is .*: 'x y'\$"
}

@test "off names a command given by its short name as on does" {
    run zsh_run "$load_plugin
        zache st; print -r -- \$?
        zache ex run k; print -r -- \$?" ZACHE_DISABLE=1
    assert_line --index 0 --regexp '^zache: status: off: '
    assert_line --index 1 2
    assert_line --index 2 --regexp '^zache: explain: off: '
    assert_line --index 3 2
}

@test "off at load names no store a parent shell exported, and takes nothing of the user's off fpath for an exported _zache_part" {
    run zsh_run "$load_plugin
        print -r -- \"[\${ZACHE_COMPLETION_DIR-unset}] \${fpath[(Ie)/u/comp]}\"" \
        ZACHE_DISABLE=1 ZACHE_COMPLETION_DIR=/parent/comp _zache_part=/u FPATH=/u/comp:/usr/share/zsh/functions
    assert_success
    assert_output '[unset] 1'
}

@test "off, a file a subshell was given stays its own: the shell's next --path file is another" {
    # A subshell has its parent's $$.
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/p" 'echo x=1'
    bin_tool "$BATS_TEST_TMPDIR/home/bin/q" 'echo y=2'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        f=\$(zache run --path a -- p && print -r -- \$REPLY)
        zache run --path b -- q; print -r -- \$?
        [[ \$f != \$REPLY ]] && print -r -- other
        print -r -- \$(<\$f) \$(<\$REPLY)" ZACHE_DISABLE=1
    assert_output "0
other
x=1 y=2"
}

@test "off, the producer gets the plain line's argv[0], as on" {
    run zsh_run "path=(\${ZSH_TEST:h} \$path); $load_plugin
        zache run k -- \${ZSH_TEST:t} -fc 'print -r -- \$0'
        print -r -- \$REPLY" ZACHE_DISABLE=1 ZSH_TEST="$ZSH_TEST_BIN"
    assert_output "$(basename "$ZSH_TEST_BIN")"
}

@test "off, the producer's stdin is /dev/null, as on" {
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/reader" 'read -r line; echo "got:$line"'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        print -r -- hello | { zache run k -- reader; print -r -- \$? \$REPLY }
        print -r -- hello | { zache run --path kp -- reader; print -r -- \$? \$(<\$REPLY) }" ZACHE_DISABLE=1
    assert_output "0 got:
0 got:"
}

@test "on and off, a write past the file size limit never ends the shell, whose own XFSZ trap stays" {
    local off c
    bin_tool "$BATS_TEST_TMPDIR/home/bin/big" 'echo "#compdef big"' 'head -c 9000 /dev/zero | tr "\0" "#"'
    for off in '' 1; do
        for c in 'run k -- big' 'run --path k -- big' 'run --source k -- big' 'completion _big -- big' \
            'completion --at $HOME/_at -- big' 'call -v X k -- mk'; do
            run zsh_run "path=(\$HOME/bin \$path); $load_plugin
                mk() { X=\${(l:9000::x:)} }; [[ '$c' != 'run k '* ]] || TRAPXFSZ() { print mine }
                ulimit -f 4; zache $c 2>/dev/null; print -r -- alive \${+functions[TRAPXFSZ]}" ZACHE_DISABLE="$off"
            assert_success
            if [[ $c == 'run k '* ]]; then assert_line 'alive 1'; else assert_line 'alive 0'; fi
        done
    done
}

@test "off, a file cut short is told as written short, and a _zache name in the environment names no store" {
    bin_tool "$BATS_TEST_TMPDIR/home/bin/t" 'echo "#compdef t"'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        ulimit -f 0; zache run --path k -- t" ZACHE_DISABLE=1
    assert_failure 2
    assert_output --regexp '^zache: run: cannot write .*: written short \(a full disk or a file size limit\)$'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        zache completion _k -- t; print -r -- \$?" ZACHE_DISABLE=1 _zache_read=2 _zache_writes=1
    assert_output 0
}

@test "off, --source: a function named kill does not have a file in use removed" {
    run zsh_run "$load_plugin"'
        kill() { return 1 }
        zache run --source a -- printf "print one"; a=$REPLY
        zache run --source b -- printf "print two"; b=$REPLY
        source $a; source $b' ZACHE_DISABLE=1
    assert_output "one
two"
}

@test "off, a completion no place takes is told with the reason of the last one, 2" {
    bin_tool "$BATS_TEST_TMPDIR/home/bin/t" 'echo "#compdef t"'
    run zsh_run "path=(\$HOME/bin \$path); mkdir -p -m 700 {\$HOME,\$HOME/none}/.cache/zache-off/comp/_t \$TMPDIR/zache-off/comp/_t
        $load_plugin
        zache completion _t -- t" ZACHE_DISABLE=1
    assert_failure 2
    assert_output --regexp '^zache: completion: cannot write .*/zache-off/comp/_t: it is a directory$'
}
