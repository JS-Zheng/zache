#!/usr/bin/env bats
#
# The files of functions/ and the build token: what is loaded at need, and the
# go-off state, entered by a file that is missing, broken or of another build.

load '../lib/test_helper.bash'

# t prints a line and logs its run; tc prints a completion.
parts_tools() {
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/t" 'echo t >> "$HOME/log"' 'echo x=1'
    bin_tool "$BATS_TEST_TMPDIR/home/bin/tc" 'printf "#compdef t\n_t() { :; }\n"'
}

# The rare files: neither a hit nor an ordinary miss into the store loads one.
# Which are loaded: only the lib's own record of its loads can show it.
rare_loaded='\[${(oM)${(@k)_zache_fn_loaded}:#zache-(usage|failure|write)}\]'

# The copy at ~/z is updated under the running shell.
stale_rare="$other_build_fn
other_build \$HOME/z/functions/zache-{usage,failure,write}"

@test "a load again after zache is updated loads the new files and stays on" {
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        zache run -o \$HOME/out1 -- t; print -r -- \$?
        sed 's/^\\(typeset -g _zache_build=\\)[0-9]*\$/\\11/' \$HOME/z/lib/zache-command.zsh > \$HOME/z/new
        mv \$HOME/z/new \$HOME/z/lib/zache-command.zsh
        $other_build_fn
        other_build \$HOME/z/functions/zache-* \$HOME/z/lib/zache-store.zsh
        . \$HOME/z/zache.plugin.zsh
        zache run -o \$HOME/out2 -- t; print -r -- \$?
        # On: the second call is a hit.
        zache run k -- t; zache run k -- t
        print -r -- \$? \$REPLY \$(wc -l < \$HOME/log)" 2>&1
    assert_output "0
0
0 x=1 3"
}

@test "the main use cases, hit and miss, load no rare file, under each style" {
    parts_tools
    cat > "$BATS_TEST_TMPDIR/home/rc.zsh" <<'EOR'
mk() { typeset -g x=v }
zache run k -- t; zache run -- t; zache run --source ks -- t
zache run --var HOME --file $HOME/rc.zsh --cmd tc ke -- t
zache completion _t -- tc; unset x; zache call -v x kc -- mk
unset x; zache call -v x --cmd t kt -- mk; zache which t
EOR
    local style
    local -a styles=(:
        "zstyle ':zache:' dir \$HOME/s2; zstyle ':zache:' use-hash yes"
        "zstyle ':zache:' dir \$HOME/s4; zstyle ':zache:' host h1")
    for style in "${styles[@]}"; do
        rm -f "$BATS_TEST_TMPDIR/home/log"
        run zsh_run "path=(\$HOME/bin \$path)
            $style
            $load_plugin
            repeat 2 source \$HOME/rc.zsh
            print -r -- $rare_loaded \$(wc -l < \$HOME/log)"
        assert_success
        assert_output '[] 4'
    done
}

@test "zache-call loads at a shell's first call miss or call -o, once; a start of hits, and one off without call -o, load none of it" {
    # A marker put in the loaded function stays, so it was not read again.
    parts_tools
    cat > "$BATS_TEST_TMPDIR/home/rc.zsh" <<'EOR'
mk() { echo mk >> $HOME/log; typeset -g x=v }
unset x; zache call -v x k1 -- mk; zache run k -- t; zache which t
EOR
    local loaded='print -r -- ${+functions[_zache_call_read]} ${+functions[_zache_call_render]} ${+functions[zache-call]}'
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        $loaded
        source \$HOME/rc.zsh; $loaded
        functions[_zache_call_render]+=\$'\n: marker'
        unset x; zache call -v x k2 -- mk; [[ \$functions[_zache_call_render] == *marker ]] && print -r -- \$x marked" 2>&1
    assert_output "0 0 0
1 1 1
v marked"
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        source \$HOME/rc.zsh; print -r -- \$x; $loaded; print -r -- \$(wc -l < \$HOME/log)" 2>&1
    assert_output "v
0 0 0
3"
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        source \$HOME/rc.zsh; zache run -o \$HOME/o -- t; print -r -- \$x; $loaded" ZACHE_DISABLE=1 2>&1
    assert_output "v
0 0 0"
    run zsh_run "$load_plugin
        mk() { typeset -g x=w }
        zache call -o \$HOME/c.zsh -v x -- mk; print -r -- \$?; $loaded" 2>&1
    assert_output "0
1 1 1"
}

