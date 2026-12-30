#!/usr/bin/env bats
#
# run: the state line, hit and miss, delivery and failure. Fake producers log
# each run to $HOME/log.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin" "$h/d1" "$h/cwd"
    cat > "$h/bin/tool" <<'SH'
#!/bin/sh
echo run >> "$HOME/log"
printf '%s\n' "args:$*" "x:${X-unset}" "lc:${LC_ALL-unset}"
SH
    chmod +x "$h/bin/tool"
}

r_run() {
    zsh_run "cd \$HOME/cwd
        path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn
        # Each call states its inputs afresh, as a later start would.
        $1" "${@:2}" </dev/null
}

@test "a miss runs the producer, a hit delivers the same bytes without running it" {
    run r_run 'zache run k -- tool a "b c"; print -r -- $?; a=$REPLY
        zache run k -- tool a "b c"; print -r -- $?
        print -rl -- "miss: ${(q+)a}" "hit: ${(q+)REPLY}" "tool: ${(q+)$(command tool a "b c")}"
        runs'
    assert_output "0
0
miss: \$'args:a b c\\nx:unset\\nlc:unset'
hit: \$'args:a b c\\nx:unset\\nlc:unset'
tool: \$'args:a b c\\nx:unset\\nlc:unset'
runs 2"
}

