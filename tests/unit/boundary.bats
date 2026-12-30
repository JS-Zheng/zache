#!/usr/bin/env bats
#
# What of the caller's shell may reach zache, and what of zache's may reach the
# caller or a producer. Every command must give a clean shell's result under
# each hostile caller, or 3 with nothing changed.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    bin_tool p 'printf "%s|" "$@"'
    bin_tool t 'printf "#compdef t\n# match=%s mbegin=%s line=%s\n" "$match" "$mbegin" "$line"'
    bin_tool q 'printf "%s %s %s" "$match" "$mbegin" "$line"'
}

# Every command a config calls, each result printed. In quoted, option-proof
# forms, so a hostile setup changes nothing of its own.
workload='mk() { a=(1 "2 3"); m=(k "v w") }
mf() { typeset -gE3 e=1234.5 }
w() {
    local -a a ; local -A m
    local wh o st e
    local -a ks
    zache which -v wh sh; print -r -- "which $? $wh"
    zache run -v o kr -- p "a b" c; print -r -- "run $? $o"
    zache run -v o kr -- p "a b" c; print -r -- "run again $? $o"
    zache completion _t -- t; print -r -- "completion $?"
    zache completion _t -- t; print -r -- "completion again $?"
    # For force_float: a read sized by arithmetic, the precision of a float, a
    # hash.
    zache completion _l -- t ${(l:1100::a:)${:-}}; zache completion _l -- t ${(l:1100::a:)${:-}}
    print -r -- "long header $?"
    zache call -v e kf -- mf; e=; zache call -v e kf -- mf; print -r -- "float $? ${(t)e} $e"
    zache run -v o -- p Implicit; print -r -- "implicit $? $o"
    zache clean run +2ac4dfae >/dev/null; print -r -- "implicit cleaned $?"
    zache call -v a -v m --cmd sh -f "$HOME/bin/p" kc -- mk "a b"; print -r -- "call $?"
    unset a m; zache call -v a -v m --cmd sh -f "$HOME/bin/p" kc -- mk "a b"
    print -r -- "call again $? ${(j:,:)a} ${(j: :)${(@kv)m}}"
    st=$(\command head -1 "${_zache_part-}/run/kr"); print -r -- "record ${st#r }"
    st=$(\command head -1 "${_zache_part-}/call/kc"); print -r -- "call record ${st#v }"
    st=$(\command sed -n 2p "${ZACHE_COMPLETION_DIR-}/_t"); print -r -- "completion file ${st#\# zache }"
    zache explain run kr; zache explain call kc; zache explain completion _t
    # Associations read before zache has filled them, for KSH_ZERO_SUBSCRIPT.
    zache completion --at "$HOME/atnone/_t" -- t; print -r -- "at $?"
    zache call -v a k0 -- mk; zache explain call k0
    zache clean run "zz*"; print -r -- "clean none $?"
    zache status | \command sed "s|${_zache_part-}|PART|; s|${${_zache_part-}:h}|ROOT|; s/  20[0-9-]* [0-9:]*//"
    zache clean run "k*" && zache clean call "k*"
    ks=("${_zache_part-}"/{run,call}/*(N:t)); print -r -- "clean $? ${(j: :)ks}"
}
# Reports the dump init named, then writes it, for a publish to remove.
dump() {
    local name=1 directory=1 file=1
    if [[ -n "${_zache_part-}" ]]; then
        [[ "${ZACHE_COMPDUMP-}" == "$_zache_part/dump/zcompdump" ]] && name=0
        [[ -d "$_zache_part/dump" ]] && directory=0
        [[ -e "$ZACHE_COMPDUMP" || -e "$ZACHE_COMPDUMP.zwc" ]] && file=0
        \command touch -- "$ZACHE_COMPDUMP" "$ZACHE_COMPDUMP.zwc"
    else
        [[ -z "${ZACHE_COMPDUMP+set}" ]] && name=0 directory=0
    fi
    print -rl -- "dump name $name" "dump directory $directory" "dump file $file"
}'

# boundary_run BEFORE AFTER DIR [VAR=VALUE ...]: loads zache after BEFORE,
# runs AFTER, then the workload in the store DIR.
boundary_run() {
    local dir=$3
    [[ $dir == /* ]] || dir=$BATS_TEST_TMPDIR/home/.cache/$dir
    zsh_run "zstyle ':zache:' dir '$dir'
        path=(\$HOME/bin \$path)
        $1
        $load_plugin
        $workload
        $2
        {
        dump
        w
        dump
        } 2>&1 | \\command sed \"s|\$HOME|HOME|g\"" "${@:4}" </dev/null
}

# NAME|BEFORE load|AFTER load. Not a heredoc in `$(…)`: bash 3.2 expands
# `$'\n'` there.
hostile_callers() {
    cat <<'EOF'
ifs-newline||IFS=$'\n'
ifs-nul||IFS=$'\0'
ifs-empty||IFS=
aliases|for f in emulate zmodload setopt printf eval autoload unfunction zstat sysread zf_chmod zf_mv zf_rm zf_mkdir; do aliases[$f]='print -r -- ALIAS'; done|
functions||for f in zstat sysread zf_chmod zf_mv zf_rm zf_mkdir; do functions[$f]='print -r -- FUNCTION; return 1'; done
options||setopt sh_word_split glob_subst ksh_glob no_unset rc_expand_param no_equals
options-kept||setopt mark_dirs force_float c_bases no_case_glob ksh_zero_subscript no_prompt_percent
aliases-late||alias ':'='print -r -- ALIAS' 'print'='print -r -- ALIAS' 'command'='print -r -- ALIAS'
EOF
}

@test "every command, and init's dump, gives a clean shell's result under a hostile caller" {
    # Only that the workload reached every command.
    local clean name before after
    run boundary_run '' '' clean
    assert_success
    clean=$output
    assert_line 'run again 0 a b|c|'
    assert_line 'completion again 0'
    assert_line 'long header 0'
    assert_line --regexp '^float 0 '
    assert_line 'implicit cleaned 0'
    assert_line --regexp '^call again 0 '
    assert_line --regexp '^call kc: current '
    assert_line 'at 2'
    assert_line --regexp '^call k0: current '
    assert_line --regexp '^clean 0 *$'
    while IFS='|' read -r name before after; do
        run boundary_run "$before" "$after" "$name"
        assert_equal "$name: $output" "$name: $clean"
    done < <(hostile_callers)
}

@test "off: every command, and init's naming no dump, gives a clean shell's result under a hostile caller" {
    local clean name before after
    run boundary_run '' '' clean-off ZACHE_DISABLE=1
    assert_success
    clean=$output
    assert_line 'run again 0 a b|c|'
    assert_line --regexp '^call again 0 '
    while IFS='|' read -r name before after; do
        run boundary_run "$before" "$after" "$name-off" ZACHE_DISABLE=1
        assert_equal "$name off: $output" "$name off: $clean"
    done < <(hostile_callers)
}

@test "call's outer frame: a miss and a hit under each option of the zsh under test, set and unset" {
    # no_exec and restricted stop the test itself.
    run zsh_run "$load_plugin
        _p() { typeset -g _v=\"\$#:\$1:\$2\" }
        integer i=0 bad=0
        for o in \${(ko)options:#(exec|restricted)}; do
            for s in setopt unsetopt; do
                i+=1
                for t in miss hit; do
                    _v=
                    () {
                        setopt local_options
                        builtin \$s \$o
                        zache call -v _v k\$i -- _p '' 'a b'
                        r=\$?
                    } 2>/dev/null
                    [[ \$r:\$_v == '0:2::a b' ]] ||
                        print -r -- \"\$s \$o \$t: \$r:\$_v\" \$(( ++bad ))
                done
            done
        done
        # The loop ran: some 190 options, each set and unset.
        (( i > 300 && ! bad )) && print -r -- all" </dev/null
    assert_output all
}

@test "a load fires none of the caller's ZERR trap and returns 0: on, with a style set, and off, with zsh/zutil loaded and no zache style" {
    run zsh_run "zstyle ':other:' x y
        integer fired=0
        TRAPZERR() { (( ++fired )) }
        $load_plugin
        print -r -- plugin \$?
        zstyle ':zache:' host h1
        $load_plugin
        print -r -- 'plugin, a style set' \$?
        ZACHE_DISABLE=1
        $load_plugin
        print -r -- off \$?
        print -r -- fired \$fired" </dev/null
    assert_output "plugin 0
plugin, a style set 0
off 0
fired 0"
}

@test "a lib that cannot be sourced stops the loader with one ZERR: it returns source's status and changes nothing, on and off" {
    local d=$BATS_TEST_TMPDIR/nolib
    mkdir -p "$d"
    cp "$ZACHE_ROOT/zache.plugin.zsh" "$d/"
    local mode
    for mode in ZACHE_DISABLE= ZACHE_DISABLE=1; do
        run zsh_run "integer fired=0
            TRAPZERR() { (( ++fired )) }
            typeset -a before=(\$fpath)
            . $d/zache.plugin.zsh 2>\$HOME/err
            print -r -- plugin \$? \$fired \${+functions[zache]} \${\${\${(j: :)fpath}:#\${(j: :)before}}:+fpath changed}
            [[ -s \$HOME/err ]] && print -r -- 'source told'" "$mode" </dev/null
        assert_output "plugin 127 1 0
source told"
    done
}

@test "a hit forks nothing, for every kind of call" {
    # Past `ulimit -u 1` a fork fails and stops the script. Root is not held by
    # the limit.
    skip_root 'root is not held by RLIMIT_NPROC'
    bin_tool t 'echo "#compdef t"'
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        typeset -i 10 N; typeset -A M; mk() { N=5; M=(k v) }
        zache run r -- echo hi; zache run --source s -- echo x=1
        zache completion _t -- t; zache call -v N -v M k -- mk
        mt() { T=t }
        lt() {
            setopt local_options typeset_to_unset 2>/dev/null
            local T; zache call -v T kt -- mt; print -r -- typed \$? \$T
        }
        ma() { A=1 B=2 }
        unset A B; zache call -v A -v B ka -- ma
        lt >/dev/null
        print 'completion _t -- t' > \$HOME/b.zache; print 'completion _t -- t' > \$HOME/m.zache; sleep 1
        zache run --keep-failure bad -- false 2>/dev/null
        zache bundle \$HOME/b.zache; zache bundle --manual \$HOME/m.zache; records=(\$_zache_part/bundle/*)
        ulimit -u 1
        zache bundle \$HOME/b.zache; print -r -- bundle \$? \$#records; zache bundle --manual \$HOME/m.zache; print -r -- manual \$?
        zache run --keep-failure bad -- false; print -r -- failure \$?
        lt
        unset A B; zache call -v A -v B ka -- ma; print -r -- absent \$? \$A \$B
        zache run r -- echo hi; print -r -- run \$? \$REPLY
        zache run --source s -- echo x=1; print -r -- source \$?
        zache completion _t -- t; print -r -- completion \$?
        N=0 M=(); zache call -v N -v M k -- mk; print -r -- call \$? \$N \$M[k]
        zache which -v w echo; print -r -- which \$?" </dev/null
    assert_output "bundle 0 2
manual 0
failure 2
typed 0 t
absent 0 1 2
run 0 hi
source 0
completion 0
call 0 5 v
which 0"
}

@test "a hit forks nothing with each kind of input, an implicit key, -v and --at" {
    # As above, with every kind of input.
    skip_root 'root is not held by RLIMIT_NPROC'
    bin_tool t 'echo "#compdef t"'
    mkdir -p "$h/d" "$h/zf"
    : > "$h/f"
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        S=s; A=(1 2); typeset -A M=(k v); typeset -F F=1.5
        typeset -lx L=Ab; typeset -Z4 Z=7
        g() { typeset -g G=1 }
        print -r -- 'zache call -v G kt -- g || print -r -- this \$?' > \$HOME/this.zsh
        hits() {
            zache run --var S --var A --var M --var F --var L --var Z \\
                --file \$HOME/f --file \$HOME/d --file \$HOME/nope \\
                --cmd t --cmd nosuch ki -- echo hi || print -r -- inputs \$?
            source \$HOME/this.zsh
            zache run -v V kv -- echo v || print -r -- v \$?
            zache run -- echo Implicit || print -r -- implicit \$?
            zache completion --at \$HOME/zf/_t -- t 2>/dev/null || print -r -- at \$?
        }
        hits
        ulimit -u 1
        hits; print -r -- done \$REPLY \$V" </dev/null
    assert_output "done Implicit v"
}

# SCRIPT with a ZERR trap that counts, then the count.
zerr_run() {
    bin_tool bad 'exit 3'
    bin_tool g 'echo X=1'
    zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        mk() { V=v }
        zache run --keep-failure b -- bad 2>/dev/null; zache completion --keep-failure _b -- bad 2>/dev/null
        print junk > \$_zache_part/run/junk; print junk > \$_zache_part/comp/_junk
        integer fired=0 failed=0
        TRAPZERR() { (( ++fired )) }
        # On the left of || or && zsh would keep ZERR off.
        ok() {
            \"\$@\" >/dev/null
            integer r=\$?
            (( r == 0 )) || print -r -- \"returned \$r: \$*\" \$(( ++failed ))
        }
        $1
        (( \$+functions[TRAPZERR] )) || print -r -- 'trap gone'
        print -r -- fired \$fired failed \$failed" </dev/null
}

@test "a call that returns 0 fires none of the caller's ZERR trap: each kind's miss and hit, -o and --at" {
    run zerr_run "for pass in miss hit; do
            ok zache run k -- p a
            ok zache run --source s -- g
            ok zache run --path pp -- p a
            ok zache completion _t -- t
            ok zache call -v V c -- mk
            ok zache which -- p
        done
        X=1 ok zache run -V X kx -- p
        # A key whose hash passes through 0.
        ok zache run -- g swmsypq; ok zache run -- g swmsypq
        mkdir -p \$HOME/out
        ok zache run -o \$HOME/out/r -- p a
        ok zache completion -o \$HOME/out/_c -- t
        ok zache call -o \$HOME/out/c.zsh -v V -- mk
        ok zache completion --at \$HOME/out/_a -- t 2>/dev/null"
    assert_output 'fired 0 failed 0'
}

@test "a tool that returns 0 fires none of the caller's ZERR trap: status, explain of every answer, clean" {
    run zerr_run "zache run k -- p a; zache run --source s -- g; zache completion _t -- t
        zache call -v V c -- mk; X=1 zache run -V X kx -- p
        ok zache status
        for a in 'run k' 'run kx' 'run nope' 'run b' 'run s' 'call c' 'completion _t' 'completion _b' 'completion _none' 'run junk' 'completion _junk'; do
            ok zache explain \${=a}
        done
        ok zache run --cmd nosuch kn -- p a
        ok zache explain run kn
        ok zache call -v V --cmd nosuch cn -- mk
        ok zache explain call cn
        ok zache run kg -- g
        mv \$HOME/bin/g \$HOME/g.away
        ok zache explain run kg
        mv \$HOME/g.away \$HOME/bin/g
        mkdir -p \$HOME/open && chmod 777 \$HOME/open
        ok zache explain completion --at \$HOME/open/_x 2>/dev/null
        ok zache clean run k"
    assert_output 'fired 0 failed 0'
}

@test "a failing call fires the caller's ZERR trap once, for its own status, and keeps the trap" {
    # The second `run k -- bad` meets the kept failure.
    bin_tool bad 'exit 3'
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        integer fired
        TRAPZERR() { fired+=1 }
        for c in 'run --keep-failure k -- bad' 'run --source s -- bad' 'run --path pp -- bad' 'completion _b -- bad' 'run --keep-failure k -- bad' 'run -o \$HOME/no/x -- bad' 'run kc -- nosuch' 'completion _c -- nosuch'; do
            fired=0
            zache \${(e)=c} 2>/dev/null
            print -r -- \"\$? \$fired \$c\"
        done
        ZACHE_DISABLE=1
        $load_plugin
        fired=0
        zache run k -- bad 2>/dev/null
        print -r -- \"\$? \$fired off\"
        (( \$+functions[TRAPZERR] )) && print -r -- kept" </dev/null
    assert_output '2 1 run --keep-failure k -- bad
2 1 run --source s -- bad
2 1 run --path pp -- bad
2 1 completion _b -- bad
2 1 run --keep-failure k -- bad
2 1 run -o $HOME/no/x -- bad
1 1 run kc -- nosuch
1 1 completion _c -- nosuch
2 1 off
kept'
}

@test "a statement of zache's that ends non-zero fires none of the caller's ZERR trap; a failing call fires it once, with its status" {
    # A function named as a builtin zache uses makes one of its own statements
    # fail inside.
    bin_tool bad 'exit 3'
    bin_tool g 'echo X=1'
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        integer fired=0
        TRAPZERR() { (( ++fired )) }
        unset() { builtin unset \"\$@\"; return 1 }
        _zache_here=\$ZACHE_ROOT; . \$ZACHE_ROOT/lib/zache-command.zsh; . \$ZACHE_ROOT/lib/zache-store.zsh
        unfunction unset
        print -r -- load \$fired
        printf() { builtin printf \"\$@\"; return 1 }
        zache run -- g >/dev/null; print -r -- run \$? \$fired
        unfunction printf
        zache run k -- bad 2>/dev/null; print -r -- failed \$? \$fired
        m() { typeset -g N=\$'a\\0b' }
        zache call -v N kn -- m 2>/dev/null; print -r -- notkept \$? \$fired
        zache call -v 1N kn -- m 2>/dev/null; print -r -- refused \$? \$fired" </dev/null
    assert_output 'load 0
run 0 0
failed 2 1
notkept 0 1
refused 3 2'
}

@test "the behaviour matrix: every command and option, on and off, keeps zache's invariants" {
    # tests/lib/matrix.zsh makes the cells and prints each broken invariant.
    local m=$BATS_TEST_TMPDIR
    zsh_run '. $ZACHE_ROOT/tests/lib/cli_options.zsh $ZACHE_ROOT' > "$m/options"
    zsh_run '. $ZACHE_ROOT/tests/lib/matrix.zsh run $ZACHE_ROOT $HOME/../options' > "$m/on"
    zsh_run '. $ZACHE_ROOT/tests/lib/matrix.zsh run $ZACHE_ROOT $HOME/../options' \
        ZACHE_DISABLE=1 > "$m/off"
    run zsh_run '. $ZACHE_ROOT/tests/lib/matrix.zsh check $HOME/../on $HOME/../off'
    assert_success
    assert_output ''
    local c cmds
    cmds=$(sed -n 's/^_zache_commands=(\(.*\))$/\1/p' "$ZACHE_ROOT/functions/zache-help")
    assert [ -n "$cmds" ]
    run cut -f1 "$m/on"
    for c in $cmds "''" nope _zache_call --version; do
        assert_line --regexp "^$c( |\$)"
    done
}

# guard WORDS: runs WORDS, killed with a line after 30 s.
# split_check WORDS: splits a value holding a NUL in a child, which shares
# the parent's character table; prints a line when it never ends.
split_fns='zmodload zsh/system zsh/zselect
exec {watch_out}>&1
guard() {
    local me=$sysparams[pid] w st
    ( zselect -t 3000; print -r -- "hangs in: $*" >&$watch_out
      kill -9 $$; kill -9 $me ) &!
    w=$!
    "$@"
    st=$?
    kill $w 2>/dev/null
    return st
}
split_check() {
    ( x=$(printf "a\0b"); a=(${=x}); a=($(printf "a\0b")) ) &
    local p=$! i
    for (( i = 0; i < 500; i++ )); do
        kill -0 $p 2>/dev/null || return 0
        zselect -t 1
    done
    kill -9 $p 2>/dev/null
    print -r -- "hangs after: $*"
    return 1
}'

# split_ok WORDS: guard, then split_check; hangs are counted in `hung`.
split_ok="$split_fns"'
integer hung=0
split_ok() {
    guard "$@" >/dev/null 2>&1
    split_check "$@" || hung+=1
}'

nul_setup() {
    bin_tool g 'echo X=1'
    bin_tool fails 'exit 1'
    mkdir -m 700 "$h/zf"
    z=$BATS_TEST_TMPDIR/z
    copy_zache "$z"
}

# Every command once, each followed by the splits.
split_each="
        $split_ok
        mk() { V=v }
        mf() { return 1 }
        for c in run 'run -v O' 'run --path' 'run --source' 'run -o \$HOME/zf/o'; do
            split_ok zache \${(z)c} k -- p a
        done
        split_ok zache completion _t -- t
        split_ok zache completion --at \$HOME/zf/_t -- t
        split_ok zache completion -o \$HOME/zf/_o -v CV -- t
        split_ok zache call -v V c -- mk
        split_ok zache call -v V cf -- mf
        split_ok zache which -- p
        split_ok zache which nosuch
        split_ok zache run kf -- fails
        for c in init status 'explain run k' 'clean run k*' help --version ''; do
            split_ok zache \${(z)c}
        done
        print -r -- hung \$hung"

@test "after every command the caller still splits a value holding a NUL" {
    # A frame that rebuilds zsh's character table leaves the caller's next
    # split looping forever: see the top of lib/zache-command.zsh.
    local z
    nul_setup
    run zsh_run "path=(\$HOME/bin \$path)
        . $z/zache.plugin.zsh
        $split_ok
        mk() { V=v }
        ma() {
            typeset -g S=s; typeset -ga A=(1 2); typeset -gA H=(k v)
            typeset -gi 16 I=255; typeset -gF 3 F=1.5; export X=x
        }
        mr() { typeset -gr R=r }
        mf() { return 1 }
        mu() { setopt local_options typeset_to_unset; typeset -g U }
        for pass in miss hit; do
            split_ok zache run k -- p a
            split_ok zache run -v O kv -- p a
            split_ok zache run --path kp -- p a
            split_ok zache run --source s -- g
            split_ok zache completion _t -- t
            split_ok zache completion --at \$HOME/zf/_t -- t
            split_ok zache call -v V c -- mk
            unset S A H I F X
            split_ok zache call -v S -v A -v H -v I -v F -v X cm -- ma
            ( split_ok zache call -v R cr -- mr; exit \$hung ) || hung+=1
            [[ \$ZSH_VERSION == 5.8* ]] || split_ok zache call -v U cu -- mu
            split_ok zache which -- p
        done
        touch -t 202001010000 \$HOME/bin/t
        split_ok zache completion _t -- t
        split_ok zache completion --at \$HOME/zf/_t -- t
        print -r -- '#compdef t' > \$HOME/zf/_x
        split_ok zache completion --force --at \$HOME/zf/_x -- t
        split_ok zache init
        split_ok zache status
        split_ok zache explain run k
        split_ok zache explain completion _t
        zache call -v V ca -- mk
        split_ok zache explain call ca
        split_ok zache explain completion --at \$HOME/zf/_t
        split_ok zache compile --check
        split_ok zache help
        split_ok zache help call
        split_ok zache --version
        split_ok zache call -o \$HOME/zf/c.zsh -v V -- mk
        split_ok . \$HOME/zf/c.zsh
        split_ok zache completion -o \$HOME/zf/_o -- t
        split_ok zache completion -o \$HOME/zf/_v -v CV -- t
        split_ok zache run kf -- fails
        split_ok zache run --keep-failure kf -- fails
        split_ok zache run --keep-failure kf -- fails
        split_ok zache explain run kf
        split_ok zache run BAD -- p
        split_ok zache nosuch
        split_ok zache run -v 1x k -- p
        split_ok zache which nosuch
        split_ok zache call -v V cf -- mf
        split_ok zache completion _f -- fails
        split_ok zache completion --at \$HOME/zf/_f -- fails
        split_ok zache run -o \$HOME/zf/ro -- p a
        split_ok zache run --path kpf -- fails
        split_ok zache run --source sf -- fails
        split_ok zache
        for c in run completion call which init status explain clean compile help; do
            split_ok zache \$c -h
        done
        split_ok zache init x
        split_ok zache clean run 'k*'
        split_ok zache clean call 'c*'
        split_ok zache clean completion '_*'
        split_ok zache compile
        [[ -f $z/lib/zache-store.zsh.zwc ]] && print -r -- compiled
        print -r -- hung \$hung" </dev/null
    assert_output 'compiled
hung 0'
}

@test "off: after every command the caller still splits a value holding a NUL" {
    local z
    nul_setup
    run zsh_run "path=(\$HOME/bin \$path)
        . $z/zache.plugin.zsh
        $split_each" ZACHE_DISABLE=1 </dev/null
    assert_output 'hung 0'
}

@test "the go-off state (another build's zache-usage): after every command the caller still splits a value holding a NUL" {
    local z
    nul_setup
    run zsh_run "path=(\$HOME/bin \$path)
        . $z/zache.plugin.zsh
        zache run k -- p a
        $other_build_fn
        other_build $z/functions/zache-usage
        $split_each
        print -r -- \${_zache_part:+on}" </dev/null
    assert_output 'hung 0
on'
}

@test "each delivery into an unset, set, exported or local scalar leaves what NAME=\$(tool) leaves, miss and hit, and the caller still splits a NUL after" {
    # Each delivery must leave the type, value and environment the plain line
    # leaves.
    bin_tool g 'echo X=1'
    mkdir -m 700 "$h/zf"
    {
        printf '%s\n' "$split_fns"
        cat <<'ZSH'
opath=$PATH pe=$(whence -p printenv)
st() {
    local s="${(Pt)n}|${(P)n}|$($pe $n)"
    [[ $kind != tied ]] || s+="|${(Pt)${(L)n}}|${(Pj:,:)${(L)n}}"
    [[ $n != PATH ]] || s+="|${(t)path}|${(j:,:)path}|$(hash)"
    print -r -- "$s"
}
deliver() { guard deliver_one "$@" }
deliver_one() {
    case $1 in
        (run) zache run -v $2 r$3 -- p a ;;
        (path) zache run --path -v $2 p$3 -- p a ;;
        (source) zache run --source -v $2 s$3 -- g ;;
        (which) zache which -v $2 -- p ;;
        (o) zache run -o $HOME/zf/o$3 -v $2 -- p a ;;
        (co) zache completion -o $HOME/zf/_c$3 -v $2 -- t ;;
    esac
}
# Assigning PATH empties the command table this fills.
fill() { [[ $n != PATH ]] || p a >/dev/null }
setup() {
    case $kind in
        (unset|localunset) unset $n ;;
        (export) eval "export $n=\$old" ;;
        (*) eval "$n=\$old" ;;
    esac
}
check() {
    local kind=$1 n=$2 form=$3 k=${(L)2}-$1-$3 old=old s0 s1 s2 Q
    # The third character of histchars starts comments, also in code loaded
    # later.
    case $n in
        (PATH) old=$opath ;;
        (HISTCHARS|histchars) old='!^#' ;;
    esac
    case $kind in
        (local|localunset) local $n ;;
    esac
    setup; fill; deliver $form $n $k >/dev/null 2>&1; s1=$(st); split_check miss $k || exit 1
    setup; fill; deliver $form $n $k >/dev/null 2>&1; s2=$(st); split_check hit $k || exit 1
    setup; deliver $form Q $k >/dev/null 2>&1
    fill; eval "$n=\$Q"; s0=$(st)
    [[ $s1 == $s0 && $s2 == $s0 ]] || print -r -- "$k: miss [$s1] hit [$s2] plain [$s0]"
}
for form in run path source which o co; do
    deliver $form W w$form >/dev/null 2>&1
done
for kind in unset set export local localunset; do
    for form in run path source which o co; do
        ( check $kind X $form ) || break 2
    done
done
print -r -- done
ZSH
    } > "$BATS_TEST_TMPDIR/kinds.zsh"
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        . $BATS_TEST_TMPDIR/kinds.zsh" </dev/null
    assert_output done
}

@test "a delivery into IFS, WORDCHARS, HISTCHARS or histchars, unset, is 3, and the caller still splits a NUL after" {
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        $split_fns
        mk() { typeset -g \$n=x-y }
        for n in WORDCHARS IFS HISTCHARS histchars; do
            ( unset \$n
              zache which -v \$n -- p 2>/dev/null; print -r -- \$n which \$?
              zache call -v \$n c\${(L)n} -- mk 2>/dev/null; print -r -- \$n call \$?
              split_check refused \$n ) || break
        done
        print -r -- done" </dev/null
    assert_output "WORDCHARS which 3
WORDCHARS call 3
IFS which 3
IFS call 3
HISTCHARS which 3
HISTCHARS call 3
histchars which 3
histchars call 3
done"
}

@test "call -o's script keeps its words from the sourcing shell's global aliases: the target's name and each option" {
    run zsh_run "$load_plugin
        mkdir -m 700 \$HOME/zf
        mk() { L=x-y; typeset -gi T=5 }
        zache call -o \$HOME/zf/l.zsh -v L -v T -- mk >/dev/null
        unset L T; integer L=3
        alias -g -- L='| cat' T='| cat' --='| cat' -i='| cat' -g='| cat'
        . \$HOME/zf/l.zsh; print -r -- \$? \${(t)L} \$L \${(t)T} \$T" </dev/null
    assert_output "0 scalar x-y integer 5"
}

@test "after the loader, on, and off by its store, the caller still splits a value holding a NUL" {
    run zsh_run "$split_ok
        split_ok . $ZACHE_ROOT/zache.plugin.zsh
        f() { . $ZACHE_ROOT/zache.plugin.zsh }
        split_ok f
        print -r -- plugin \$hung" </dev/null
    assert_output 'plugin 0'
    run zsh_run "path=(\$HOME/bin \$path)
        $split_ok
        zstyle ':zache:' dir rel
        split_ok . $ZACHE_ROOT/zache.plugin.zsh
        split_ok zache run --path k -- p a
        print -r -- init-off \$hung \${\${REPLY:h}#\$HOME/}" </dev/null
    assert_output 'init-off 0 .cache/zache-off/run'
    skip_root 'root writes a directory of mode 500'
    run zsh_run "path=(\$HOME/bin \$path)
        $split_ok
        $load_plugin
        mkdir -p -m 500 \$_zache_part/run_src
        split_ok zache run --path k -- p a
        print -r -- refused \$hung \${\${REPLY:h}#\$HOME/}" </dev/null
    assert_output 'refused 0 .cache/zache-off/run'
}

@test "call's function runs as the plain call runs it: set -e stops it, ZERR fires inside it, nothing is kept" {
    run zsh_run "$load_plugin
        e() { typeset -g ev=start; false; typeset -g ev=after }
        ( set -e; e; print -r -- reached ); print -r -- plain \$?
        ( set -e; zache call -v ev k -- e; print -r -- reached ); print -r -- zache \$?
        l=(\$_zache_part/call/*(N)); print -r -- kept \$#l
        TRAPZERR() { print -r -- zerr }
        e; zache call -v ev k -- e; print -r -- ev \$ev" </dev/null
    assert_output "plain 1
zache 1
kept 0
zerr
zerr
ev after"
}

@test "a caller's no_case_glob hides nothing below a directory that can be entered but not read" {
    # With case_glob off, a glob reads every directory of its path.
    skip_root 'root reads a directory of mode 0311'
    local clean locked=$BATS_TEST_TMPDIR/locked
    run boundary_run '' '' clean
    clean=$output
    mkdir -p "$locked/in"
    chmod 0311 "$locked"
    run boundary_run 'setopt no_case_glob' '' "$locked/in/z"
    chmod 0700 "$locked"
    assert_equal "$output" "$clean"
    local first
    for first in 'zache run k -- p' 'mk() { V=v }; zache call -v V k -- mk'; do
        command rm -rf -- "$locked/in"
        mkdir -p "$locked/in"
        chmod 0311 "$locked"
        run zsh_run "path=(\$HOME/bin \$path)
            setopt no_case_glob
            zstyle ':zache:' dir '$locked/in/z'; $load_plugin
            mkdir -p \$_zache_part/tmp; ( exit 0 ) & d=\$!; wait \$d
            : > \$_zache_part/tmp/\$_zache_tmp_host.\$d.1
            $first
            print -r -- left: \$(command ls -A \$_zache_part/tmp)" </dev/null
        chmod 0700 "$locked"
        assert_output 'left:'
    done
}

@test "a typed or readonly REPLY is 3 with nothing changed, for every command that delivers" {
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        zache run kr -- p
        for decl in 'local -i REPLY=5' 'local -a REPLY=(5)' 'local -r REPLY=5'; do
            () {
                eval \$decl
                zache which sh; print -r -- \"which \$? \$REPLY\"
                zache run kr -- p; print -r -- \"run \$? \$REPLY\"
            } 2>&1 | command sed -E 's/ is an? .*/ is not a plain scalar/'
        done" </dev/null
    assert_success
    local -a expected=()
    local cmd decl
    for decl in integer array readonly; do
        for cmd in which run; do
            expected+=("zache: $cmd: REPLY is not a plain scalar" "$cmd 3 5")
        done
    done
    assert_output "$(printf '%s\n' "${expected[@]}")"
}

@test "-v REPLY is a target like any other: an array kept and restored into an array REPLY, and into a scalar one the hit replaces" {
    run zsh_run "$load_plugin
        mk() { REPLY=(1 2) }
        () { local -a REPLY; zache call -v REPLY ka -- mk; print -r -- \"\$? \${(t)REPLY} \$REPLY\" }
        () { local -a REPLY; zache call -v REPLY ka -- mk; print -r -- \"\$? \${(t)REPLY} \$REPLY\" }
        () { local REPLY=s; zache call -v REPLY ka -- mk; print -r -- \"\$? \${(t)REPLY} \$REPLY\" } 2>&1" \
        </dev/null
    assert_output "0 array-local 1 2
0 array-local 1 2
0 array-local 1 2"
}

@test "every command, miss and hit, leaves no _zache variable but those the code declares with typeset -g" {
    # A name a frame forgets to declare local becomes the caller's global.
    mkdir -p "$h/zf"
    chmod 755 "$h/zf"
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        zmodload zsh/parameter zsh/mapfile
        mk() { typeset -g x=v }
        local i
        for i in 1 2; do
            zache run k -- p; zache run -- p a; zache run --path kp -- p; zache run --source ks -- echo x=1
            zache completion _t -- t; zache completion --at \$HOME/zf/_a -- t 2>/dev/null
            zache call -v x kc -- mk; zache which p
            zache run -o \$HOME/o -- p; zache call -o \$HOME/c.zsh -v x -- mk
            zache status; zache explain run k; zache explain call kc; zache explain completion --at \$HOME/zf/_a; zache clean run none; zache clean run kp
            zache clean completion \$HOME/zf/none; zache clean completion \$HOME/zf/_a
        done >/dev/null
        local -a declared words files=(\$ZACHE_ROOT/lib/zache-command.zsh \$ZACHE_ROOT/\${^\${(f)\"\$(\$ZACHE_ROOT/tests/stamp --list)\"}})
        local f line
        for f in \$files; do
            for line in \"\${(@f)mapfile[\$f]}\"; do
                [[ \$line == *'typeset -g'* ]] || continue
                words=(\${(z)line##*typeset -g[a-zA-Z]#})
                declared+=(\${\${(M)words:#_zache*}%%=*})
            done
        done
        print -rl -- \${\${(k)parameters[(I)_zache*]}:|declared} \${(k)functions[(I)_zache_clean_(each|list|remove)]}"
    assert_success
    assert_output ''
}

@test "a producer sees the caller's exported variables of any name but _zache..., for run and completion" {
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        zache completion _t -- t
        command cp \$HOME/bin/t \$HOME/bin/t2; command mv \$HOME/bin/t2 \$HOME/bin/t
        export match=M mbegin=B line=L
        zache completion _t -- t; print -r -- \${\${(f)\"\$(<\$ZACHE_COMPLETION_DIR/_t)\"}[3]}
        zache run k -- q; print -r -- \$REPLY" </dev/null
    assert_output "# match=M mbegin=B line=L
M B L"
}

# Fails on 100 names or fewer: the files moved.
zache_names() {
    names=($(grep -ohE '_zache_[a-z0-9_]+' "$ZACHE_ROOT/zache.plugin.zsh" "$ZACHE_ROOT/_zache" \
        "$ZACHE_ROOT/lib/zache-command.zsh" "$ZACHE_ROOT/lib/zache-store.zsh" \
        "$ZACHE_ROOT"/functions/* | LC_ALL=C sort -u))
    (( ${#names[@]} > 100 )) || { echo "names: ${#names[@]}"; false; }
}

@test "an environment holding every _zache name of the code changes nothing: run, completion, call, failures, the internal word" {
    # zsh imports the environment, which could set a name zache reads unset.
    local -a names env
    zache_names
    env=("${names[@]/%/=1}")
    local script="cd \$HOME; path=(\$HOME/bin \$path)
        zmodload zsh/zutil; zstyle ':zache:' dir \$HOME/store-\$RUN
        $load_plugin
        mk() { typeset -g x=v }
        local i
        for i in 1 2; do
            zache run k -- p a; print -r -- \"run \$? [\$REPLY]\"
            zache run -- p b; print -r -- \"implicit \$? [\$REPLY]\"
            zache run kf -- false; print -r -- \"failure \$?\"
            zache completion _t -- t; print -r -- \"completion \$?\"
            unset x; zache call -v x kc -- mk; print -r -- \"call \$? \${x-unset}\"
            unset v; zache run -v v kv -- p c; print -r -- \"run -v \$? \${(t)v}\"
            zache _zache_call; print -r -- \"internal \$?\"
        done 2>&1
        print -r -- *(DN^/)"
    run zsh_run "$script" RUN=1
    assert_success
    local clean=$output
    [[ $clean == *'run 0 [a|]'* ]] || { echo "clean: $clean"; false; }
    run zsh_run "$script" RUN=2 "${env[@]}"
    assert_success
    assert_output "$clean"
}

@test "an imported _zache_part is not an earlier load's: the first init leaves the user's fpath alone" {
    run zsh_run "fpath=(\$HOME/x/comp \$fpath)
        $load_plugin
        print -r -- kept \${fpath[(I)\$HOME/x/comp]}
        old=\$_zache_part
        $load_plugin
        print -r -- earlier \${fpath[(I)\$old/comp]} \${(M)#fpath:#\$old/comp}" _zache_part="$h/x" </dev/null
    assert_output 'kept 2
earlier 1 1'
}

@test "an imported off reason never reaches a producer: after a load, and after a go-off" {
    local z=$h/z
    copy_zache "$z"
    other_build "$z/functions/zache-usage"
    local show='sh -c '\''echo "[${_zache_off-unset}]"'\'
    run zsh_run "path=(\$HOME/bin \$path); . \$HOME/z/zache.plugin.zsh
        zache run -o \$HOME/o -- p a 2>/dev/null; print -r -- \$?
        zache run -v o k -- $show; print -r -- \$? \$o" _zache_off=x </dev/null 2>&1
    assert_output '2
0 [unset]'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        zache run -o \$HOME/o -- $show
        print -r -- \$(<\$HOME/o)" _zache_off=x </dev/null 2>&1
    assert_output '[unset]'
}

@test "an environment holding every _zache name leaves none exported: no producer gets zache's values, on or off" {
    # Each name is given 13; a producer prints those holding another value,
    # which only zache can have given.
    local -a names env
    local load
    zache_names
    env=("${names[@]/%/=13}")
    bin_tool envp 'env | grep "^_zache" | grep -v "=13\$" | LC_ALL=C sort'
    for load in "$load_plugin" "ZACHE_DISABLE=1; $load_plugin"; do
        rm -rf -- "$h/.cache/zache"
        run zsh_run "path=(\$HOME/bin \$path)
            print -r -- imported \${#\${(M)\${(f)\"\$(env)\"}:#_zache*}}
            $load
            mk() { typeset -g x=v }
            zache run k -- p a; zache call -v x kc -- mk; zache completion _t -- t
            zache status >/dev/null 2>&1; zache explain run k >/dev/null 2>&1
            zache run --force ke -- envp; print -r -- \"run \$? [\$REPLY]\"
            print -r -- after \${#\${\${(M)\${(f)\"\$(env)\"}:#_zache*}:#*=13}}" "${env[@]}" </dev/null
        assert_success
        assert_output "imported ${#names[@]}
run 0 []
after 0"
    done
}

@test "a readonly LC_ALL of any value is the caller's: zache sets no locale" {
    local v
    local -a values=(C POSIX)
    for v in C.UTF-8 en_US.UTF-8; do
        if [[ $(zsh_run 'print -r -- ${#${:-é}}' LC_ALL=$v) == 1 ]]; then
            values+=("$v")
            break
        fi
    done
    for v in "${values[@]}"; do
        run zsh_run "path=(\$HOME/bin \$path)
            zstyle ':zache:' dir '$BATS_TEST_TMPDIR/home/.cache/$v'; $load_plugin
            typeset -r LC_ALL=$v
            zache run k -- p a; print -r -- \$? \$REPLY
            mk() { V=v }; zache call -v V k2 -- mk; print -r -- \$?
            print -r -- \$HOME/.cache/$v/*/{run,call}/*(N:t)
            print -r -- after" </dev/null
        assert_output "0 a|
0
k k2
after"
    done
}

@test "the tmp/ host name is spelled by bytes under a UTF-8 locale, at most 64" {
    # Seen by the sweep: a publish removes tmp/ files of a gone writer named by
    # this host's spelling, and no other.
    local utf x64 x70
    utf8_locale
    x64=$(printf 'x%.0s' {1..64}) x70=$(printf 'x%.0s' {1..70})
    # A file of a gone writer for each NAME, a publish, then what is left.
    local plant='plant() {
            local t=($HOME/.cache/zache/*(/)) d n
            t=$t[1]/tmp; mkdir -p $t
            ( exit 0 ) & d=$!; wait $d
            for n; do : > $t/$n.$d.1; done
            zache run k$#1 -- p a >/dev/null
            print -r -- ${${(o)$(print -l -- $t/*(N:t))}//.$d./.D.}
        }'
    run zsh_run "path=(\$HOME/bin \$path)
        zstyle ':zache:' host h1
        HOST=\$'h\\xe2\\x82\\xac\\xc3\\xa9'
        $load_plugin
        $plant
        plant h_____ h__" LC_ALL=$utf </dev/null
    assert_output 'h__.D.1'
    rm -rf -- "$BATS_TEST_TMPDIR/home/.cache/zache"
    run zsh_run "path=(\$HOME/bin \$path)
        zstyle ':zache:' host h1
        HOST=$x70.example
        $load_plugin
        $plant
        plant $x64 $x70" LC_ALL=$utf </dev/null
    assert_output "$x70.D.1"
}

@test "HOST is read at load only: a / in it, or a caller's local, names no file outside tmp/" {
    # A name outside tmp/ would land in ~/.cache, made unwritable here.
    skip_root 'root writes a directory of mode 500'
    mkdir -p "$h/.cache"
    run zsh_run "zstyle ':zache:' host h1; $load_plugin
        chmod 500 \$HOME/.cache
        mk() { V=\$W }; W=v
        zache call -v V k0 -- mk; print -r -- \$?
        () { local HOST=../../../y; zache call -v V k -- mk; print -r -- \$? }
        chmod 700 \$HOME/.cache
        W=fresh; zache call -v V k -- mk; print -r -- \$V" HOST=a/../../b </dev/null
    assert_output "0
0
v"
}

@test "every option of the caller's, turned the other way, on and off: each command gives what it gives without" {
    # Left out: options that end or change this shell itself.
    local off
    bin_tool t 'echo V=1'
    bin_tool c 'echo "#compdef c"'
    for off in '' 1; do
        run zsh_run "path=(\$HOME/bin \$path); $load_plugin; zmodload zsh/parameter"'
            f() { typeset -g x=1 }
            all() {
                zache run k -- t; print -r -- run:$?:$REPLY
                zache run k -- absent; print -r -- absent:$?
                zache completion _c -- c; print -r -- completion:$?
                zache call -v x kc -- f; print -r -- call:$?:$x
                zache call -o $HOME/o.zsh -v x -- f; print -r -- call-o:$?
                zache run -o $HOME/r.zsh -- t; print -r -- run-o:$?
                zache which t; print -r -- which:$?:$REPLY
            }
            want=$(all 2>&1); print -r -- "$want"; n=0
            for o in ${(ok)options}; do
                case $o in
                    (exec|interactive|login|shinstdin|stdin|singlecommand|onecmd|privileged|restricted|monitor|zle) continue ;;
                    (xtrace|verbose|sourcetrace|errexit|errreturn|warnnestedvar) continue ;;
                esac
                [[ $options[$o] == on ]] && w=unsetopt || w=setopt
                got=$( $w $o; all 2>&1 )
                n=$((n + 1))
                [[ $got == "$want" ]] || print -r -- "DIFFERS under $w $o: $got"
            done
            (( n > 100 )) && print tried' ZACHE_DISABLE=$off
        refute_output --partial DIFFERS
        assert_line --index 0 'run:0:V=1'
        assert_line --index 1 'absent:1'
        assert_line --index 4 'call-o:0'
        assert_line tried
    done
}

@test "text over ASCII of any byte is as good a word as another: a second run, call and completion hit, their paths, a tool's own #compdef line and a bundle's path too" {
    # Of these zsh counts é and 中 right in a pattern's index, the others not.
    local w lc utf
    utf8_locale
    bin_tool p 'echo p >> "$HOME/log"' 'echo x=1'
    # shellcheck disable=SC2016
    bin_tool c 'echo c >> "$HOME/log"' 'printf "#compdef c=%s\n# c\n" "$1"'
    for lc in C "$utf"; do
        for w in é 中 à ß 文 檔; do
            mkdir -p "$BATS_TEST_TMPDIR/home/$w"
            echo "completion _d -- c $w" > "$BATS_TEST_TMPDIR/home/$w/b.zache"
            # shellcheck disable=SC2016
            run zsh_run "path=(\$HOME/bin \$path); $load_plugin"'
                f() { print -r -- f >> $HOME/log; typeset -g V=$1 }
                zache clean --all >/dev/null; : > $HOME/log; : > $HOME/$W/conf
                for i in 1 2; do
                    zache run k -- p $W; zache run --file $HOME/$W/conf k2 -- p
                    zache run --path k3 -- p $W; zache call -v V k -- f $W
                    zache completion _c -- c $W; zache bundle $HOME/$W/b.zache
                done
                sort $HOME/log | uniq -c | tr -s " \n" " "' LC_ALL="$lc" W="$w"
            assert_output --regexp '^ ?2 c 1 f 3 p ?$'
        done
    done
}