@test "a start after a kept failure, run or completion, returns 2 loading no rare file" {
    mkdir -p "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/f" 'exit 1'
    local call
    for call in 'run --keep-failure k -- f' 'completion --keep-failure _f -- f'; do
        run --separate-stderr zsh_run "path=(\$HOME/bin \$path); $load_plugin
            zache $call; print -r -- \$?"
        assert_output 2
        run zsh_run "path=(\$HOME/bin \$path); $load_plugin
            zache $call; print -r -- \$? $rare_loaded"
        assert_success
        assert_output '2 []'
    done
}

@test "a hit with --keep-failure, run and completion, loads no rare file" {
    parts_tools
    local rc='path=($HOME/bin $path)
        '"$load_plugin"'
        zache run --keep-failure k -- t
        zache completion --keep-failure _t -- tc'
    run zsh_run "$rc"
    assert_success
    run zsh_run "$rc
        print -r -- $rare_loaded \$(wc -l < \$HOME/log)"
    assert_success
    assert_output '[] 1'
}

@test "a --path hit loads no rare file: the lib parses --path, as --source" {
    parts_tools
    local rc='path=($HOME/bin $path)
        '"$load_plugin"'
        zache run --path k -- t'
    run zsh_run "$rc >/dev/null"
    assert_success
    run zsh_run "$rc
        print -r -- \$? $rare_loaded \$(wc -l < \$HOME/log)"
    assert_output '0 [] 1'
}

@test "a --at hit loads no rare file, and delivers in the go-off state" {
    parts_tools
    mkdir -p "$BATS_TEST_TMPDIR/home/at"
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    local rc='path=($HOME/bin $path)
        . $HOME/z/zache.plugin.zsh
        zache completion --at $HOME/at/_t -- tc'
    run zsh_run "$rc >/dev/null 2>&1"
    assert_success
    run zsh_run "$rc; print -r -- \$? $rare_loaded" 2>&1
    assert_output '0 []'
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        $stale_rare
        zache completion --at \$HOME/at/_t -- tc; print -r -- \$?" 2>&1
    assert_output '0'
}

@test "bad usage of --at and --force is 3 loading no rare file" {
    parts_tools
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        zache run --force -o 2>/dev/null; print -r -- \$? $rare_loaded
        zache completion --at 2>/dev/null; print -r -- \$? $rare_loaded
        zache run --force --force k -- t 2>/dev/null; print -r -- \$? $rare_loaded"
    assert_output '3 []
3 []
3 []'
}

@test "a rare file of another build under a running shell is refused at the first need; the lib's hits and misses go on in its store" {
    # Owns the whole text of the stale build's line.
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        zache run k -- t
        $stale_rare
        zache run -o \$HOME/out -- t; print -r -- \$?
        zache run k -- t; print -r -- \$? \$REPLY \${_zache_part:+on}
        zache run k2 -- t; print -r -- \$? \$(wc -l < \$HOME/log)
        print -rl -- \$HOME/.cache/zache/*/*/*(N:t)" 2>&1
    assert_output "zache: off: zache was updated on disk since this shell loaded it; start a new shell, or run zache compile with zache on if a new one tells this too
2
0 x=1 on
0 2
k
k2"
}