@test "a record past 4 KiB hits, delivering its output whole" {
    # Past 4 KiB the header is searched in its first 1 KiB first.
    cat > "$h/bin/big" <<'SH'
#!/bin/sh
echo run >> "$HOME/log"
i=0; while [ $i -lt 600 ]; do echo "line $i of the output"; i=$((i + 1)); done
SH
    chmod +x "$h/bin/big"
    run r_run 'zache run k -- big; a=$REPLY
        zache run k -- big; print -r -- $? ${#REPLY}
        [[ $REPLY == "$a" ]] && print same; runs'
    assert_output "0 13689
same
runs 1"
}

@test "-v delivers into a scalar, the caller's local" {
    run r_run 'f() { local o; zache run -v o k -- tool; print -r -- ${${(f)o}[1]} }
        f; f; print -r -- ${o-unset}; runs'
    assert_output "args:
args:
unset
runs 1"
}

@test "-v delivers the output's bytes as REPLY gets them, miss and hit: a NUL, quotes and code, never run" {
    # The output must never become code.
    cat > "$h/bin/odd" <<'SH'
#!/bin/sh
printf 'a\000b "q" '"'"'s'"'"' $(echo ran >> "$HOME/ran") `x` \\ *?[\n\n\n'
SH
    chmod +x "$h/bin/odd"
    run r_run 'for pass in miss hit; do
            zache run -v O kv -- odd; zache run kr -- odd
            [[ $O == $REPLY ]] && print -r -- $pass same ${(q+)O}
            zache run --path -v P kp -- odd; zache run --path kq -- odd
            [[ $P == ${REPLY:h}/${P:t} && -f $P ]] && print -r -- $pass path
        done
        print -r -- ran: $HOME/ran(N)'
    local v="\$'a\\C-@b \"q\" \\'s\\' \$(echo ran >> \"\$HOME/ran\") \`x\` \\\\ *?['"
    assert_output "miss same $v
miss path
hit same $v
hit path
ran:"
}

@test "a changed tool, file or variable runs the producer again, and only its own record's" {
    printf 1 > "$h/f"
    cp "$h/bin/tool" "$h/bin/other"
    run r_run 'zache run ko -- other
        zache run --file $HOME/f --var X k -- tool; runs
        print 2 >> $HOME/f
        zache run --file $HOME/f --var X k -- tool; runs
        export X=1
        zache run --file $HOME/f --var X k -- tool; runs
        zache run --file $HOME/f --var X k -- tool; runs
        command cp $HOME/bin/tool $HOME/bin/tool.new; command mv $HOME/bin/tool.new $HOME/bin/tool
        zache run --file $HOME/f --var X k -- tool; runs
        zache run ko -- other; runs'
    assert_output "runs 2
runs 3
runs 4
runs 4
runs 5
runs 5"
}

@test "a file rewritten to the same size within one second runs the producer again" {
    # Only the mtime's nanoseconds tell the two writes apart.
    printf 1 > "$h/f"
    tenth_second "$h/f"
    run r_run 'zache run --file $HOME/f k -- tool; runs
        printf 2 > $HOME/f; command touch -d 2023-01-01T00:00:00.2 $HOME/f
        zache run --file $HOME/f k -- tool; runs
        zache run --file $HOME/f k -- tool; runs'
    assert_output "runs 1
runs 2
runs 2"
}

@test "a tool or a file replaced by one of the same size and mtime runs the producer again: a link moved to it, or its inode used again" {
    # A Nix store, and an archive of fixed times, give every version one mtime.
    # A write in place stands for the inode a file system gives again.
    local v
    for v in 1 2; do
        mkdir -p "$h/v$v"
        printf '#!/bin/sh\ncat "$HOME/f"\necho v%s\n' "$v" > "$h/v$v/t"
        chmod +x "$h/v$v/t"
        echo "f$v" > "$h/v$v/f"
        touch -t 200001010000 "$h/v$v/t" "$h/v$v/f"
    done
    run r_run 'u() { ln -sfn $HOME/$1/t $HOME/bin/t; ln -sfn $HOME/$2/f $HOME/f }
        r() { zache run --file $HOME/f k -- t; print -r -- ${(f)REPLY} }
        u v1 v1; r; u v2 v1; r; u v2 v2; r
        sed s/v2/v3/ $HOME/v2/t > $HOME/n; cat $HOME/n > $HOME/v2/t; touch -t 200001010000 $HOME/v2/t; r
        echo f3 > $HOME/v2/f; touch -t 200001010000 $HOME/v2/f; r'
    assert_output "f1 v1
f1 v2
f2 v2
f2 v3
f3 v3"
}

@test "--var under -l or -u: any two texts are two states, and none stops the config, run and call" {
    # zsh 5.9 reads some of these converted alike, or as a pattern it cannot
    # parse.
    utf8_locale
    bin_tool "$h/bin/t" 'echo "$X"'
    run r_run 'mk() { typeset -g OUT=$X }
        for f in l u; do for x in È É é х ь 漢字 "a{b" "$(print "\u0228")"; do
            unset X; typeset -gx -$f X=$x
            zache run --var X k -- t; [[ $REPLY == "$(printenv X)" ]] || print -r -- "run -$f $x: $REPLY"
            zache call -v OUT --var X k -- mk; [[ $OUT == "$X" ]] || print -r -- "call -$f $x: $OUT"
        done; done; print -r -- end' LC_ALL="$utf" 2>&1
    assert_output end
}

@test "an absent watched file and a variable not in the environment are states, which hit; exporting the variable, and changing it, each miss" {
    run r_run 'zache run --file $HOME/none --var X k -- tool; runs
        zache run --file $HOME/none --var X k -- tool; runs
        export X=-
        zache run --file $HOME/none --var X k -- tool; runs
        export X=
        zache run --file $HOME/none --var X k -- tool; runs'
    assert_output "runs 1
runs 1
runs 2
runs 3"
}

@test "--var: a producer's variable is its text in the environment: unexported, an array none; another type of the same text hits, -l and -u apart" {
    run r_run 'v() { zache run --var X k -- tool; runs }
        unset X; v; X=1; v; typeset -a X=(p q); v; typeset -xa X=(p q); v
        unset X; export X=1; v; v; X=2; v
        unset X; typeset -xi X=2; v
        unset X; typeset -xF 1 X=2; v
        unset X; typeset -xa X=(2); v
        unset X; export X=ABC; v
        unset X; typeset -xu X=abc; v
        unset X; typeset -xl X=MiXed; v'
    assert_output "runs 1
runs 1
runs 1
runs 1
runs 2
runs 2
runs 3
runs 3
runs 4
runs 5
runs 6
runs 7
runs 8"
}

@test "--var on a call: an unexported scalar, and one under -L3 holding multibyte text, run the function again when they change" {
    # Under -L3 the two values read alike in bytes, not in characters.
    utf8_locale
    run r_run 'mk() { print run >> $HOME/log; typeset -g OUT=$X }
        c() { zache call -v OUT --var X kc -- mk; print -r -- "[$OUT] $(runs)" }
        X=a; c; c; X=b; c
        unset X; typeset -L3 X=äbcdef; c; c; X=äbXdef; c' LC_ALL=$utf
    assert_output "[a] runs 1
[a] runs 1
[b] runs 2
[äbc] runs 3
[äbc] runs 3
[äbX] runs 4"
}

@test "--var on a call: a float states its value at full precision, so values its text rounds alike run the function again, under -F, -E and -L" {
    run r_run 'mk() { print run >> $HOME/log; typeset -g OUT=$(( X * 10000 )) }
        c() { zache call -v OUT --var X kc -- mk; print -r -- "[$OUT] $(runs)" }
        typeset -F2 X=1.234; c; c; X=1.2341; c
        unset X; typeset -E1 X=12345; c; X=14999; c
        unset X; typeset -F2 -L6 X=1.234; c; X=1.2341; c' 2>&1
    assert_output "[12340.] runs 1
[12340.] runs 1
[12341.] runs 2
[123450000.] runs 3
[149990000.] runs 4
[12340.] runs 5
[12341.] runs 6"
}

@test "an exported variable never assigned states as empty" {
    run r_run 'export X=
        zache run --var X k -- tool; runs
        unset X; export X
        zache run --var X k -- tool; runs'
    assert_output "runs 1
runs 1"
}

@test "--var: an exported variable under -L, -R, -Z, -l or -u states its text as assigned; its attributes are kept" {
    # zsh justifies on read; the environment holds the text as assigned.
    run r_run 'e() { zache run --var X k -- tool; print -r -- ${${(f)REPLY}[2]} }
        typeset -xL3 X=abcdef; e; X=abcxyz; e; e; runs; print -r -- "${(t)X} [$X]"
        unset X; typeset -xZ5 X=12; e; X=012; e; runs; print -r -- "${(t)X} [$X]"
        unset X; typeset -xuR4 X=abcdef; e; X=xbcdef; e; X=XBCDEF; e; runs; print -r -- "${(t)X} [$X]"
        unset X; typeset -xi X=1234567; typeset -Z3 X; e; X=9234567; e; runs; print -r -- "${(t)X} [$X]"
        unset X; typeset -xrL2 X=abc; e; e; runs; print -r -- "${(t)X} [$X]"
        f() { local -xL3 X=abcdef; local p; e; X=abcxyz; p=$(typeset -p X); e
              [[ $(typeset -p X) == $p ]] && print -r -- "local kept: ${(t)X} [$X]" }
        f; runs; print -r -- "${(t)X} [$X]"'
    assert_output 'x:abcdef
x:abcxyz
x:abcxyz
runs 2
scalar-left-export [abc]
x:12
x:012
runs 4
scalar-right_zeros-export [00012]
x:ABCDEF
x:XBCDEF
x:XBCDEF
runs 7
scalar-right_blanks-upper-export [CDEF]
x:1234567
x:9234567
runs 9
integer-right_zeros-export [567]
x:abc
x:abc
runs 10
scalar-left-readonly-export [ab]
x:abcdef
x:abcxyz
local kept: scalar-local-left-export [abc]
runs 12
scalar-left-readonly-export [ab]'
}

@test "--var: a variable declared with no value (zsh 5.9) is not in the environment, unlike an empty one, and is left as declared" {
    # A type but no value: a child gets no X, unlike after `X=`.
    run r_run 'setopt typeset_to_unset 2>/dev/null || { print -r -- no option; exit }
        e() { zache run --var X k -- tool; print -r -- ${${(f)REPLY}[2]} }
        typeset -x X; e; X=; e; unset X; typeset -x X; e; runs
        unset X; typeset -xi -Z4 X; e; runs; typeset -p X'
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    assert_output "x:unset
x:
x:unset
runs 3
x:unset
runs 3
export -iZ4 X"
}

@test "arguments are words: a 'b c' and 'a b' c are two states" {
    run r_run 'zache run k -- tool a "b c"; zache run k -- tool "a b" c; runs
        zache run k -- tool "a b" c; runs'
    assert_output "runs 2
runs 2"
}

@test "the state line and an implicit key's name are the same bytes under C and a UTF-8 locale" {
    local utf
    utf8_locale
    local calls
    text calls <<'ZSH'
zache run k -- tool é $'\xff'; runs
mk() { V=$W }
ZSH
    run r_run "$calls"'W=v; zache call -v V -- mk é
        print -r -- $_zache_part/call/*(N:t) $_zache_part/run/*(N:t)' LC_ALL=C
    assert_output --regexp "^runs 1
\\+[0-9a-f]{8} k\$"
    run r_run "$calls"'W=w; zache call -v V -- mk é; print -r -- $V' LC_ALL=$utf
    assert_output "runs 1
v"
}

@test "the producer sees the caller's locale and exported variables" {
    # POSIX, not C, to tell the caller's value from one zache would set.
    run r_run 'export LC_ALL=POSIX X="a b"
        zache run k -- tool; print -r -- "$REPLY"'
    assert_output "args:
x:a b
lc:POSIX"
}

@test "the producer gets the plain line's argv[0], whichever way the call keeps its output" {
    local z
    z=$(basename "$ZSH_TEST_BIN")
    run r_run "path=(\${ZSH_TEST:h} \$path); z=\${ZSH_TEST:t}
        zache run --cmd \$z k -- \$z -fc 'print -r -- \$0'
        print -r -- run \$REPLY
        zache run --path kp -- \$z -fc 'print -r -- \$0'
        print -r -- path \$(<\$REPLY)
        zache run --source ks -- \$z -fc 'print -r -- A0=\$0'
        source \$REPLY; print -r -- source \$A0
        mkdir -p \$HOME/zf
        zache completion --at \$HOME/zf/_a -- \$z -fc 'print -r -- \"#compdef a\"; print -r -- \"# \$0\"' 2>/dev/null
        print -r -- at \$(sed -n 2p \$HOME/zf/_a)" ZSH_TEST="$ZSH_TEST_BIN"
    assert_output "run $z
path $z
source $z
at # $z"
}

@test "a miss forks once for its producer, as the plain line: the producer is the shell's own child, on and off, with -o too" {
    bin_tool parent 'echo "#compdef parent"' 'echo $PPID'
    local off
    for off in '' 1; do
        run zsh_run "path=(\$HOME/bin \$path)
            ZACHE_DISABLE=$off
            $load_plugin
            zache run k -- parent; print -r -- run \$(( \${\${(f)REPLY}[2]} == \$\$ ))
            zache run -o \$HOME/o -- parent; print -r -- -o \$(( \${\${(f)\"\$(<\$HOME/o)\"}[2]} == \$\$ ))
            zache completion --at \$HOME/_parent -- parent 2>/dev/null
            print -r -- completion \${(M)#\${(f)\"\$(<\$HOME/_parent)\"}:#\$\$}
            print -r -- alive" </dev/null
        assert_output "run 1
-o 1
completion 1
alive"
        rm -f "$BATS_TEST_TMPDIR/home/_parent"
    done
}

@test "-o: the producer keeps the signals the user ignores, and a trap of the shell writes nothing into the file, on and off" {
    bin_tool hup 'kill -HUP $$; echo survived'
    bin_tool usr 'kill -USR1 $PPID; echo out'
    local off
    for off in '' 1; do
        run zsh_run "path=(\$HOME/bin \$path)
            ZACHE_DISABLE=$off
            $load_plugin
            trap '' HUP; trap 'print -r -- trapped' USR1
            zache run -o \$HOME/o -- hup; print -r -- \$? \$(<\$HOME/o)
            zache run -o \$HOME/o -- usr; print -r -- \$? \$(<\$HOME/o)" </dev/null
        assert_output "0 survived
trapped
0 out"
    done
}

@test "an absent producer returns 1, delivering nothing, by name or by path with --cmd" {
    run r_run 'REPLY=kept
        zache run k -- nosuch; print -r -- $? $REPLY
        zache run --cmd tool k -- $HOME/nosuch; print -r -- $? $REPLY; runs'
    assert_output "1 kept
1 kept
runs 0"
}

@test "an absent --cmd is a state: the producer runs, hits while it stays absent, misses when it comes and goes" {
    run r_run 'zache run --cmd nosuch k -- tool; print -r -- $? ${${(f)REPLY}[1]}; runs
        zache run --cmd nosuch k -- tool; runs
        print "#!/bin/sh" > $HOME/bin/nosuch; command chmod +x $HOME/bin/nosuch
        zache run --cmd nosuch k -- tool; zache run --cmd nosuch k -- tool; runs
        command rm $HOME/bin/nosuch; zache run --cmd nosuch k -- tool; runs'
    assert_output "0 args:
runs 1
runs 1
runs 2
runs 3"
}

@test "a launcher runs without --cmd, its tool no input; with --cmd, a removed tool is a new state" {
    run r_run 'zache run k -- sh -c "tool"; print -r -- $?
        zache run k2 -- /bin/sh -c "tool"; print -r -- $?; runs
        zache run k4 -- env tool >/dev/null; print -r -- $?
        zache run --cmd tool k3 -- sh -c "tool"; print -r -- $?
        command rm $HOME/bin/tool
        zache run k -- sh -c "tool"; print -r -- $?
        zache run --cmd tool k3 -- sh -c "tool" 2>/dev/null; print -r -- $?; runs'
    assert_output '0
0
runs 2
0
0
0
2
runs 4'
}

@test "a precommand word is never the producer, with --cmd too: 3, running nothing; a command file is a launcher" {
    # A launcher named command, by its path, is a file like any other.
    bin_tool command 'exec "$@"'
    run r_run 'for w in - builtin command exec noglob nocorrect; do
            zache run --cmd tool k -- $w tool 2>&1; print -r -- $?
        done; runs
        zache run k -- $HOME/bin/command tool 2>&1; print -r -- $?
        zache run --cmd tool k2 -- $HOME/bin/command tool; print -r -- $?; runs'
    local -a expected=()
    local w
    for w in - builtin command exec noglob nocorrect; do
        expected+=("zache: run: $w is a precommand word; name the tool itself" 3)
    done
    expected+=('runs 0' 0 0 'runs 2')
    assert_output "$(printf '%s\n' "${expected[@]}")"
}

@test "with --cmd, the launcher is still the producer and an input: it runs, its change reruns, its removal is 1" {
    bin_tool launch 'echo launched' 'exec tool "$@"'
    run r_run 'zache run --cmd tool k -- launch a; print -r -- $? ${${(f)REPLY}[1]}; runs
        zache run --cmd tool k -- launch a; runs
        command cp $HOME/bin/launch $HOME/bin/l2; command mv $HOME/bin/l2 $HOME/bin/launch
        zache run --cmd tool k -- launch a; runs
        command rm $HOME/bin/launch
        zache run --cmd tool k -- launch a; print -r -- $?; runs'
    assert_output "0 launched
runs 1
runs 1
runs 2
1
runs 2"
}

@test "a failing producer with --keep-failure is 2 with one line, delivers nothing, and keeps a failure record" {
    bin_tool bad 'echo run >> "$HOME/log"' 'echo partial' 'exit 3'
    run r_run 'REPLY=kept
        zache run --keep-failure --var X k -- bad; print -r -- $? $REPLY
        zache run --keep-failure --var X k -- bad; print -r -- $? $REPLY; runs
        zache status | grep -o "^  k  run failed ([^)]*)"
        export X=1
        zache run --keep-failure --var X k -- bad 2>/dev/null; print -r -- $?; runs
        printf "#!/bin/sh\necho run >> \"\$HOME/log\"\necho ok\n" > $HOME/bin/bad
        zache run --keep-failure --var X k -- bad; print -r -- $? $REPLY; runs
        zache run --keep-failure --var X k -- bad; print -r -- $? $REPLY; runs' 2>&1
    assert_line --index 0 --regexp '^zache: run: k: failed \(status 3\); '
    assert_equal "${output#*$'\n'}" "2 kept
2 kept
runs 1
  k  run failed (status 3)
2
runs 2
0 ok
runs 3
0 ok
runs 3"
}

@test "a run --source failure with --keep-failure is kept, told once, then 2 silently" {
    bin_tool bad 'echo run >> "$HOME/log"' 'exit 5'
    run r_run 'zache run --keep-failure --source k -- bad; print -r -- $?
        zache run --keep-failure --source k -- bad; print -r -- $?; runs' 2>&1
    assert_line --index 0 --regexp '^zache: run: k: failed \(status 5\); '
    assert_equal "${output#*$'\n'}" "2
2
runs 1"
}

@test "the producer's stdin is /dev/null, not the caller's, -o's too" {
    bin_tool reader 'read -r line; echo "got:$line"'
    bin_tool creader 'read -r line; echo "#compdef r"; echo "# got:$line"'
    bin_tool sreader 'read -r line; echo "R=got:$line"'
    run r_run 'print -r -- hello | { zache run k -- reader; print -r -- $? $REPLY }
        print -r -- hello | { zache run -o $HOME/o.txt -- reader; print -r -- $? $(<$HOME/o.txt) }
        print -r -- hello | { zache completion -o $HOME/_r -- creader; print -r -- $? $(sed -n 2p $HOME/_r) }
        print -r -- hello | { zache run --path kp -- reader; print -r -- $? $(<$REPLY) }
        print -r -- hello | { zache run --source ks -- sreader; print -r -- $?; source $REPLY; print -r -- R=$R }
        mkdir -p $HOME/zf
        print -r -- hello | { zache completion --at $HOME/zf/_r -- creader 2>/dev/null; print -r -- $? $(sed -n 2p $HOME/zf/_r) }'
    assert_output "0 got:
0 got:
0 # got:
0 got:
0
R=got:
0 # got:"
}

@test "an interrupted producer keeps nothing: KILL, INT and TERM, for run and completion" {
    local sig
    for sig in KILL INT TERM; do
        bin_tool killed$sig 'echo "#compdef t"' "kill -$sig \$\$"
    done
    run r_run 'for sig in KILL INT TERM; do
            zache run --keep-failure k$sig:l -- killed$sig 2>/dev/null; print -rn -- "$? "
            zache completion --keep-failure _k$sig:l -- killed$sig 2>/dev/null; print -rn -- "$? "
        done; print
        print -r -- records: $_zache_part/run/*(N) $_zache_part/comp/.*(N)'
    assert_output "2 2 2 2 2 2 
records:"
}

@test "output is delivered as \$(...) gives it: empty, a NUL, no trailing newline" {
    bin_tool nul 'printf "a\0b\n\n"'
    bin_tool empty
    bin_tool bare 'printf x'
    run r_run 'for t in nul empty bare; do
            zache run k$t -- $t; a=$REPLY
            zache run k$t -- $t
            [[ $REPLY == $a && $a == "$(command $t)" ]] && print -rn -- "$t:${#a} "
        done; print'
    assert_output 'nul:3 empty:0 bare:1 '
}

@test "an unwritable store delivers from memory with 0, telling the store line once" {
    skip_root 'root ignores a mode that denies the owner'
    run r_run 'chmod 500 $_zache_part
        zache run k -- tool; print -r -- $? ${${(f)REPLY}[1]}
        zache run k -- tool; print -r -- $?; runs
        chmod 700 $_zache_part'
    assert_output --regexp "^$store_line_re
0 args:
0
runs 2$"
}

@test "a failure record the store cannot take tells the store line, once, and the call is 2 as it fails" {
    skip_root 'root ignores a mode that denies the owner'
    bin_tool bad 'echo run >> "$HOME/log"' 'exit 3'
    run r_run 'chmod 500 $_zache_part
        zache run --keep-failure k -- bad; print -r -- $?
        zache run --keep-failure k -- bad; print -r -- $?; runs
        chmod 700 $_zache_part' 2>&1
    assert_output --regexp "^$store_line_re
zache: run: k: failed \\(status 3\\)
2
zache: run: k: failed \\(status 3\\)
2
runs 2$"
}

@test "a record not valid is a silent miss, then replaced" {
    run r_run 'zache run k -- tool
        print -rn -- "$(head -c 30 $_zache_part/run/k)" > $_zache_part/run/k
        zache run k -- tool; print -r -- $?
        zache run k -- tool; runs'
    assert_output '0
runs 2'
}

@test "a record not valid with a failure not kept: the producer's line only; the record stays, which status lists" {
    bin_tool fail 'exit "$1"'
    local call
    for call in 'zache run k -- fail 1' 'zache run --keep-failure k -- fail 126'; do
        run r_run 'zache run k -- tool
            print -rn -- "$(head -c 30 $_zache_part/run/k)" > $_zache_part/run/k'
        assert_success
        run r_run "$call; print -r -- \$?" 2>&1
        assert_line --index 0 --regexp '^zache: run: k: '
        assert_line --index 1 2
        assert_equal "${#lines[@]}" 2
        run r_run "$call; print -r -- \$?; [[ -e \$_zache_part/run/k ]] && print -r -- stays
            zache status | grep -c 'not valid'" 2>&1
        assert_line --index 0 --regexp '^zache: run: k: '
        assert_line --index 1 2
        assert_line --index 2 stays
        assert_line --index 3 1
    done
}

@test "two calls sharing a key are both correct" {
    run r_run 'zache run k -- tool 1; a=$REPLY; zache run k -- tool 2; b=$REPLY
        zache run k -- tool 1; [[ $REPLY == $a ]] && print one
        zache run k -- tool 2; [[ $REPLY == $b ]] && print two'
    assert_output "one
two"
}

@test "an array -v target is refused before the producer runs" {
    run r_run 'typeset -a o=(1); zache run -v o k -- tool; print -r -- $?; runs'
    assert_line --index 1 3
    assert_line --index 2 'runs 0'
}

@test "an option after the key is bad usage that says where options go" {
    run r_run 'zache run k --cmd tool -- tool; print -r -- $?
        zache completion _t -V X -- tool; print -r -- $?
        zache run k --; print -r -- $?
        zache completion --; print -r -- $?' 2>&1
    # Owns the whole text of the lines of an option after the key or the _name,
    # and of completion's usage line.
    assert_line --index 0 'zache: run: options come before the key: --cmd'
    assert_line --index 1 3
    assert_line --index 2 'zache: completion: options come before the _name: -V'
    assert_line --index 3 3
    assert_line --index 4 --regexp '^zache: run: takes '
    assert_line --index 5 3
    assert_line --index 6 'zache: completion: takes [<_name>] -- <command> [args...]'
    assert_line --index 7 3
    assert_equal "${#lines[@]}" 8
}

@test "a producer that did not run, 126 or 127, records nothing: run and completion run it again once it can" {
    mkdir -p "$h/interp"
    printf '#!%s/interp/sh\necho "#compdef pi"\n' "$h" > "$h/bin/pi"
    printf '#!%s/interp/nx\necho "#compdef nx"\n' "$h" > "$h/bin/nx"
    printf '#!/bin/sh\n' > "$h/interp/nx"
    chmod +x "$h/bin/pi" "$h/bin/nx"
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        nx 2>/dev/null; print -r -- plain \$?
        zache run --keep-failure k6 -- nx 2>/dev/null; print -r -- run \$?
        zache completion --keep-failure _nx -- nx 2>/dev/null; print -r -- completion \$?
        zache run --keep-failure k -- pi 2>/dev/null; print -r -- run \$?
        zache completion --keep-failure _pi -- pi 2>/dev/null; print -r -- completion \$?
        print -r -- kept \${#\${(f)\"\$(print -rl -- \$_zache_part/run/*(N) \$_zache_part/comp/.*(N))\"}}
        ln -s /bin/sh \$HOME/interp/sh
        zache run --keep-failure k -- pi; print -r -- run \$? \$REPLY
        zache completion --keep-failure _pi -- pi; print -r -- completion \$?" </dev/null
    assert_output "plain 126
run 2
completion 2
run 2
completion 2
kept 0
run 0 #compdef pi
completion 0"
}

@test "a run and a call of one key are two entries, each hitting its own record" {
    run r_run 'm=0; mk() { (( ++m )); V=v }
        zache run k -- tool; zache call -v V k -- mk; unset V; zache call -v V k -- mk
        zache run k -- tool; zache run k -- tool; runs; print -r -- calls $m
        print -r -- $_zache_part/{run,call}/k(N:h:t)'
    assert_output "runs 1
calls 1
run call"
}

@test "off: the producer runs at every call, by the same rules" {
    run r_run 'zache run k -- tool; print -r -- $?
        zache run k -- tool; runs
        zache run k -- nosuch; print -r -- $?
        zache run --cmd nosuch k -- tool; print -r -- $?; runs' ZACHE_DISABLE=1
    assert_output '0
runs 2
1
0
runs 3'
}

@test "eval of the delivered script leaves what the plain line leaves (P1)" {
    cat > "$h/bin/init" <<'SH'
#!/bin/sh
echo run >> "$HOME/log"
cat <<'ZSH'
typeset -g INIT_VAR=1
typeset -ga INIT_ARR=(a 'b c')
init_fn() { print -r -- "fn $1" }
alias ia='print alias'
setopt AUTO_CD
export INIT_EXP=yes
ZSH
SH
    chmod +x "$h/bin/init"
    run r_run 'show() {
            print -r -- "$(typeset -p INIT_VAR INIT_ARR INIT_EXP)"
            functions init_fn; alias ia; [[ -o AUTO_CD ]] && print autocd
        }
        eval "$(command init)"; plain=$(show)
        unset INIT_VAR INIT_ARR INIT_EXP; unfunction init_fn; unalias ia; unsetopt AUTO_CD
        zache run k -- init && eval "$REPLY"; a=$(show)
        unset INIT_VAR INIT_ARR INIT_EXP; unfunction init_fn; unalias ia; unsetopt AUTO_CD
        zache run k -- init && eval "$REPLY"; b=$(show)
        [[ $a == $plain && $b == $plain ]] || print -r -- "plain: $plain" "miss: $a" "hit: $b"; runs'
    assert_output "runs 2"
}

@test "an exported variable of any name but _zache... reaches the producer unchanged" {
    bin_tool env1 'printf "%s|" "$key" "$line" "$out" "$v" "$c" "$st" "$x" "$found" "$REPLY"'
    run r_run 'export key=1 line=2 out=3 v=4 c=5 st=6 x=7 found=8 REPLY=9
        zache run k -- env1; print -r -- $REPLY'
    assert_output '1|2|3|4|5|6|7|8|9|'
}

@test "off: the producer sees the caller's LC_ALL" {
    run r_run 'export LC_ALL=POSIX; zache run k -- tool; print -r -- ${${(f)REPLY}[-1]}' \
        ZACHE_DISABLE=1
    assert_output 'lc:POSIX'
}

@test "during a start, run and completion hit: the second call of each runs nothing" {
    bin_tool c 'echo run >> "$HOME/log"' 'printf "#compdef c\n_c() { : }\n"'
    run zsh_start "path=(\$HOME/bin \$path)
        $load_plugin
        zache run k -- tool a; print -r -- \$?; a=\$REPLY
        zache run k -- tool a; print -r -- \$?
        [[ \$REPLY == \$a ]] || print -r -- \"miss: \$a\" \"hit: \$REPLY\"
        zache completion _c -- c; print -r -- \$?
        zache completion _c -- c; print -r -- \$?
        print -r -- runs \$(( \$(wc -l < \$HOME/log) ))" '' </dev/null
    assert_output "0
0
0
0
runs 2"
}

@test "a failing producer without --keep-failure delivers nothing: REPLY, -v's variable and --path's REPLY stay as they were" {
    bin_tool bad 'echo out; exit 3'
    run r_run 'REPLY=kept V=old
        zache run k -- bad 2>/dev/null; print -r -- $? $REPLY
        zache run -v V kv -- bad 2>/dev/null; print -r -- $? $V
        zache run --path kp -- bad 2>/dev/null; print -r -- $? $REPLY
        zache run k -- bad 2>/dev/null; print -r -- $? $REPLY'
    assert_output "2 kept
2 old
2 kept
2 kept"
}

@test "a kept failure's line says it is kept and how to run it again, which works" {
    # Owns the whole text of the failure line of a kept failure.
    bin_tool bad 'echo run >> "$HOME/log"' 'exit 3'
    run r_run 'zache run --keep-failure k -- bad; zache run --keep-failure k -- bad; runs
        zache clean run k; zache run --keep-failure k -- bad 2>/dev/null; runs' 2>&1
    assert_output "zache: run: k: failed (status 3); later calls return 2 silently until an input changes; retry: zache clean run k
runs 1
removed run k
runs 2"
}

@test "a failure not kept says nothing of keeping: without --keep-failure, with --force, and -o's; --force keeps no failure" {
    # Owns the whole text of the failure line of a failure not kept.
    bin_tool bad 'echo run >> "$HOME/log"' 'exit 3'
    run r_run 'zache run n -- bad
        zache run --keep-failure --force f -- bad; runs
        zache run --keep-failure f -- bad 2>/dev/null; runs
        zache run -o $HOME/o -- bad 2>&1 | sed "s|[^ ]*/home/|HOME/|"' 2>&1
    assert_output "zache: run: n: failed (status 3)
zache: run: f: failed (status 3)
runs 2
runs 3
zache: run: HOME/o: failed (status 3)"
}

@test "a value forgotten: an option that took -- as its value says so, writing nothing" {
    # Owns the whole text of the line of a value that took --.
    mkdir -p "$h/w"
    run r_run 'cd $HOME/w
        for c in "call -v X --var -- f" "run --file -- tool a" "completion --cmd -- _t" "run -o -- tool" \
            "completion --at -- _t" "which -v -- tool" "run --cmd -- k -- tool a" "run --cmd -- -- tool a" \
            "call -v X --cmd -- c -- f" "run -o -- -- tool a" "call -v X -o -- -- f"; do
            zache ${=c}; print -r -- "$? $c"
        done
        print -r -- "files: $(print -r -- *(N))"' 2>&1
    assert_output "zache: call: --var needs a value: it took '--' as one
3 call -v X --var -- f
zache: run: --file needs a value: it took '--' as one
3 run --file -- tool a
zache: completion: --cmd needs a value: it took '--' as one
3 completion --cmd -- _t
zache: run: -o needs a value: it took '--' as one
3 run -o -- tool
zache: completion: --at needs a value: it took '--' as one
3 completion --at -- _t
zache: which: -v needs a value: it took '--' as one
3 which -v -- tool
zache: run: --cmd needs a value: it took '--' as one
3 run --cmd -- k -- tool a
zache: run: --cmd needs a value: it took '--' as one
3 run --cmd -- -- tool a
zache: call: --cmd needs a value: it took '--' as one
3 call -v X --cmd -- c -- f
zache: run: -o needs a value: it took '--' as one
3 run -o -- -- tool a
zache: call: -o needs a value: it took '--' as one
3 call -v X -o -- -- f
files: "
}

@test "- as a key is named by the key's rule, and as completion's name by the _name rule: 3" {
    run r_run 'zache run - k -- tool; print -r -- $?
        zache call -v X - k -- f; print -r -- $?
        zache completion - -- t; print -r -- $?' 2>&1
    assert_line --index 0 --regexp '^zache: run: a key is lower-case letters,'
    assert_line --index 1 3
    assert_line --index 2 --regexp '^zache: call: a key is lower-case letters,'
    assert_line --index 3 3
    assert_line --index 4 --regexp '^zache: completion: a _name is lower-case letters,'
    assert_line --index 5 3
    assert_equal "${#lines[@]}" 6
}

@test "an option given as the last word says it needs a value: 3; off it is 3 with one line" {
    run r_run 'for c in "which -v" "call -v X --var" "run --file" "completion --cmd" \
            "run -o" "completion --at"; do
            zache ${=c}; print -r -- "$? $c"
        done
        ZACHE_DISABLE=1 zache init; zache completion --at 2>$HOME/e; print -r -- "$? off"
        print -r -- lines $(( $(wc -l < $HOME/e) )) $(grep -c "^zache: completion: " $HOME/e)' 2>&1
    assert_output "zache: which: -v needs a value
3 which -v
zache: call: --var needs a value
3 call -v X --var
zache: run: --file needs a value
3 run --file
zache: completion: --cmd needs a value
3 completion --cmd
zache: run: -o needs a value
3 run -o
zache: completion: --at needs a value
3 completion --at
3 off
lines 1 1"
}

@test "the short names r comp c w st ex each run their subcommand" {
    bin_tool t 'echo "#compdef t"'
    run r_run 'zache r k -- tool a; print -r -- $? ${${(f)REPLY}[1]}; zache r k -- tool a; runs
        zache comp _t -- t; print -r -- $? $ZACHE_COMPLETION_DIR/*(N:t)
        mk() { V=v }; zache c -v V kc -- mk; print -r -- $? $V
        zache w -v p tool; print -r -- $? ${p:t}
        a=$(zache st); b=$(zache status)
        [[ -n $a && $a == $b ]] || print -r -- "st: $a" "status: $b"
        a=$(zache ex run k); b=$(zache explain run k)
        [[ -n $a && $a == $b ]] || print -r -- "ex: $a" "explain: $b"' 2>&1
    assert_output "0 args:a
runs 1
0 _t
0 v
0 tool"
}

@test "a line of a call by its short name names the full subcommand" {
    run r_run 'zache r K -- tool; print -r -- $?' 2>&1
    assert_line --index 0 --regexp '^zache: run: a key is lower-case letters,'
    assert_line --index 1 3
    assert_equal "${#lines[@]}" 2
}

@test "a key's length is the system's to judge: past its limit the call runs and delivers, with the system's line and the store line once" {
    run r_run 'k=${(l:300::a:)}
        zache run $k -- tool 2>$HOME/e; print -r -- $? ${+REPLY} >> $HOME/e
        sed "s|$_zache_part|P|g" $HOME/e
        zache run $k -- tool; print -r -- $? ${+REPLY}; runs' 2>&1
    assert_line --index 0 --regexp "^mv: .*: [Ff]ile name too long$"
    assert_line --index 1 --regexp '^zache: store write failed: P/run; '
    assert_line --index 2 '0 1'
    assert_line --index 3 '0 1'
    assert_line --index 4 'runs 2'
    assert_equal "${#lines[@]}" 5
}

@test "a builtin named as the producer is bad usage; a function shadowing a tool not installed is 1" {
    # Owns the whole text of the builtin producer's line.
    run r_run 'zache run -- print hi; print -r -- $?
        zache completion _p -- print; print -r -- $?
        notatool() { : }; zache run -- notatool; print -r -- $?' 2>&1
    assert_output "zache: run: print is a shell builtin, not a program on PATH; name a program
3
zache: completion: print is a shell builtin, not a program on PATH; name a program
3
1"
}

@test "a --path miss whose kept file is gone, with zache-failure of another build, keeps a new file: it needs none of it" {
    # zache-failure of another build would tell if it were loaded.
    local z=$h/z
    mkdir -p "$z"
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        $runs_fn
        zache run --path k -- tool; rm -- \$REPLY
        $other_build_fn
        other_build \$HOME/z/functions/zache-failure
        zache run --path k -- tool; print -r -- \$?; [[ -f \$REPLY ]] && print -r -- kept; runs" </dev/null 2>&1
    assert_output '0
kept
runs 2'
}

@test "a word holding a NUL runs as in the plain line, the producer getting it cut there; the call hits after, apart from the words it splits into" {
    local script
    text script <<'ZSH'
zache run -- tool $'a\0b'; print -r -- "$? $(runs)"
zache run -- tool $'a\0b'; print -r -- "$? $(runs)"
zache run -- tool a b; print -r -- "$? $(runs)"
ZSH
    run r_run "$script"
    assert_output "0 runs 1
0 runs 1
0 runs 2"
}

@test "a path option holding a NUL is bad usage: -o, --at and --file name no file the system would open" {
    local script
    text script <<'ZSH'
n=$HOME/a$'\0'b
zache run -o $n -- out x; print -r -- $?
zache completion --at $n/_t -- out x; print -r -- $?
zache run --file $n k -- out x; print -r -- $?
print -r -- $HOME/a(N)
ZSH
    run r_run "$script" 2>&1
    assert_line --index 0 --regexp "^zache: run: -o holds a NUL byte, which no path can: .*$"
    assert_line --index 1 "3"
    assert_line --index 2 --regexp "^zache: completion: --at holds a NUL byte, which no path can: .*$"
    assert_line --index 3 "3"
    assert_line --index 4 --regexp "^zache: run: --file holds a NUL byte, which no path can: .*$"
    assert_line --index 5 "3"
    assert_equal "${#lines[@]}" 6
}

@test "brew shellenv with no Homebrew: REPLY is empty, 0, and one no value can be given to is bad usage, left as it was" {
    local z=$h/z
    mkdir -p "$z"
    copy_zache "$z"
    sed "s#=/usr/local ;;#=$h/none ;;#" "$z/lib/zache-command.zsh" > "$z/new"
    mv "$z/new" "$z/lib/zache-command.zsh"
    run zsh_run '. $HOME/z/zache.plugin.zsh; OSTYPE=freebsd
        REPLY=before; zache brew shellenv; print -r -- $? "[$REPLY]"
        t() { zache brew shellenv 2>/dev/null; print -r -- $? ${${(t)REPLY}%%-*} $REPLY }
        () { local -a REPLY=(1 2); t }
        () { local -i REPLY=5; t }
        () { local -r REPLY=x; t }
        () { local -i REPLY=5; zache brew shellenv 2>&1 }'
    assert_output "0 []
3 array 1 2
3 integer 5
3 scalar x
zache: brew: REPLY is an integer-local, not a plain scalar"
}

@test "brew shellenv, run as a run: with no git index too, a failure leaves REPLY and says so, on and off, and each call runs it" {
    # A scratch copy of zache whose Homebrew prefix is in the test's home.
    local z=$h/z off n f
    mkdir -p "$z" "$h/hb/bin"
    copy_zache "$z"
    f=$z/lib/zache-command.zsh
    assert_equal "$(grep -c '^ *(\*) _zache_[a-z]*=/usr/local ;;$' "$f")" 1
    sed "s#=/usr/local ;;#=$h/hb ;;#" "$f" > "$f.new"
    mv "$f.new" "$f"
    bin_tool "$h/hb/bin/brew" \
        'echo run >> "$HOME/log"' \
        '[ ! -e "$HOME/ko" ] || { echo partial; exit 7; }' \
        'echo "B=$1-$2"'
    for off in '' 1; do
        rm -f "$h/log" "$h/ko"
        for n in 1 2; do
            run zsh_run '. $HOME/z/zache.plugin.zsh; OSTYPE=freebsd; zache brew shellenv; print -r -- $? $REPLY' ZACHE_DISABLE=$off
            assert_output '0 B=shellenv-zsh'
        done
        assert_equal "$(grep -c . "$h/log")" 2
        : > "$h/ko"
        run zsh_run '. $HOME/z/zache.plugin.zsh; OSTYPE=freebsd; REPLY=before; zache brew shellenv; print -r -- $? $REPLY' ZACHE_DISABLE=$off
        assert_output --regexp '^zache: run: brew:shellenv(:[0-9]+)?: failed \(status 7\)
2 before$'
    done
}

@test "brew shellenv: starts of several PATHs in turn each hit once made, one led by Homebrew and one led by another directory" {
    # The key holds PATH's length modulo 64: 9 characters longer, whatever $h is.
    local z=$h/z n p own=/zz-none
    mkdir -p "$z" "$h/hb/bin" "$h/hb/.git"
    copy_zache "$z"
    sed "s#=/usr/local ;;#=$h/hb ;;#" "$z/lib/zache-command.zsh" > "$z/lib/zache-command.zsh.new"
    mv "$z/lib/zache-command.zsh.new" "$z/lib/zache-command.zsh"
    : > "$h/hb/.git/index"
    bin_tool "$h/hb/bin/brew" 'echo run >> "$HOME/log"' 'echo "P=\"$PATH\""'
    for n in 1 2 3; do
        for p in '' "$h/hb/bin:$h/hb/sbin:" "$own:$h/hb/bin:$h/hb/sbin:"; do
            run zsh_run '. $HOME/z/zache.plugin.zsh; OSTYPE=freebsd; PATH=$P$PATH; zache brew shellenv; [[ $REPLY == "P=\"$PATH\"" ]]; print -r -- $?' P="$p"
            assert_output 0
        done
    done
    assert_equal "$(grep -c . "$h/log")" 3
}

@test "a run inside \$(…) or <(…) is told at its miss, as REPLY is lost there; elsewhere nothing is" {
    run r_run 'eval "$(zache run a -- tool)"; source <(zache run --source b -- tool)
        print hits; eval "$(zache run a -- tool)"; source <(zache run --source b -- tool)
        print quiet
        zache run c -- tool; (zache run d -- tool); zache run e -- tool | cat
        x=$(zache run -v v f -- tool); x=$(zache run --path g -- tool && print -r -- $REPLY)
        [[ -f $x ]] && print path
        f() { zache run h -- tool && print -r -- ${${(f)REPLY}[1]} }; print -r -- "$(f)"
'
    assert_output 'zache: run: a: the output goes to REPLY, which $(...) and <(...) lose: write the line without them, with && eval "$REPLY" after it
zache: run: b: the output goes to REPLY, which $(...) and <(...) lose: write the line without them, with && source "$REPLY" after it
hits
quiet
path
args:'
}

@test "off, a run inside \$(…) says nothing: it does the plain line's work alone" {
    ZACHE_DISABLE=1 run r_run 'x=$(zache run a -- tool); print -r -- "[$x]"' ZACHE_DISABLE=1
    assert_output '[]'
}
