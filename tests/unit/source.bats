#!/usr/bin/env bats
#
# run --path, --source, --force and --keep-failure: an output kept as a file.
# The producer logs each run to $HOME/log.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin"
    # Checks what `source` must give: an alias and a function of the caller's,
    # %x, a top-level return with STOP. FAIL fails it.
    cat > "$h/bin/gen" <<'SH'
#!/bin/sh
echo run >> "$HOME/log"
[ -n "$FAIL" ] && exit 3
cat <<'ZSH'
typeset -g G_LOADED=1
greet
[[ ${(%):-%x} == $REPLY ]] && print -r -- x-ok
[[ -n $STOP ]] && return 0
print -r -- after
ZSH
SH
    bin_tool bad 'echo run >> "$HOME/log"' 'echo "if then ("'
    bin_tool vgen 'echo "V=$V"'
    chmod +x "$h/bin/gen"
}

s_run() {
    zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn
        greet() { print -r -- FUNC }
        alias greet='print -r -- ALIAS'
        $1" "${@:2}" </dev/null
}

@test "--source: a hit sources the kept file, by its .zwc: no caller alias, %x the file, a top-level return ending the script only" {
    run s_run 'zache run --source k -- gen && source "$REPLY"; print -r -- st=$? G=$G_LOADED
        zache run --source k -- gen && source "$REPLY"
        [[ $REPLY == $_zache_part/run_src/k@* && -f $REPLY.zwc &&
           ! $REPLY -nt $REPLY.zwc ]] && print -r -- kept
        STOP=1
        zache run --source k -- gen && source "$REPLY"
        print -r -- went on
        runs'
    assert_output "FUNC
x-ok
after
st=0 G=1
FUNC
x-ok
after
kept
FUNC
x-ok
went on
runs 1"
}

