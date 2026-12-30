#!/usr/bin/env bats
#
# status and what the tools share; explain.bats and clean.bats hold those
# tools.

load '../lib/test_helper.bash'
load '../lib/cli.bash'

setup() {
    cli_setup
}

@test "status lists records with their kinds and inputs, completions, and other partitions; a row with no time ends with its last word" {
    skip_root 'root reads a file of mode 000'
    run cli_run 'mkdir -p ${_zache_part:h}/${_zache_format}-old-x86_64-5.0/{run,run_src,comp,dump,tmp} ${_zache_part:h}/2-x-y-.z/other ${_zache_part:h}/mine
        chmod 700 ${_zache_part:h}/${_zache_format}-old-x86_64-5.0
        two() { typeset -ga a=(1); typeset -gA m=(k v) }
        zache call -v a -v m hk -- two 1; put sk
        put uk; chmod 000 $_zache_part/call/uk; command ln -s $HOME/nowhere $_zache_part/call/dk
        export X="a b"
        zache run --var X --var Y --file $HOME/f rk -- p "1 2"
        zache completion _t -- t
        zache completion _c -- t; print -rn x >> $_zache_part/comp/_c
        st 2>/dev/null | sed "s|$_zache_part|PART|; s|${_zache_part:h}|ROOT|" | home' Y=$'a\nb'
    assert_output "zache: on
store: ROOT
records: runs 1, calls 4, completions 2
failures remembered: 0
details:
partition: PART
lookup: path
runs: 1
  rk  run
    runs: p '1 2'
    command p: HOME/bin/p
    variable X: 'a b' in the environment
    variable Y: \$'a\\nb' in the environment
    file HOME/f: absent
calls: 4
  dk  unreadable
  hk  call
    calls: two 1
    keeps: a m
    function two: its code
  sk  call
    calls: mk
    keeps: x
    function mk: its code
  uk  unreadable
completions: 2
  _c  not valid
  _t
    runs: t
    command t: HOME/bin/t
completion failures: 0
completions --at: 0
other partitions: 1
  ${zache_format}-old-x86_64-5.0  SIZE"
}

@test "status marks a completion whose recorded file's mtime moved within one second" {
    tenth_second "$h/g"
    run cli_run 'zache completion --file $HOME/g _g -- t
        command touch -d 2023-01-01T00:00:00.2 $HOME/g
        zache status | grep -c "stale for its recorded call"'
    assert_output 1
}

@test "status marks a completion whose recorded command or file differs now; an unchanged one is not" {
    run cli_run 'cp $HOME/bin/t $HOME/bin/u; cp $HOME/bin/t $HOME/bin/x
        zache completion _t -- t; zache completion _u -- u
        zache completion _x -- x
        zache completion --file $HOME/f _f -- u
        touch -t 200001010000 $HOME/bin/t; : > $HOME/f; chmod -x $HOME/bin/x
        st | sed -n "/^completions:/,/^completion failures:/p" | home'
    assert_output "completions: 4
  _f
    stale for its recorded call; if the config no longer calls it: zache clean completion _f
    runs: u
    command u: HOME/bin/u
    file HOME/f: absent
  _t
    stale for its recorded call; if the config no longer calls it: zache clean completion _t
    runs: t
    command t: HOME/bin/t
  _u
    runs: u
    command u: HOME/bin/u
  _x
    stale for its recorded call; if the config no longer calls it: zache clean completion _x
    runs: x
    command x: HOME/bin/x
completion failures: 0"
}

# status's summary, the home as HOME and a hashed name as +H.
status_sum='sum() { zache status | sed -n "/^details:/q; /^not compiled, /d; /^records:/,\$p" | home | sed "s|+[0-9a-f]*|+H|" }'

@test "status lists each call whose tool was not on PATH, once, by its tool, command and name; not one found, nor a which, and none after a reload" {
    run cli_run "$status_sum"'
        repeat 2 zache completion _k -- gone completion zsh
        zache run a:b -- "g n"; zache run -o "$HOME/o p]" -- gone; zache run -- gone X; zache which gone
        zache run found -- p >/dev/null; sum
        source $_zache_plugin/zache.plugin.zsh; sum'
    assert_output "records: runs 1, calls 0, completions 0
failures remembered: 0
not on PATH at its line: gone (completion _k)
not on PATH at its line: gone (run +H)
not on PATH at its line: gone (run 'HOME/o p]')
not on PATH at its line: 'g n' (run a:b)
records: runs 1, calls 0, completions 0
failures remembered: 0"
}

