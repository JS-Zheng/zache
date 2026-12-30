#!/usr/bin/env bats
#
# completion: the file, its hit and miss, off, and compinit listing comp/.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin" "$h/other"
    local t
    for t in t u; do
        bin_tool $t "echo $t >> \"\$HOME/log\"" \
            "printf '#compdef $t\n_$t() { _arguments -s -- --zache-$t }\n_$t \"\$@\"\n'"
    done
}

comp_run() {
    zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn
        $1" TERM=xterm ZSH_BIN="$ZSH_TEST_BIN" "${@:2}" </dev/null
}

@test "a miss publishes the file, a hit runs nothing, REPLY untouched" {
    run comp_run 'REPLY=kept
        zache completion _t -- t; print -r -- $? $REPLY
        zache completion _t -- t; print -r -- $? $REPLY; runs
        f=$ZACHE_COMPLETION_DIR/_t
        sed -n 1p $f; grep -cxF "_t() { _arguments -s -- --zache-t }" $f'
    assert_output "0 kept
0 kept
runs 1
#compdef t
1"
}

@test "a first and a second line of 20 KB each, past the first read, are read whole, and the file hits" {
    run comp_run 'printf "#!/bin/sh\necho l >> \"\$HOME/log\"\nprintf \"#compdef l %%s\\n_l() { : }\\n\" \"\$1\"\n" > $HOME/bin/l
        chmod +x $HOME/bin/l
        local long=${(l:20000::x:)}
        zache completion _l -- l $long; zache completion _l -- l $long; print -r -- $?; runs'
    assert_output "0
runs 1"
}

@test "a #compdef line at the 1 KiB edge, 1023 to 1025 bytes, or bare, the whole output too, is kept whole, and the file hits" {
    # At the edge of the 1 KiB the line is looked for in first.
    bin_tool e 'echo e >> "$HOME/log"' 'printf "%s\n_e() { : }\n" "$1"'
    bin_tool e0 'echo e >> "$HOME/log"' 'printf "#compdef"'
    run comp_run 'local n line st l1
        for n in 1023 1024 1025 8; do
            line="#compdef e ${(l:n-11::x:)}"
            (( n > 8 )) || line="#compdef"
            zache completion _e$n -- e $line; zache completion _e$n -- e $line; st=$?
            l1=$(sed -n 1p $ZACHE_COMPLETION_DIR/_e$n)
            print -rn -- "$st $#l1 "
        done
        zache completion _e0 -- e0; zache completion _e0 -- e0; st=$?
        l1=$(sed -n 1p $ZACHE_COMPLETION_DIR/_e0)
        print -r -- "$st $#l1"; runs'
    assert_output "0 1023 0 1024 0 1025 0 8 0 8
runs 5"
}

