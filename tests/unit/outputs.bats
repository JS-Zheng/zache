#!/usr/bin/env bats
#
# Files of the user's: `-o P`, written as `tool > tmp && mv tmp P` and never
# judged, and `completion --at P`, whose file is part of its state. The
# producers log each run to $HOME/log.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin" "$h/zf" "$h/cwd"
    chmod 755 "$h" "$h/zf"
    # out prints its arguments and two empty lines, or fails with FAIL.
    bin_tool out \
        'echo run >> "$HOME/log"' \
        '[ -n "$FAIL" ] && exit 3' \
        'printf "%s\n" "$@"; printf "\n\n"'
    # t prints a completion; FAIL fails it, BAD leaves out `#compdef`.
    bin_tool t \
        'echo run >> "$HOME/log"' \
        '[ -n "$FAIL" ] && exit 4' \
        '[ -n "$BAD" ] && { echo nope; exit 0; }' \
        'echo "#compdef t"' \
        'echo "_t() { :; }"'
}

o_run() {
    zsh_run "cd \$HOME/cwd
        path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn
        $1" "${@:2}" </dev/null
}

@test "off, -o writes the output to the byte and gives P's absolute path, for run, completion and call, and touches no store" {
    run o_run 'zache run -o rel.txt -- out a "b c"; print -r -- $? ${REPLY[1]} ${${REPLY:A}#${PWD:A}/}
        zache run -o rel.txt -- out a "b c"; runs
        print -r -- "[$(cat rel.txt; print -n .)]"
        zache run -v o -o $HOME/v.txt k -- out x; print -r -- $? ${o#$HOME/}
        zache completion -o $HOME/zf/_t -- t; print -r -- $? ${REPLY#$HOME/} $(head -1 $HOME/zf/_t)
        f() { V=v1 }; zache call -o $HOME/c.zsh -v V -- f; print -r -- $? $V $HOME/c.zsh(N:t)
        print -r -- store: $HOME/.cache/zache(N)' ZACHE_DISABLE=1
    assert_output "0 / rel.txt
runs 2
[a
b c


.]
0 v.txt
0 zf/_t #compdef t
0 v1 c.zsh
store:"
}

@test "-o: a failing or an absent producer leaves P as it is; an absent --cmd, which feeds only a record, does not stop the write" {
    run o_run 'print old > $HOME/p.txt
        FAIL=1 zache run -o $HOME/p.txt -- out a; print -r -- $? $(<$HOME/p.txt)
        zache run -o $HOME/p.txt -- nosuch; print -r -- $? $(<$HOME/p.txt)
        zache run -o $HOME/q.txt --cmd nosuch -- out q; print -r -- $? $(<$HOME/q.txt)' 2>&1
    assert_output --regexp "^zache: run: .*p.txt: failed \\(status 3\\)
2 old
1 old
0 q$"
}

@test "-o: the new file has the umask's mode; P's mode and setuid are not kept" {
    run o_run 'print old > $HOME/p.txt; chmod 640 $HOME/p.txt
        print old > $HOME/s; chmod 6755 $HOME/s
        umask 077; zache run -o $HOME/p.txt -- out new; print -r -- $? $(<$HOME/p.txt)
        zache run -o $HOME/s -- out s; print -r -- $? $(<$HOME/s)
        zmodload -F zsh/stat b:zstat
        print -r -- p.txt $(zstat -L +mode -o $HOME/p.txt) s $(zstat -L +mode -o $HOME/s)' 2>&1
    assert_output "0 new
0 s
p.txt 0100600 s 0100600"
}

@test "-o leaves no temporary file beside P, on success, on a failing producer, on a refused rename" {
    run o_run 'mkdir $HOME/d $HOME/d/dir
        zache run -o $HOME/d/p -- out a; print -r -- $?
        FAIL=1 zache run -o $HOME/d/p -- out b 2>/dev/null; print -r -- $?
        zache run -o $HOME/d/dir -- out c 2>/dev/null; print -r -- $?
        f() { V=1 }; zache call -o $HOME/d/c.zsh -v V -- f; print -r -- $?
        print -r -- left: $HOME/d/.*(DN:t)'
    assert_output "0
2
2
0
left:"
}

@test "-o: an interrupt leaves no temporary file beside P, on and off" {
    # Interactive, where an interrupt ends the line and not the shell.
    local off
    bin_tool cut 'echo part' 'echo cut >> "$HOME/log"' 'kill -INT $PPID' 'kill -INT $$'
    for off in '' 1; do
        run env -i HOME="$h" PATH="$h/bin:/usr/bin:/bin" ZACHE_DISABLE=$off \
            ZACHE_ROOT="$ZACHE_ROOT" "$ZSH_TEST_BIN" -f -i -c "zstyle ':zache:' auto-compile no; $load_plugin
            zache run -o \$HOME/cwd/P -- cut; print -r -- not reached" </dev/null
        refute_output --partial 'not reached'
        run find "$h/cwd" -type f
        assert_output ''
    done
    run cat "$h/log"
    assert_output "cut
cut"
}

@test "-o: a missing directory runs nothing, as tool > tmp does not; a directory at P is refused at the rename; each line names P" {
    run o_run 'mkdir $HOME/d
        zache run -o $HOME/nodir/p -- out a; print -r -- $?; runs
        zache completion -o $HOME/nodir/_t -- t; print -r -- $?; runs
        zache run -o $HOME/d -- out a; print -r -- $?; runs
        V=old; f() { V=new }
        zache call -o $HOME/nodir/c.zsh -v V -- f; print -r -- $? $V $HOME/nodir(N) $HOME/d/*(DN)' 2>&1
    assert_output --regexp "^zache: run: cannot write .*/nodir/p: [Nn]o such file or directory
2
runs 0
zache: completion: cannot write .*/nodir/_t: [Nn]o such file or directory
2
runs 0
zache: run: cannot write .*/d: it is a directory
2
runs 1
zache: call: cannot write .*/nodir/c.zsh: [Nn]o such file or directory
2 new\$"
}

@test "-o and --at: a rename the system refuses is 2 with its reason, P as it was, no temporary file left" {
    # As in a sticky directory whose P is another user's.
    run o_run 'mkdir $HOME/no; print -r -- "#!/bin/sh
echo \"mv: rename a to b: Operation not permitted\" >&2; exit 1" > $HOME/no/mv
        chmod 755 $HOME/no/mv; path=($HOME/no $path)
        mkdir $HOME/d; print old > $HOME/d/p; print old > $HOME/d/_t
        zache run -o $HOME/d/p -- out a; print -r -- $?
        # Where the store writes, the rename is a builtin.
        _zache_file_move() { _zache_why="zf_mv: $2: operation not permitted"; return 1 }
        zache completion --at $HOME/d/_t -- t; print -r -- $?
        print -r -- $(<$HOME/d/p) $(<$HOME/d/_t) $HOME/d/*(DN:t)' 2>&1
    assert_output --regexp "^zache: run: cannot write .*/d/p: Operation not permitted
2
zache: completion: cannot write .*/d/_t: operation not permitted
2
old old _t p\$"
}

@test "-o: no file at P is judged: a FIFO, a read-only file and another's mode are replaced as mv replaces them" {
    # The rename needs only the directory.
    skip_root 'root writes any file anyway'
    run o_run 'mkfifo ff _ff; echo orig > ro; chmod 444 ro
        zache run -o $PWD/ff -- out a; print -r -- $? $([[ -f ff ]] && print file)
        zache completion -o $PWD/_ff -- t; print -r -- $? $(head -1 _ff)
        zache run -o $PWD/ro -- out a; print -r -- $? $(<ro)
        runs' 2>&1
    assert_output "0 file
0 #compdef t
0 a
runs 3"
}

@test "-o: a directory P cannot be written in names P and the system's reason; P as the call wrote it" {
    skip_root 'root writes a directory of mode 500'
    run o_run 'mkdir $HOME/real $HOME/real/ro; ln -s real $HOME/ln; chmod 500 $HOME/real/ro
        { zache run -o $HOME/ln/ro/p -- out a; print -r -- $? } 2>&1 | sed "s|$HOME|HOME|g"
        chmod 700 $HOME/real/ro; runs' 2>&1
    assert_output --regexp "^zache: run: cannot write HOME/ln/ro/p: [Pp]ermission denied
2
runs 0\$"
}

@test "-o: the temporary name is P's and about 16 bytes more: a name near the system's limit is told by the system, nothing run" {
    # 255 bytes is a name's limit on the file systems tested.
    run o_run 'zache run -o $HOME/${(l:200::p:)} -- out a; print -r -- $?
        zache run -o $HOME/${(l:250::q:)} -- out a 2>&1 | sed "s|/q*:|/Q:|"
        print -r -- left: $HOME/.q*(DN) $HOME/q*(N); runs' 2>&1
    assert_line --index 0 0
    assert_line --index 1 --regexp "^zache: run: cannot write .*/Q: [Ff]ile name too long$"
    assert_line --index 2 left:
    assert_line --index 3 "runs 1"
    assert_equal "${#lines[@]}" 4
}

@test "-o: the temporary file is created exclusively: one at its name, another writer's of the same pid or a dangling link, is passed over and stays" {
    # Containers sharing a home can share a pid.
    run o_run 'cd $HOME; print other > .p.zache.$$.1; ln -s nowhere .p.zache.$$.2
        zache run -o p -- out a; print -r -- $? ${(f)"$(<p)"} $(<.p.zache.$$.1)
        f() { V=1 }; zache call -o p -v V -- f; print -r -- $?
        l=(.*zache*(DN)); print -r -- ${l//$$/PID}'
    assert_output '0 a other
0
.p.zache.PID.1 .p.zache.PID.2'
}

@test "completion -o: the name is the file's, its output written as it is, no #compdef asked; a _name, or -v without -o, is 3" {
    run o_run 'zache completion -v w -o $HOME/zf/_t -- t; print -r -- $? ${w#$HOME/}; head -1 $HOME/zf/_t
        BAD=1 zache completion -o $HOME/zf/_t -- t; print -r -- $?; head -1 $HOME/zf/_t
        zache completion -o $HOME/zf/_t _t -- t; print -r -- $?
        zache completion -v w _t -- t; print -r -- $?' 2>&1
    assert_output "0 zf/_t
#compdef t
0
nope
zache: completion: with -o the name is the file's: takes -- <command> [args...], no _name
3
zache: completion: -v names the file -o writes: it needs -o
3"
}

@test "-o writes through a symlink at P to the existing file it names; the link stays" {
    run o_run 'cd $HOME; print old > target
        ln -s $HOME/target l1; ln -s l1 l0; ln -s target _c
        for l in l1 l0; do zache run -o $HOME/$l -- out $l; print -r -- "$? $([[ -L $l ]] && print link) $(<target)"; done
        zache completion -o $HOME/_c -- t; print -r -- "$? $([[ -L _c ]] && print link) $(head -1 target)"
        f() { V=1 }; zache call -o $HOME/l1 -v V -- f; print -r -- "$? $([[ -L l1 ]] && print link)"
        unset V; source $HOME/target; print -r -- "script in target: V=$V"' 2>&1
    assert_output "0 link l1
0 link l0
0 link #compdef t
0 link
script in target: V=1"
}

@test "-o and --at write through a symlink that names no file yet: the file is made, the link stays, on and off" {
    local off
    for off in '' 1; do
        run o_run 'rm -rf $HOME/d; mkdir -p $HOME/d/real; cd $HOME/d
            ln -s real/f l1; ln -s l1 l0; ln -s $HOME/d/real/g la; ln -s real/_c _c; ln -s none/f lx; ln -s lp lp
            for l in l0 la; do zache run -o $l -- out $l; print -r -- "$? $([[ -L $l ]] && print link)"; done
            print -r -- $(<real/f) $(<real/g)
            zache completion --at $HOME/d/_c -- t 2>/dev/null; print -r -- "$? $([[ -L _c ]] && print link) $(head -1 real/_c)"
            zache run -o lx -- out x 2>/dev/null; print -r -- "$? $([[ -L lx ]] && print link)"
            print -r -- left: *(DN) real/*(DN)' ZACHE_DISABLE=$off
        assert_output "0 link
0 link
l0 la
0 link #compdef t
2 link
left: _c l0 l1 la lp lx real real/_c real/f real/g"
    done
}

@test "-o: P's path is anchored before anything runs and delivered as the file written: a function changing directory, a directory through a symlink" {
    run o_run 'mkdir -p $HOME/t/a/b $HOME/w2; ln -s a/b $HOME/t/l
        zache run -o $HOME/t/l/o1 -- out x; print -r -- $? ${REPLY#$HOME/}; [[ -f $REPLY && -f $HOME/t/a/b/o1 && -L $HOME/t/l ]] || print -r -- not written
        f() { cd $HOME/w2; V=1 }
        zache call -o o2.zsh -v V -- f; print -r -- $? ${PWD:t}
        print -rl -- $HOME/cwd/o2.zsh(N:t) $HOME/w2/o2.zsh(N)'
    assert_output "0 t/l/o1
0 w2
o2.zsh"
    run o_run 'mkdir -p $HOME/w3
        f() { cd $HOME/w3; V=1 }
        zache call -o o3.zsh -v V -- f; print -r -- $? ${PWD:t}
        print -rl -- $HOME/cwd/o3.zsh(N:t) $HOME/w3/o3.zsh(N)' ZACHE_DISABLE=1
    assert_output "0 w3
o3.zsh"
}

@test "-o: bad usage is 3, and what feeds only a record is accepted and unused: a key, -f, -e, a launcher" {
    run usage_run "path=(\$HOME/bin \$path); $load_plugin" '' \
        'run --source -o p -- out' 'run -o a -o b -- out' "run -o '' -- out" \
        'completion --at /x/_t -o p -- t' 'run --at /x/_t -- out' 'which -o p out' 'call -v X --at /x -- f' \
        'run -o p/ -- out' 'completion --at /x/_t/ -- t'
    assert_output "3|1|zache: run: -o never compiles: --source takes no -o|
3|1|zache: run: -o is given twice|
3|1|zache: run: -o needs a value|
3|1|zache: completion: --at and -o are two places: give one|
3|1|zache: run: unknown option: --at|
3|1|zache: which: unknown option: -o|
3|1|zache: call: unknown option: --at|
3|1|zache: run: -o names a file: p/|
3|1|zache: completion: --at names a file: /x/_t/|"
    run o_run 'X=1 zache run -o $HOME/k.txt -f $HOME/nofile -V X --cmd out k -- sh -c "echo hi"; print -r -- $? $(<$HOME/k.txt)
        mk() { V=v }; zache call -o $HOME/c.zsh -v V -- mk; print -r -- $? $V
        print -r -- store: $_zache_part/{run,call}/*(N)'
    assert_output "0 hi
0 v
store:"
}

@test "call -o: the function runs here and its variables are set; P restores them, an unset -v by unset; REPLY untouched; a failure leaves P" {
    run o_run 'REPLY=kept; mk() { typeset -g A=(x "" "y z") S=$1 }
        zache call -o $HOME/c.zsh -v A -v S -- mk s1; print -r -- $? $REPLY $S
        unset A S; source $HOME/c.zsh; print -r -- ${(qq)A} $S
        bad() { return 5 }; zache call -o $HOME/c.zsh -v S -- bad; print -r -- $?
        un() { unset S }; zache call -o $HOME/c.zsh -v S -- un; print -r -- $?
        S=old; source $HOME/c.zsh; print -r -- ${+S} $(grep -c "S=" $HOME/c.zsh)' 2>&1
    assert_line --index 0 "0 kept s1"
    assert_line --index 1 "'x' '' 'y z' s1"
    assert_line --index 2 "5"
    assert_line --index 3 "0"
    assert_line --index 4 "0 0"
    assert_equal "${#lines[@]}" 5
}

@test "call -o: a variable it cannot keep is 2 with the line, nothing written" {
    # Owns the whole text of -o's line for what it cannot keep.
    local script='z() { typeset -gT Z z; Z=a:b }
        zache call -o $HOME/z.zsh -v Z -- z; print -r -- $? $HOME/z.zsh(N)'
    run o_run "$script"
    assert_output --regexp "^zache: call: -v Z is tied to another variable, which one -v cannot restore; no file is written: .*/z.zsh
2\$"
}

@test "call -o's script refuses a target readonly, tied or special where it is sourced, as a hit does, before any target changes; a plain source restores" {
    run o_run 'mk() { A=new B=new C=new }
        zache call -o $HOME/c.zsh -v A -v B -v C -- mk; print -r -- $?
        A=old B=old C=old
        r() { local -r B=ro; source $HOME/c.zsh; print -r -- $? $A $B $C }; r
        t() { typeset -T C c; source $HOME/c.zsh; print -r -- $? $A $B }; t
        source $HOME/c.zsh; print -r -- $? $A $B $C
        # Loading zsh/mapfile makes a plain name special.
        m() { mapfile=new }
        zache call -o $HOME/m.zsh -v mapfile -- m; print -r -- $?
        unset mapfile; zmodload zsh/mapfile; source $HOME/m.zsh; print -r -- $?' 2>&1
    assert_output "0
zache: call: -v B is scalar-local-readonly: this script cannot replace a readonly, tied or special variable
3 old ro old
zache: call: -v C is scalar-local-tied: this script cannot replace a readonly, tied or special variable
3 old old
0 new new new
0
zache: call: -v mapfile is association-hide-hideval-special: this script cannot replace a readonly, tied or special variable
3"
}

# Every type and attribute, with odd bytes among the values; `show` prints all
# of a variable that can differ.
off_defs='mk() { typeset -g S=hello E=; typeset -ga A=(x "" "y z"); typeset -gA M=(k v "" e)
        typeset -gi 16 -Z 8 N=255; typeset -gF 3 F=3.14159; typeset -gE 2 G=12345.678
        typeset -gh HH=h; typeset -gH HV=secret; typeset -gL 5 -l LL=HelloWorld
        typeset -gR 3 -u RU=xyz12; typeset -gZ 4 ZZ=7; export X=ex; typeset -gr RO=r
        typeset -g O=$'"'"'a\x1cb\x9cc\u009c'"'"' }
    vs=(S E A M N F G HH HV LL RU ZZ X RO O) vargs=()
    for v in $vs; do vargs+=(-v $v); done
    show() { local v
        for v in $vs; do
            if [[ ${(Pt)v} == association* ]]; then
                print -r -- $v ${(Pt)v} ${(@oqqqq)${(@Pkv)v}}
            else
                print -r -- $v ${(Pt)v} ${(@qqqq)${(@P)v}}
            fi
        done
        print -r -- "[$(command printenv X)]"
        # The text as last assigned, under the display attributes.
        typeset -g +L +R +Z +l +u LL RU ZZ
        print -r -- $LL $RU $ZZ }'

@test "call -o off writes the bytes on writes, every type and attribute and odd bytes; sourced in a new shell, the plain call's types and values" {
    utf8_locale
    run o_run "$off_defs"'; mk; show' LC_ALL=$utf
    assert_success
    local plain=$output
    run o_run "$off_defs"'; zache call -o $HOME/on.zsh $vargs -- mk; print -r -- $?' LC_ALL=$utf
    assert_output 0
    run o_run "$off_defs"'; zache call -o $HOME/off.zsh $vargs -- mk; print -r -- $?' LC_ALL=$utf ZACHE_DISABLE=1
    assert_output 0
    cmp "$h/on.zsh" "$h/off.zsh"
    run o_run "$off_defs"'; source $HOME/off.zsh; print -r -- $?; show' LC_ALL=$utf
    assert_output "0
$plain"
}

@test "call -o off: a failing function writes nothing, its status; what cannot be kept is told after the run, 2, no file; a word that is no name is 3, nothing run, never expanded" {
    run o_run 'bad() { V=1; return 5 }; zache call -o $HOME/c.zsh -v V -- bad; print -r -- $? $V
        t() { typeset -gT TT tt; TT=a:b }; zache call -o $HOME/c.zsh -v TT -- t; print -r -- $?
        f() { typeset -gF FL=inf }; zache call -o $HOME/c.zsh -v FL -- f; print -r -- $?
        r() { print -r -- ran; typeset -ga x=(a b) }
        zache call -o $HOME/c.zsh -v 1x -- r; print -r -- $?
        zache call -o $HOME/c.zsh -v _zache_v -- r; print -r -- $?
        zache call -o $HOME/c.zsh -v V -v '"'"'x[$(touch $HOME/ran)]'"'"' -- r; print -r -- $? $HOME/ran(N)
        zache call -o $HOME/c.zsh -v IFS -- r; print -r -- $?
        print -r -- left: $HOME/c.zsh(N)' ZACHE_DISABLE=1 2>&1
    assert_line --index 0 '5 1'
    assert_line --index 1 --regexp "^zache: call: -v TT is tied .*; no file is written: .*/c.zsh\$"
    assert_line --index 2 2
    assert_line --index 3 --regexp "^zache: call: -v FL is a float .*; no file is written: .*/c.zsh\$"
    assert_line --index 4 2
    local why='^zache: call: not a variable name, or one starting with _zache: '
    assert_line --index 5 --regexp "${why}1x\$"
    assert_line --index 6 3
    assert_line --index 7 --regexp "${why}_zache_v\$"
    assert_line --index 8 3
    assert_line --index 9 --regexp "${why}'x\[.*\]'\$"
    assert_line --index 10 3
    assert_line --index 11 'zache: call: -v IFS: zache delivers into no special variable'
    assert_line --index 12 3
    assert_line --index 13 'left:'
    assert_equal "${#lines[@]}" 14
}

@test "call -o off, zsh 5.9: a declaration with no value is told after the run, 2, no file" {
    [[ $(zsh_run 'setopt typeset_to_unset 2>/dev/null && print y') == y ]] ||
        skip 'no typeset_to_unset (zsh before 5.9)'
    run o_run 'd() { setopt typeset_to_unset; typeset -g D }
        zache call -o $HOME/c.zsh -v D -- d; print -r -- $? $HOME/c.zsh(N)' ZACHE_DISABLE=1 2>&1
    assert_line --index 0 --regexp "^zache: call: -v D is a declaration .*; no file is written: .*/c.zsh\$"
    assert_line --index 1 2
    assert_equal "${#lines[@]}" 2
}

@test "call -o off: functions/zache-call of another build, missing or not parsing is -o's failed write as on, 2, no file; a start off without call -o loads none of it" {
    local z=$h/z how
    copy_zache "$z"
    run zsh_run '. $HOME/z/zache.plugin.zsh
        f() { V=1 }; zache call -v V k -- f; zache call -v V -- f; zache run -o $HOME/o -- cat /dev/null
        print -r -- ${+functions[_zache_call_read]} ${+functions[_zache_call_render]} ${+functions[zache-call]}' ZACHE_DISABLE=1 2>&1
    assert_output '0 0 0'
    for how in "$other_build_fn; other_build \$HOME/z/functions/zache-call" \
        'rm $HOME/z/functions/zache-call' 'print "f() {" > $HOME/z/functions/zache-call'; do
        copy_zache "$z"
        run zsh_run ". \$HOME/z/zache.plugin.zsh; $how; f() { V=1 }
            zache call -o \$HOME/c.zsh -v V -- f; print -r -- \$? \$HOME/c.zsh(N) \${+functions[_zache_call_read]}" ZACHE_DISABLE=1 2>&1
        assert_line --regexp "^zache: call: cannot write $h/c.zsh: (zache was updated |cannot read zache's own file: .*/zache-call\$)"
        assert_equal "${lines[${#lines[@]}-1]}" '2 0'
    done
}

# The hit's `typeset -p` and that of -o's script must match, each in a
# shell of its own. FIXTURE runs first in the calling function.
diff_case() {
    local fixture=$1 vars=$2 body=$3 a b
    local defs="mk() { echo run >> \$HOME/log; $body }"
    local -a vs=()
    local v
    for v in $vars; do vs+=(-v "$v"); done
    rm -f "$h/log" "$h/r.zsh"
    rm -rf "$h/.cache/zache"
    run o_run "$defs; w() { $fixture; zache call ${vs[*]} k -- mk }; w"
    assert_success
    run o_run "$defs; w() { $fixture; zache call ${vs[*]} k -- mk; typeset -p $vars }; w; runs"
    assert_success
    a=$output
    [[ $a == *'runs 1' ]] || { echo "not a hit: $a"; return 1; }
    run o_run "$defs; w() { $fixture; zache call -o \$HOME/r.zsh ${vs[*]} -- mk }; w"
    assert_success
    run o_run "$defs; w() { $fixture; source \$HOME/r.zsh; typeset -p $vars }; w; runs"
    assert_success
    b=$output
    assert_equal "${b%runs *}" "${a%runs *}"
}

@test "call -o: the go-off state met while the function ran is -o's failed write: its line with the reason, 2; nothing is written" {
    # The function's own `zache status` enters the go-off state.
    local z=$h/z
    mkdir -p "$z"
    copy_zache "$z"
    other_build "$z/functions/zache-status"
    run zsh_run ". \$HOME/z/zache.plugin.zsh
        f() { V=1; zache status >/dev/null 2>&1; : }
        zache call -o \$HOME/c.zsh -v V -- f; print -r -- \$? \$V \$HOME/c.zsh(N:t)" </dev/null 2>&1
    assert_line -n 0 --regexp "^zache: call: cannot write /.*/c.zsh: zache was updated "
    assert_line -n 1 '2 1'
    assert_equal "${#lines[@]}" 2
}

@test "call -o's script leaves what the hit leaves: every type and attribute, a caller's local, a target set before, one the function unset and assigned again" {
    diff_case ':' 's e a z m' 's=hello e= a=(x "" "y z") z=(); typeset -gA m=(k v "" e)'
    diff_case ':' 'N F G' 'typeset -gi 16 -Z 8 N=255; typeset -gF 3 F=3.14159; typeset -gE 2 G=12345.678'
    diff_case ':' 'V R U u L b' 'export V=x; typeset -gu U=abc; typeset -gaU u=(a a b); typeset -gL 5 L=ab; b=$'"'"'\xff\n'"'"'; typeset -gr R=r'
    diff_case 'local s a' 's a' 's=v; a=(1 2)'
    diff_case 'typeset -i s=3; local -x e=1' 's e' 's=text; e=2'
    diff_case 'typeset -i s=3' 's' 'unset s; s=text'
}

@test "completion --at P: P holds the output alone; a hit runs nothing and never reads P, REPLY untouched; a terminal is told, a start is not" {
    # Owns the whole text of the updated line. An unreadable P still hits.
    run o_run 'REPLY=kept
        zache completion --at $HOME/zf/_t -- t; print -r -- $? $REPLY
        zache completion --at $HOME/zf/_t -- t; print -r -- $?; runs
        cat $HOME/zf/_t
        chmod 000 $HOME/zf/_t; zache completion --at $HOME/zf/_t -- t; print -r -- $?; runs
        chmod 600 $HOME/zf/_t' 2>&1
    assert_output --regexp "^zache: completion: updated .*/zf/_t
0 kept
0
runs 1
#compdef t
_t\(\) \{ :; \}
0
runs 1$"
    rm -f "$h/zf/_t"
    run zsh_start "path=(\$HOME/bin \$path); $load_plugin
        zache completion --at \$HOME/zf/_t -- t; print -r -- \$?" ':' 2>&1
    assert_output '0'
    rm -f "$h/zf/_t"
    printf '%s\n' 'zache completion --at $HOME/zf/_t -- t; print -r -- $?' > "$h/rc"
    run o_run '. $HOME/rc' 2>&1
    assert_output '0'
    # zsh_eval_context says filecode for a .zwc.
    rm -f "$h/zf/_t"
    printf '%s\n' 'zache completion --at $HOME/zf/_t -- t; print -r -- $? ${zsh_eval_context[-1]}' > "$h/rcc"
    run o_run 'zcompile $HOME/rcc; . $HOME/rcc' 2>&1
    assert_output '0 filecode'
}

@test "completion --at: any file at P is replaced at a miss, ours or not; a hit leaves it; P edited, touched or removed is written again" {
    run o_run 'print "#compdef t\n_t() { mine }" > $HOME/zf/_t
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $(sed -n 2p $HOME/zf/_t); runs
        zache completion --at $HOME/zf/_t -- t; print -r -- $?; runs
        print "# mine" >> $HOME/zf/_t; zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $(grep -c mine $HOME/zf/_t); runs
        print -rn -- "$(<$HOME/zf/_t | tr : x)" > $HOME/zf/_t
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $(grep -c x $HOME/zf/_t); runs
        touch -m -t 200001010000 $HOME/zf/_t
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?; runs
        rm $HOME/zf/_t; zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $HOME/zf/_t(N:t); runs
        zache completion --at $HOME/zf/_t -- t; print -r -- $?; runs'
    assert_output "0 _t() { :; }
runs 1
0
runs 1
0 0
runs 2
0 0
runs 3
0
runs 4
0 _t
runs 5
0
runs 5"
}

@test "a write of zache's own data cut short (a full disk, a file size limit) leaves P as it was: --at and call -o, 2, the written-short line" {
    # A file-size limit stands for a full disk: print reports no error.
    bin_tool big \
        'echo run >> "$HOME/log"' \
        'echo "#compdef big"' \
        'awk "BEGIN{for(i=0;i<400;i++) print \"_big() { : padding padding padding }\"}"'
    run o_run 'print old > $HOME/zf/_big; print old > $HOME/c.zsh
        f() { typeset -g V=${(l:6000::x:)} }
        trap "" XFSZ; ulimit -f 4
        zache completion --at $HOME/zf/_big -- big 2>&1 | grep -v "store write failed"
        print -r -- $pipestatus[1] $(<$HOME/zf/_big)
        zache call -o $HOME/c.zsh -v V -- f; print -r -- $? $(<$HOME/c.zsh)
        print -r -- left: $HOME/zf/.*(DN) $HOME/.c.zsh*(DN)'
    assert_line --index 0 --regexp "^zache: completion: cannot write .*/zf/_big: written short \(a full disk or a file size limit\)$"
    assert_line --index 1 '2 old'
    assert_line --index 2 --regexp "^zache: call: cannot write .*/c.zsh: written short \(a full disk or a file size limit\)$"
    assert_line --index 3 '2 old'
    assert_line --index 4 'left:'
    assert_equal "${#lines[@]}" 5
}

@test "-o and --at write where the user's shell has taken zsh/files away" {
    run o_run 'zache run k -- out a; zmodload -u zsh/files
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $(head -1 $HOME/zf/_t)
        zache run -o $HOME/o -- out a; print -r -- $? $(<$HOME/o)' 2>&1
    assert_output "0 #compdef t
0 $(printf 'a')"
}

@test "completion --at: the record states the file its miss wrote, so another start's file renamed over P just after is a miss, never a hit" {
    # This move stands for another start: once, right after zache's rename, it
    # puts its own file at P.
    run o_run 'functions[real_move]=$functions[_zache_file_move]
        _zache_file_move() {
            real_move "$@" || return
            [[ $2 == */zf/_t && -z ${raced-} ]] || return 0
            typeset -g raced=1
            printf "#compdef t\n_t() { other; }\n" > $2.o && command mv -f $2.o $2
        }
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $(grep -c other $HOME/zf/_t); runs
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $? $(grep -c other $HOME/zf/_t); runs
        zache completion --at $HOME/zf/_t -- t; print -r -- $?; runs'
    assert_output "0 1
runs 1
0 0
runs 2
0
runs 2"
}

@test "completion --at: a file at P is never read by a hit, a gigabyte or one the user cannot read; a miss replaces it" {
    # Sparse files of 1 GiB: read whole they pass the CPU limit.
    skip_root 'root reads a file of mode 000'
    run o_run 'dd if=/dev/zero of=$HOME/zf/_p bs=1 count=0 seek=67108864 2>/dev/null
        (( $(du -k $HOME/zf/_p | cut -f1) < 1024 )) || { print -r -- no sparse file; exit }
        rm $HOME/zf/_p
        dd if=/dev/zero of=$HOME/zf/_z bs=1 count=0 seek=1073741824 2>/dev/null
        print "#compdef t\n_t() { mine }" > $HOME/zf/_u; chmod 000 $HOME/zf/_u
        ulimit -t 3
        for p in _z _u; do
            zache completion --at $HOME/zf/$p -- t 2>/dev/null; print -r -- $? $(wc -c < $HOME/zf/$p)
        done
        zache completion --at $HOME/zf/_z -- t; print -r -- $?
        chmod 000 $HOME/zf/_z; zache completion --at $HOME/zf/_z -- t; print -r -- $?
        chmod 600 $HOME/zf/_z; runs'
    [[ $output != 'no sparse file' ]] || skip 'the file system makes no sparse file'
    assert_output "0 23
0 23
0
0
runs 2"
}

@test "completion --at: a symlink at P stays, the file it names written" {
    run o_run 'mkdir $HOME/real; print mine > $HOME/real/_l; ln -s ../real/_l $HOME/zf/_l
        zache completion --at $HOME/zf/_l -- t 2>/dev/null; print -r -- $? $([[ -L $HOME/zf/_l ]] && print link) $(head -1 $HOME/real/_l)
        zache completion --at $HOME/zf/_l -- t; print -r -- $?; runs
        print junk >> $HOME/real/_l
        zache completion --at $HOME/zf/_l -- t 2>/dev/null; print -r -- $? $(grep -c junk $HOME/real/_l); runs
        print -r -- left: $HOME/zf/.*(DN) $HOME/real/.*(DN)'
    assert_output "0 link #compdef t
0
runs 1
0 0
runs 2
left:"
}

@test "completion --at: no place is judged; a missing directory, one not writable, or a directory at P fails at the write, 2, P named" {
    skip_root 'root writes a directory of mode 555'
    run o_run 'mkdir -m 1777 $HOME/sp $HOME/ro; mkdir $HOME/zf/_d
        zache completion --at $HOME/sp/_t -- t 2>/dev/null; print -r -- sticky $?
        zache completion --at $HOME/none/_t -- t 2>&1 | sed "s|[^ ]*/none|none|"
        chmod 555 $HOME/ro; zache completion --at $HOME/ro/_t -- t 2>&1 | sed "s|[^ ]*/ro|ro|"; chmod 755 $HOME/ro
        zache completion --at $HOME/zf/_d -- t 2>&1 | sed "s|[^ ]*/zf|zf|"
        zache completion --force --at $HOME/zf/_d -- t 2>/dev/null; print -r -- $?
        r=($_zache_part/comp/+*(N)); print -r -- records: $#r; runs'
    assert_output --regexp "^sticky 0
zache: completion: cannot write none/_t: [Nn]o such file or directory
zache: completion: cannot write ro/_t: [Pp]ermission denied
zache: completion: cannot write zf/_d: it is a directory
2
records: 1
runs 5\$"
}

@test "completion --at: its record in comp/ is never read by compinit, and the store completion of that _name is apart" {
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        autoload -Uz compinit; compinit -d $HOME/dump; print -r -- compinit ${_comps[t]-none}
        zache completion _t -- t 2>/dev/null
        print "_t() { cut }" >> $HOME/zf/_t
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?; runs
        zache completion _t -- t; print -r -- $?; runs'
    assert_output "compinit none
0
runs 3
0
runs 3"
}

@test "--at: ten starts writing P at once leave it whole, and the next start converges to a hit" {
    # A second start before the first end shows that the starts overlapped.
    bin_tool ts 'echo start >> "$HOME/ov"; sleep 0.3; t "$@"; echo end >> "$HOME/ov"'
    run o_run 'print "# 1" >> $HOME/bin/t
        for i in {1..10}; do
            $ZSH_ARGZERO -fc "path=($HOME/bin \$path); source $ZACHE_ROOT/zache.plugin.zsh; zache completion --at $HOME/zf/_t -- ts" 2>/dev/null &
        done; wait
        cmp -s $HOME/zf/_t <(t 2>/dev/null) && print whole
        zache completion --at $HOME/zf/_t -- ts 2>/dev/null
        rm -f $HOME/log; zache completion --at $HOME/zf/_t -- ts; print -r -- $? $(cat $HOME/log 2>/dev/null | wc -l)
        print -r -- left: $HOME/zf/.*(DN)
        print -r -- overlap: $(sed -n 2p $HOME/ov)'
    # By its label: a failure above must fail, not skip.
    [[ $output == *'overlap: start'* ]] || skip 'the ten starts did not overlap'
    assert_output --regexp "^whole
0 +0
left:
overlap: start\$"
}

@test "--at: a record that cannot be published leaves P written; the next call writes it again, then hits" {
    skip_root 'root writes a directory of mode 500'
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        print "# 1" >> $HOME/bin/t
        chmod 500 $_zache_part/comp
        zache completion --at $HOME/zf/_t -- t >/dev/null 2>&1; print -r -- $? $HOME/zf/_t(N:t)
        chmod 700 $_zache_part/comp
        zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?; runs
        zache completion --at $HOME/zf/_t -- t; print -r -- $?; runs'
    assert_output "0 _t
0
runs 3
0
runs 3"
}

@test "--at: a P changed since, with --keep-failure and a failing producer: the failure is kept, P left as it is" {
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        print junk >> $HOME/zf/_t
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_t -- t; print -r -- $?
        grep -c junk $HOME/zf/_t; runs'
    assert_output "2
2
1
runs 2"
}

@test "--at in / names P as given in the write's line" {
    skip_root 'root writes /'
    run o_run 'zache completion --at /_zq -- t 2>&1; print -r -- $?' 2>&1
    assert_line --index 0 --regexp "^zache: completion: cannot write /_zq: "
    assert_line --index 1 "2"
    assert_equal "${#lines[@]}" 2
}

@test "-o writes in a sticky directory others can write, as > does" {
    run o_run 'mkdir $HOME/st $HOME/sg; chmod 1777 $HOME/st; chmod 1770 $HOME/sg
        zache run -o $HOME/st/p -- out a; print -r -- $?
        f() { V=1 }; zache call -o $HOME/sg/c.zsh -v V -- f; print -r -- $?
        print -r -- in st and sg: $HOME/st/*(DN:t) $HOME/sg/*(DN:t)' 2>&1
    assert_output "0
0
in st and sg: p c.zsh"
}

@test "-o writes in a directory that is sticky alone or others can write alone" {
    run o_run 'mkdir $HOME/so $HOME/sk; chmod 777 $HOME/so; chmod 1755 $HOME/sk
        zache run -o $HOME/so/p -- out a; zache run -o $HOME/sk/p -- out a
        print -r -- $(<$HOME/so/p) $(<$HOME/sk/p)' 2>&1
    assert_output "a a"
}

@test "completion --at: a failure with --keep-failure is kept in the store, P left; served silently; a success writes P and removes it; off writes P" {
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null; cp $HOME/zf/_t $HOME/before
        FAIL=1 zache completion --force --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?
        cmp -s $HOME/zf/_t $HOME/before && print P kept
        print "# 1" >> $HOME/bin/t
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_t -- t; print -r -- $?; runs
        f=($_zache_part/comp/.*(N)); print -r -- failures: $#f
        cmp -s $HOME/zf/_t $HOME/before && print P kept
        print "# 2" >> $HOME/bin/t; zache completion --at $HOME/zf/_t -- t 2>/dev/null; print -r -- $?
        print -r -- failures: $_zache_part/comp/.*(N)'
    assert_output "2
P kept
2
2
runs 3
failures: 1
P kept
0
failures:"
    rm -rf "$h/.cache/zache"
    run o_run 'zache completion --at $HOME/zf/_n -- t; print -r -- $? $(head -1 $HOME/zf/_n)
        print -r -- store: $HOME/.cache/zache(N)' ZACHE_DISABLE=1
    assert_output '0 #compdef t
store:'
}

@test "completion --at: the retry of a failure beside a P changed since leaves P, as its line says" {
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        print "# mine" >> $HOME/zf/_t
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_t -- t
        zache clean completion $HOME/zf/_t >/dev/null; tail -1 $HOME/zf/_t' 2>&1
    assert_line --index 0 --partial 'also removing it unless it changed since zache wrote it: '
    assert_line --index 1 '# mine'
}

@test "completion --at: a kept failure beside a valid P says the earlier file serves; its retry removes the failure and the file zache wrote; with no P it says nothing serves" {
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        print "# 1" >> $HOME/bin/t
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_t -- t 2>&1 | sed "s|$HOME/|HOME/|g"
        zache clean completion $HOME/zf/_t >/dev/null; print -r -- P $HOME/zf/_t(N:t)
        FAIL=1 zache completion --keep-failure --at $HOME/zf/_n -- t 2>&1 | sed "s|$HOME/|HOME/|g"'
    assert_line --index 0 --partial "zache: completion: HOME/zf/_t: failed (status 4)"
    assert_line --index 0 --partial "(the earlier file serves); retry, also removing it unless it changed since zache wrote it: zache clean completion HOME/zf/_t"
    assert_line --index 1 "P"
    assert_line --index 2 --partial "zache: completion: HOME/zf/_n: failed (status 4)"
    assert_line --index 2 --partial "retry: zache clean completion HOME/zf/_n"
    assert_equal "${#lines[@]}" 3
}

@test "-o and --at: the file's name follows the _name rule; -o takes no --force, --keep-failure or --path" {
    # Owns the whole text of the -o and --at name lines.
    run o_run 'zache completion -o $HOME/zf/t -- t; print -r -- $?
        zache completion --at $HOME/zf/T_x -- t; print -r -- $?
        zache run -o $HOME/zf/o --force -- out; print -r -- $?
        zache run -o $HOME/zf/o --keep-failure -- out; print -r -- $?
        zache run -o $HOME/zf/o --path -- out; print -r -- $?
        print -r -- $HOME/zf/*(N:t); runs' 2>&1
    assert_output "zache: completion: with -o the file's name is the _name: lower-case letters, digits and _ + -, starting with _: t
3
zache: completion: with --at the file's name is the _name: lower-case letters, digits and _ + -, starting with _: T_x
3
zache: run: -o keeps nothing and is never judged: it takes no --force
3
zache: run: -o keeps nothing and is never judged: it takes no --keep-failure
3
zache: run: -o keeps nothing and is never judged: it takes no --path
3

runs 0"
}

@test "--at: a directory moved leaves its record under the old path, which clean takes; P there is made afresh, and one made again with its file is current" {
    run o_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        mv $HOME/zf $HOME/zm
        zache completion --at $HOME/zm/_t -- t 2>/dev/null; print -r -- $?; runs
        zache completion --at $HOME/zm/_t -- t; print -r -- $?; runs
        zache status | grep -c "its file is gone"
        zache clean completion $HOME/zf/_t | sed "s|/.*/zf|zf|"
        mv $HOME/zm $HOME/zk; mkdir -m 755 $HOME/zm; mv $HOME/zk/_t $HOME/zm/_t
        zache explain completion --at $HOME/zm/_t | grep -o "current for the recorded call"
        zache completion --at $HOME/zm/_t -- t; runs' 2>&1
    assert_output "0
runs 2
0
runs 2
1
removed completion --at zf/_t
current for the recorded call
runs 2"
}

@test "--at: each path has a record of its own: a + in it, one past a file name's length, a kept failure where the directory is missing" {
    run o_run 'mkdir -p $HOME/a+b $HOME/a/b $HOME/a+sb $HOME/${(l:200::d:)}/${(l:200::e:)}
        for i in 1 2; do
            for d in a+b a/b a+sb ${(l:200::d:)}/${(l:200::e:)}; do
                zache completion --at $HOME/$d/_t -- t 2>/dev/null
            done; runs
        done
        zache status | grep -c "/_t"
        zache clean completion $HOME/${(l:200::d:)}/${(l:200::e:)}/_t | wc -l | tr -d " "
        print -r -- $_zache_part/comp/+*(N:t) | wc -w | tr -d " "
        for i in 1 2; do FAIL=1 zache completion --keep-failure --at $HOME/none/_t -- t; print -r -- $?; done 2>&1 | grep -c "zache:"' 2>&1
    assert_output "runs 4
runs 4
4
2
3
1"
}

@test "--at: a P changed since zache wrote it, or gone, is told by status; clean leaves a changed P, which removes the record; an unchanged P clean removes" {
    run o_run 'zache completion --at $HOME/zf/_c -- t 2>/dev/null
        zache completion --at $HOME/zf/_u -- t 2>/dev/null
        zache completion --at $HOME/zf/_g -- t 2>/dev/null
        print mine >> $HOME/zf/_c; command rm $HOME/zf/_g
        zache status | grep -e "its file changed since zache wrote it" -e "its file is gone" | sed "s/^.*\/zf\///; s/  [0-9-]* [0-9:]*\$//"
        zache clean completion $HOME/zf/_c $HOME/zf/_u $HOME/zf/_g >/dev/null
        print -r -- left: $_zache_part/comp/+*(N:t) $HOME/zf/_*(N:t) $(tail -1 $HOME/zf/_c)' 2>&1
    assert_output "_c  its file changed since zache wrote it; the next call writes it again
_g  its file is gone; the next call makes it again
left: _c mine"
}

@test "-o resolves P as > does: a .. after a symlink is taken from the directory the link names, on and off" {
    # dir/link names other/sub, so dir/link/../f is other/f for `>`.
    mkdir -p "$h/dir" "$h/other/sub"
    ln -s "$h/other/sub" "$h/dir/link"
    local mode
    for mode in ZACHE_DISABLE= ZACHE_DISABLE=1; do
        run zsh_run "$load_plugin
            zache run -o \$HOME/dir/link/../f -- echo z; print -r -- \$?
            print -r -- other \$(<\$HOME/other/f) dir \$(ls \$HOME/dir)
            command rm -f -- \$HOME/other/f" "$mode"
        # dir holds the link alone: no f was made there.
        assert_output '0
other z dir link'
    done
}