@test "status's summary counts a section it cannot list as ?, names it not listed, and its failures ? where they may be" {
    skip_root 'root reads a directory of mode 000'
    run cli_run "$status_sum"'
        mkdir -m 000 $_zache_part/call; print -r -- "== call/"; sum; rmdir $_zache_part/call
        mkdir -m 000 $_zache_part/run; print -r -- "== run/"; sum; rmdir $_zache_part/run
        chmod 000 $_zache_part/comp; print -r -- "== comp/"; sum; chmod 700 $_zache_part/comp'
    assert_output "== call/
records: runs 0, calls ?, completions 0
failures remembered: 0
not listed: calls; see details
== run/
records: runs ?, calls 0, completions 0
failures remembered: ?
not listed: runs; see details
== comp/
records: runs 0, calls 0, completions ?
failures remembered: ?
not listed: completions; see details"
}

@test "status counts the failures when both calls and bundles are not listed, as neither holds one" {
    run cli_run "$status_sum"'
        touch $_zache_part/call $_zache_part/bundle; sum'
    assert_line 'failures remembered: 0'
    assert_line 'not listed: calls, bundles; see details'
}

@test "status's summary gives a fresh store's next step, and none once writes are refused, a store line was told or a record is kept; a --at record alone counts as a completion" {
    # In a subshell, so the later cases start with nothing told.
    skip_root 'root writes a directory of mode 500'
    run cli_run "$status_sum"'
        print -r -- "== fresh"; sum
        touch $_zache_part/tmp; print -r -- "== tmp/ a file"; sum | cut -d: -f1-3; rm $_zache_part/tmp
        mkdir -m 500 $_zache_part/tmp
        (zache run k -- p >/dev/null 2>&1; print -r -- "== a store line told"
            sum | sed "s|^\(zache: store\) .*/tmp;.*|\1 ... TMP|"); chmod 700 $_zache_part/tmp
        zache completion _ok -- t; print -r -- "== a completion"; sum
        zache clean --all >/dev/null; mkdir -p $HOME/at
        zache completion --at $HOME/at/_t -- t >/dev/null 2>&1; print -r -- "== a --at record"; sum'
    assert_output "== fresh
records: runs 0, calls 0, completions 0
failures remembered: 0
no records yet: add a zache line to your .zshrc (see the README quick start)
if it has one: its tool failed (status 2), or this shell did not run the line
== tmp/ a file
records: runs 0, calls 0, completions 0
failures remembered: 0
writes: refused: the store's tmp directory is not a directory
== a store line told
records: runs 0, calls 0, completions 0
failures remembered: 0
zache: store ... TMP
== a completion
records: runs 0, calls 0, completions 1
failures remembered: 0
== a --at record
records: runs 0, calls 0, completions 1
failures remembered: 0"
}

@test "status's summary of failures: one's retry by its key, hashed name or --at path; several by the forms" {
    tools_setup
    run cli_run "$status_sum"'
        one() { sum | sed "s/^\(failures remembered: 1\); .*\(retry: \)/\1 ... \2/" }
        zache run --keep-failure boom -- bad 2>/dev/null; print -r -- "== a key"; one
        zache clean run boom >/dev/null
        zache run --keep-failure -- bad A 2>/dev/null; print -r -- "== an implicit key"; one
        zache clean run "+*" >/dev/null
        zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null; print -r -- "== a --at place"; one
        zache run --keep-failure boom -- bad 2>/dev/null; zache run --keep-failure -- bad A 2>/dev/null
        zache run --keep-failure ok -- tool; print -r -- "== three"; sum'
    # Owns the whole text of the summary of several failures.
    assert_output "== a key
records: runs 0, calls 0, completions 0
failures remembered: 1 ... retry: zache clean run boom
== an implicit key
records: runs 0, calls 0, completions 0
failures remembered: 1 ... retry: zache clean run +H
== a --at place
records: runs 0, calls 0, completions 0
failures remembered: 1 ... retry: zache clean completion HOME/zf/_b
== three
records: runs 1, calls 0, completions 0
failures remembered: 3; fix each cause, then retry: zache clean run KEY, or zache clean completion NAME or PATH (each listed under details)"
}

@test "status's summary of one failure says its retry as the call does: an earlier file that serves is removed too" {
    # Owns the whole text of status's summary of one failure.
    tools_setup
    run cli_run "$status_sum"'
        zache completion --keep-failure _zt -- tool "#compdef zt"
        zache completion --keep-failure _zt -- bad 2>/dev/null; sum'
    assert_output "records: runs 0, calls 0, completions 1
failures remembered: 1; later calls return 2 silently until an input changes (the earlier file serves); retry, also removing it: zache clean completion _zt"
}