@test "the file's size is its two lines and the length it states" {
    run comp_run 'zmodload -F zsh/stat b:zstat
        zache completion _t -- t; f=$ZACHE_COMPLETION_DIR/_t
        l2=$(sed -n 2p $f); l1=$(sed -n 1p $f)
        print -r -- $(zstat +size $f) $(( $#l1 + $#l2 + 2 + 10#$l2[33,42] ))'
    assert_output --regexp '^[0-9]+ [0-9]+$'
    assert_equal "${output% *}" "${output#* }"
}

@test "a changed tool, file or variable runs the producer again and replaces the file" {
    run comp_run 'zache completion --file $HOME/f --var X _t -- t; runs
        print x > $HOME/f
        zache completion --file $HOME/f --var X _t -- t; runs
        export X=1
        zache completion --file $HOME/f --var X _t -- t; runs
        zache completion --file $HOME/f --var X _t -- t; runs'
    assert_output "runs 1
runs 2
runs 3
runs 3"
}

@test "a script is not a completion, nor is a #compdefx line: 2 with one line, nothing published, its failure kept" {
    # Owns the whole text of the line of output with no #compdef line.
    bin_tool s 'echo s >> "$HOME/log"' 'echo "compdef _x x"'
    run comp_run 'zache completion --keep-failure _s -- s; print -r -- $?
        zache completion --keep-failure _s -- s; print -r -- $?; runs
        print -r -- files: $ZACHE_COMPLETION_DIR/*(N:t)'
    assert_line --index 0 --partial "zache: completion: _s: does not start with #compdef, so not a completion; for a script, use zache run"
    assert_line --index 0 --partial "retry: zache clean completion _s"
    assert_line --index 1 "2"
    assert_line --index 2 "2"
    assert_line --index 3 "runs 1"
    assert_line --index 4 "files:"
    assert_equal "${#lines[@]}" 5
    bin_tool cx 'echo "#compdefx t"'
    run comp_run 'zache completion --keep-failure _cx -- cx; print -r -- $? files: $ZACHE_COMPLETION_DIR/*(N:t)'
    assert_line --index 0 --partial "zache: completion: _cx: does not start with #compdef, so not a completion; for a script, use zache run"
    assert_line --index 0 --partial "retry: zache clean completion _cx"
    assert_line --index 1 "2 files:"
    assert_equal "${#lines[@]}" 2
    run comp_run 'zache completion _sn -- s; print -r -- $?
        zache completion _sn -- s; print -r -- $?
        print -r -- x: $_zache_part/comp/._sn(N:t)'
    assert_output "zache: completion: _sn: does not start with #compdef, so not a completion; for a script, use zache run
2
zache: completion: _sn: does not start with #compdef, so not a completion; for a script, use zache run
2
x:"
}

@test "a directory where a failure record goes: one store line naming it, then the failure; status repeats it" {
    run comp_run 'printf "#!/bin/sh\nexit 4\n" > $HOME/bin/bad; chmod +x $HOME/bin/bad
        zache completion --keep-failure _x -- bad >/dev/null 2>&1
        command rm -f $_zache_part/comp/._x; mkdir $_zache_part/comp/._x
        zache completion --keep-failure --var X _x -- bad; print -r -- $?
        zache status 2>&1 | grep -c "^zache: store.*comp/[.]_x"' 2>&1
    assert_line --index 0 --regexp "^zache: store .*/comp/[.]_x; "
    assert_line --index 1 --regexp '^zache: completion: _x: failed \(status 4\)'
    assert_line --index 2 2
    assert_line --index 3 1
    assert_equal "${#lines[@]}" 4
}

@test "a failing producer's failure is kept as comp/._t: its state is 2, silently, until an input changes" {
    run comp_run 'cp $HOME/bin/t $HOME/bin/t.ok
        printf "#!/bin/sh\necho t >> \"\$HOME/log\"\nexit 4\n" > $HOME/bin/t
        zache completion --keep-failure --var X _t -- t; print -r -- $?
        zache completion --keep-failure --var X _t -- t; print -r -- $?; runs
        print -r -- comp: $ZACHE_COMPLETION_DIR/*(N:t) x: $_zache_part/comp/.*(N:t)
        zache completion --keep-failure --force --var X _t -- t 2>/dev/null; print -r -- force $?; runs
        mv $HOME/bin/t.ok $HOME/bin/t; export X=1
        zache completion --keep-failure --var X _t -- t; print -r -- $?; runs
        print -r -- comp: $ZACHE_COMPLETION_DIR/*(N:t) x: $_zache_part/comp/.*(N:t)' 2>&1
    assert_line --index 0 --partial "zache: completion: _t: failed (status 4)"
    assert_line --index 0 --partial "retry: zache clean completion _t"
    assert_line --index 1 "2"
    assert_line --index 2 "2"
    assert_line --index 3 "runs 1"
    assert_line --index 4 "comp: x: ._t"
    assert_line --index 5 "force 2"
    assert_line --index 6 "runs 2"
    assert_line --index 7 "0"
    assert_line --index 8 "runs 3"
    assert_line --index 9 "comp: _t x:"
    assert_equal "${#lines[@]}" 10
}

@test "a failing producer is 2 with one line, and a valid earlier file stays; the line says its retry removes that file too, as it does" {
    # Owns the whole text of the failure line beside an earlier file.
    run comp_run 'zache completion --var X _t -- t
        export X=1
        printf "#!/bin/sh\nexit 4\n" > $HOME/bin/t
        zache completion --keep-failure --var X _t -- t; print -r -- $?
        sed -n 1p $ZACHE_COMPLETION_DIR/_t
        zache clean completion _t'
    assert_output "zache: completion: _t: failed (status 4); later calls return 2 silently until an input changes (the earlier file serves); retry, also removing it: zache clean completion _t
2
#compdef t
removed completion _t
removed completion failure _t"
}

@test "a kept failure is comp/._t beside the earlier comp/_t, which serves unchanged in compinit's view; status lists it, clean removes both" {
    run comp_run 'zache completion --var X _t -- t; cp $ZACHE_COMPLETION_DIR/_t $HOME/before
        export X=1
        printf "#!/bin/sh\necho t >> \"\$HOME/log\"\nexit 4\n" > $HOME/bin/t
        zache completion --keep-failure --var X _t -- t 2>/dev/null; print -r -- $?; runs
        f=($ZACHE_COMPLETION_DIR/.*(N)); print -r -- failure: ${f#$_zache_part/}
        print -r -- compinit: $ZACHE_COMPLETION_DIR/*(N:t)
        cmp -s $ZACHE_COMPLETION_DIR/_t $HOME/before && print -r -- unchanged
        zache completion --keep-failure --var X _t -- t; print -r -- hit $?; runs
        zache status | sed -n "/^completion failures:/,/^completions --at:/p" |
            sed -n "1p;2s/failed (status 4).*/failed (status 4)/p"
        zache clean completion _t
        print -r -- left: $ZACHE_COMPLETION_DIR/*(ND:t)' 2>&1
    assert_output "2
runs 2
failure: comp/._t
compinit: _t
unchanged
hit 2
runs 2
completion failures: 1
  _t  failed (status 4)
removed completion _t
removed completion failure _t
left:"
}

@test "a kept failure holds when its earlier file is then cut: 2, the producer not run, the cut file removed silently" {
    run comp_run 'zache completion --var X _t -- t
        export X=1
        printf "#!/bin/sh\necho t >> \"\$HOME/log\"\nexit 4\n" > $HOME/bin/t
        zache completion --keep-failure --var X _t -- t 2>/dev/null; print -r -- $?; runs
        f=$ZACHE_COMPLETION_DIR/_t
        print -rn -- "$(head -c 30 $f)" > $f
        zache completion --keep-failure --var X _t -- t; print -r -- $?; runs
        [[ -e $f ]] || print gone' 2>&1
    assert_line --index 0 2
    assert_line --index 1 'runs 2'
    assert_line --index 2 2
    assert_line --index 3 'runs 2'
    assert_line --index 4 gone
    assert_equal "${#lines[@]}" 5
}

@test "--force over a file not valid removes it first, silently, though the producer fails" {
    run comp_run 'zache completion _t -- t; print -rn x >> $ZACHE_COMPLETION_DIR/_t
        printf "#!/bin/sh\nexit 4\n" > $HOME/bin/t
        zache completion --force _t -- t 2>&1; print -r -- $?
        [[ -e $ZACHE_COMPLETION_DIR/_t ]] || print gone'
    assert_output "zache: completion: _t: failed (status 4)
2
gone"
}

@test "--force runs the producer on a current file, the next call hits; a failure keeps the file" {
    run comp_run 'zache completion _t -- t; zache completion --force _t -- t; print -r -- $?
        zache completion _t -- t; runs
        printf "#!/bin/sh\necho t >> \"\$HOME/log\"\nexit 4\n" > $HOME/bin/t.new
        chmod +x $HOME/bin/t.new; cp -p $HOME/bin/t $HOME/bin/t.ok
        mv $HOME/bin/t.new $HOME/bin/t
        zache completion --force _t -- t; print -r -- $?
        zache explain completion _t | sed -n "1s/;.*//p"
        sed -n 1p $ZACHE_COMPLETION_DIR/_t; runs'
    assert_output "0
runs 2
zache: completion: _t: failed (status 4)
2
completion _t: stale for the recorded call
#compdef t
runs 3"
}

@test "a file not valid is removed by the miss that finds it, silently" {
    run comp_run 'zache completion _t -- t; f=$ZACHE_COMPLETION_DIR/_t
        print -rn -- "$(head -c 30 $f)" > $f
        zache completion _t -- t; print -r -- $?; runs
        zache completion _t -- t; runs'
    assert_output '0
runs 2
runs 2'
}

@test "a file whose #compdef or header mark was damaged is not valid: compinit would pass it over, or run the header" {
    run comp_run 'f=$ZACHE_COMPLETION_DIR/_t
        for how in "1s/#c/xc/" "2s/#/x/"; do
            zache completion _t -- t; sed "$how" $f > $HOME/new; cat $HOME/new > $f
            zache completion _t -- t; runs; head -1 $f
        done'
    assert_output 'runs 2
#compdef t
runs 3
#compdef t'
}

@test "a file not valid is removed even when the producer fails, or the publish" {
    skip_root 'root ignores a mode that denies the owner'
    run comp_run 'zache completion _t -- t; f=$ZACHE_COMPLETION_DIR/_t
        print -rn -- "#compdef t" > $f
        printf "#!/bin/sh\nexit 1\n" > $HOME/bin/t
        zache completion _t -- t 2>/dev/null; print -r -- $? ${f}(N:t)
        command cp $HOME/bin/u $HOME/bin/t
        : > $f
        chmod 500 $_zache_part/tmp
        zache completion _t -- t 2>/dev/null; print -r -- $? ${f}(N:t)
        chmod 700 $_zache_part/tmp'
    assert_output "2
2"
}

@test "an empty file, and one with bytes past its length, are not valid" {
    run comp_run 'zache completion _t -- t; f=$ZACHE_COMPLETION_DIR/_t
        print x >> $f
        zache completion _t -- t; runs
        : > $f
        zache completion _t -- t; runs' 
    assert_output 'runs 2
runs 3'
}

@test "the input rules are run's: a launcher runs without --cmd, -v needs -o, an absent tool is 1" {
    run comp_run 'zache completion _t -- sh -c t; print -r -- $?; runs
        zache completion -v x _t -- t; print -r -- $?
        zache completion _t -- nosuch; print -r -- $?
        zache completion --cmd t _t -- sh -c t; print -r -- $?; runs'
    assert_line --index 0 0
    assert_line --index 1 'runs 1'
    assert_line --index 2 --regexp '^zache: completion: -v names the file -o writes: it needs -o'
    assert_line --index 3 3
    assert_line --index 4 1
    assert_line --index 5 0
    assert_line --index 6 'runs 2'
}

@test "a key and a completion of one name are kept apart" {
    run comp_run 'mk() { V=$W }; W=v; zache call -v V _t -- mk; zache completion _t -- t
        W=x; unset V; zache call -v V _t -- mk; print -r -- $? $V
        zache completion _t -- t; print -r -- $?; runs'
    assert_output "0 v
0
runs 1"
}

@test "a completion the store cannot take fails as its plain line does: told, 2, and the old one keeps serving" {
    run comp_run 'zache completion _t -- t; rmdir $_zache_part/tmp; : > $_zache_part/tmp
        bin=$HOME/bin/t; print -r -- "#" >> $bin; f=$fpath; was=$(<$_zache_part/comp/_t)
        zache completion _t -- t 2>&1; print -r -- $?
        zache completion _u -- t 2>&1; print -r -- $? $_zache_part/comp/_u(N)
        [[ $(<$_zache_part/comp/_t) == $was && $fpath == $f ]] && print -r -- as it was
        print -r -- $HOME/.cache/zache-off(N)'
    assert_line --index 0 --regexp '^zache: store write failed: '
    assert_line --index 1 'zache: completion: _t: not written'
    assert_line --index 2 2
    assert_line --index 3 'zache: completion: _u: not written'
    assert_line --index 4 2
    assert_line --index 5 'as it was'
    assert_equal "${#lines[@]}" 6
}

@test "off: a name not a _name is 3, an absent producer 1, otherwise _name written in the user's own directory at fpath's front" {
    run comp_run 'zache completion t -- t 2>/dev/null; print -r -- $?
        zache completion _t -- nosuch; print -r -- $?
        zache completion _t -- t; print -r -- $?; runs
        [[ $fpath[1] == $HOME/.cache/zache-off/comp ]] && print -r -- own
        head -1 $fpath[1]/_t
        print -r -- ${ZACHE_COMPLETION_DIR-unset} store: $HOME/.cache/zache(N)' ZACHE_DISABLE=1
    assert_output "3
1
0
runs 1
own
#compdef t
unset store:"
}

@test "off: compinit takes zache-off when TMPDIR is open to all, as /tmp is" {
    # compaudit also judges the parent of an fpath directory.
    mkdir "$BATS_TEST_TMPDIR/pub" && chmod 1777 "$BATS_TEST_TMPDIR/pub"
    run comp_run 'zache completion _t -- t
        autoload -Uz compinit; compinit -d $HOME/dump
        print -r -- ${_comps[t]-none}' ZACHE_DISABLE=1 TMPDIR="$BATS_TEST_TMPDIR/pub"
    assert_output "_t"
}

@test "compinit lists comp/, and zache's file wins over a copy on fpath before it loaded" {
    printf '#compdef t\n_t() { print other }\n' > "$h/other/_t"
    run comp_run 'fpath=($HOME/other $fpath); . $ZACHE_ROOT/zache.plugin.zsh
        zache completion _t -- t
        autoload -Uz compinit; compinit -d $HOME/dump
        print -r -- $_comps[t]
        autoload +X _t; functions _t | grep -c zache-t'
    assert_output "_t
1"
}

@test "the load makes comp/, and a completion another shell publishes later is listed" {
    run comp_run 'print -r -- ${ZACHE_COMPLETION_DIR:t} ${fpath[(Ie)$ZACHE_COMPLETION_DIR]} $([[ -d $ZACHE_COMPLETION_DIR ]] && print made)
        # Another shell publishes now.
        $ZSH_BIN -fc "path=($HOME/bin \$path); . $ZACHE_ROOT/zache.plugin.zsh; zache completion _t -- t"
        autoload -Uz compinit; compinit -d $HOME/dump
        print -r -- $_comps[t]'
    assert_output "comp 1 made
_t"
}

@test "init names the dump in the partition, dump/ 0700; the first start's compinit writes it, the next keeps it and reads it unchanged" {
    # The second start must read the dump without rewriting it.
    local start="zache completion _t -- t
        zmodload -F zsh/stat b:zstat
        [[ \$ZACHE_COMPDUMP == \${ZACHE_COMPLETION_DIR:h}/dump/zcompdump ]] &&
            print -r -- named \$(zstat +mode -o -- \${ZACHE_COMPDUMP:h})
        [[ -e \$ZACHE_COMPDUMP ]] && print -r -- found || print -r -- none
        autoload -Uz compinit; compinit -d \$ZACHE_COMPDUMP
        print -r -- \${_comps[t]-none} \$(zstat -F %s.%N +mtime -- \$ZACHE_COMPDUMP) \$(zstat +inode -- \$ZACHE_COMPDUMP)
        runs"
    run comp_run "$start"
    assert_success
    assert_line --index 0 'named 040700'
    assert_line --index 1 none
    assert_line --index 3 'runs 1'
    local first=${lines[2]}
    [[ $first == '_t '* ]] || { echo "first: $first"; false; }
    run comp_run "$start"
    assert_success
    assert_output "named 040700
found
$first
runs 1"
}

@test "each change to what compinit lists removes the dump and its .zwc; a hit, a republish of the same first line, a failure, -o and a failure's clean keep it" {
    # compinit reads a file's name and first line only.
    mkdir -p "$h/zf"
    chmod 755 "$h" "$h/zf"
    bin_tool f 'exit 1'
    bin_tool v 'cat "$HOME/vc"'
    printf '#compdef v\n_v() { : }\n' > "$h/vc"
    run comp_run "d() { : > \$ZACHE_COMPDUMP; : > \$ZACHE_COMPDUMP.zwc }
        g() {
            [[ -e \$ZACHE_COMPDUMP && -e \$ZACHE_COMPDUMP.zwc ]] && print -r -- \"\$1: kept\"
            [[ -e \$ZACHE_COMPDUMP || -e \$ZACHE_COMPDUMP.zwc ]] || print -r -- \"\$1: gone\"
        }
        d; zache completion _t -- t; g publish
        d; zache completion _t -- t; g hit
        d; zache completion --force _t -- t; g republish
        d; zache completion _v -- v; g 'v new'
        print -r -- '#compdef v vv' > \$HOME/vc
        d; zache completion --force _v -- v; g 'v first line changed'
        d; zache completion --at \$HOME/zf/_u -- u 2>/dev/null; g --at
        d; zache completion --force --at \$HOME/zf/_u -- u 2>/dev/null; g '--at republish'
        d; zache completion --at \$HOME/zf/_v -- v 2>/dev/null; g '--at v'
        print -r -- '#compdef v' > \$HOME/vc
        d; zache completion --force --at \$HOME/zf/_v -- v 2>/dev/null; g '--at v first line changed'
        mkdir \$HOME/zf/_d
        d; zache completion --at \$HOME/zf/_d -- t 2>/dev/null; g '--at a directory'
        d; zache completion _f -- f 2>/dev/null; g failure
        d; zache completion -o \$HOME/other/_o -- t; g -o
        d; zache clean completion _f >/dev/null; g 'clean of a failure'
        print -r -- x > \$ZACHE_COMPLETION_DIR/_g
        d; zache completion _g -- f 2>/dev/null; g 'not valid'
        d; zache clean completion _t >/dev/null; g clean"
    assert_success
    assert_output "publish: gone
hit: kept
republish: kept
v new: gone
v first line changed: gone
--at: gone
--at republish: kept
--at v: gone
--at v first line changed: gone
--at a directory: kept
failure: kept
-o: kept
clean of a failure: kept
not valid: gone
clean: gone"
}

@test "a start killed right after the completion changed leaves no dump that hides its new name, in comp/ and by --at" {
    mkdir -p "$h/zf"
    chmod 755 "$h" "$h/zf"
    bin_tool v 'cat "$HOME/vc"'
    local how file list="autoload -Uz compinit; compinit -C -u -d \$ZACHE_COMPDUMP
        print -r -- \${_comps[v]-none} \${_comps[vv]-none}"
    for how in _v "--at \$HOME/zf/_v"; do
        file=\$ZACHE_COMPLETION_DIR/_v
        [[ $how == _v ]] || file=\$HOME/zf/_v
        printf '#compdef v\n_v() { : }\n' > "$h/vc"
        run comp_run "fpath=(\$HOME/zf \$fpath)
            zache completion $how -- v 2>/dev/null; $list"
        assert_output '_v none'
        printf '#compdef vv\n_v() { : }\n' > "$h/vc"
        run comp_run "$die_when_fn
            die_when 'first $file; [[ \$l == \"#compdef vv\" ]]'
            zache completion --force $how -- v; print -r -- lived"
        assert_equal "$status" 137
        run comp_run "fpath=(\$HOME/zf \$fpath)
            zache completion $how -- v 2>/dev/null; $list"
        assert_output 'none _v'
        rm -rf "$h/.cache/zache" "$h/zf/_v"
    done
}

@test "a --at file made again after it was removed is offered, though a dump was written while it was gone" {
    mkdir -p "$h/zf"
    chmod 755 "$h" "$h/zf"
    run comp_run 'fpath=($HOME/zf $fpath); autoload -Uz compinit
        line() { zache completion --at $HOME/zf/_t -- t 2>/dev/null }
        line; rm $HOME/zf/_t; compinit -u -d $ZACHE_COMPDUMP; print -r -- ${_comps[t]-none}
        line; compinit -C -u -d $ZACHE_COMPDUMP; print -r -- ${_comps[t]-none}'
    assert_output 'none
_t'
}

@test "a start killed right after a file not valid went leaves no dump that offers it" {
    bin_tool f 'exit 1'
    run comp_run "print -r -- '#compdef f' > \$ZACHE_COMPLETION_DIR/_f; : > \$ZACHE_COMPDUMP
        $die_when_fn
        die_when '[[ ! -e \$ZACHE_COMPLETION_DIR/_f ]]'
        zache completion _f -- f; print -r -- lived"
    assert_equal "$status" 137
    run comp_run 'print -r -- dump: $ZACHE_COMPDUMP(N)'
    assert_output 'dump:'
}

@test "a dump another shell wrote just after a completion changed is removed too" {
    mkdir -p "$h/zf"
    chmod 755 "$h" "$h/zf"
    bin_tool f 'exit 1'
    run comp_run "c=\$ZACHE_COMPLETION_DIR
        # At the first command after TEST holds, a dump appears.
        dump_when() { w=0; trap \"if (( ! w )) && \$1; then w=1; : > \$ZACHE_COMPDUMP; fi\" DEBUG }
        g() { trap - DEBUG; print -r -- \$1 \$w \$ZACHE_COMPDUMP(N:t) }
        dump_when '[[ -e \$c/_t ]]'; zache completion _t -- t; g comp
        dump_when '[[ -e \$HOME/zf/_u ]]'; zache completion --at \$HOME/zf/_u -- u 2>/dev/null; g --at
        dump_when '[[ ! -e \$c/_t ]]'; zache clean completion _t >/dev/null; g clean
        dump_when '[[ ! -e \$HOME/zf/_u ]]'; zache clean completion \$HOME/zf/_u >/dev/null; g 'clean --at'
        print -r -- x > \$c/_f
        dump_when '[[ ! -e \$c/_f ]]'; zache completion _f -- f 2>/dev/null; g 'not valid'"
    assert_output "comp 1
--at 1
clean 1
clean --at 1
not valid 1"
}

@test "a --at file written elsewhere, by another partition or with zache off, never leaves this partition's dump with its old names" {
    mkdir -p "$h/zf"
    chmod 755 "$h" "$h/zf"
    bin_tool v 'cat "$HOME/vc"'
    local how styles line='zache completion --at $HOME/zf/_v -- v 2>/dev/null'
    local list='autoload -Uz compinit; compinit -C -u -d $ZACHE_COMPDUMP
        print -r -- ${_comps[v]-none} ${_comps[vv]-none}'
    for how in partition off new; do
        printf '#compdef v\n_v() { : }\n' > "$h/vc"
        # `new`: a dump from before the line was in this partition's config.
        styles="zstyle ':zache:' host one"
        if [[ $how == new ]]; then
            run comp_run "fpath=(\$HOME/zf \$fpath); $list"
            assert_output 'none none'
        else
            run comp_run "fpath=(\$HOME/zf \$fpath); $line; $list"
            assert_output '_v none'
        fi
        printf '#compdef vv\n_v() { : }\n' > "$h/vc"
        if [[ $how == off ]]; then
            run comp_run "$line" ZACHE_DISABLE=1
        else
            styles="zstyle ':zache:' host two"
            run comp_run "$line"
        fi
        assert_equal "$(head -n 1 "$h/zf/_v")" '#compdef vv'
        styles="zstyle ':zache:' host one"
        run comp_run "fpath=(\$HOME/zf \$fpath); $line; $list"
        assert_output 'none _v'
        # A dump made while the tool failed holds the other's name.
        if [[ $how == partition ]]; then
            printf '#compdef v\n_v() { : }\n' > "$h/vc"
            styles="zstyle ':zache:' host two"
            run comp_run "$line"
            mv "$h/vc" "$h/vc.off"
            styles="zstyle ':zache:' host one"
            run comp_run "rm -f \$ZACHE_COMPDUMP; fpath=(\$HOME/zf \$fpath); $line; $list"
            assert_output '_v none'
            printf '#compdef vv\n_v() { : }\n' > "$h/vc"
            run comp_run "fpath=(\$HOME/zf \$fpath); $line; $list"
            assert_output 'none _v'
        fi
        rm -rf "$h/.cache/zache" "$h/zf/_v"
    done
}

@test "a dump that cannot be removed is told by the store line, once, and the completion is written: dump/ a file, or not writable" {
    skip_root 'permissions do not bind root'
    local how
    for how in 'rm -rf $d; : > $d' 'chmod 500 $d' 'chmod 000 $d'; do
        run comp_run ": > \$ZACHE_COMPDUMP; d=\${ZACHE_COMPDUMP:h}
            $how
            zache completion _t -- t; print -r -- \$? \$ZACHE_COMPLETION_DIR/_t(N:t)
            [[ -d \$d ]] && chmod 700 \$d" 2>&1
        assert_line --partial "/dump; check space and permissions"
        assert_line '0 _t'
        assert_equal "${#lines[@]}" 2
        rm -rf "$h/.cache/zache"
    done
}

@test "the store removed, the next start has no dump, and compinit lists no name gone with it" {
    run comp_run "zache completion _t -- t
        autoload -Uz compinit; compinit -d \$ZACHE_COMPDUMP; print -r -- \${_comps[t]-none}"
    assert_output _t
    rm -rf "$h/.cache/zache"
    run comp_run "[[ -e \$ZACHE_COMPDUMP ]] || print -r -- none
        autoload -Uz compinit; compinit -d \$ZACHE_COMPDUMP; print -r -- \${_comps[t]-none}"
    assert_output "none
none"
}

@test "a name published after the dump is seen by ez-compinit's cached start" {
    # A submodule not fetched fails, as a skip would hide it.
    [[ -f $ZACHE_ROOT/tests/deps/ez-compinit/ez-compinit.plugin.zsh ]] ||
        fail 'ez-compinit is missing: run make test-deps'
    run comp_run "zstyle ':plugin:ez-compinit' 'use-cache' yes
        ZSH_COMPDUMP=\$ZACHE_COMPDUMP
        source \$ZACHE_ROOT/tests/deps/ez-compinit/ez-compinit.plugin.zsh
        zache completion _t -- t
        run-compinit; print -r -- \${_comps[t]-} \${_comps[u]-none}
        [[ -e \$ZACHE_COMPDUMP ]] && print -r -- written
        \$ZSH_BIN -fc \"path=(\$HOME/bin \\\$path); . \$ZACHE_ROOT/zache.plugin.zsh; zache completion _u -- u\"
        [[ -e \$ZACHE_COMPDUMP ]] || print removed
        unfunction compinit; autoload -Uz compinit
        compinit -i -d \$ZACHE_COMPDUMP; print -r -- \${_comps[u]-none}"
    # Found, not indexed: ez-compinit compiles the dump in the background and
    # may add a line.
    assert_line '_t none'
    assert_line written
    assert_line removed
    assert_line _u
}

@test "ZSH_COMPDUMP is the user's: set before or after, exported or not, or unset, it and its file stay as they were, through a change, a reload and off" {
    printf '#files: 1\tversion: x\n' > "$h/mine"
    local show='print -r -- ${ZSH_COMPDUMP-unset} ${(t)ZSH_COMPDUMP}'
    local uses="zache clean completion --all >/dev/null; zache completion _t -- t
        . \$ZACHE_ROOT/zache.plugin.zsh; ZACHE_DISABLE=1 . \$ZACHE_ROOT/zache.plugin.zsh"
    run comp_run "$uses; $show"
    assert_output unset
    run comp_run "$uses; $show" ZSH_COMPDUMP="$h/mine"
    assert_output "$h/mine scalar-export"
    local zache_setup="ZSH_COMPDUMP=\$HOME/mine"
    run zsh_run "path=(\$HOME/bin \$path); $zache_setup; $load_plugin; $uses; $show"
    assert_output "$h/mine scalar"
    run comp_run "$zache_setup; $uses; $show"
    assert_output "$h/mine scalar"
    assert [ -e "$h/mine" ]
}

@test "off, ZACHE_COMPDUMP is unset, an inherited one too" {
    run comp_run 'print -r -- off ${ZACHE_COMPDUMP-none}' ZACHE_DISABLE=1 ZACHE_COMPDUMP=/env/dump
    assert_output 'off none'
}

@test "on, ZACHE_COMPDUMP replaces an inherited one and is never exported, so a child off or without zache never writes into the partition" {
    run comp_run "[[ \$ZACHE_COMPDUMP == */dump/zcompdump ]] && print -r -- named
        print -r -- \${(t)ZACHE_COMPDUMP}
        ZACHE_DISABLE=1 \$ZSH_BIN -fc '. \$ZACHE_ROOT/zache.plugin.zsh; print -r -- child \${ZACHE_COMPDUMP-none}'
        \$ZSH_BIN -fc 'print -r -- plain \${ZACHE_COMPDUMP-none}'" ZACHE_COMPDUMP=/env/dump
    assert_output "named
scalar
child none
plain none"
}

@test "a reload off unsets ZACHE_COMPDUMP, a reload into another store names that store's" {
    run comp_run "on=\$ZACHE_COMPDUMP
        ZACHE_DISABLE=1 . \$ZACHE_ROOT/zache.plugin.zsh
        print -r -- reload off \${ZACHE_COMPDUMP-none}
        . \$ZACHE_ROOT/zache.plugin.zsh
        [[ \$ZACHE_COMPDUMP == \$on ]] && print -r -- reload named
        zstyle ':zache:' dir \$HOME/s2; . \$ZACHE_ROOT/zache.plugin.zsh
        [[ \$ZACHE_COMPDUMP == */s2/*/dump/zcompdump ]] && print -r -- another store"
    assert_success
    assert_output "reload off none
reload named
another store"
}

# own_run PATH CODE: with the compdump style.
own_run() {
    zsh_run "path=(\$HOME/bin \$path); zmodload zsh/zutil; zstyle ':zache:' compdump $1
        $load_plugin
        $2" 2>&1
}

@test "the compdump style: ZACHE_COMPDUMP is that path, and a change removes that dump and its .zwc; a hit keeps them; zache's own goes with it, or it would be stale once the style is taken off" {
    run own_run '$HOME/mine' 'print -r -- $ZACHE_COMPDUMP
        d() { print "#files: 1	version: x" > $HOME/mine; : > $HOME/mine.zwc }
        g() { print -r -- $1: $HOME/mine*(N:t) }
        own=${ZACHE_COMPLETION_DIR:h}/dump/zcompdump; : > $own; : > $own.zwc
        d; zache completion _t -- t; g publish
        d; zache completion _t -- t; g hit
        d; zache clean completion _t >/dev/null; g clean
        print -r -- own: $own*(N)'
    assert_output "$h/mine
publish:
hit: mine mine.zwc
clean:
own:"
}

@test "the compdump style removes nothing but a dump: another file, a directory, a FIFO; and a link to a dump, not what it links to" {
    printf 'precious\n' > "$h/file"
    : > "$h/empty"
    mkdir "$h/dir"
    mkfifo "$h/fifo"
    printf '#files: 1\tversion: x\n' > "$h/real"
    ln -s real "$h/link"
    local x
    for x in file empty dir fifo none link; do
        run own_run "\$HOME/$x" "zache completion _t -- t; print -r -- \$?"
        assert_output 0
        rm -rf "$h/.cache/zache"
    done
    assert_equal "$(cat "$h/file")" precious
    assert [ -e "$h/empty" ]
    assert [ -d "$h/dir" ]
    assert [ -p "$h/fifo" ]
    assert [ -e "$h/real" ]
    assert [ ! -L "$h/link" ]
}

@test "the compdump style's dump that cannot be removed is told, once, and the completion is written" {
    skip_root 'permissions do not bind root'
    mkdir "$h/ro"
    printf '#files: 1\tversion: x\n' > "$h/ro/d"
    chmod 500 "$h/ro"
    run own_run '$HOME/ro/d' 'zache completion _t -- t; print -r -- $? $ZACHE_COMPLETION_DIR/_t(N:t)'
    chmod 700 "$h/ro"
    assert_output "zache: cannot remove compinit's dump, which is out of date: $h/ro/d; check the permissions of its directory
0 _t"
}

@test "a compdump style that is no one absolute path turns zache off, told; an empty one is none" {
    run own_run 'rel/dump' 'print -r -- ${ZACHE_COMPDUMP-none}'
    assert_output "zache: off: the compdump style must be an absolute path: rel/dump
none"
    run own_run '/a /b' 'print -r -- ${ZACHE_COMPDUMP-none}'
    assert_output "zache: off: the compdump style takes one value: /a /b
none"
    run own_run "''" 'print -r -- ${ZACHE_COMPDUMP:t}'
    assert_output zcompdump
}

@test "the producer is the file the lookup found, with the plain line's argv[0]" {
    mkdir -p "$h/d0"
    printf 'x\n' > "$h/d0/${ZSH_TEST_BIN##*/}"
    run comp_run "path=(\$HOME/d0 \${ZSH_TEST:h} \$path)
        zache completion --cmd \${ZSH_TEST:t} _z -- \${ZSH_TEST:t} -fc 'print -r -- \"#compdef z\"; print -r -- \"# \$0\"'; print -r -- \$?
        print -r -- \${\${(f)\"\$(<\$ZACHE_COMPLETION_DIR/_z)\"}[3]}" ZSH_TEST="$ZSH_TEST_BIN"
    assert_output "0
# ${ZSH_TEST_BIN##*/}"
}

# What a start left: zache, and what compinit registered.
comps='print -r -- "zache=${+functions[zache]} zt=${_comps[zt]-none} zache-comp=${_comps[zache]-none}"'

@test "a manager's load serves a second start: fpath and the plugin file as Antidote's static file writes them, or the file sourced by its name from fpath" {
    # The plugin as a link where each manager keeps it, loaded by its own line.
    bin_tool zt 'echo zt >> "$HOME/log"' 'printf "#compdef zt\n_zt() { : }\n"'
    mkdir -p "$h/plugins"
    ln -s "$ZACHE_ROOT" "$h/plugins/zache"
    local load rc
    for load in 'fpath+=( $HOME/plugins/zache ); source $HOME/plugins/zache/zache.plugin.zsh' \
        'fpath=( $HOME/plugins/zache $fpath ); source ${^fpath}/zache.plugin.zsh(N[1])'; do
        rm -rf -- "${h:?}/.cache/zache" "$h/log"
        rc="path=(\$HOME/bin \$path)
$load
zache completion _zt -- zt
autoload -Uz compinit && compinit -i -d \$ZACHE_COMPDUMP"
        run zsh_start "$rc" "$comps"
        assert_output 'zache=1 zt=_zt zache-comp=_zache'
        run zsh_start "$rc" "$comps"
        assert_output 'zache=1 zt=_zt zache-comp=_zache'
        run zsh_run "$runs_fn
            runs"
        assert_output 'runs 1'
    done
}

@test "the recipes' lines on stand-ins: set up at the first start, none run at the second" {
    # Stand-ins print what the real tools' lines load.
    local t
    for t in fzf zoxide starship direnv atuin pyenv; do
        bin_tool $t "echo $t >> \"\$HOME/log\"" "echo typeset -g ${t}_loaded=1"
    done
    for t in gh kubectl uv ruff rg just; do
        bin_tool $t "echo $t >> \"\$HOME/log\"" "printf '#compdef $t\n_$t() { : }\n'"
    done
    local rc="path=(\$HOME/bin \$path)
source \$ZACHE_ROOT/zache.plugin.zsh
$(readme_block 'recipe: tools' docs/recipes.md)
autoload -Uz compinit && compinit -i -d \$ZACHE_COMPDUMP"
    local shown='print -r -- loaded $fzf_loaded$zoxide_loaded$starship_loaded$direnv_loaded$atuin_loaded$pyenv_loaded
        print -r -- comps ${_comps[gh]-} ${_comps[kubectl]-} ${_comps[uv]-} ${_comps[ruff]-} ${_comps[just]-}'
    run zsh_start "$rc" "$shown"
    assert_line 'loaded 111111'
    assert_line 'comps _gh _kubectl _uv _ruff _just'
    run zsh_run "$runs_fn
        runs"
    assert_output 'runs 12'
    run zsh_start "$rc" "$shown"
    assert_line 'loaded 111111'
    run zsh_run "$runs_fn
        runs"
    assert_output 'runs 12'
    run zsh_start "$rc" "$shown" _ZO_ECHO=1
    assert_line 'loaded 111111'
    run tail -1 "$h/log"
    assert_output zoxide
    run zsh_run "$runs_fn
        runs"
    assert_output 'runs 13'
}
