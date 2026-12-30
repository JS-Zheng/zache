#!/usr/bin/env bats
#
# The store's internal helpers: file names, publishing, reading a record.

load '../lib/test_helper.bash'

# A record of run/: a header stating LENGTH (the body's by default), then BODY.
record='rec() { local LC_ALL=C; printf "r 0000000006 0000000000 %010d scalar\n%s" ${2:-${#1}} "$1" }'

@test "an implicit key is the words joined by :, as a key may be written" {
    bin_tool tool 'echo "$@"'
    run store_run 'path=($HOME/bin $path); mk() { V=1 }
        zache run -- tool init zsh; zache run -- tool; zache run -- tool a:b --c_d
        zache run -- tool ""; zache run -- tool ${(l:95::x:):-}; zache call -v V -- mk
        f=($_zache_part/run/*(N:t)); print -rl -- ${f/xxxxx*/LONG}; print -r -- $_zache_part/call/*(N:t)'
    assert_output "tool
tool:
tool:a:b:--c_d
tool:init:zsh
tool:LONG
mk"
}

@test "an implicit key no key may spell is FNV-1a of the producer's argv joined by NUL, alike under C and a UTF-8 locale; an argv holding a NUL by its quoted words" {
    # The names are a reference implementation's (32-bit FNV-1a).
    local utf script loc
    utf8_locale
    bin_tool tool 'echo "$@"'
    text script <<'EOS'
path=($HOME/bin $path); mk() { V=1 }
zache run -- tool "a b"; zache run -- tool A; zache run -- tool é
zache run -- tool ${(l:96::x:):-}; zache call -v V -- mk A
zache run -- tool $'a\0b'
print -r -- $_zache_part/run/*(N:t); print -r -- $_zache_part/call/*(N:t)
EOS
    for loc in C "$utf"; do
        run store_run "$script" LC_ALL=$loc
        assert_output "+34a0437a +3f0aa041 +989b7f4c +b78ff672 +e6901ec5
+248dad3e"
    done
}

@test "a published record reads back whole, with a NUL, mode 600, nothing left in tmp/" {
    local script
    text script <<'EOS'
_zache_store_publish run k "$(rec $'a\0b\n')"$'\n'; print -r -- $?
_zache_rec_read run k; print -r -- $? "[$_zache_rec_buf[1,35]]" ${#${_zache_rec_buf:$_zache_rec_body_at}}
zmodload -F zsh/stat b:zstat
print -r -- $(zstat -L +mode -o -- $_zache_part/run/k) $(zstat -L +mode -o -- $_zache_part/run)
print -r -- tmp: $_zache_part/tmp/*(N)
EOS
    run store_run "$record
$script"
    assert_output "0
0 [r 0000000006 0000000000 0000000004 ] 4
0100600 040700
tmp:"
}

@test "a record not valid is 2: empty, cut, too long, no header, a short, a missing or a bad length" {
    local script
    text script <<'EOS'
mkdir -p $_zache_part/run
for data in "" "$(rec abcd 5)" "$(rec abcd 3)" "no header" \
    $'r 6 0 4 scalar\nabcd' $'r 0000000006 0000000000 scalar\nabcd' \
    $'r 0000000006 00000000x0 0000000004 scalar\nabcd' \
    $'r 0000000006 9999999999 0000000004 scalar\nabcd' $'r 0000000006 0000'; do
    print -rn -- $data > $_zache_part/run/k
    _zache_rec_read run k; print -rn -- "$? "
done
print
EOS
    run store_run "$record
$script"
    assert_output '2 2 2 2 2 2 2 2 2 '
}

@test "bytes past the length after 64 KiB of header and body are not valid" {
    # One byte after exactly 64 KiB, the first read.
    local script='
        local LC_ALL=C n=$(( 65536 - 42 ))
        mkdir -p $_zache_part/run
        { printf "r 0000000006 0000000000 %010d scalar\n" $n; print -rn -- ${(l:$n::x:)}; print -rn x } > $_zache_part/run/k
        _zache_rec_read run k; print -r -- $?'
    run store_run "$script"
    assert_output 2
}

@test "an absent record is 1, silently" {
    local script='_zache_rec_read run none; print -r -- $?'
    run store_run "$script"
    assert_output 1
}

@test "a state line, words and a body longer than one read are read whole, each by its length" {
    local script
    text script <<'EOS'
local LC_ALL=C _zache_rec_state big=${(l:100000::x:)} state=${(l:70000::h:)} words=${(l:70000::w:)}
_zache_rec_write run k r $state $words $big
_zache_rec_read run k; print -r -- $? ${#_zache_rec_state} $_zache_rec_body_at ${#${_zache_rec_buf:$_zache_rec_body_at}}
EOS
    run store_run "$script"
    assert_output '0 70000 140036 100000'
}

@test "a completion's first line, state line and words of any length are read whole" {
    # Its reader takes 1 KiB first; the edges of that and of the next read.
    local script
    text script <<'EOS'
local LC_ALL=C _zache_rec_state a b c first
for a b c in 0 5 5  0 900 5  0 960 80  960 5 5  1003 5 5  1004 5 5  1005 5 5  1006 5 5 \
    1015 5 5  70000 5 5  0 70000 5  0 5 70000  990 9000 9000; do
    first="#compdef t${(l:a:: :)}"
    _zache_rec_write comp _t c ${(l:b::s:)} ${(l:c::w:)} $'body\n' $first
    _zache_rec_read comp _t
    print -rn -- "$? $(( ${#_zache_rec_state} == b && ${#_zache_rec_buf} >= _zache_rec_body_at - 1 )) "
done
print
EOS
    run store_run "$script"
    assert_output '0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 0 1 '
}

@test "publishing replaces a record the user made read-only" {
    run store_run "$record"'
        _zache_store_publish run k "$(rec old)"
        chmod 400 $_zache_part/run/k
        _zache_store_publish run k "$(rec new)"; print -r -- $?
        _zache_rec_read run k; print -r -- ${_zache_rec_buf:$_zache_rec_body_at}'
    assert_output "0
new"
}

@test "a tmp/ name another writer holds is skipped" {
    run store_run "$record"'
        zmodload -F zsh/system p:sysparams
        mkdir -p $_zache_part/tmp
        print -n taken > $_zache_part/tmp/$_zache_tmp_host.$sysparams[pid].1
        _zache_store_publish run k "$(rec v)"; print -r -- $?
        print -r -- $(< $_zache_part/tmp/$_zache_tmp_host.$sysparams[pid].1)
        files=($_zache_part/tmp/*(N)); print -r -- $#files'
    assert_output "0
taken
1"
}

@test "a tmp/ name whose .zwc exists, a dangling link too, is passed over: zcompile would write over it" {
    run store_run '
        cd $_zache_part
        print -n mine > t.1.zwc; ln -s none t.2.zwc; ln -s none t.3
        _zache_file_new t.; print -r -- $? $_zache_made $(<t.1.zwc) t.*(N)'
    assert_output '0 t.4 mine t.1.zwc t.2.zwc t.3 t.4'
}

@test "a shell's first publish removes tmp/ files of this host whose writer is gone, once, whatever their age; a live writer's, another host's and other names stay" {
    # The gone writer's pid is above every system's pid_max.
    run store_run "$record"'
        mkdir -p $_zache_part/tmp; t=$_zache_part/tmp
        d=2147483646
        sleep 30 & l=$!
        : > $t/$_zache_tmp_host.$d.1
        mkdir $t/$_zache_tmp_host.$d.1.d; : > $t/$_zache_tmp_host.$d.1.d/k
        : > $t/$_zache_tmp_host.$l.1; touch -t 202001010000 $t/$_zache_tmp_host.$l.1
        : > $t/other-host.$d.1
        : > $t/old; touch -t 202001010000 $t/old
        _zache_store_publish run k "$(rec v)"
        : > $t/$_zache_tmp_host.$d.2
        _zache_store_publish run k "$(rec v)"
        for f in $_zache_tmp_host.$d.1{,.d} $_zache_tmp_host.$l.1 other-host.$d.1 old $_zache_tmp_host.$d.2; do
            [[ -e $t/$f ]] && print -n 1 || print -n 0
        done; print
        kill $l'
    assert_output '001111'
}

@test "a partition removed under the shell fails the publish, which tells the store line once" {
    run store_run "$record"'
        command rm -r $_zache_part
        _zache_store_publish run k "$(rec v)"; print -r -- $?
        _zache_store_publish run k "$(rec v)"; print -r -- $?'
    assert_store_line --index 0
    assert_line --index 1 1
    assert_line --index 2 1
    assert_equal "${#lines[@]}" 3
}

@test "a partition removed under a shell is made again by the next start" {
    run store_run "$record"'
        command rm -r $_zache_part
        _zache_store_publish run k "$(rec v)" 2>/dev/null; print -r -- $?'
    assert_output 1
    run store_run 'mk() { V=$W }; W=v; zache call -v V k -- mk; print -r -- $?
        W=x; unset V; zache call -v V k -- mk; print -r -- $V'
    assert_output "0
v"
}

@test "publishing loads only zsh/files' z-builtins, so rm, mv, ln and mkdir stay" {
    run store_run "$record"'
        before=$(whence -w rm mv ln mkdir chmod)
        _zache_store_publish run k "$(rec v)"
        after=$(whence -w rm mv ln mkdir chmod)
        [[ $before == $after ]] || print -r -- "before: $before" "after: $after"'
    assert_success
    assert_output ''
}

@test "twenty shells publishing at once, five killed mid-write, leave a valid record a reader always sees whole" {
    # Every read falls among fifteen writers' publishes. Five die by SIGXFSZ in
    # the middle of a write, as a kill would land.
    local i st home=$BATS_TEST_TMPDIR/home
    zsh_run "$load_store
        $record"'
        _zache_store_publish run k "$(rec seed)"'
    # env -i execs zsh, so `wait` gets the writers' own pids.
    local -a cut=() writers=()
    for i in {1..20}; do
        if (( i <= 5 )); then
            env -i HOME="$home" PATH=/usr/bin:/bin ZACHE_ROOT="$ZACHE_ROOT" \
                "$ZSH_TEST_BIN" -f -c "$load_store
                $record"'
                # As a kill in the write: without what spares the shell.
                functions[_zache_file_new]=${functions[_zache_file_new]/trap * XFSZ/:}
                ulimit -f 1
                _zache_store_publish run k "$(rec ${(l:'$((3000 + i))'::x:)})"' &
            cut+=($!)
        else
            env -i HOME="$home" PATH=/usr/bin:/bin ZACHE_ROOT="$ZACHE_ROOT" \
                "$ZSH_TEST_BIN" -f -c "$load_store
                $record"'
                local r="$(rec ${(l:'$((i * 300))'::'$((i % 10))':)})"
                _zache_store_publish run k "$r"; : >> $HOME/published
                until [[ -e $HOME/stop ]] || (( SECONDS >= '"$BATS_TEST_TIMEOUT"' )); do
                    _zache_store_publish run k "$r"
                done' &
            writers+=($!)
        fi
    done
    # bash would report a cut writer's end on this stderr.
    zsh_run 'exec >$HOME/reader 2>&1
        '"$load_store"'
        zmodload zsh/zselect
        repeat 1000 { [[ -e $HOME/published ]] && break; zselect -t 1 }
        [[ -e $HOME/published ]] || print -r -- "no writer published"
        repeat 2000 { _zache_rec_read run k || print -r -- "read $?" }
        print -r -- "reader done"' || :
    : > "$home/stop"
    # A bare `wait` would also wait for Bats' watchdog.
    for i in "${cut[@]}"; do
        st=0
        wait "$i" || st=$?
        printf '%s\n' "$st"
    done > "$BATS_TEST_TMPDIR/cut"
    wait "${writers[@]}"
    run cat "$home/reader"
    assert_output 'reader done'
    # 128 + SIGXFSZ, 25 on Linux and macOS.
    run cat "$BATS_TEST_TMPDIR/cut"
    assert_output "153
153
153
153
153"
    run store_run "$record"'
        _zache_rec_read run k; print -r -- $?
        local -a left=($_zache_part/tmp/*(N)); (( $#left <= 5 )) && print -r -- at most 5
        _zache_store_publish run k "$(rec v)"
        left=($_zache_part/tmp/*(N)); print -r -- $#left'
    assert_output '0
at most 5
0'
}

@test "a store directory raced between its look and its mkdir: a directory taken, a file refused" {
    # Owns the whole text of the store line.
    #
    # A DEBUG trap stands for the other shell: before the statement that runs
    # `zf_mkdir`, it makes a directory or a file there.
    mkdir -p "$BATS_TEST_TMPDIR/home/mine"
    bin_tool p 'echo x=1'
    local d kind part src
    for kind in dir file; do
        for d in run_src tmp run comp; do
            rm -rf -- "$BATS_TEST_TMPDIR/home/mine/"*
            printf x > "$BATS_TEST_TMPDIR/home/mine/old"
            touch -t 202001010000 "$BATS_TEST_TMPDIR/home/mine/old"
            rm -rf -- "$BATS_TEST_TMPDIR/home/.cache/zache"
            part="$(zsh_run "$load_plugin; print -r -- \$_zache_part")"
            rm -rf -- "${part:?}/$d"
            src=
            [[ $d == run_src ]] && src=--source
            run zsh_run "path=(\$HOME/bin \$path)
                nl=\$'\\n'
                trap '[[ \${ZSH_DEBUG_CMD%%\$nl*} == *\"zf_mkdir -m\"* && ! -e \$P/\$D && ! -L \$P/\$D ]] &&
                    if [[ \$KIND == dir ]]; then mkdir -m 700 \$P/\$D; else print x > \$P/\$D; fi' DEBUG
                $load_plugin
                print -r -- \"on [\${_zache_part:+1}]\"
                zache run $src k -- p; print -r -- \"run \$?\"
                trap - DEBUG
                print -r -- \"mine: \$(cd \$HOME/mine && print -r -- *(N))\"" P="$part" D="$d" KIND="$kind" </dev/null
            if [[ $kind == dir ]]; then
                assert_output "on [1]
run 0
mine: old"
            elif [[ $d == comp ]]; then
                assert_output "on [1]
run 0
mine: old"
            else
                assert_output "on [1]
zache: store write failed: $part/$d; check space and permissions, remove anything in its way, or set zstyle ':zache:' dir
run 0
mine: old"
            fi
        done
    done
}

@test "a store and an -o file in a path holding CJK characters are written and read" {
    local utf
    utf8_locale
    mkdir -p "$BATS_TEST_TMPDIR/home/語/o"
    chmod 700 "$BATS_TEST_TMPDIR/home/語"
    styles="zstyle ':zache:' dir \$HOME/語/z" run zsh_run "$load_plugin
        zache run k -- echo hi; zache run k -- echo hi; print -r -- run \$? \$REPLY
        zache run --source s -- echo x=1; print -r -- source \$?; source \$REPLY; print -r -- x=\$x
        zache run -o \$HOME/語/o/輸出 -- echo o; print -r -- o \$? \$(<\$HOME/語/o/輸出)
        print -r -- left \$(ls -A \$HOME/語/o | wc -l)" LANG=$utf </dev/null
    assert_output "run 0 hi
source 0
x=1
o 0 o
left 1"
}

@test "a write into a partition that takes no new directory names the directory, not a later one" {
    skip_root 'root writes into a mode 500 directory'
    run zsh_run "$load_plugin
        chmod 500 \$_zache_part
        zache run k -- echo hi; print -r -- run \$? \$REPLY
        chmod 700 \$_zache_part" </dev/null
    assert_output --regexp "^zache: store write failed: .*/${zache_format}-[^/]*/run; "
    assert_line --index 1 "run 0 hi"
}