@test "--source: off gives a file outside the store holding the output, the store untouched" {
    run s_run 'REPLY=kept; zache run --source k -- vgen; print -r -- $? $(<$REPLY)
        [[ $REPLY == $HOME/.cache/zache-off/run/*.$$.* ]] && print -r -- private
        print -r -- store: $HOME/.cache/zache(N)' ZACHE_DISABLE=1 V=v
    assert_output '0 V=v
private
store:'
}

@test "--source: an output zcompile cannot parse is 2, REPLY untouched, nothing kept" {
    run s_run 'REPLY=kept; zache run --source k -- bad; print -r -- $? $REPLY
        zache run --source k -- bad 2>/dev/null; runs
        print -r -- left: $_zache_part/{run,run_src,tmp}/*(N)'
    assert_output 'zache: run: k: zcompile cannot compile the output; nothing is kept
2 kept
runs 2
left:'
}

@test "--source: under --force an output zcompile cannot parse is 2 and leaves the state's earlier file, which the next call hits" {
    bin_tool cg 'echo run >> "$HOME/log"' 'cat "$HOME/cfg"'
    run s_run 'print "print good" >$HOME/cfg; zache run --source k -- cg; held=$REPLY
        print "if then ((" >$HOME/cfg
        zache run --force --source k -- cg 2>/dev/null; print -r -- $?
        zache run --source k -- cg; print -r -- $? $(<$REPLY)
        [[ $REPLY == $held && -s $held.zwc ]] && print -r -- same; runs'
    assert_output '2
0 print good
same
runs 2'
}

@test "--source: a miss parses its output once: only one zcompile refuses is parsed again, to tell why" {
    run s_run 'functions[parses]=$functions[_zache_code_parses]
        _zache_code_parses() { print -r -- again; parses "$@" }
        zache run --source k -- vgen; print -r -- $? $(<$REPLY)
        zache run --source --force k -- vgen; print -r -- $?
        zache run --source bad -- echo "if true; then" 2>/dev/null; print -r -- $?
        print -r -- tmp: $_zache_part/tmp/*(N)' V=v
    assert_output '0 V=v
0
again
2
tmp:'
}

@test "--source: shells of one state write a .zwc of one size, whatever their pid and count, so each one's record holds for the other's file" {
    run s_run 'n=$_zache_part/tmp/$_zache_tmp_host.$$. ; mkdir -p $_zache_part/tmp
        zache run --source k -- vgen; z=$REPLY.zwc; zstat -A a +size $z
        # The tenth name is one digit longer, as a longer pid is.
        for i in {1..9}; do : > $n$i; done
        for v in 1 22 333 4444; do
            zache run --source --force $v -- vgen; zstat -A a +size $REPLY.zwc
            command rm $n<1-9>; zache run --source --force $v -- vgen; zstat -A b +size $REPLY.zwc
            print -r -- $(( a[1] == b[1] ))
            for i in {1..9}; do : > $n$i; done
        done' V=v
    assert_output '1
1
1
1'
}

@test "--source: what an interrupted compile left in tmp/ does not fail the shell's next miss" {
    run s_run 'mkdir -p $_zache_part/tmp
        for i in .d .zwc; do
            mkdir $_zache_part/tmp/$_zache_tmp_host.$$.1$i
            zache run --source k$i -- vgen; print -r -- $? ${REPLY:h:t} $(<$REPLY)
        done' V=v
    assert_output '0 run_src V=v
0 run_src V=v'
}

@test "--source: an interrupt at the compile leaves nothing of it in tmp/, nor a record" {
    # Interactive, where an interrupt ends the line and not the shell.
    run env -i HOME="$h" PATH="$h/bin:/usr/bin:/bin" V=v \
        ZACHE_ROOT="$ZACHE_ROOT" "$ZSH_TEST_BIN" -f -i -c "zstyle ':zache:' auto-compile no; $load_plugin
        _zache_zwc_whole() { print -r -- compiled; kill -INT \$\$; return 1 }
        zache run --source k -- vgen; print -r -- not reached" </dev/null
    assert_output --partial compiled
    refute_output --partial 'not reached'
    cd "$h/.cache/zache"
    run find . -path '*/tmp/*' -o -path '*/run/*' -o -path '*/run_src/*'
    assert_output ''
}

@test "--source: a run_src/ that takes no file tells the system's reason, then the store line, once" {
    skip_root 'root writes into a mode 500 directory'
    run s_run 'zache run --source k -- vgen; chmod 500 $_zache_part/run_src
        zache run --source --force k -- vgen; print -r -- $?
        zache run --source --force k -- vgen; print -r -- $?
        chmod 700 $_zache_part/run_src
        print -r -- tmp: $_zache_part/tmp/*(N)' V=v
    assert_line --index 0 --regexp '[Pp]ermission denied$'
    assert_line --index 1 --regexp '^zache: store write failed: .*/run_src; '
    assert_line --index 2 0
    assert_line --index 3 0
    assert_line --index 4 'tmp:'
    assert_equal "${#lines[@]}" 5
}

@test "--source: an unwritable store tells the store line and delivers by a file outside the store" {
    skip_root 'root ignores a mode that denies the owner'
    run s_run 'chmod 500 $_zache_part
        REPLY=kept; zache run --source k -- vgen; print -r -- $? $(<$REPLY)
        [[ $REPLY == $HOME/.cache/zache-off/run/*.$$.* ]] && print -r -- private
        chmod 700 $_zache_part' V=v
    assert_output --regexp "^zache: store write failed: [^
]*/run_src; [^
]*
0 V=v
private$"
}

@test "--source: a record the store cannot take after the file was kept tells the store line, the kept pair left whole, the output delivered by a file outside the store" {
    # The pair stays, whole, though its record could not be published.
    skip_root 'root ignores a mode that denies the owner'
    run s_run 'zache run kr -- gen; chmod 500 $_zache_part/run
        REPLY=kept; zache run --source k -- vgen; print -r -- $? $(<$REPLY)
        [[ $REPLY == $HOME/.cache/zache-off/run/*.$$.* ]] && print -r -- private
        f=($_zache_part/run_src/*(N:t)); print -r -- left: $f | sed -E "s/@[0-9a-f]{8}/@H/g"
        print -r -- $(<$_zache_part/run_src/$f[1]); chmod 700 $_zache_part/run
        print -r -- tmp: $_zache_part/tmp/*(N)' V=v
    assert_output --regexp "^mv: [^
]*
$store_line_re
0 V=v
private
left: k@H k@H.zwc
V=v
tmp:$"
}

@test "--source: a kept .zwc gone, a kept file of another size, a .zwc of another size: each a silent miss, kept again at its name" {
    run s_run 'zache run --source k -- gen; f=$REPLY
        rm $f.zwc
        zache run --source k -- gen; print -r -- $?; [[ $REPLY == $f && -f $f.zwc ]] && print -r -- same
        print -rn -- x >> $REPLY
        zache run --source k -- gen; print -r -- $?
        chmod u+w $REPLY.zwc; print -rn -- x >> $REPLY.zwc
        zache run --source k -- gen; print -r -- $?
        zache run --source k -- gen; runs'
    assert_output '0
same
0
0
runs 4'
}

@test "--source: a kept file removed outside zache with a .zwc of other code left: the next miss keeps the pair again at its name, the .zwc replaced" {
    # A .zwc compiled from other code, and newer than the text.
    run s_run 'zache run --source k -- gen; f=$REPLY
        rm $f; print -r -- "print -r -- OTHER" > $HOME/o
        zcompile -U $HOME/o; mv -f $HOME/o.zwc $f.zwc; touch -t 203001010000 $f.zwc
        zache run --source k -- gen 2>/dev/null; print -r -- $?
        [[ $REPLY == $f && -f $f.zwc ]] && print -r -- same
        source $REPLY; runs'
    assert_output '0
same
FUNC
x-ok
after
runs 2'
}

@test "--source, --path: a kept name is the key, @ and FNV-1a of the record's type and state line; a keep after its file was removed takes the same name, and the next call hits it" {
    # The name computed here apart, by the same hash.
    local fns
    text fns <<'ZSH'
fnv() { emulate -L zsh -o no_multibyte; local c; integer h=2166136261
    for c in ${(s::)1}; do (( h = ((h ^ #c) * 16777619) & 0xffffffff )); done
    printf "%08x" $h }
head_of() { print -r -- "$(rec_part $_zache_part/run/k type) $(rec_part $_zache_part/run/k state)" }
ZSH
    run s_run "$put_record_fn
$fns"'zache run --source k -- gen; f=$REPLY
        [[ ${f:t} == k@$(fnv "$(head_of)") && -f $f.zwc ]] && print -r -- shape
        rm $f $f.zwc
        zache run --source k -- gen; print -r -- $?
        [[ $REPLY == $f && -f $f && -f $f.zwc ]] && print -r -- same name
        runs; zache run --source k -- gen; print -r -- $? $([[ $REPLY == $f ]] && print same); runs
        zache run --path k -- gen; p=$REPLY
        [[ ${p:t} == k@$(fnv "$(head_of)") && $p != $f && ! -e $p.zwc ]] && print -r -- path apart'
    assert_output 'shape
0
same name
runs 2
0 same
runs 2
path apart'
}

@test "--path: a shell stopped between keeping and publishing leaves its file unnamed; an older record whose file is gone is a miss, never a hit on another output" {
    # The older record is put back, as if this publish had been stopped.
    run s_run 'export V=1; zache run --path --var V k -- vgen; f=$REPLY; cp $_zache_part/run/k $HOME/rec
        rm $f
        export V=2; zache run --path --var V k -- vgen; cp $HOME/rec $_zache_part/run/k
        export V=1; zache run --path --var V k -- vgen; print -r -- $? $(<$REPLY) $([[ $REPLY == $f ]] && print same)
        zache status | grep "^kept files" | sed "s/ ([0-9]*K)//; s/;.*//"'
    assert_output '0 V=1 same
kept files no record names: 1, earlier outputs of k'
}

@test "--path: a path held across zache clean and a new keep of the key reads nothing, never the new output" {
    run s_run 'export V=1; zache run --path --var V k -- vgen; f=$REPLY
        zache clean run k >/dev/null
        export V=2; zache run --path --var V k -- vgen
        [[ -e $f ]] || print -r -- gone; print -r -- $(<$REPLY)'
    assert_output 'gone
V=2'
}

@test "--path: two hundred misses of one state in one shell keep one name, none failing, nothing left in tmp/" {
    run s_run 'typeset -A seen; integer bad
        for i in {1..200}; do
            zache run --force --path k -- gen || bad+=1
            seen[$REPLY]=1
        done
        kept=($_zache_part/run_src/k@*(N)); print -r -- $bad ${#seen} $#kept
        print -r -- tmp: $_zache_part/tmp/*(N)'
    assert_output '0 1 1
tmp:'
}

@test "--source, --path: one state in two shells keeps one file at one name; the second shell's miss of it writes the same name" {
    run s_run 'zache run --source k -- gen; print -r -- $REPLY > $HOME/p1
        zache run --path j -- vgen; print -r -- $REPLY > $HOME/q1' V=v
    assert_success
    run s_run 'zache run --source k -- gen; a=$REPLY; zache run --force --source k -- gen; b=$REPLY
        zache run --force --path j -- vgen
        [[ $a == $(<$HOME/p1) && $b == $a && $REPLY == $(<$HOME/q1) ]] && print -r -- one name
        f=($_zache_part/run_src/*(N:t)); print -r -- $f | sed -E "s/@[0-9a-f]{8}/@H/g"; print -r -- $(<$REPLY); runs
        zache status | grep -c "^kept files"' V=v
    assert_output 'one name
j@H k@H k@H.zwc
V=v
runs 2
0'
}

@test "--path: an input changed keeps a second file, the first left as it was; status counts it, clean removes it" {
    run s_run 'export V=1; zache run --path --var V k -- vgen; a=$REPLY
        export V=2; zache run --path --var V k -- vgen; b=$REPLY
        [[ $a != $b ]] && print -r -- two names; print -r -- $(<$a) $(<$b)
        zache status | grep "^kept files" | sed "s/ ([0-9]*K)//; s/;.*//"
        zache clean run k; f=($_zache_part/run_src/*(N)); print -r -- left $#f' 2>&1
    assert_output 'two names
V=1 V=2
kept files no record names: 1, earlier outputs of k
removed run k
left 0'
}

@test "--path: a path handed out holds its own state's output after another state's miss, and after its own state's miss again" {
    # Two shells of different states, as tmux and a plain pane.
    run s_run 'zache run --path --var V k -- vgen; print -r -- $REPLY > $HOME/a' V=1
    run s_run 'zache run --path --var V k -- vgen; print -r -- $(<$(<$HOME/a)) $(<$REPLY)' V=2
    assert_output 'V=1 V=2'
    run s_run 'zache run --path --var V k -- vgen; [[ $REPLY == $(<$HOME/a) ]] && print -r -- same
        print -r -- $(<$REPLY)' V=1
    assert_output 'same
V=1'
}

@test "--source: ten starts missing one state at once each deliver the whole pair; one pair is left, nothing in tmp/, no kept file unnamed" {
    # Started together behind a barrier, the producer slow, so they overlap.
    cat > "$h/bin/slow" <<'SH'
#!/bin/sh
echo run >> "$HOME/ran"
sleep 0.3
echo "typeset -g T=one"
SH
    chmod +x "$h/bin/slow"
    run s_run 'for i in {1..10}; do
            ( while [[ ! -e $HOME/go ]]; do sleep 0.01; done
              zache run --source k -- slow; rc=$?; T=; source $REPLY
              [[ -f $REPLY.zwc && $(<$REPLY) == "typeset -g T=one" && $T == one ]] && whole=whole || whole=cut
              print -r -- $rc $whole ${REPLY:t} | sed -E "s/@[0-9a-f]{8}/@H/" > $HOME/out$i ) &
        done
        : > $HOME/go; wait
        cat $HOME/out{1..10} | sort | uniq -c | sed "s/^ *//"
        print -r -- ran $(wc -l < $HOME/ran)
        f=($_zache_part/run_src/*(N:t)); print -r -- $f | sed -E "s/@[0-9a-f]{8}/@H/g"
        print -r -- tmp: $_zache_part/tmp/*(N)
        zache status | grep -c "^kept files"'
    if grep -qx 'ran *1' <<< "$output"; then
        skip 'the shells did not overlap: one producer ran'
    fi
    assert_line --index 0 '10 0 whole k@H'
    assert_line --index 2 'k@H k@H.zwc'
    assert_line --index 3 'tmp:'
    assert_line --index 4 '0'
}

@test "--source and --path: no call removes a kept file, however old: a later output, a switch, a failure, a recovery" {
    # Times set back stand for age.
    printf 1 > "$h/f"
    run s_run 'old() { touch -t 200001010000 $_zache_part/run_src/*(N) }
        c() { zache run $1 -V FAIL --file $HOME/f k -- gen; print 1 >> $HOME/f }
        c --source; a=$REPLY; old; c --source; old; c --path; p=$REPLY; old
        zache run -V FAIL --file $HOME/f k -- gen >/dev/null; old
        FAIL=1 zache run --path -V FAIL --file $HOME/f k -- gen 2>/dev/null; old
        c --path; old; c --path
        [[ -e $a && -e $a.zwc && -e $p ]] && print -r -- held
        f=($_zache_part/run_src/k@*(N)); print -r -- $#f'
    # Two --source outputs with their .zwc, and three --path ones.
    assert_output "held
7"
}

@test "--source: clean and clean --all remove a key's kept files" {
    # `@` ends a key: k1.x's files are not k1's.
    run s_run 'for k in k1 k1.x k2 k3; do zache run --source $k -- gen; done
        : > $_zache_part/run_src/orphan
        zache clean run k1
        zache clean run k2
        b=($_zache_part/run_src/*(N:t)); print -r -- ${b%%@*}
        zache clean --all >/dev/null
        print -r -- left: $_zache_part/run_src/*(N:t)'
    assert_output 'removed run k1
removed run k2
k1.x k1.x k3 k3 orphan
left:'
}

@test "--source: run and run --source of one key are one entry, each replacing the other" {
    run s_run 'zache run k -- gen; zache run --source k -- gen; zache run --source k -- gen
        zache status | grep -e "^records:" -e "^  k " | sed -E "s/ [(].*//; s/  [0-9]{4}-.*//"
        zache run k -- gen; zache run k -- gen
        zache status | grep -e "^records:" -e "^  k " | sed -E "s/ [(].*//; s/  [0-9]{4}-.*//"; runs'
    assert_output "records: runs 1, calls 0, completions 0
  k  run --source
records: runs 1, calls 0, completions 0
  k  run
runs 3"
}

@test "status counts the kept files no record names, an output and its .zwc as one, naming the keys whose clean removes them; the rest by run --all" {
    # Owns the whole text of status's kept-files line.
    printf 1 > "$h/f"
    run s_run 'c() { zache run --source --file $HOME/f k -- gen >/dev/null; zache run --path --file $HOME/f m -- gen >/dev/null; print 1 >> $HOME/f }
        c; c; zache run --path j -- gen >/dev/null; zache run --path j:x -- gen >/dev/null
        zache status | grep "^kept files" | sed "s/ ([0-9]*K)//"
        rm $_zache_part/run/j
        zache status | grep "^kept files" | sed "s/ ([0-9]*K)//"
        zache clean run k m
        zache status | grep "^kept files" | sed "s/ ([0-9]*K)//"
        zache clean run j "*"; zache explain run j
        zache clean run --all; zache status | grep -c "^kept files"' 2>&1
    assert_output "kept files no record names: 2, earlier outputs of k, m; a shell may still hold one: zache clean run KEY removes a key's with its record, run --all every one, with every run record
kept files no record names: 3, earlier outputs of k, m, and 1 of no key's record; a shell may still hold one: zache clean run KEY removes a key's with its record, run --all every one, with every run record
removed run k
removed run m
kept files no record names: 1, of no key's record; a shell may still hold one: zache clean run --all removes them, with every run record
matched nothing: run j
removed run j:x
run j: absent; a call making it runs the producer and keeps a record
  made at a start but kept nothing? its tool was not on PATH at the line (status 1, no message) or failed (status 2)
removed kept files no record names: 1
0"
}

@test "status names an implicit key's kept files by its label, as its entry shows it" {
    printf 1 > "$h/f"
    run s_run 'c() { zache run --path --file $HOME/f -- gen A >/dev/null; zache run --path --file $HOME/f k -- gen >/dev/null; print 1 >> $HOME/f }
        # A damaged record listed before k keeps the labels in step.
        c; c; print garbage > $_zache_part/run/a
        zache status | grep "^kept files" | sed "s/ ([0-9]*K)//; s/+[0-9a-f]\{8\}/+H/"' 2>&1
    assert_output --regexp '^kept files no record names: 2, earlier outputs of \+H  -- gen A, k; [^
]*$'
}

@test "status takes a kept file as named by its record though the record is not valid: a --source whose .zwc was removed" {
    run s_run 'zache run --source sk -- gen >/dev/null; rm $REPLY.zwc
        zache status | grep -c "kept files no record names"' 2>&1
    assert_output 0
}

@test "an f record naming a file outside run_src/ is not valid: the call misses" {
    # A name in a record must stay one name in run_src/.
    run s_run "$put_record_fn"'
        zache run --source k -- gen >/dev/null
        f=$_zache_part/run/k
        # Of the stated size, so only the rule on names refuses it.
        print -rn -- 1234567890 > $_zache_part/x
        print -rn -- 12345678901234567890 > $_zache_part/x.zwc
        put_record $f "../x 10 20"
        zache run --source k -- gen >/dev/null; runs
        [[ $REPLY == $_zache_part/run_src/k@* ]] && print -r -- kept'
    assert_output 'runs 2
kept'
}

@test "a p record naming a file outside run_src/ is not valid: the call misses" {
    run s_run "$put_record_fn"'
        zache run --path k -- gen >/dev/null
        f=$_zache_part/run/k
        print -rn -- 1234567890 > $_zache_part/x
        put_record $f "../x 10"
        zache run --path k -- gen >/dev/null; runs
        [[ $REPLY == $_zache_part/run_src/k@* ]] && print -r -- kept'
    assert_output 'runs 2
kept'
}

@test "--force: runs the producer on a current record, and the next call hits; a failure keeps the record" {
    run s_run 'zache run k -- gen; zache run --force k -- gen; print -r -- $?
        zache run k -- gen; runs
        FAIL=1 zache run --force k -- gen; print -r -- $?
        zache run k -- gen; print -r -- $?; runs
        zache run --source s -- gen; zache run --force --source s -- gen
        zache run --source s -- gen; runs'
    assert_output "0
runs 2
zache: run: k: failed (status 3)
2
0
runs 3
runs 5"
}

@test "--force: over a record not valid replaces it, silently, as a plain miss does" {
    run s_run 'zache run k -- gen; print -rn -- x >> $_zache_part/run/k
        zache run --force k -- gen; print -r -- $?
        zache run k -- gen; print -r -- $?' 2>&1
    assert_output '0
0'
}

@test "--force: runs past a failure record" {
    run s_run 'FAIL=1 zache run --keep-failure k -- gen 2>/dev/null
        FAIL=1 zache run --keep-failure k -- gen 2>/dev/null; print -r -- $?; runs
        FAIL=1 zache run --keep-failure --force k -- gen 2>/dev/null; print -r -- $?; runs'
    assert_output "2
runs 1
2
runs 2"
}

@test "--source: a key past the system's name limit tells the system's line and the store line, once; nothing kept, the output delivered" {
    run s_run 'zache run --source ${(l:300::k:)} -- gen 2>$HOME/e; print -r -- $? >> $HOME/e
        sed "s|$_zache_part|P|g; s|kkkk*|K|g" $HOME/e
        zache run --source ${(l:300::k:)} -- vgen; print -r -- $? $(<$REPLY)
        print -r -- kept: $_zache_part/run_src/*(N)' V=v
    assert_line --index 0 --regexp "^mv: .*P/tmp/.*: [Ff]ile name too long$"
    assert_line --index 1 --regexp '^zache: store write failed: P/run_src; '
    assert_line --index 2 0
    assert_line --index 3 '0 V=v'
    assert_line --index 4 'kept:'
    assert_equal "${#lines[@]}" 5
}

@test "--path, --source, --force and --keep-failure given twice: bad usage is 3" {
    run usage_run "path=(\$HOME/bin \$path); $load_plugin" '$REPLY' \
        'run --source --source k -- gen' 'run --force --force k -- gen' \
        'call -v X --force --force k -- f' 'run --path --source --path k -- gen' \
        'run --keep-failure --keep-failure k -- gen'
    assert_output "3|1|zache: run: --source is given twice|
3|1|zache: run: --force is given twice|
3|1|zache: call: --force is given twice|
3|1|zache: run: --path is given twice|
3|1|zache: run: --keep-failure is given twice|"
}

@test "--source: status lists the key as a kept run, explain restates its call with --source" {
    run s_run 'zache run --source k -- gen
        zache status | grep -A1 "^  k "
        zache explain run k | head -2
        print -rn -- x >> $HOME/bin/gen
        zache explain run k | head -1'
    assert_line --index 0 --regexp '^  k  run --source \([0-9]+ bytes\)  '
    assert_line --index 1 '    runs: gen'
    assert_line --index 2 --regexp '^run k: current '
    assert_line --index 3 '  call: zache run --source k -- gen'
    assert_line --index 4 --regexp '^run k: stale '
}

@test "--source: a large output, its .zwc past 128 KiB, is kept whole and hits" {
    # Large enough for the highest byte of the .zwc's length.
    bin_tool big \
        'echo run >> "$HOME/log"' \
        'i=0' \
        'while [ $i -lt 3000 ]; do echo "typeset -g V$i=$i"; i=$((i+1)); done'
    run s_run 'zmodload -F zsh/stat b:zstat; local -A st
        zache run --source k -- big; print -r -- first $?; source $REPLY
        zstat -H st -- $REPLY.zwc; (( st[size] > 131072 )) && print -r -- past
        zache run --source k -- big; print -r -- hit $? $V2999; runs'
    assert_output "first 0
past
hit 0 2999
runs 1"
}

@test "--path: a kept file's path, hit and miss alike, no .zwc, output that is not zsh kept; off gives a file outside the store" {
    run s_run 'zache run --path k -- bad; print -r -- $? ${REPLY:h:t}; a=$REPLY
        zache run --path k -- bad; print -r -- $?; [[ $REPLY == $a ]] || print -r -- "miss: $a" "hit: $REPLY"
        cat $REPLY; print -r -- zwc: $_zache_part/run_src/*.zwc(N); runs
        zache status | grep "^  k "' 
    assert_output --regexp "^0 run_src
0
if then \(
zwc:
runs 1
  k  run --path \(10 bytes\)  "
    rm -f "$h/log"
    run s_run 'REPLY=kept; zache run --path k -- bad; print -r -- $?; cat $REPLY
        [[ $REPLY == $HOME/.cache/zache-off/run/*.$$.* ]] && print -r -- private; runs' ZACHE_DISABLE=1
    assert_output '0
if then (
private
runs 1'
}

@test "--path and --source keep the output to the byte, trailing newlines too, hit and miss alike; the .zwc compiles" {
    bin_tool nl 'echo run >> "$HOME/log"' 'printf "a\nb\n\n\n"'
    run s_run 'z() { zache run $1 ${1#--} -- nl; a=$REPLY; zache run $1 ${1#--} -- nl
            [[ $REPLY == $a ]] || print -r -- "miss: $a" "hit: $REPLY"
            print -r -- $1 $(command wc -c < $REPLY) ${(qqqq)"$(command cat $REPLY; print -n .)"} }
        z --path; z --source; [[ -f $REPLY.zwc ]] && print -r -- zwc; runs'
    assert_output "--path 6 $'a\nb\n\n\n.'
--source 6 $'a\nb\n\n\n.'
zwc
runs 2"
}

@test "--path: a process the producer left, writing after it, loses no byte" {
    bin_tool bg '(sleep 0.3; echo late) & echo now'
    run s_run 'zache run --path k -- bg; print -r -- $(<$REPLY)'
    assert_output 'now xlate'
}

@test "--path and --source of one key replace each other; both given are --source; explain restates --path" {
    run s_run 'zache run --path k -- gen; zache run --source k -- gen; zache run --path --source k -- gen
        runs; zache run --path k -- gen; runs; print -r -- $_zache_part/run_src/*.zwc(N:e)
        zache explain run k | head -2'
    assert_output --regexp "^runs 2
runs 3
zwc
run k: current [^
]*
  call: zache run --path k -- gen\$"
}

@test "a p record whose file is gone or changed is not valid: the call misses" {
    run s_run 'zache run --path k -- gen; f=$REPLY
        print x >> $f; zache run --path k -- gen 2>/dev/null; print -r -- $?; runs
        f=$REPLY; rm $f; zache run --path k -- gen 2>/dev/null; print -r -- $? ${REPLY:+delivered}; runs
        [[ -f $REPLY ]] && print -r -- kept'
    assert_output "0
runs 2
0 delivered
runs 3
kept"
}

@test "without --keep-failure a failure is neither kept nor served, for run and completion" {
    bin_tool t 'echo run >> "$HOME/log"' '[ -n "$FAIL" ] && exit 3' 'echo "#compdef t"'
    run s_run 'FAIL=1 zache run k -- gen 2>/dev/null; print -r -- $?
        FAIL=1 zache run k -- gen 2>/dev/null; print -r -- $?; runs
        print -r -- records: $_zache_part/run/*(N:t)
        FAIL=1 zache run --keep-failure k -- gen 2>/dev/null; FAIL=1 zache run --keep-failure k -- gen; print -r -- $?; runs
        FAIL=1 zache run k -- gen 2>/dev/null; print -r -- $?; runs
        FAIL=1 zache completion _t -- t 2>/dev/null; print -r -- $?
        FAIL=1 zache completion _t -- t 2>/dev/null; runs
        print -r -- failures: $_zache_part/comp/.*(N:t)
        FAIL=1 zache completion --keep-failure _t -- t 2>/dev/null; FAIL=1 zache completion _t -- t 2>/dev/null; runs'
    assert_output "2
2
runs 2
records:
2
runs 3
2
runs 4
2
runs 6
failures:
runs 8"
}

@test "call refuses --keep-failure: a call keeps no failure, so the option is unknown to it" {
    run s_run 'mk() { V=v }; zache call --keep-failure -v V kc -- mk; print -r -- $? ${V-unset}'
    assert_output "zache: call: unknown option: --keep-failure
3 unset"
}

@test "a kept file removed outside zache is a silent miss, never the store line" {
    run s_run 'zache run --source k -- gen >/dev/null; rm -f $REPLY
        zache run --source k -- gen 2>&1 >/dev/null; [[ -e $REPLY ]] && print -r -- made
        zache run --path p -- gen >/dev/null; rm -f $REPLY
        zache run --path p -- gen 2>&1 >/dev/null; zache status | grep -c "^zache: store"' 2>&1
    assert_output "made
0"
}