@test "a delivery outside the store that needs a part of another build is 2 before its producer runs: --at, and off --path and a completion" {
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z v
    copy_zache "$z"
    for v in '' 1; do
        run zsh_run "path=(\$HOME/bin \$path)
            ZACHE_DISABLE=$v; . \$HOME/z/zache.plugin.zsh
            $other_build_fn
            other_build \$HOME/z/functions/zache-write
            zache completion --at \$HOME/_a -- t; print -r -- \$?
            if [[ -n \$ZACHE_DISABLE ]]; then
                zache run --path k -- t; print -r -- \$?
                zache completion _t -- t; print -r -- \$?
            fi
            [[ -e \$HOME/log ]] || print -r -- not run"
        output=$(grep -v '^zache: off: ' <<<"$output")
        assert_output "${v:+2
2
}2
not run"
    done
}

@test "functions/zache-write of another build under a running shell is the go-off state at its first need: -o is 2, told, each time, writing nothing; hits go on" {
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        zache run k -- t
        $other_build_fn
        other_build \$HOME/z/functions/zache-write
        zache run -o \$HOME/out -- t; print -r -- \$?
        zache run -o \$HOME/out -- t; print -r -- \$?
        zache run k -- t; print -r -- \$? \$REPLY \$(wc -l < \$HOME/log)
        [[ -e \$HOME/out ]] || print -r -- no-out" 2>&1
    # The fixture holds another build's token.
    grep -qF '== 1 ]] || ' "$z/functions/zache-write" ||
        fail 'other_build left the file of this build'
    assert_stale_line -n 0
    assert_line -n 1 2
    assert_stale_line -n 2
    assert_line -n 3 2
    # A hit: t ran once.
    assert_line -n 4 '0 x=1 1'
    assert_line -n 5 no-out
    assert_equal "${#lines[@]}" 6
}

@test "functions/zache-write unreadable under a running shell is the go-off state at its first need, as a file of functions/: told by the file, then each command needing another file is 2; hits go on" {
    skip_root 'root reads a file of mode 000'
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        zache run k -- t
        chmod 000 \$HOME/z/functions/zache-write
        zache run -o \$HOME/out -- t; print -r -- \$?
        zache status >/dev/null; print -r -- \$?
        zache run k -- t; print -r -- \$? \$REPLY
        chmod 644 \$HOME/z/functions/zache-write" 2>&1
    assert_line -n 0 --regexp "^zache: off: cannot read zache's own file: .*/z/functions/zache-write$"
    assert_line -n 1 2
    assert_line -n 2 --regexp "^zache: off: cannot read zache's own file: "
    assert_line -n 3 2
    assert_line -n 4 '0 x=1'
    assert_equal "${#lines[@]}" 5
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        print -r -- 'f() {' > \$HOME/z/functions/zache-write
        zache run -o \$HOME/out -- t 2>&1 | tail -n 1; print -r -- \$pipestatus[1]" 2>&1
    assert_stale_line -n 0
    assert_line -n 1 2
}

@test "help, --version and no command load no rare file" {
    run zsh_run "$load_plugin
        zache --version >/dev/null; zache help run >/dev/null
        zache >/dev/null 2>&1; zache nope >/dev/null 2>&1
        zache status -h >/dev/null
        print -r -- $rare_loaded"
    assert_success
    assert_output '[]'
}

@test "the rare files of another build: no command, help and --version are 2, each after the off line, ZERR once each" {
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run ". \$HOME/z/zache.plugin.zsh
        $stale_rare
        zache run -o \$HOME/out -- true; print -r -- \$?
        integer fired
        TRAPZERR() { fired+=1 }
        for c in '' nope '' 'help nope' help --version; do
            fired=0
            zache \${=c}
            print -r -- \"\$? \$fired \$c\"
        done" 2>&1
    assert_output --regexp "^$stale_line_re
2
$stale_line_re
2 1 
$stale_line_re
2 1 nope
$stale_line_re
2 1 
$stale_line_re
2 1 help nope
$stale_line_re
2 1 help
$stale_line_re
2 1 --version\$"
}

@test "the rare files of another build: an option given no value is still bad usage, 3" {
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run ". \$HOME/z/zache.plugin.zsh
        $stale_rare
        zache run -c; print -r -- \$?
        zache run -c --; print -r -- \$?" 2>&1
    assert_line --index 0 "zache: run: -c needs a value"
    assert_line --index 1 "3"
    assert_line --index 2 --partial "zache: run: -c needs a value"
    assert_line --index 2 --partial "'--'"
    assert_line --index 3 "3"
    assert_equal "${#lines[@]}" 4
}