@test "a write cut short replaces nothing and is not called stored, for call, run and completion" {
    # A file-size limit stands for a full disk: with SIGXFSZ ignored, print and
    # the close both return 0 with the file short.
    bin_tool big 'head -c "$1" /dev/zero | tr "\0" x'
    bin_tool bigc 'printf "#compdef t\n"; head -c "$1" /dev/zero | tr "\0" x'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$ZACHE_ROOT/zache.plugin.zsh
        mk() { V=\$W }; export W=old
        zache call -v V -V W k -- mk; zache run kr -- big 10; zache completion _t -- bigc 10
        trap '' XFSZ; ulimit -f 1
        W=\${(l:6000::x:)}; zache call -v V -V W k -- mk; print -r -- call \$? \$#V
        zache run kr -- big 6000; print -r -- run \$? \$#REPLY
        zache completion _t -- bigc 6000; print -r -- completion \$?
        ulimit -f unlimited
        local _zache_rec_buf _zache_rec_type _zache_rec_body _zache_rec_body_at _zache_rec_state
        local _zache_rec_script
        _zache_rec_read call k; print -r -- kept \$? \${(M)\${(f)_zache_rec_script}:#*V=*}
        _zache_rec_read run kr; print -r -- record \$? \${#\${_zache_rec_buf:\$_zache_rec_body_at}}
        _zache_rec_read comp _t; print -r -- comp \$? \$_zache_rec_buf[25,34]
        print -r -- tmp \${#\${(f)\"\$(print -rl -- \$_zache_part/tmp/*(N))\"}}" </dev/null
    assert_store_line --index 0
    assert_line --index 1 'call 0 6000'
    assert_line --index 2 'run 0 6000'
    assert_line --index 3 'zache: completion: _t: not written'
    assert_line --index 4 'completion 2'
    assert_line --index 5 "kept 0     V=\$'old'"
    assert_line --index 6 'record 0 10'
    assert_line --index 7 'comp 0 0000000011'
    assert_line --index 8 'tmp 0'
    assert_equal "${#lines[@]}" 9
}

@test "each path once a shell: run_src/ and tmp/ made files, alternating run and run --path tell two lines in all" {
    bin_tool p 'echo "$@"'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$ZACHE_ROOT/zache.plugin.zsh
        print -n > \$_zache_part/tmp; print -n > \$_zache_part/run_src
        for i in 1 2 3; do
            zache run kr -- p a; print -r -- run \$?
            zache run --path kp -- p a; print -r -- path \$? \$(<\$REPLY)
        done
        zache status | grep -c '^zache: store'" </dev/null
    assert_line --index 0 --regexp "^zache: store .*/tmp; "
    assert_line --index 1 'run 0'
    assert_line --index 2 --regexp "^zache: store .*/run_src; "
    assert_equal "$(printf '%s\n' "${lines[@]:3}")" "path 0 a
run 0
path 0 a
run 0
path 0 a
2"
}

@test "the store line is told once a path; a cut record says nothing" {
    bin_tool tool 'echo "$@"'
    run zsh_run 'path=($HOME/bin $path)
        . $ZACHE_ROOT/zache.plugin.zsh
        zache run k -- tool
        print -rn -- "$(head -c 30 $_zache_part/run/k)" > $_zache_part/run/k
        zache run k -- tool; zache run k -- tool
        print -rn -- "$(head -c 30 $_zache_part/run/k)" > $_zache_part/run/k
        zache run k -- tool
        print x > $_zache_part/run_src
        zache run --path kq -- printf z; print -r -- $? $(<$REPLY)
        zache run --path kq -- printf z; print -r -- $? $(<$REPLY)' </dev/null 2>&1
    assert_line --index 0 --regexp "^zache: store .*/run_src; "
    assert_line --index 1 '0 z'
    assert_line --index 2 '0 z'
    assert_equal "${#lines[@]}" 3
}

@test "write features that cannot load are told by their own line, once a shell, which status repeats; run still delivers" {
    # Owns the whole text of the write features' line. The module_path is set
    # after the load, as the features load at the first write.
    ! built_in zsh/files b:zf_rm || skip 'zsh/files is built into this zsh'
    bin_tool tool 'echo "$@"'
    run zsh_run 'path=($HOME/bin $path)
        . $ZACHE_ROOT/zache.plugin.zsh; zache run k0 -- tool' </dev/null
    assert_success
    run zsh_run 'path=($HOME/bin $path)
        . $ZACHE_ROOT/zache.plugin.zsh
        module_path=($HOME/none)
        zache run --path kq -- tool a; print -r -- $? $(<$REPLY)
        zache run k -- tool b; print -r -- $REPLY $?
        zache status | grep "^zache: cannot load"
        f=($_zache_part/run_src/*(N) $_zache_part/run/*(N:t)); print -r -- kept $f' </dev/null 2>&1
    assert_output "zache: cannot load zf_chmod, zf_mkdir, zf_mv, zf_rm (zsh/files) or sysparams (zsh/system), which writing to the store needs; nothing is stored
0 a
b 0
zache: cannot load zf_chmod, zf_mkdir, zf_mv, zf_rm (zsh/files) or sysparams (zsh/system), which writing to the store needs; nothing is stored
kept k0"
}

@test "a zsh without zsh/parameter keeps a record silently" {
    ! built_in zsh/parameter p:builtins || skip 'zsh/parameter is built into this zsh'
    run zsh_run 'd=$HOME/modules; mkdir -p $d; cp -R $module_path[1]/zsh $d/; rm $d/zsh/parameter.*
        module_path=($d); . $ZACHE_ROOT/zache.plugin.zsh
        zache run k -- echo a; print -r -- $? $REPLY $_zache_part/run/*(:t)'
    assert_output '0 a k'
}

@test "zsh/files that cannot load: a missing comp/ and run/ are not made, with no zsh error; the write tells the write features' line" {
    ! built_in zsh/files b:zf_rm || skip 'zsh/files is built into this zsh'
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh; print -r -- $_zache_part' </dev/null
    assert_success
    rmdir "$output/comp"
    run zsh_run 'zmodload zsh/stat zsh/system; module_path=($HOME/none)
        . $ZACHE_ROOT/zache.plugin.zsh; print -r -- load $?
        zache run k -- echo x; print -r -- $? $REPLY
        print -r -- left: $_zache_part/*(N:t)' </dev/null 2>&1
    assert_line --index 0 'load 0'
    assert_line --index 1 --partial 'zache: cannot load zf_chmod, zf_mkdir, zf_mv, zf_rm (zsh/files) or sysparams (zsh/system)'
    assert_line --index 2 '0 x'
    assert_line --index 3 --regexp '^left: '
    refute_line --partial 'comp'
    refute_line --partial 'run'
    assert_equal "${#lines[@]}" 4
}

@test "a cut record after a write failure is a silent miss" {
    bin_tool tool 'echo "$@"'
    run zsh_run 'path=($HOME/bin $path)
        . $ZACHE_ROOT/zache.plugin.zsh
        zache run k -- tool
        print x > $_zache_part/run_src
        zache run --path kq -- printf z; print -r -- $?
        print -rn -- "$(head -c 30 $_zache_part/run/k)" > $_zache_part/run/k
        zache run k -- tool; print -r -- $?' </dev/null 2>&1
    assert_line --index 0 --regexp "^zache: store .*/run_src; "
    assert_line --index 1 0
    assert_line --index 2 0
    assert_equal "${#lines[@]}" 3
}

@test "a call meeting a cut record and a refused tmp/ tells tmp/, once a shell" {
    skip_root 'root writes a directory of mode 500'
    bin_tool tool 'echo "$@"'
    run zsh_run 'path=($HOME/bin $path)
        . $ZACHE_ROOT/zache.plugin.zsh
        zache run --source k1 -- tool >/dev/null
        print -rn -- "$(head -c 30 $_zache_part/run/k1)" > $_zache_part/run/k1
        chmod 500 $_zache_part/tmp
        zache run --source k1 -- tool x=1; print -r -- source $? $(<$REPLY)
        zache run --source k3 -- tool y=2; print -r -- again $? $(<$REPLY)
        chmod 700 $_zache_part/tmp' </dev/null 2>&1
    assert_line --index 0 --regexp "^_zache_file_make:[0-9]+: [Pp]ermission denied: .*/tmp/[^/]*$"
    assert_line --index 1 --regexp "^zache: store .*/tmp; "
    assert_line --index 2 'source 0 x=1'
    assert_line --index 3 'again 0 y=2'
    assert_equal "${#lines[@]}" 4
}

@test "a call's function running a zache that tells its store line: the inner problem and the call's own each told once" {
    skip_root 'root writes a directory of mode 500'
    bin_tool p 'echo "$@"'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$ZACHE_ROOT/zache.plugin.zsh
        mkdir -p \$_zache_part/run/kr \$_zache_part/call; chmod 500 \$_zache_part/call
        mk() { zache run kr -- p a; V=v }
        zache call -v V kc -- mk; print -r -- call \$? \$V
        chmod 700 \$_zache_part/call" </dev/null
    assert_line --index 0 --regexp "^zache: store .*; "
    assert_line --index 1 --regexp "^mv: .*"
    assert_line --index 2 --regexp "^zache: store .*/call; "
    assert_line --index 3 'call 0 v'
    assert_equal "${#lines[@]}" 4
}

@test "a directory where a record or a completion goes takes no publish: the store line, nothing moved in, explain and status name it, clean removes it" {
    # mv moves a file into a directory target.
    bin_tool p 'echo "$@"'
    bin_tool t 'echo "#compdef t"'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$ZACHE_ROOT/zache.plugin.zsh
        mkdir -p \$_zache_part/run/kr \$_zache_part/call/k \$_zache_part/comp/_t
        mk() { V=v }
        zache run kr -- p a; print -r -- run \$? \$REPLY
        zache run kr -- p a; print -r -- again \$?
        zache call -v V k -- mk; print -r -- call \$? \$V
        zache completion _t -- t; print -r -- completion \$?
        n=(\$_zache_part/{run/kr,call/k,comp/_t}/*(DN)); print -r -- inside \$#n
        zache explain run kr; zache explain call k; zache explain completion _t
        zache status | grep 'not a file' | sed 's/  [0-9-]* [0-9:]*\$//'
        zache clean run kr >/dev/null; zache clean call k >/dev/null; zache clean completion _t >/dev/null
        zache run kr -- p a; zache completion _t -- t
        print -r -- after \$? \$_zache_part/run/kr(N.:t) \$_zache_part/comp/_t(N.:t)" </dev/null
    assert_line --index 0 --regexp "^zache: store .*/run/kr; "
    assert_line --index 1 'run 0 a'
    assert_line --index 2 'again 0'
    assert_line --index 3 --regexp "^zache: store .*/call/k; "
    assert_line --index 4 'call 0 v'
    assert_line --index 5 --regexp "^zache: store .*/comp/_t; "
    assert_line --index 6 'zache: completion: _t: not written'
    assert_line --index 7 'completion 2'
    assert_line --index 8 'inside 0'
    assert_line --index 9 'run kr: not a file (zache clean removes it)'
    assert_line --index 10 'call k: not a file (zache clean removes it)'
    assert_line --index 11 'completion _t: not a file (zache clean removes it)'
    assert_line --index 12 '  kr  not a file (zache clean removes it)'
    assert_line --index 13 '  k  not a file (zache clean removes it)'
    assert_line --index 14 '  _t  not a file (zache clean removes it)'
    assert_line --index 15 'after 0 kr _t'
    assert_equal "${#lines[@]}" 16
}

@test "a .zwc zcompile cannot write is a failed write for run --source: the store line, no record, delivered by a file outside the store" {
    # The output fits the limit and its .zwc does not. The lines differ, as
    # zcompile stores a repeated string once.
    bin_tool bigs 'i=0; while [ $i -lt 400 ]; do echo "typeset -g V$i=$i; f$i() { print $i }"; i=$((i+1)); done'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$ZACHE_ROOT/zache.plugin.zsh
        ( ulimit -f 90; zache run --source ks -- bigs; print -r -- source \$? \$REPLY
          source \$REPLY; print -r -- \$#V399 ) 2>&1
        print -r -- record \${#\${(M)\$(print -l \$_zache_part/run/*(N)):#*/ks}}
        kept=(\$_zache_part/run_src/*(N)); print -r -- run_src \$#kept
        print -r -- tmp \${#\${(f)\"\$(print -rl -- \$_zache_part/tmp/*(N))\"}}
        zache run --source ks -- bigs && source \$REPLY && print -r -- whole \$#V399" </dev/null
    assert_line --index 0 --regexp '^zache: store write failed: .*/tmp; '
    assert_line --index 1 --regexp '^source 0 .*/zache-off/run/'
    assert_line --index 2 3
    assert_line --index 3 'record 0'
    assert_line --index 4 'run_src 0'
    assert_line --index 5 'tmp 0'
    assert_line --index 6 'whole 3'
    assert_equal "${#lines[@]}" 7
}

@test "the format: the number, the partition's tree and every record kind's bytes, as this format writes them" {
    # The format's one fixture. A build must write the same bytes, with the
    # same meaning, as every build of its format number: a failure here means
    # raising `_zache_format`, not only editing this text.
    #
    # Replaced, as they differ by host or run: N numbers, N.N a time to the ns, @F:H:A:V the
    # identity, HOME, HEX a kept file's hash, L and Z sizes, INO an inode,
    # <SP> a trailing space.
    local hm=$BATS_TEST_TMPDIR/home
    mkdir -p "$hm/at"
    bin_tool fx 'echo out'
    bin_tool fl 'exit 4'
    bin_tool fc 'printf "#compdef fx\n_fx() { : }\n"'
    run store_run 'path=($HOME/bin $path)
        print -r -- format $_zache_format
        { typeset -x W="q r"; typeset -xu Y=ab; zache run --var W --var Y k -- fx; zache run --source ks -- fx
          zache run --path kp -- fx; zache run -- fx A; zache run --keep-failure kx -- fl
          zache completion _fx -- fc; zache completion --keep-failure _no -- fx
          zache completion --at $HOME/at/_fa -- fc; zache completion --keep-failure --at $HOME/at/_no -- fx
          mk() { export V=x; A=(a ""); typeset -gA M=(k v); typeset -gi 16 -Z 8 N=255
                 unset U; typeset -gF 3 F=2.5 }
          export V=old; zache call -v V -v A -v M -v N -v U -v F --var W --cmd fx kc -- mk "b c"
        } >/dev/null 2>&1
        cd $_zache_part; print -rl -- **/*(NMD)
        for f in run/k run/ks run/kp run/+*(N) run/kx call/kc comp/._no comp/.+*(N); do
            print -r -- "== $f"; cat -v $f; print
        done
        for f in comp/_fx comp/+*(N); do print -r -- "== $f"; sed -n 1,2p $f; done
        print -r -- "== HOME/at/_fa"; cat $HOME/at/_fa'
    run sed -E -e "s#(/private)?$hm#HOME#g" -e 's/ [0-9]+[.][0-9]{9}/ N.N/g' \
        -e 's/ [0-9]+ [0-9]+ [0-9]+ N[.]N/ N N N N.N/g' -e 's/ [0-9]+ [0-9]+ N[.]N/ N N N.N/g' \
        -e 's/@[0-9a-f]{8}/@HEX/g' -e 's/^(ks@HEX 4) [0-9]+$/\1 Z/' \
        -e 's#^(== )?(comp/[.]?)[+][+]s.*[+]s_#\1\2+PATH+s_#' \
        -e "s/^((# zache )?[rfpvxc]) [0-9]{10} [0-9]{10} ([0-9]{10}) @$zache_format:[^ :]+:[^ :]+:[^ 	:]+/\\1 L L \\3 @F:H:A:V/" \
        -e '/^f /s/ [0-9]{10} @/ L @/' \
        -e $'s/\t/<TAB>/g' -e 's/ $/<SP>/' <<<"$output"
    assert_output "format $zache_format
call/
call/kc
comp/
comp/+PATH+s_fa
comp/.+PATH+s_no
comp/._no
comp/_fx
dump/
run/
run/+15979b98
run/k
run/kp
run/ks
run/kx
run_src/
run_src/kp@HEX
run_src/ks@HEX
run_src/ks@HEX.zwc
tmp/
== run/k
r L L 0000000003 @F:H:A:V<TAB>\$'fx'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N<TAB>V W \$'=q r'<TAB>V Y \$'u=ab'--var W --var Y k -- fx
out
== run/ks
f L L L @F:H:A:V<TAB>\$'fx'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N--source ks -- fx
ks@HEX 4 Z
== run/kp
p L L 0000000013 @F:H:A:V<TAB>\$'fx'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N--path kp -- fx
kp@HEX 4
== run/+15979b98
r L L 0000000003 @F:H:A:V<TAB>\$'fx' \$'A'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N-- fx A
out
== run/kx
x L L 0000000001 @F:H:A:V<TAB>\$'fl'<TAB>c \$'fl' \$'HOME/bin/fl' N N N N.N--keep-failure kx -- fl
4
== call/kc
v L L 0000000533 @F:H:A:V<TAB>\$'mk' \$'b c'<TAB>v V A M N U F<TAB>F \$'mk' 104<TAB>V W \$'scalar-export' - \$'q r'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N-v V -v A -v M -v N -v U -v F --var W --cmd fx kc -- mk 'b c'
0000000104    'builtin' 'unset' '--' 'V'
    'builtin' 'typeset' '-g' '-x' 'V'
    V=\$'x'
    'builtin' 'unset' '--' 'A'
    A=(\$'a' \$'')
    'builtin' 'unset' '--' 'M'
    'builtin' 'typeset' '-g' '-A' 'M'
    M=(\$'k' \$'v')
    'builtin' 'unset' '--' 'N'
    'builtin' 'typeset' '-g' '-i16' '-Z8' 'N'
    N=\$'255'
    'builtin' 'unset' '--' 'U'
    'builtin' 'unset' '--' 'F'
    'builtin' 'typeset' '-g' '-F3' 'F'
    F=\$'2.5'
<TAB>export V=x<SP>
<TAB>A=(a \"\")<SP>
<TAB>typeset -gA M=(k v)<SP>
<TAB>typeset -gi 16 -Z 8 N=255<SP>
<TAB>unset U
<TAB>typeset -gF 3 F=2.5<SP>
== comp/._no
x L L 0000000001 @F:H:A:V<TAB>\$'fx'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N--keep-failure _no -- fx
0
== comp/.+PATH+s_no
x L L 0000000001 @F:H:A:V<TAB>\$'fx'<TAB>c \$'fx' \$'HOME/bin/fx' N N N N.N<TAB>a \$'HOME/at/_no' ---keep-failure --at HOME/at/_no -- fx
0
== comp/_fx
#compdef fx
# zache c L L 0000000012 @F:H:A:V<TAB>\$'fc'<TAB>c \$'fc' \$'HOME/bin/fc' N N N N.N_fx -- fc
== comp/+PATH+s_fa
#compdef fx
# zache c L L 0000000012 @F:H:A:V<TAB>\$'fc'<TAB>c \$'fc' \$'HOME/bin/fc' N N N N.N<TAB>a \$'HOME/at/_fa' N N N.N--at HOME/at/_fa -- fc
== HOME/at/_fa
#compdef fx
_fx() { : }"
}

@test "the format's fixture: a bundle's record, auto and manual, a line's file, its variable, a failing line and a tool not found in it" {
    # Part of the fixture above, apart as a record waits for the second its
    # files were changed in to end: past before the first load, or that second's
    # last moment would choose whether it keeps a line, and the inputs' order.
    local hm=$BATS_TEST_TMPDIR/home
    mkdir -p "$hm"
    bin_tool fc 'printf "#compdef fx\n"'
    bin_tool fl 'exit 4'
    : > "$hm/conf"
    printf 'completion %s\n' '--file ~/conf --var W _fa -- fc "a b"' '--keep-failure _fb -- fl' '_fc -- none' > "$hm/b.zache"
    sleep 1.1
    # shellcheck disable=SC2016
    run store_run 'path=($HOME/bin $path); export W="q r"
        for m in "" --manual; do
            zache bundle $m $HOME/b.zache; command sleep 1.1; zache bundle $m $HOME/b.zache
            print -r -- "== ${m:-auto}"; cat $_zache_part/bundle/+* | tr "\\000" "|"; print
        done 2>/dev/null'
    run sed -E -e "s#(/private)?$hm#HOME#g" -e 's/ [0-9]+ [0-9]+ [0-9]+ [0-9]+[.][0-9]{9}/ N N N N.N/g' \
        -e 's/[0-9]{9,}[.][0-9]{9}/T/g' -e 's/ (auto|manual) [0-9]+ [0-9]+ T/ \1 INO SIZE T/' \
        -e "s/@$zache_format:[^ :]+:[^ :]+:[^ :|am	]+/@F:H:A:V/" -e 's/^b [0-9]{10} [0-9]{10} [0-9]{10}/b L L L/' -e $'s/\t/<TAB>/g' <<<"$output"
    assert_output "== auto
b L L L auto INO SIZE T T HOME||2|c
none
c
fc
f
HOME/conf
V
W|@F:H:A:V<TAB><TAB>c \$'none' -<TAB>c \$'fc' \$'HOME/bin/fc' N N N N.N<TAB>f \$'HOME/conf' N N N N.N<TAB>V W \$'=q r'auto HOME/b.zache
_fa|T|3
1
1
1
1|'--file' 'HOME/conf' '--var' 'W' '_fa' '--' 'fc' 'a b'
'--keep-failure' '_fb' '--' 'fl'
'_fc' '--' 'none'
== --manual
b L L L manual INO SIZE T T HOME -: -:|T|2|c
none|@F:H:A:V<TAB><TAB>c \$'none' -manual HOME/b.zache
_fa|T|3
1|'--file' 'HOME/conf' '--var' 'W' '_fa' '--' 'fc' 'a b'
'--keep-failure' '_fb' '--' 'fl'
'_fc' '--' 'none'"
}

@test "the format's fixture, zsh 5.9: a declaration with no value is declared again in a frame of its own" {
    # Part of the fixture above, apart as 5.8.1 cannot write it.
    run store_run 'setopt typeset_to_unset 2>/dev/null || { print -r -- no option; exit }
        mk() { typeset -gi 16 -Z 6 I; typeset -gL 5 S; typeset -ga Y; typeset -gA H
               typeset -gu U; typeset -gxr R }
        zache call -v I -v S -v Y -v H -v U -v R kd -- mk >/dev/null 2>&1
        local _zache_rec_code _zache_rec_script
        _zache_rec_read call kd; print -rn -- $_zache_rec_script'
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    local own='() { emulate -LR ''zsh -o no_multibyte -o typeset_to_unset -o no_aliases; typeset -g'
    assert_output "    'builtin' 'unset' '--' 'I'
    $own -i16 -Z6 I }
    'builtin' 'unset' '--' 'S'
    $own -L5 S }
    'builtin' 'unset' '--' 'Y'
    $own -a Y }
    'builtin' 'unset' '--' 'H'
    $own -A H }
    'builtin' 'unset' '--' 'U'
    $own -u U }
    'builtin' 'unset' '--' 'R'
    $own -x -r R }"
}

@test "a store of another format is never read; status lists the partition for removal by hand" {
    run store_run 'mk() { print run >> $HOME/runs; typeset -g V=$X }
        export X=abc; zache call -v V --var X k -- mk
        o=${_zache_part:h}/9-${${_zache_part:t}#$_zache_format-}
        cp -Rp $_zache_part $o
        sed -i.bak -e "s/@$_zache_format:/@9:/" $o/call/k
        rm -f $o/call/k.bak $_zache_part/call/k
        grep -c "@9:" $o/call/k
        unset V; zache call -v V --var X k -- mk
        print -r -- "$V $(wc -l < $HOME/runs)"
        zache status | sed -n "/^other formats/,\$p" | sed -E "s/^  9-.*/  9-PART/"'
    assert_output --regexp "^1
abc +2
other formats \\(remove by hand\\): 1
  9-PART$"
}

@test "a call record's code is taken by its length from the end, after the script" {
    local script="$put_record_fn"'
        local _zache_rec_code _zache_rec_script
        mkdir -p $_zache_part/call
        w() {
            local LC_ALL=C b=$(printf "$1"; print -n .)
            b=${b%.}
            rec_of v 1 c "$b" > $_zache_part/call/kc
            _zache_rec_code=none _zache_rec_script=; _zache_rec_read call kc
            print -r -- "$? [$_zache_rec_code] [$_zache_rec_script]"
        }
        w "0000000005X=1\n:\na\nb\tc"
        w "0000000000X=1"
        w "00000000x5X=1a\nb\tc"
        w "0000000099X=1a\nb\tc"
        w "0000000009X=1a\nb\tc"
        w "X=1"'
    run store_run "$script"
    assert_output "0 [a
b	c] [X=1
:
]
0 [] [X=1]
2 [none] []
2 [none] []
2 [none] []
2 [none] []"
}

@test "a read gives the state line of a run, call or failure record or a completion file; a type its directory does not hold is not valid" {
    run store_run "$put_record_fn"'
        local _zache_rec_state _zache_rec_script
        mkdir -p $_zache_part/run $_zache_part/call $_zache_part/comp
        rec_of z "1 b" w "" > $_zache_part/run/kz
        rec_of v "1 b" w 0000000000X=1 > $_zache_part/run/kv
        rec_of r "1 b" w "" > $_zache_part/call/kr
        rec_of r "1 b" w "" > $_zache_part/comp/._r
        rec_of x "1 d" w 3 > $_zache_part/run/kx
        rec_of r "1 a" w xy > $_zache_part/run/kr
        rec_of v "1 c" w 0000000000X=1 > $_zache_part/call/kc
        rec_of x "1 e" w 0 > $_zache_part/comp/._x
        { print -r -- "#compdef t"; print -rn -- "# zache "; rec_of c "1 t" w "" } > $_zache_part/comp/_t
        _zache_rec_read run kr; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read run kz; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read run kr; _zache_rec_read run kv; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read call kr; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read comp ._r; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read run kr; _zache_rec_read run none; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read comp _t; print -r -- $? "[$_zache_rec_state]"
        _zache_rec_read call kc; print -r -- $? "[$_zache_rec_state]" $_zache_rec_script
        _zache_rec_read run kx; print -r -- $? "[$_zache_rec_state]" $_zache_rec_body
        _zache_rec_read comp ._x; print -r -- $? "[$_zache_rec_state]" $_zache_rec_body' 2>&1
    assert_output "0 [1 a]
2 []
2 []
2 []
2 []
1 []
0 [1 t]
0 [1 c] X=1
0 [1 d] 3
0 [1 e] 0"
}

@test "a record or completion that cannot be opened is absent: the shell's own line at a hit, the tools say unreadable alone, a hit runs and replaces it" {
    # A hit does not test `-r`, for speed, so the shell itself reports the
    # file.
    skip_root "root opens a file of mode 000"
    bin_tool p 'echo run >> "$HOME/runs"' 'echo "$@"'
    bin_tool t 'echo run >> "$HOME/runs"' 'echo "#compdef t"'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$ZACHE_ROOT/zache.plugin.zsh
        zache run k -- p a; zache completion _t -- t
        chmod 000 \$_zache_part/run/k \$_zache_part/comp/_t
        zache explain run k; zache explain completion _t
        zache status 2>&1 | grep -E '^  (k|_t) |denied' | sed 's/  [0-9-]* [0-9:]*\$//'
        zache run k -- p a; print -r -- run \$? \$REPLY
        zache completion _t -- t; print -r -- completion \$?
        print -r -- runs \$(wc -l < \$HOME/runs) \$_zache_part/{run/k,comp/_t}(N.r:t)" </dev/null
    local denied='^_zache_rec_read:[0-9]+: [Pp]ermission denied: /'
    assert_line --index 0 --partial 'run k: unreadable'
    assert_line --index 1 --partial 'completion _t: unreadable'
    assert_line --index 2 '  k  unreadable'
    assert_line --index 3 '  _t  unreadable'
    assert_line --index 5 'run 0 a'
    assert_line --index 7 'completion 0'
    assert_line --index 8 'runs 4 k _t'
    assert_equal "${#lines[@]}" 9
    local n
    for n in 4 6; do
        [[ ${lines[n]} =~ $denied ]] || fail "line $n: ${lines[n]}"
    done
}

@test "making the store's directory adds only zf_mkdir, so no command is hidden" {
    # The whole of zsh/files would turn rm, mv and mkdir into builtins.
    run zsh_run "before=\$(whence -w rm mv ln mkdir chmod)
        $load_plugin
        after=\$(whence -w rm mv ln mkdir chmod)
        [[ \$before == \$after ]] || print -r -- \"before: \$before\" \"after: \$after\"
        whence -w zf_mkdir; print -r -- \${_zache_part:+on}"
    assert_output "zf_mkdir: builtin
on"
}
