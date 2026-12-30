#!/usr/bin/env bats
#
# clean: removing records, failures and partitions, named as status shows them.

load '../lib/test_helper.bash'
load '../lib/cli.bash'

setup() {
    cli_setup
}

@test "clean removes what a pattern matches, and --all every record and completion, keeping the store's directories" {
    run cli_run 'put a:1; put a:2; put b; zache completion _t -- t
        zache clean call "a:*"; keys
        zache clean completion "_t"; print -r -- $ZACHE_COMPLETION_DIR/*(N:t) $ZACHE_COMPLETION_DIR(N/:t)
        put c; zache completion _t -- t
        zache clean --all; keys; print -r -- left: $ZACHE_COMPLETION_DIR/*(N:t)
        print -r -- kept: $_zache_part/*(N/:t)'
    assert_output "removed call a:1
removed call a:2
b
removed completion _t
comp
removed call b
removed call c
removed completion _t
left:
kept: call comp dump tmp"
}

@test "clean leaves the shell none of its own functions" {
    run cli_run 'before=(${(k)functions}); zache clean call none >/dev/null 2>&1
        zache status >/dev/null; own=(${(k)functions[(I)_zache_(clean_(args|list|remove|record)|bundle_clean|run_remove|run_clean_rest|at_remove|parses|match)]}); print -r -- "own: $own"'
    assert_output 'own: '
}

@test "clean <subcommand> --all removes every entry of that subcommand only" {
    # Owns the whole text of clean's kept-files line. A dotfile is never
    # zache's.
    run cli_run 'put a; put b; zache run r1 -- p; zache run --source rs -- p
        zache completion _t -- t; : > $_zache_part/run_src/orphan; : > $_zache_part/run_src/.mine
        zache clean call --all; keys
        zache clean run --all; keys; print -r -- run_src: $_zache_part/run_src/*(DN:t)
        zache clean completion --all; print -r -- comp: $ZACHE_COMPLETION_DIR/*(N:t)
        print -r -- kept: $_zache_part/*(N/:t)'
    assert_output "removed call a
removed call b
r1
rs
removed run r1
removed run rs
removed kept files no record names: 1
run_src: .mine
removed completion _t
comp:
kept: call comp dump run run_src tmp"
}

@test "clean --all and <subcommand> --all with nothing to remove say so" {
    run cli_run 'zache clean --all; zache clean run --all; zache clean call --all
        zache clean completion --all; print -r -- $?'
    assert_output "removed nothing: no record or completion
removed nothing: no run entry
removed nothing: no call entry
removed nothing: no completion entry
0"
}

@test "clean --others and status take only partitions: the shape, the user's 0700 directory, this format's directories; nothing to remove is said" {
    # Owns the whole text of the lines of partitions not removed. Each entry
    # here breaks one rule of a partition's name, mode or content. On host h1,
    # for a known order.
    styles="zstyle ':zache:' host h1" run cli_run 'r=${_zache_part:h}
        mkdir -p $r/${_zache_format}-old-x86_64-5.0/{run,run_src,call,comp,bundle,tmp} $r/${_zache_format}-h.x-x86_64-5.0/{run,comp,tmp} $r/${_zache_format}-open-x86_64-5.9/run $r/${_zache_format}-sfile-x86_64-5.9 $r/${_zache_format}-other-x86_64-5.9/other $r/${_zache_format}-user-a-.b/tmp $r/${_zache_format}-empty-x86_64-5.9 $r/${_zache_format}-plus-x86_64-5.9+dev/run $r/${_zache_format}-dev-x86_64-dev/run $r/${_zache_format}--dash-x86_64-5.9/run $r/98-fmt4-x86_64-5.9/{s,b,comp,x,tmp} $r/0-comp-x86_64-5.9/{comp,tmp} $r/99-new-x86_64-5.9/comp $r/mine
        chmod 700 $r/mine $r/${_zache_format}-old-x86_64-5.0 $r/${_zache_format}-h.x-x86_64-5.0 $r/${_zache_format}-sfile-x86_64-5.9 $r/${_zache_format}-other-x86_64-5.9 $r/${_zache_format}-user-a-.b $r/${_zache_format}-empty-x86_64-5.9 $r/${_zache_format}-plus-x86_64-5.9+dev $r/${_zache_format}-dev-x86_64-dev $r/${_zache_format}--dash-x86_64-5.9 $r/98-fmt4-x86_64-5.9 $r/0-comp-x86_64-5.9 $r/99-new-x86_64-5.9
        chmod 705 $r/${_zache_format}-open-x86_64-5.9
        print notes > $r/${_zache_format}-sfile-x86_64-5.9/run; print notes > $r/${_zache_format}-user-a-.b/tmp/notes
        command ln -s $r/${_zache_format}-old-x86_64-5.0 $r/${_zache_format}-link-x86_64-5.9
        print notes > $r/${_zache_format}-file-x86_64-5.9; chmod 600 $r/${_zache_format}-file-x86_64-5.9
        zache status | sed -n "/^other partitions/,\$p" | sed "s/  [0-9]*K .*//"
        zache clean --others
        l=($r/*(N)); print -r -- ${${l/#$_zache_part/OWN}:t}
        zache clean --others'
    assert_output "other partitions: 5
  ${zache_format}-dev-x86_64-dev
  ${zache_format}-empty-x86_64-5.9
  ${zache_format}-h.x-x86_64-5.0
  ${zache_format}-old-x86_64-5.0
  ${zache_format}-plus-x86_64-5.9+dev
not removed (not private, or holds other files; remove by hand): 3
  ${zache_format}-open-x86_64-5.9
  ${zache_format}-other-x86_64-5.9
  ${zache_format}-sfile-x86_64-5.9
other formats (remove by hand): 3
  0-comp-x86_64-5.9
  98-fmt4-x86_64-5.9
  99-new-x86_64-5.9
removed partition ${zache_format}-dev-x86_64-dev
removed partition ${zache_format}-empty-x86_64-5.9
removed partition ${zache_format}-h.x-x86_64-5.0
removed partition ${zache_format}-old-x86_64-5.0
removed partition ${zache_format}-plus-x86_64-5.9+dev
0-comp-x86_64-5.9 ${zache_format}--dash-x86_64-5.9 ${zache_format}-file-x86_64-5.9 OWN ${zache_format}-link-x86_64-5.9 ${zache_format}-open-x86_64-5.9 ${zache_format}-other-x86_64-5.9 ${zache_format}-sfile-x86_64-5.9 ${zache_format}-user-a-.b 98-fmt4-x86_64-5.9 99-new-x86_64-5.9 mine
removed nothing: no other partition zache can remove; zache status lists 6 to remove by hand"
}

@test "clean: bad usage is 3" {
    # In one zsh (usage_run): status|lines|the line|nothing to check.
    run usage_run "path=(\$HOME/bin \$path)
        $load_plugin" '' clean 'clean k' 'clean --all x' 'clean --others --all' \
        'clean completion' 'clean -x a' 'clean run -x a' 'clean run --all x' \
        'clean run --others'
    local usage='needs what to remove: --all for everything; zache help clean shows the rest'
    assert_output "3|1|zache: clean: $usage|
3|1|zache: clean: unknown subcommand: k|
3|1|zache: clean: --all takes nothing else|
3|1|zache: clean: --others takes nothing else|
3|1|zache: clean: completion needs patterns or --all|
3|1|zache: clean: unknown option: -x|
3|1|zache: clean: unknown option: -x|
3|1|zache: clean: run --all takes nothing else|
3|1|zache: clean: unknown option: --others|"
}

@test "clean: a record or link the directory's mode keeps is told, 2" {
    skip_root 'root ignores a mode that denies the owner'
    # Judged by the entry being gone: a dangling symlink the mode keeps.
    run cli_run 'put k; command ln -s $HOME/nowhere $_zache_part/call/dl
        chmod 500 $_zache_part/call
        zache clean call k dl; print -r -- $?; chmod 700 $_zache_part/call'
    assert_line --index 0 --regexp '^zache: clean: cannot remove call dl'
    assert_line --index 1 --regexp '^zache: clean: cannot remove call k'
    assert_line --index 2 2
    assert_equal "${#lines[@]}" 3
}

@test "clean: run's kept files the mode keeps are told, 2" {
    skip_root 'root ignores a mode that denies the owner'
    run cli_run 'zache run --source k -- p; touch $_zache_part/run_src/stray
        chmod 500 $_zache_part/run_src
        zache clean run k; print -r -- $?
        zache clean run --all; print -r -- $?; chmod 700 $_zache_part/run_src'
    assert_output --regexp "^removed run k
zache: clean: cannot remove the kept files of run k: .*/run_src
2
zache: clean: cannot remove the kept files in .*/run_src
2\$"
}

@test "clean run PATTERN takes the kept files of each key it removes, and no other key's" {
    run cli_run 'for k in a a.b ab b; do zache run --source $k -- p; done
        zache clean run "a*"; print -r -- $?
        k=($_zache_part/run_src/*(N:t)); print -r -- kept: ${(u)k%%@*}'
    assert_output 'removed run a
removed run a.b
removed run ab
0
kept: b'
}

@test "clean: a run record the mode keeps keeps its kept file, by --all and run --all" {
    skip_root 'root ignores a mode that denies the owner'
    # A record left still names its kept file.
    local all
    for all in --all 'run --all'; do
        run cli_run "zache run k1 -- p; zache run --path k2 -- p
            chmod 500 \$_zache_part/run
            zache clean $all; print -r -- \$?; chmod 700 \$_zache_part/run
            k=(\$_zache_part/run_src/k2@*(N:t)); print -r -- kept: \${(u)k%%@*}"
        assert_line --regexp '^zache: clean: cannot remove run k1'
        assert_line --regexp '^zache: clean: cannot remove run k2'
        refute_line --partial 'no record names'
        assert_line 2
        assert_line 'kept: k2'
    done
}

@test "clean reports a pattern that matched nothing, and takes options before the patterns only" {
    run cli_run 'put a1; put a2; put b
        for a in "clean call a1 none" "clean call a* a2" "clean call b --others" "clean call b -x" "clean call b --" \
                 "clean call -- -x" clean "clean -- call b" "clean foo" "clean call --all"; do
            zache ${=a}; print -r -- $?
        done'
    assert_output "matched nothing: call none
removed call a1
0
removed call a2
0
zache: clean: options come before the patterns: --others
3
zache: clean: options come before the patterns: -x
3
zache: clean: -- comes before the patterns
3
matched nothing: call -x
0
zache: clean: needs what to remove: --all for everything; zache help clean shows the rest
3
zache: clean: needs what to remove: --all for everything; zache help clean shows the rest
3
zache: clean: unknown subcommand: foo
3
removed call b
0"
}

@test "clean reports a blank pattern as matching nothing, given alone, after --, or among others" {
    run cli_run 'put a1
        zache clean run ""; print -r -- $?
        zache clean call -- ""; print -r -- $?
        zache clean call "" a1; print -r -- $?'
    assert_output "matched nothing: run ''
0
matched nothing: call ''
0
matched nothing: call ''
removed call a1
0"
}

@test "clean: a pattern matches each entry's one name: an implicit key by its hashed name, never by its words, a --at failure by its place" {
    # A pattern runs over names, not over the words after a hashed name.
    tools_setup
    run cli_run 'zache run -- tool A; zache run -- tool B; zache run tool-k -- tool c; zache run -- tool D
        zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null
        zache clean run -- "-- tool A" "tool A"; print -r -- $?
        zache clean run "-- tool A" 2>&1; print -r -- $?
        n=$(hashed "tool A"); zache clean run "$n"
        zache clean run "tool*"
        zache clean run "+*"
        zache clean completion "*/zf/*" | home; print -r -- $HOME/zf/_b(N)
        zache status | grep -c "^  "'
    assert_output --regexp "^matched nothing: run '-- tool A'
matched nothing: run 'tool A'
0
zache: clean: unknown option: '-- tool A'
3
removed run \+[0-9a-f]{8}  -- tool A
removed run tool-k
removed run \+[0-9a-f]{8}  -- tool [BD]
removed run \+[0-9a-f]{8}  -- tool [BD]
removed completion failure HOME/zf/_b

0$"
}

@test "clean: a pattern matches an implicit key's record not valid by its name, as status shows it" {
    # Its words cannot be read, so status shows its hashed name alone.
    run cli_run 'zache run -- p A; f=($_zache_part/run/+*); print -rn -- x >> $f
        zache clean run "+*" | sed -E "s/[+][0-9a-f]{8}/+H/"'
    assert_output 'removed run +H'
}

@test "clean takes a name as status shows it, and a pattern only when no name equals it" {
    # A name is taken literally before it is a pattern.
    tools_setup
    mkdir -p "$h/s f[1]"
    chmod 755 "$h/s f[1]"
    run cli_run 'for w in "a[1]" "*"; do zache run -- tool $w; done
        zache completion --keep-failure --at "$HOME/s f[1]/_w" -- bad 2>/dev/null
        l=$(zache status | sed -n "/^completion failures:/{n;p;}"); l=${${l#  }%%  *}
        eval "zache clean completion $l"
        zache clean run "["; print -r -- $?
        n=$(hashed "tool '"'"'*'"'"'"); zache clean run "$n"; print -r -- $?
        zache status | sed -n "/^runs:/,/^calls:/p" | grep -c "^  +"' 2>&1
    assert_output --regexp "^removed completion failure '/[^']*/s f\[1\]/_w'
matched nothing: run '\['
0
removed run \+[0-9a-f]{8}  -- tool '\*'
0
1$"
}

@test "clean: a word that does not parse is a name only: it matches nothing, or the entry it names, and where the listing is refused" {
    skip_root 'root reads a directory of mode 000'
    tools_setup
    mkdir -p "$h/(x"
    chmod 755 "$h/(x"
    run cli_run 'zache run k -- tool
        zache completion --keep-failure --at "$HOME/(x/_w" -- bad 2>/dev/null
        zache clean run "(y"; print -r -- "on $?"
        zache clean completion "(y"; print -r -- "comp $?"
        chmod 000 $_zache_part/run
        zache clean run "(x"; print -r -- "refused $?"
        chmod 700 $_zache_part/run
        zache clean completion "$HOME/(x/_w" | home; print -r -- "name $pipestatus[1]"' 2>&1
    assert_output --regexp "^matched nothing: run '\\(y'
on 0
matched nothing: completion '\\(y'
comp 0
zache: clean: .*
refused 2
removed completion failure 'HOME/\\(x/_w'
name 0$"
}

@test "clean takes a keyless call by its hashed name, that record alone" {
    tools_setup
    run cli_run 'ma() { typeset -g V=1 }; mb() { typeset -g W=1 }
        zache call -v V -- ma A; zache call -v W -- mb B
        n=$(hashed "ma A")
        zache clean call "$n  -- ma A" "${n[1,5]}" | sed "s/$n/+H/; s/${n[1,5]}/+P/"
        zache clean call "$n" | sed "s/$n/+H/"; print -r -- $pipestatus[1]
        zache status | sed -En "s/^  [+][0-9a-f]{8}  (-- [^ ]* [^ ]*).*/+H  \\1/p"'
    assert_output "matched nothing: call '+H  -- ma A'
matched nothing: call +P
removed call +H  -- ma A
0
+H  -- mb B"
}

@test "clean removes hashed records of any inputs: by +hash, by --all, and a --at failure with --var by its retry" {
    # Input names that must not be read as math.
    tools_setup
    printf 'zache call -v x -- mk A\n' > "$h/cfg.zsh"
    run cli_run 'export LANG=C
        zache run --var LANG -- tool A; zache run -f $HOME/x -- tool B
        zache run -- $HOME/bin/tool C; zache run --var LANG -- tool D
        source $HOME/cfg.zsh
        zache completion --keep-failure --var LANG --at $HOME/zf/_b -- bad 2>/dev/null
        n=$(hashed "tool A"); zache clean run "$n" 2>&1; print -r -- $?
        n=$(hashed "tool D")
        zache clean run "$n" 2>&1 | sed "s/+[0-9a-f]*/+H/"
        zache clean run --all 2>&1 | sed "s/+[0-9a-f]*/+H/"
        zache clean call --all 2>&1 | sed "s/+[0-9a-f]*/+H/"
        zache clean completion $HOME/zf/_b 2>&1 | home; print -r -- $?
        zache status | grep -c "^  "'
    assert_output --regexp '^removed run \+[0-9a-f]{8}  -- tool A
0
removed run \+H  -- [^ ]*tool [BCD]
removed run \+H  -- [^ ]*tool [BCD]
removed run \+H  -- [^ ]*tool [BCD]
removed call \+H  -- mk A
removed completion failure HOME/zf/_b
0
0$'
}

@test "a --at file whose directory cannot be entered: status says so, clean keeps the record, 2, and removes both once it can" {
    skip_root 'root enters any directory'
    tools_setup
    local d
    bin_tool good 'echo "#compdef good"'
    # The file's own directory, then one above it.
    for d in shut shut/in; do
        mkdir -p "$h/$d"
        run cli_run 'd=$HOME/$D; zache completion --at $d/_a -- good 2>/dev/null
            chmod 000 $HOME/shut
            zache status | grep "shut.*/_a" | home
            zache explain completion --at $d/_a | grep -E "  file|  place" | home
            zache clean completion $d/_a 2>&1 | home; print -r -- $pipestatus[1]
            chmod 700 $HOME/shut
            zache clean completion $d/_a | home; ls $d' D="$d"
        assert_line --partial "HOME/$d/_a  its file cannot be reached: a directory above it cannot be entered"
        assert_line "  file HOME/$d/_a: cannot be reached: a directory above it cannot be entered"
        assert_line "zache: clean: cannot remove completion --at HOME/$d/_a: a directory above it cannot be entered"
        refute_line --partial '  place:'
        assert_line 2
        assert_line "removed the file zache wrote: HOME/$d/_a"
    done
}

@test "clean: a completion goes from a store that takes no write, and a bundle makes it again once it does; a store removed by hand has nothing to remove" {
    tools_setup
    bin_tool good 'echo "#compdef good"'
    mkdir -p "$h/.zache"
    echo 'completion _g -- good' > "$h/.zache/m.zache"
    sleep 1.1
    run cli_run 'for i in 1 2; do zache bundle --manual m; sleep 1.1; done; zache bundle --manual m
        p=${_zache_part:?}; print -r -- records $p/bundle/+*(N:t)
        mv $p/tmp $HOME/kept; : > $p/tmp
        zache clean completion _g >/dev/null 2>&1; print -r -- $? $p/bundle/+*(N:t)
        rm $p/tmp; mv $HOME/kept $p/tmp
        zache bundle --manual m; print -r -- $p/comp/_*(N:t)
        mv $p $HOME/gone; zache clean --all; print -r -- $? ${p}(N:t)'
    assert_line --index 0 --regexp '^records \+[0-9]+\.m$'
    assert_line --index 1 --regexp '^0 \+[0-9]+\.m$'
    assert_line --index 2 '_g'
    assert_line --index 3 'removed nothing: no record or completion'
    assert_line --index 4 '0'
}

@test "clean: a completion a manual bundle holds is made again though bundle/ takes no write; --all, whose records stay, is 2" {
    skip_root 'root writes in any directory'
    tools_setup
    bin_tool good 'echo "#compdef good"'
    mkdir -p "$h/.zache"
    echo 'completion _g -- good' > "$h/.zache/m.zache"
    sleep 1.1
    run cli_run 'for i in 1 2; do zache bundle --manual m; sleep 1.1; done
        b=${_zache_part:?}/bundle; chmod 500 $b
        zache clean completion _g >/dev/null; print -r -- $?
        zache bundle --manual m 2>/dev/null; print -r -- $b:h/comp/_*(N:t)
        zache clean --all 2>&1 | grep bundle; print -r -- $pipestatus[1]; chmod 700 $b'
    assert_line --index 0 0
    assert_line --index 1 _g
    assert_line --index 2 --regexp "^zache: clean: cannot remove the bundles' records in .*/bundle\$"
    assert_line --index 3 2
}

@test "clean: a --at failure is named by its P as the config writes it, through a symlink above its directory, and by a pattern of its name there" {
    tools_setup
    run cli_run 'ln -s $HOME $HOME/hl
        zache completion --keep-failure --at $HOME/hl/zf/_b -- bad 2>/dev/null
        zache clean completion $HOME/hl/zf/_b | home
        zache completion --keep-failure --at $HOME/hl/zf/_b -- bad 2>/dev/null
        zache clean completion "$HOME/hl/zf/_[ab]" | home
        zache completion --keep-failure --at $HOME/hl/zf/_b -- bad 2>/dev/null
        zache clean completion "$HOME/hl/zf/_c" | home
        ln -s $HOME "$HOME/h[l]"
        zache completion --keep-failure --at "$HOME/h[l]/zf/_b" -- bad 2>/dev/null
        zache clean completion "$HOME/h[l]/zf/_b" | home
        # A slash inside a group: the word is only a pattern.
        zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null
        zache clean completion "*/(nope/_x|zf/_b)" 2>&1 | home
        zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null
        cd $HOME; zache clean completion zf/_b 2>&1
        zache clean completion $HOME/zf/_b/ 2>&1 | home
        zache clean completion $HOME/zf/_b | home'
    assert_output "removed completion failure HOME/zf/_b
removed completion failure HOME/zf/_b
matched nothing: completion HOME/hl/zf/_c
removed completion failure HOME/zf/_b
removed completion failure HOME/zf/_b
matched nothing: completion zf/_b
matched nothing: completion HOME/zf/_b/
removed completion failure HOME/zf/_b"
}

@test "clean killed right after a completion went leaves no dump that offers it" {
    run cli_run 'zache completion _t -- t
        autoload -Uz compinit; compinit -C -u -d $ZACHE_COMPDUMP; print -r -- ${_comps[t]-none}'
    assert_output _t
    run cli_run "$die_when_fn
        die_when '[[ ! -e \$ZACHE_COMPLETION_DIR/_t ]]'
        zache clean completion _t; print -r -- lived"
    assert_equal "$status" 137
    run cli_run 'autoload -Uz compinit; compinit -C -u -d $ZACHE_COMPDUMP; print -r -- ${_comps[t]-none}'
    assert_output none
}

@test "clean of a --at, killed after the first of its two files went, leaves no dump that offers it and removes both when run again" {
    tools_setup
    run cli_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        : > $ZACHE_COMPDUMP
        print -rl -- $HOME/zf/_t(N:t) $ZACHE_COMPLETION_DIR/+*(N) | wc -l | tr -d " "'
    assert_output 2
    run cli_run "$die_when_fn
        r=(\$ZACHE_COMPLETION_DIR/+*)
        die_when '[[ ! -e \$HOME/zf/_t || ! -e \$r ]]'
        zache clean completion \$HOME/zf/_t; print -r -- lived"
    assert_equal "$status" 137
    run cli_run 'print -r -- dump: $ZACHE_COMPDUMP(N)'
    assert_output 'dump:'
    run cli_run 'zache clean completion $HOME/zf/_t >/dev/null
        print -r -- left: $HOME/zf/_t(N:t) $ZACHE_COMPLETION_DIR/+*(N:t)'
    assert_output 'left:'
}