@test "status and explain report each entry by itself: one not valid before a valid one, a present file, a state line this zache does not read" {
    touch "$h/g"
    bin_tool "$h/bin/no" 'exit 1'
    run cli_run "$put_record_fn"'
        zache run --keep-failure ra -- p; print -n x >> $_zache_part/run/ra
        zache run --keep-failure --file $HOME/g rb -- p
        rec_of r junk w "" > $_zache_part/run/rc
        rec_of r "@1"$'\'\\t\''"p"$'\'\\t\''"c x" w "" > $_zache_part/run/rd
        put ca; print -n x >> $_zache_part/call/ca; put cb
        zache completion --keep-failure _a -- t; print -n x >> $_zache_part/comp/_a
        zache completion --keep-failure _b -- t
        zache completion --keep-failure _fa -- no 2>/dev/null; print -n x >> $_zache_part/comp/._fa
        zache completion --keep-failure _fb -- no 2>/dev/null
        st | sed -n "/^runs:/,\$p" | home
        zache explain run rc; zache explain run rd'
    assert_output "runs: 4
  ra  not valid
  rb  run
    runs: p
    command p: HOME/bin/p
    file HOME/g
  rc  run
    (a state line this zache does not read)
  rd  run
    (a state line this zache does not read)
calls: 2
  ca  not valid
  cb  call
    calls: mk
    keeps: x
    function mk: its code
completions: 2
  _a  not valid
  _b
    runs: t
    command t: HOME/bin/t
completion failures: 2
  _fa  not valid
  _fb  failed (status 1)
    runs: no
    command no: HOME/bin/no
completions --at: 0
other partitions: 0
run rc: a state line this zache does not read
run rd: a state line this zache does not read"
}

@test "status shows a --cmd recorded absent as absent, never as a completion's staleness" {
    run cli_run 'zache call -v x --cmd tl ka -- mk; zache completion --cmd tl _t -- t
        st | grep -v "^    function " | grep -E -A3 "^  (ka|_t)" | sed "/^--\$/d" | home'
    assert_output "  ka  call
    calls: mk
    keeps: x
    command tl: absent
  _t
    runs: t
    command t: HOME/bin/t
    command tl: absent"
}

@test "a record of a type its directory's subcommand never writes is not valid, to status and explain alike" {
    # A record of one kind is not valid in another's directory.
    run cli_run 'put k; mkdir -p $_zache_part/run $_zache_part/comp
        command cp $_zache_part/call/k $_zache_part/run/k
        command cp $_zache_part/call/k $_zache_part/comp/._z
        zache explain run k; zache explain call k | head -1; zache explain completion _z
        st | grep -E "^  (k|_z) "'
    assert_line --index 0 --partial "run k: not valid"
    assert_line --index 1 --partial "call k: current for the recorded call"
    assert_line --index 2 --partial "completion _z: not valid"
    assert_line --index 3 "  k  not valid"
    assert_line --index 4 "  k  call"
    assert_line --index 5 "  _z  not valid"
    assert_equal "${#lines[@]}" 6
}

@test "an entry is what the listing shows: a dangling symlink in run/ or comp/ is unreadable to explain, removed by clean" {
    run cli_run 'put a; mkdir $_zache_part/run; command ln -s $HOME/nowhere $_zache_part/run/dl
        keys; zache explain run dl
        zache clean run "dl*"; print -r -- $?; keys
        mkdir -p $_zache_part/comp; command ln -s $HOME/nowhere $_zache_part/comp/_dl
        zache explain completion _dl
        command ln -s $HOME/nowhere $_zache_part/comp/._df
        zache explain completion _df
        mkdir -m 700 $HOME/zf; zache completion --keep-failure --at $HOME/zf/_q -- false 2>/dev/null
        f=($_zache_part/comp/.+*); command rm $f; command ln -s $HOME/nowhere $f
        zache explain completion --at $HOME/zf/_q | home'
    assert_line --index 0 "dl"
    assert_line --index 1 "a"
    assert_line --index 2 --partial "run dl: unreadable"
    assert_line --index 3 "removed run dl"
    assert_line --index 4 "0"
    assert_line --index 5 "a"
    assert_line --index 6 --partial "completion _dl: unreadable"
    assert_line --index 7 --partial "completion _df: unreadable"
    assert_line --index 8 --partial "completion --at HOME/zf/_q: unreadable"
    assert_equal "${#lines[@]}" 9
}