@test "zache-usage missing is refused at the first need, naming the file; the main cases never needed it and go on" {
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    rm "$z/functions/zache-usage"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        zache run k -- t; print -r -- \$? \$REPLY
        zache run -o \$HOME/out -- t; print -r -- \$? \$HOME/out(N:t)
        zache run k -- t; print -r -- \$? \$REPLY \$(wc -l < \$HOME/log) \${_zache_part:+on}" 2>&1
    assert_output --regexp "^0 x=1
zache: off: cannot read zache's own file: /.*/z/functions/zache-usage
2
0 x=1 1 on\$"
}

@test "zache-failure refused at the miss of a record not valid: completion's ends at each call (the off line, 2, nothing run); run's and call's need none and publish" {
    # An invalid completion file is removed by zache-failure, refused here.
    parts_tools
    bin_tool "$BATS_TEST_TMPDIR/home/bin/tc" \
        'echo tc >> "$HOME/log"' \
        'printf "#compdef t\n_t() { :; }\n"'
    local -a calls=('call -v x kc -- mk' 'completion _t -- tc' 'run k -- t')
    local -a files=(call/kc comp/_t run/k)
    local i z
    for (( i = 0; i < ${#calls[@]}; i++ )); do
        z=$BATS_TEST_TMPDIR/home/z$i
        mkdir -p "$z"
        copy_zache "$z"
        run zsh_run "path=(\$HOME/bin \$path)
            . \$HOME/z$i/zache.plugin.zsh
            mk() { typeset -g x=v; t >/dev/null }
            zache ${calls[i]} >/dev/null
            f=\$_zache_part/${files[i]}
            print -rn -- \"\$(head -c 20 \$f)\" > \$f
            $other_build_fn
            other_build \$HOME/z$i/functions/zache-{usage,failure,write}
            n=\$(wc -l < \$HOME/log)
            unset x; zache ${calls[i]} >/dev/null
            print -r -- \$? \${x-unset} \$(( \$(wc -l < \$HOME/log) - n )) \$(wc -c < \$f)
            zache ${calls[i]} >/dev/null; print -r -- \$? \${_zache_part:+on}" 2>&1
        if [[ ${calls[i]} == completion* ]]; then
            assert_output --regexp "^$stale_line_re
2 unset 0 20
$stale_line_re
2 on\$" || fail "${calls[i]}"
        else
            local want=unset
            [[ ${calls[i]} != call* ]] || want=v
            assert_output --regexp "^0 $want 1 [0-9]+
0 on\$" || fail "${calls[i]}"
            # Whole again, past the 20 bytes cut.
            local size=${lines[0]##* }
            (( size > 20 )) || fail "${calls[i]}: not replaced ($size bytes)"
        fi
    done
}

@test "zache-usage and zache-failure refused leave a --at miss whose producer succeeds whole: P written, then a hit" {
    parts_tools
    bin_tool "$BATS_TEST_TMPDIR/home/bin/tc" \
        'echo tc >> "$HOME/log"' \
        'printf "#compdef t\n_t() { :; }\n"'
    local z=$BATS_TEST_TMPDIR/home/z
    mkdir -p "$z" "$BATS_TEST_TMPDIR/home/at"
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        print a > \$HOME/conf
        # In a subshell, so this shell has loaded no file.
        ( zache completion --at \$HOME/at/_t --file \$HOME/conf -- tc ) >/dev/null 2>&1
        print b > \$HOME/conf
        $other_build_fn
        other_build \$HOME/z/functions/zache-{usage,failure}
        n=\$(wc -l < \$HOME/log)
        zache completion --keep-failure --at \$HOME/at/_t --file \$HOME/conf -- tc
        print -r -- \$? \$(( \$(wc -l < \$HOME/log) - n ))
        zache completion --at \$HOME/at/_t --file \$HOME/conf -- tc
        print -r -- \$? \$(( \$(wc -l < \$HOME/log) - n ))" 2>&1
    assert_output --regexp "^zache: completion: updated .*/at/_t
0 1
0 1\$"
}

@test "zache-failure refused at a completion's output without #compdef ends the miss: the off line, 2, nothing published or kept; the store stays" {
    parts_tools
    bin_tool "$BATS_TEST_TMPDIR/home/bin/nc" 'echo nc >> "$HOME/log"' 'echo plain'
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        $stale_rare
        zache completion _n -- nc >/dev/null; print -r -- \$? \$(wc -l < \$HOME/log)
        print -r -- left: \$_zache_part/comp/(|.)_n(N:t)
        zache completion _n -- nc >/dev/null 2>&1; print -r -- \${_zache_part:+on}" 2>&1
    assert_stale_line -n 0
    assert_line -n 1 '2 1'
    assert_line -n 2 'left:'
    assert_line -n 3 on
    assert_equal "${#lines[@]}" 4
}

@test "a rare file refused inside a call's function: the call delivers and returns the function's status, told once a shell, keeping nothing; the store stays" {
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        $stale_rare
        mk() { zache run -o \$HOME/o -- t >/dev/null; typeset -g x=v }
        zache call -v x kc -- mk; print -r -- \$? \$x
        print -r -- kept: \$_zache_part/call/kc(N.:t)
        unset x; zache call -v x kc -- mk 2>\$HOME/err; print -r -- \$? \$x \${_zache_part:+on}
        grep -c 'zache: call: off' \$HOME/err" 2>&1
    assert_stale_line -n 0
    # Owns the whole text of a call's line in the go-off state.
    assert_line -n 1 'zache: call: off: zache was updated on disk since this shell loaded it; start a new shell, or run zache compile with zache on if a new one tells this too; nothing is kept'
    assert_line -n 2 '0 v'
    assert_line -n 3 'kept:'
    assert_line -n 4 '0 v on'
    assert_line -n 5 0
    assert_equal "${#lines[@]}" 6
}

@test "a call whose target no hit can replace runs its function with zache-write and zache-failure of another build" {
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run ". \$HOME/z/zache.plugin.zsh
        $other_build_fn
        other_build \$HOME/z/functions/zache-{failure,write}
        typeset -r ro=1
        mk() { print ran; return 4 }
        zache call -v ro k -- mk 2>/dev/null; print -r -- \$? \${_zache_off-}"
    assert_output 'ran
4'
}

@test "zache-call of another build at a call miss: the off line, then the call returns its function's status, keeping nothing, told once a shell; call -o is -o's failed write, 2" {
    # The go-off state is entered after the function has run.
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        $other_build_fn
        other_build \$HOME/z/functions/zache-call
        mk() { typeset -g x=v }
        zache call -v x kc -- mk; print -r -- \$? \$x
        unset x; zache call -v x kc -- mk; print -r -- \$? \$x
        print -r -- kept: \$_zache_part/call/kc(N.:t)" 2>&1
    assert_stale_line -n 0
    assert_line -n 1 --regexp '^zache: call: off: zache was updated .*; nothing is kept$'
    assert_line -n 2 '0 v'
    assert_line -n 3 '0 v'
    assert_line -n 4 'kept:'
    assert_equal "${#lines[@]}" 5
    run zsh_run "path=(\$HOME/bin \$path)
        . \$HOME/z/zache.plugin.zsh
        mk() { typeset -g x=v }
        zache call -o \$HOME/c.zsh -v x -- mk; print -r -- \$? \$x \$HOME/c.zsh(N)" 2>&1
    assert_stale_line -n 0
    assert_line -n 1 --regexp '^zache: call: cannot write /.*/c.zsh: zache was updated '
    assert_line -n 2 '2 v'
    assert_equal "${#lines[@]}" 3
}

@test "--path and --source the store does not take, with zache-failure of another build: the off line and the delivery, not that the output cannot be compiled" {
    # zache-write is loaded by the first -o, as nothing loads once off.
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z form
    for form in --path --source; do
        rm -rf "$z" "$BATS_TEST_TMPDIR/home/.cache/zache"
        copy_zache "$z"
        run zsh_run "path=(\$HOME/bin \$path)
            . \$HOME/z/zache.plugin.zsh
            zache run -o \$HOME/out -- t
            : > \$_zache_part/run_src
            $other_build_fn
            other_build \$HOME/z/functions/zache-failure
            zache run $form k -- t; print -r -- \$? \"\$(<\$REPLY)\"" 2>&1
        assert_stale_line -n 0
        assert_line -n 1 '0 x=1'
        assert_equal "${#lines[@]}" 2
    done
}

@test "a tool's or helper's file of another build runs nothing, before or after zache-failure loads: each command needing it is 2, told; the lib's cases go on, and what is loaded still words a failure" {
    # Each file in turn is made another build's; the command that loads it runs
    # twice, then a failure, then a hit.
    parts_tools
    local -a files=(zache-status zache-explain zache-clean zache-help
        zache-records)
    local -a cmds=(status 'explain run k' 'clean run nope' help
        status)
    local i more fails n=0
    for (( i = 0; i < ${#files[@]}; i++ )); do
        for more in : 'zache run kf -- false 2>/dev/null'; do
            n=$(( n + 1 ))
            mkdir -p "$BATS_TEST_TMPDIR/home/z$n"
            copy_zache "$BATS_TEST_TMPDIR/home/z$n"
            run zsh_run "path=(\$HOME/bin \$path)
                . \$HOME/z$n/zache.plugin.zsh
                zache run k -- t
                $more
                f=\$HOME/z$n/functions/${files[i]}
                $other_build_fn
                other_build \$f
                zache ${cmds[i]}; print -r -- \$?
                zache ${cmds[i]}; print -r -- \$?
                zache run kf2 -- false; print -r -- \$?
                zache run k -- t; print -r -- \$? \$REPLY \${_zache_part:+on}" 2>&1
            fails=$stale_line_re
            # `status` loads zache-failure before zache-records.
            [[ $more == : && ${files[i]} != zache-records ]] || fails='zache: run: kf2: failed \(status 1\)'
            assert_output --regexp "^$stale_line_re
2
$stale_line_re
2
$fails
2
0 x=1 on\$" || fail "${files[i]}, after '$more'"
        done
    done
}

@test "the go-off state: the lib's own cases work in the store, a call miss returns its function's status keeping nothing, every other call needing another file is 2 or 3 and runs nothing" {
    parts_tools
    local z=$BATS_TEST_TMPDIR/home/z
    copy_zache "$z"
    run zsh_run "path=(\$HOME/bin \$path)
        cd \$HOME
        . \$HOME/z/zache.plugin.zsh
        mk() { typeset -g x=v }
        integer fired
        TRAPZERR() { fired+=1 }
        f=\$HOME/z/functions/zache-status
        $other_build_fn
        other_build \$f
        zache status
        print -r -- \$?
        for c in 'run k -- t' 'which t' init 'run --force k -- t' \\
            'completion _t -- tc' 'run --source ks -- t' 'run --path kp -- t' \\
            'call -v x kc -- mk'; do
            fired=0
            zache \${=c} >/dev/null 2>&1
            print -r -- \"\$? \$fired \$c\"
        done
        for c in 'run --var 1x k -- t' 'init x' 'completion --at /none/c/_t -- tc' \\
            'run -o o -- t' 'run k5 foo -- t' 'run kb% -- t' 'run kf -- false' status \\
            'explain run k' 'clean run k' help -h --help --version '' nope; do
            fired=0
            zache \${=c} >/dev/null 2>&1
            st=\$?
            (( (st == 2 || st == 3) && fired == 1 )) || print -r -- \"\$st \$fired \$c\"
        done
        print -r -- runs \$(wc -l < \$HOME/log) \${_zache_part:+on} \${ZACHE_COMPDUMP:+named} \${fpath[(r)*/comp]:+comp} o(N)" 2>&1
    assert_output --regexp "^$stale_line_re
2
0 0 run k -- t
0 0 which t
0 0 init
0 0 run --force k -- t
0 0 completion _t -- tc
0 0 run --source ks -- t
0 0 run --path kp -- t
0 0 call -v x kc -- mk
runs 4 on named comp\$"
}

@test "a file of functions/ that does not parse is the go-off state: zsh's line and the off line, then 2 with the off line" {
    parts_tools
    local -a files=(zache-usage zache-failure zache-write zache-status
        zache-records zache-help)
    local -a cmds=('run k5 foo -- t' 'run kf -- false' 'run -o o -- t'
        status status help)
    local i
    for (( i = 0; i < ${#files[@]}; i++ )); do
        mkdir -p "$BATS_TEST_TMPDIR/home/p$i"
        copy_zache "$BATS_TEST_TMPDIR/home/p$i"
        printf 'if then\n' >> "$BATS_TEST_TMPDIR/home/p$i/functions/${files[i]}"
        run zsh_run "path=(\$HOME/bin \$path)
            . \$HOME/p$i/zache.plugin.zsh
            zache run k -- t
            zache ${cmds[i]} >/dev/null; print -r -- \$?
            zache ${cmds[i]} >/dev/null; print -r -- \$?
            zache run k -- t; print -r -- \$? \$REPLY \${_zache_part:+on}" 2>&1
        assert_equal "${#lines[@]}" 6 || fail "${files[i]}: $output"
        assert_line -n 0 --regexp "${files[i]}:[0-9]+: parse error"
        assert_stale_line -n 1
        assert_line -n 2 2
        assert_stale_line -n 3
        assert_line -n 4 2
        assert_line -n 5 '0 x=1 on'
    done
}

@test "comp/ refused while zache-failure is refused: the start stays on, silent; a completion it cannot take is 2, with the one off line" {
    local z=$BATS_TEST_TMPDIR/home/z
    mkdir -p "$z" "$BATS_TEST_TMPDIR/home/mine" "$BATS_TEST_TMPDIR/home/bin"
    bin_tool "$BATS_TEST_TMPDIR/home/bin/t" 'printf "#compdef t\n"'
    copy_zache "$z"
    other_build "$z/functions/zache-failure"
    run zsh_run "$load_plugin; mv \$_zache_part/comp \$_zache_part/comp.real
        print x > \$_zache_part/comp" </dev/null
    assert_success
    run zsh_run "path=(\$HOME/bin \$path); . \$HOME/z/zache.plugin.zsh
        print -r -- \"[\${_zache_off-}] \${_zache_part:+on}\"
        zache completion _u -- t; print -r -- \$? \$HOME/mine/*(N:t)" </dev/null 2>&1
    assert_output --regexp "^\\[\\] on
$stale_line_re
zache: completion: _u: not written
2\$"
}

@test "the go-off state leaves comp/ on fpath and the store named, through init and a store access" {
    local z=$BATS_TEST_TMPDIR/home/z first
    copy_zache "$z"
    for first in 'zache init' 'zache run k -- /bin/echo x'; do
        cp "$ZACHE_ROOT/functions/zache-status" "$z/functions/"
        run zsh_run ". \$HOME/z/zache.plugin.zsh
            d=\$ZACHE_COMPLETION_DIR
            f=\$HOME/z/functions/zache-status
            $other_build_fn
            other_build \$f
            zache status
            $first >/dev/null
            print -r -- \$? \${(M)#fpath:#\$d} \${+ZACHE_COMPLETION_DIR} \${_zache_part:+on}
            zache status; print -r -- \$?" 2>&1
        assert_output --regexp "^$stale_line_re
0 1 1 on
$stale_line_re
2\$" || fail "first: $first"
    done
}

@test "a stub of a tool's name the config made is replaced by zache's own file: a broken file is the go-off state, another on fpath never runs" {
    # A stub of the same name made by the config is not zache's file.
    parts_tools
    mkdir -p "$BATS_TEST_TMPDIR/home/fa" "$BATS_TEST_TMPDIR/home/q1" "$BATS_TEST_TMPDIR/home/q2"
    printf 'print -r -- not zache\n' > "$BATS_TEST_TMPDIR/home/fa/zache-status"
    copy_zache "$BATS_TEST_TMPDIR/home/q1"
    copy_zache "$BATS_TEST_TMPDIR/home/q2"
    printf 'if then\n' >> "$BATS_TEST_TMPDIR/home/q1/functions/zache-status"
    run zsh_run "path=(\$HOME/bin \$path)
        fpath=(\$HOME/q1/functions \$fpath)
        . \$HOME/q1/zache.plugin.zsh
        autoload -Uz zache-status
        zache run k -- t
        zache status >/dev/null; print -r -- \$?
        zache status >/dev/null; print -r -- \$?
        zache run k -- t; print -r -- \$? \${_zache_part:+on}" 2>&1
    assert_equal "${#lines[@]}" 6
    assert_line -n 0 --regexp 'zache-status:[0-9]+: parse error'
    assert_stale_line -n 1
    assert_line -n 2 2
    assert_stale_line -n 3
    assert_line -n 4 2
    assert_line -n 5 '0 on'
    run zsh_run "path=(\$HOME/bin \$path)
        fpath=(\$HOME/fa \$fpath)
        . \$HOME/q2/zache.plugin.zsh
        autoload -Uz zache-status
        zache run k -- t
        zache status | head -1 | cut -c1-10" 2>&1
    assert_output 'zache: on'
    # A function with a body: `autoload` alone would leave it in place.
    run zsh_run "zache-status() { print not zache }
        . \$HOME/q2/zache.plugin.zsh
        zache status | head -1 | cut -c1-10" 2>&1
    assert_output 'zache: on'
}

@test "a load again drops only the files zache loaded, never a function of the user's named zache-*" {
    # The user may name a function `zache-…`.
    run zsh_run "zache-update() { print mine }
        $load_plugin
        zache status >/dev/null
        $load_plugin
        zache-update
        print -r -- \$+functions[zache-status] \${(k)_zache_fn_loaded}"
    assert_output 'mine
0'
    run zsh_run "zache-update() { print mine }
        $load_plugin
        zache status >/dev/null
        module_path=(\$HOME/none)
        $load_plugin
        zache-update" 2>&1
    assert_output 'mine'
}

@test "a hit enters no function but these: each one more costs every call some microseconds" {
    bin_tool t 'echo "#compdef t"'
    run zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        mkdir \$HOME/at; print 1 > \$HOME/f
        mk() { V=1 }
        lines=('zache which t' 'zache run k -- t' 'zache run --file \$HOME/f --cmd t --var HOME k1 -- t'
            'zache run -- t a' 'zache run -- t A' 'zache run --path k2 -- t' 'zache run --source k3 -- t'
            'zache completion _t -- t' 'zache completion --at \$HOME/at/_u -- t' 'zache call -v V k -- mk')
        for l in \$lines; do eval \$l; eval \$l; done >/dev/null 2>&1
        PS4='+%N '
        for l in \$lines; do
            functions -T zache \${(k)functions[(I)_zache_*]}
            { eval \$l } 2>\$HOME/trace
            functions +T zache \${(k)functions[(I)_zache_*]}
            print -r -- \${\${(z)l}[2]} \$(sed -n 's/^+\([_z][a-z_]*\) .*/\1/p' \$HOME/trace | awk '!n[\$0]++')
        done"
    assert_output 'which zache _zache_observe
run zache _zache_observe _zache_rec_read
run zache _zache_observe _zache_rec_read
run zache _zache_observe _zache_rec_read
run zache _zache_hash _zache_observe _zache_rec_read
run zache _zache_observe _zache_rec_read
run zache _zache_observe _zache_rec_read
completion zache _zache_observe _zache_rec_read
completion zache _zache_observe _zache_file_id _zache_rec_read
call zache _zache_observe _zache_rec_read'
}