@test "a run failure record reads its body as a status, 0 too: only a completion's 0 means output not #compdef" {
    bin_tool "$BATS_TEST_TMPDIR/home/bin/bad" 'exit 3'
    run cli_run "$put_record_fn"'
        zache run --keep-failure rk -- bad 2>/dev/null
        put_record $_zache_part/run/rk 0
        zache status | grep "^  rk  " | sed "s/  [0-9-]* [0-9:]*\$//"
        zache explain run rk | head -1' 2>&1
    assert_line -n 0 '  rk  run failed (status 0)'
    assert_line -n 1 --regexp '^run rk: failed \(status 0\)'
    assert_equal "${#lines[@]}" 2
}

# Failures of a run, a completion, one printing no #compdef, and one of
# another state beside its valid file.
failures='printf "#!/bin/sh\nexit 3\n" > $HOME/bin/bad; chmod +x $HOME/bin/bad
    printf "#!/bin/sh\necho script\n" > $HOME/bin/s; chmod +x $HOME/bin/s
    { zache run --keep-failure rk -- bad; zache completion --keep-failure _b -- bad
      zache completion --keep-failure _s -- s; zache completion --keep-failure _t -- t
      zache completion --keep-failure --var X _t -- bad } 2>/dev/null
'

@test "status lists failure records: a run's among the runs, a completion's under completion failures, one beside a valid file said so" {
    run cli_run "$failures"'
        st | sed -n "/^runs/,/^other/p" | home' 2>&1
    assert_output "runs: 1
  rk  run failed (status 3)
    runs: bad
    command bad: HOME/bin/bad
calls: 0
completions: 1
  _t
    runs: t
    command t: HOME/bin/t
completion failures: 3
  _b  failed (status 3)
    runs: bad
    command bad: HOME/bin/bad
  _s  failed (output not #compdef)
    runs: s
    command s: HOME/bin/s
  _t  failed (status 3); a valid file of another state is beside it, which a call of that state uses (zache explain judges both against now)
    runs: bad
    command bad: HOME/bin/bad
    variable X: not in the environment
completions --at: 0
other partitions: 0"
}

@test "explain says failed for a failure record, with its retry; a valid file beside a failure of another state is current" {
    # Owns the whole text of the failed verdict.
    run cli_run "$failures"'
        zache explain run rk | home
        zache explain completion _b | head -2; zache explain completion _s | head -1
        zache explain completion _t | head -1' 2>&1
    brief current
    assert_output "run rk: failed (status 3) for the recorded call; later calls return 2 silently until an input changes; retry: zache clean run rk, or --force once
  call: zache run --keep-failure rk -- bad
  command bad: HOME/bin/bad, unchanged
completion _b: failed (status 3) for the recorded call; later calls return 2 silently until an input changes; retry: zache clean completion _b, or --force once
  call: zache completion --keep-failure _b -- bad
completion _s: failed (output not #compdef) for the recorded call; later calls return 2 silently until an input changes; retry: zache clean completion _s, or --force once
completion _t: current for the recorded call"
}

@test "clean names and removes failure records: a completion's with its valid file by a pattern, the rest by --all" {
    run cli_run "$failures"'
        zache clean completion "_[bt]"
        zache clean --all; print -r -- left: $_zache_part/comp/.*(N:t)' 2>&1
    assert_output "removed completion _t
removed completion failure _b
removed completion failure _t
removed run rk
removed completion failure _s
left:"
}

@test "a root named with a trailing slash or // keeps this shell's partition from clean --others" {
    run zsh_run "zstyle ':zache:' dir '$BATS_TEST_TMPDIR/home/.cache//st/'; $load_plugin
        print -r -- \$_zache_part
        mk() { typeset -g x=v }
        zache call -v x k -- mk; zache clean --others; print -r -- \$_zache_part/call/*(N:t)" </dev/null
    assert_output --regexp '^/[^ ]*[^/]/\.cache/st/'"$zache_format"'-[^/]*
removed nothing: no other partition zache can remove
k$'
}

@test "a word that does not parse is a name for clean, and the caller goes on" {
    run cli_run 'put k
        zache clean call "("; print -r -- $?; zache clean completion "[z"; print -r -- $?; keys'
    assert_output "matched nothing: call '('
0
matched nothing: completion '[z'
0
k"
}

@test "the CLI leaves REPLY and the caller's variables of its former names alone" {
    run cli_run 'put k; zache completion _t -- t
        REPLY=mine f=F key=K line=L names=N
        zache status >/dev/null; zache clean call nothing >/dev/null; zache explain call k >/dev/null
        print -r -- $REPLY $f $key $line $names'
    assert_output "mine F K L N"
}

@test "off, status, explain and clean tell why and return 2, whatever their words; help and --version answer as on" {
    local w
    run usage_run "$load_plugin" '' status 'explain run k' 'clean --all' \
        'explain run K' 'explain completion K' -- ZACHE_DISABLE=1
    assert_line --index 0 '2|1|zache: status: off: ZACHE_DISABLE is set|'
    assert_line --index 1 '2|1|zache: explain: off: ZACHE_DISABLE is set|'
    assert_line --index 2 '2|1|zache: clean: off: ZACHE_DISABLE is set|'
    assert_line --index 3 '2|1|zache: explain: off: ZACHE_DISABLE is set|'
    assert_line --index 4 '2|1|zache: explain: off: ZACHE_DISABLE is set|'
    assert_equal "${#lines[@]}" 5
    for w in help 'help call' 'run --help' 'call -h' 'status -h' 'clean run -h' 'compile --help' 'init -h' --version; do
        run zsh_run "$load_plugin; zache $w; print -r -- \$?" ZACHE_DISABLE=1
        assert_line 0
        assert_output "$(zsh_run "$load_plugin; zache $w; print -r -- \$?")"
    done
    styles="zstyle ':zache:' host -bad" run cli_run 'zache status; print -r -- $?'
    assert_line --index 1 --regexp "^zache: status: off: .*host name.*"
    assert_line --index 2 2
}

@test "off, explain of any words runs nothing and is 2, a whole call's words and -o too; functions/zache-explain is not loaded" {
    # The producer and the function log a run.
    bin_tool "$h/bin/t" 'echo ran >> "$HOME/log"'
    run zsh_run "path=(\$HOME/bin \$path); $load_plugin
        f() { print ran >> \$HOME/log }
        for a in 'run k -- t' 'run --source k -- t' 'completion _t -- t' 'call -v x k -- f' \\
                'run --nope -- t' 'run -o \$HOME/o -- t'; do
            zache explain \${(Q)\${(z)a}} >/dev/null 2>&1; print -rn -- \"\$? \"
        done
        print; print -r -- \"log: \$(cat \$HOME/log 2>/dev/null)\"
        print -r -- zache-explain: \${+functions[zache-explain]}" ZACHE_DISABLE=1 </dev/null
    assert_output "2 2 2 2 2 2 
log: 
zache-explain: 0"
}

@test "a tool is loaded at its first use, from the plugin's functions/, never from fpath" {
    run cli_run 'print -r -- at the start: $+functions[zache-status] $+functions[zache-records]
        mkdir $HOME/fp; print "print fpath" > $HOME/fp/zache-status
        fpath=($HOME/fp $fpath)
        zache status | head -1'
    assert_output "at the start: 0 0
zache: on"
}

@test "the CLI is bad usage with arguments it does not take" {
    run cli_run 'for a in "status x" explain "explain run a b" "explain -- run a" "explain a b"; do
            zache ${=a} 2>&1 | sed "s/\(subcommand: a\);.*/\1/"; print -r -- $pipestatus[1]
        done'
    assert_output "zache: status: takes no arguments
3
zache: explain: takes run|call|completion <key>, or completion --at <path>
3
zache: explain: takes run|call|completion <key>, or completion --at <path>
3
zache: explain: takes run|call|completion <key>, or completion --at <path>
3
zache: explain: unknown subcommand: a
3"
}

@test "this shell's partition under another spelling is never listed or removed" {
    # Only where the file system ignores case.
    mkdir "$BATS_TEST_TMPDIR/Case"
    [[ -d $BATS_TEST_TMPDIR/case ]] || skip 'the file system tells case apart'
    styles="zstyle ':zache:' host h1" run cli_run 'put k'
    styles="zstyle ':zache:' host H1" run cli_run 'zache status | grep "^other partitions"
        zache clean --others; print -r -- $?
        keys'
    assert_output "other partitions: 0
removed nothing: no other partition zache can remove
0
k"
}

@test "this shell's partition made again under it is never listed or removed" {
    # The partition is moved away and made again by another shell.
    run cli_run 'put k
        command mv $_zache_part $HOME/gone
        env -i HOME=$HOME PATH=$PATH ZACHE_ROOT=$ZACHE_ROOT \
            $ZSH_TEST_BIN -f -c ". \$ZACHE_ROOT/zache.plugin.zsh
                mk2() { typeset -g x=\$V }; V=new; zache call -v x k -- mk2"
        zache status | grep "^other partitions"
        zache clean --others; print -r -- $?
        mk2() { typeset -g x=$V }; V=v
        unset x; zache call -v x k -- mk2; print -r -- $x' ZSH_TEST_BIN="$ZSH_TEST_BIN"
    assert_output "other partitions: 0
removed nothing: no other partition zache can remove
0
new"
}

@test "status repeats the store line once this shell told it, and not before, a line for each directory told" {
    skip_root 'root writes a directory of mode 500'
    run cli_run 'problems() {
            zache status | sed -n "/^zache: store/p; /^details:/q" |
                sed "s|$_zache_part|PART|; s|^\(zache: store\) .* \(PART/[a-z_]*\);.*|\1 ... \2|"
            print -r -- -
        }
        put k
        problems
        chmod 500 $_zache_part/call
        put k2 2>/dev/null; print -r -- $?
        problems
        mkdir -p $_zache_part/run; chmod 500 $_zache_part/run
        zache run r -- p >/dev/null 2>&1; print -r -- $?
        problems
        chmod 700 $_zache_part/call $_zache_part/run'
    assert_output "-
0
zache: store ... PART/call
-
0
zache: store ... PART/call
zache: store ... PART/run
-"
}

@test "status shows an implicit key by its producer with its hashed name, and a --at failure by its place" {
    tools_setup
    run cli_run 'zache run --keep-failure -- tool "a b" c; zache run --keep-failure k -- tool x
        zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null
        st | sed -n -e "/^runs:/,/^calls:/p" -e "/^completion failures:/,/^other/p" |
            home | grep -v "^    command"'
    assert_output --regexp "^runs: 2
  \+[0-9a-f]{8}  -- tool 'a b' c  run
    runs: tool 'a b' c
  k  run
    runs: tool x
calls: 0
completion failures: 1
  HOME/zf/_b  failed \(status 4\)
    runs: bad
completions --at: 0
other partitions: 0$"
}

@test "status never opens a --at failure's P that is no regular file: a FIFO there leaves it listed, never blocking" {
    tools_setup
    run cli_run 'zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null
        mkfifo $HOME/zf/_b
        st | sed -n "/^completion failures:/,/^other/p" | home | grep -v "^    command"'
    assert_output "completion failures: 1
  HOME/zf/_b  failed (status 4)
    runs: bad
completions --at: 0
other partitions: 0"
}

@test "status quotes the text a record holds: a failure's status with a control byte is shown quoted" {
    # A damaged record must send the terminal no escape.
    run cli_run "$put_record_fn"'
        zache run k -- p
        local b
        printf -v b "3\e[31m"
        put_record $_zache_part/run/k $b x
        zache status | grep "^  k "'
    assert_output --partial "  k  run failed (status \$'3\\C-[[31m')  "
}

@test "status quotes a --var's every word from the record: a float's exact value and the type word" {
    local script
    text script <<'EOS'
typeset -F2 F=1.5; g() { typeset -g Y=1 }
zache call -V F -v Y kf -- g
local LC_ALL=C r f=$_zache_part/call/kf a b
r=$(rec_part $f state)
# In variables: zsh after 5.9 matches such quoting in a pattern otherwise.
a="\$'1.5'" b="\$'\\e[31mX'"
r=${r/$a/$b}
a="\$'float'" b="\$'\\e[1mfloat'"
r=${r/$a/$b}
put_record $f "$(rec_part $f body; print -n .)" "" $r
zache status | grep "variable F"
EOS
    run cli_run "$put_record_fn
$script"
    assert_output "    variable F: 1.50, exactly \$'\\C-[[31mX' (\$'\\C-[[1mfloat')"
}

@test "status quotes a declared-unset --var's type word" {
    local script
    text script <<'EOS'
setopt typeset_to_unset 2>/dev/null || { print -r -- no option; exit }
typeset -x Z; zache call -v x --var Z kz -- mk
local LC_ALL=C r f=$_zache_part/call/kz a b
r=$(rec_part $f state)
a="\$'scalar-export'" b="\$'\\e[1mscalar-export'"
r=${r/$a/$b}
put_record $f "$(rec_part $f body; print -n .)" "" $r
zache status | grep "variable Z"
EOS
    run cli_run "$put_record_fn
$script"
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    assert_output "    variable Z: unset (declared \$'\\C-[[1mscalar-export')"
}

@test "status names a variable by its reader: a producer's -l or -u text as assigned and how the environment holds it, a call's as assigned and its type" {
    run cli_run 'typeset -xu Y=abc; typeset -xl W=ABC
        zache run --var Y --var W kl -- p; zache call -v x --var Y --var W kc -- mk
        zache status | grep "variable [YW]"; env | grep "^[YW]=" | sort'
    assert_output "    variable Y: abc in the environment, in upper case
    variable W: ABC in the environment, in lower case
    variable Y: abc (scalar-upper-export)
    variable W: ABC (scalar-lower-export)
W=abc
Y=ABC"
}

@test "every entry status lists is removed by clean, named by its pasted name and told by its label" {
    # Every kind of entry, its name pasted from status to clean. A key may
    # equal an implicit key's command.
    tools_setup
    mkdir -p "$h/s f[1]"
    chmod 755 "$h/s f[1]"
    run cli_run 'setopt extended_glob
        zache run --keep-failure k -- tool k; zache run --keep-failure -- tool "a[1]" "*"
        zache run --keep-failure tool -- tool; zache run --keep-failure -- tool A
        mk() { typeset -g x=v }
        unset x; zache call -v x c -- mk; unset x; zache call -v x -- mk A
        unset x; zache call -v x mk -- mk
        zache completion --keep-failure _t -- t; zache completion --keep-failure _f -- bad 2>/dev/null
        zache completion --keep-failure --at "$HOME/s f[1]/_w" -- bad 2>/dev/null
        typeset -A sub=(runs run calls call completions completion
            "completion failures" completion)
        typeset -A kind=(runs run calls call completions completion
            "completion failures" "completion failure")
        local sec= line label paste out n=0
        for line in "${(@f)$(zache status)}"; do
            if [[ $line == (#b)([a-z\ -]##):\ <-> ]]; then
                sec=$match[1]; continue
            fi
            [[ -n ${sub[$sec]-} && $line == "  "[^\ ]* ]] || continue
            line=${line#  }
            if [[ $line == +[0-9a-f](#c8)\ \ --\ * ]]; then
                paste=${line%% *}; label="$paste  ${${line#*  }%%  *}"
            else
                label=${line%%  *}; paste=${(Q)label}
            fi
            out=$(zache clean $sub[$sec] "$paste" 2>&1)
            n=$(( n + 1 ))
            [[ $out == "removed $kind[$sec] $label" ]] ||
                print -r -- "$sec: pasted ${(q+)paste}: $out (status shows $label)"
        done
        print -r -- "entries $n"
        zache status | grep -c "^  [^ ]"'
    assert_output "entries 10
0"
}

@test "a --at call's failure lines name P as given, a failed write too" {
    tools_setup
    bin_tool "$h/bin/t" 'echo "#compdef t"'
    run cli_run 'ln -s $HOME $HOME/hl; mkdir $HOME/zf/o; chmod 777 $HOME/zf/o
        l=$(zache completion --keep-failure --at $HOME/hl/zf/_b -- bad 2>&1); print -r -- ${l//$HOME/\~}
        zache explain completion --at $HOME/hl/zf/_b | head -1 | sed "s|$HOME|~|g"
        eval ${l##*; retry: } | home
        zache completion --keep-failure --at $HOME/hl/zf/o/_t -- t 2>&1 | sed "s|$HOME|~|g"
        mkdir $HOME/zf/_w
        zache completion --keep-failure --at $HOME/hl/zf/_w -- t 2>&1 | sed "s|$HOME|~|g"'
    assert_line --index 0 --partial "zache: completion: ~/hl/zf/_b: failed (status 4)"
    assert_line --index 0 --partial "retry: zache clean completion ~/hl/zf/_b"
    assert_line --index 1 --partial "completion --at ~/hl/zf/_b: failed (status 4) for the recorded call"
    assert_line --index 1 --partial "retry: zache clean completion ~/hl/zf/_b, or --force once"
    assert_line --index 2 "removed completion failure HOME/zf/_b"
    assert_line --index 3 --partial "zache: completion: updated ~/hl/zf/o/_t"
    assert_line --index 4 "zache: completion: cannot write ~/hl/zf/_w: it is a directory"
    assert_equal "${#lines[@]}" 5
}

@test "status says a run record whose kept file is gone as explain does; a cut record listed after it is not valid" {
    # sz's read fails after its header, so sk's body must not stand in for it.
    tools_setup
    run cli_run 'zache run --source sk -- tool x >/dev/null; rm $REPLY
        zache run --path sz -- tool y >/dev/null
        print -rn -- "$(head -c 30 $_zache_part/run/sz)" > $_zache_part/run/sz
        zache status | grep -E "^  s[kz]  " | sed "s/  [0-9-]* [0-9:]*\$//"' 2>&1
    assert_output "  sk  its kept file cannot be found or reached (removed outside zache, or past a path limit)
  sz  not valid"
}

@test "a kept failure's retry is one text in the call's line, explain's and status's; each pasted removes the record" {
    tools_setup
    bin_tool "$h/bin/fl" 'exit 4'
    mkdir -p "$h/a[1]"
    run cli_run 'p=${HOME:P}/a\[1\]/_q
        for from in call explain status; do
            zache completion --keep-failure --at $p -- fl 2>$HOME/err
            c=${"$(<$HOME/err)"##*; retry: }
            e=${${"$(zache explain completion --at $p)"%%, or --force once*}##*; retry: }
            s=${"$(zache status | grep "^failures remembered")"##*retry: }
            # same: the retry the call told.
            print -r -- "${e/#$c/same} ${s/#$c/same}"
            case $from in
                (call) r=$c ;;
                (explain) r=$e ;;
                (status) r=$s ;;
            esac
            eval $r | sed "s|.*/a|a|"; zache status | grep -c "_q"
        done
        print -r -- ${c/${HOME:P}/HOME}' 2>&1
    assert_output "same same
a[1]/_q'
0
same same
a[1]/_q'
0
same same
a[1]/_q'
0
zache clean completion 'HOME/a[1]/_q'"
}

@test "the tools read a --at place as a call does: under a directory others can write, P is read" {
    tools_setup
    run cli_run 'zache completion --keep-failure --at $HOME/zf/_t -- t 2>/dev/null
        zache completion --keep-failure --var X --at $HOME/zf/_t -- bad 2>/dev/null
        chmod 777 $HOME/zf
        zache explain completion --at $HOME/zf/_t; print -r -- $?
        zache status | grep -c "valid file of another state"
        chmod 755 $HOME/zf
        zache status | grep -c "valid file of another state"' 2>&1
    assert_line --index 0 --regexp "^completion --at .*/zf/_t: current for the recorded call; .*$"
    assert_line --index 1 --regexp "^  call: zache completion --keep-failure --at .*/zf/_t -- t$"
    assert_line --index 2 --regexp "^  command t: .*/home/bin/t, unchanged$"
    assert_line --index 3 --regexp "^  file .*/zf/_t: as zache wrote it, unchanged$"
    assert_line --index 4 "  a failure is kept beside it, of another call or state, not read by the recorded call"
    assert_line --index 5 --regexp "^0$"
    assert_line --index 6 --regexp "^1$"
    assert_line --index 7 --regexp "^1\$"
    assert_equal "${#lines[@]}" 8
}

@test "a store directory that cannot be read is named by status, clean and explain, never listed as empty" {
    skip_root 'root reads a directory of mode 000'
    run cli_run 'zache run k -- p; zache run k2 -- p
        chmod 000 $_zache_part/run
        zache status | grep "^runs"
        zache clean run --all; print -r -- "clean run $?"
        zache explain run k; print -r -- "explain $?"
        chmod 700 $_zache_part/run; print -r -- $_zache_part/run/*(N:t)' 2>&1
    assert_output --regexp "^runs: not listed: the store's run directory cannot be read: .*/run
zache: clean: the store's run directory cannot be read: .*/run
clean run 2
zache: explain: the store's run directory cannot be read: .*/run
explain 2
k k2$"
}

@test "status shows a kept run's size, and status and explain tell its kept file removed, by the body the record holds" {
    # Owns the whole text of the verdict of a run whose kept file is gone.
    tools_setup
    run cli_run 'zache run --path k -- tool x=1 >/dev/null
        zache run --source ks -- tool x=1 >/dev/null
        zache status | grep -E "^  ks? "
        rm $_zache_part/run_src/k@*
        zache explain run k | head -1
        zache status | grep -E "^  k "' 2>&1
    assert_line --index 0 --regexp '^  k  run --path \(4 bytes\)  [0-9-]+ [0-9:]+$'
    assert_line --index 1 --regexp '^  ks  run --source \(4 bytes\)  [0-9-]+ [0-9:]+$'
    assert_line --index 2 'run k: its kept file cannot be found or reached (removed outside zache, or past a path limit); the next call produces it again'
    assert_line --index 3 --regexp '^  k  its kept file cannot be found or reached \(removed outside zache, or past a path limit\)  [0-9-]+ [0-9:]+$'
    assert_equal "${#lines[@]}" 4
}

@test "status says when each record was written, a kept failure too" {
    run cli_run 'print -r -- "#!/bin/sh
exit 3" > $HOME/bad; chmod +x $HOME/bad
        zache run --keep-failure rk -- $HOME/bad 2>/dev/null
        put ck
        touch -t 202301020304.05 $_zache_part/run/rk
        touch -t 202211100908.07 $_zache_part/call/ck
        zache status'
    assert_line '  rk  run failed (status 3)  2023-01-02 03:04:05'
    assert_line '  ck  call  2022-11-10 09:08:07'
}
