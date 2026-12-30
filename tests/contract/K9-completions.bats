#!/usr/bin/env bats
#
# K9: what compinit offers from its dump is what the config's lines made, by
# zache's own directory and by `--at`. (A real Tab: tests/e2e.)

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() {
    contract_setup
    # One completion NAME for the commands in ~/c.NAME, its text ~/b.NAME.
    bin_tool gen 'echo "$1" >> "$HOME/log"' '[ -e "$HOME/c.$1" ] || exit 1' \
        'echo "#compdef $(cat "$HOME/c.$1")"' 'echo "print body-$(cat "$HOME/b.$1")"'
    echo 'ta' > "$h/c._a"; echo 1 > "$h/b._a"
    echo 'tb' > "$h/c._b"; echo 1 > "$h/b._b"
    names=_a
    styles=
}

# comp HOW: a start. Prints each command's completion as compinit knows it,
# what running it says, and whether the dump is the file it was.
comp() {
    local how=$1
    zsh_run "path=(\$HOME/bin \$path); $styles $load_plugin
        for n in $names; do
            in=(--file \$HOME/c.\$n --file \$HOME/b.\$n)
            if [[ $how == at ]]; then zache completion --at \$HOME/at/\$n \$in -- gen \$n
            else zache completion \$in \$n -- gen \$n; fi
        done 2>/dev/null
        [[ $how != at ]] || fpath=(\$HOME/at \$fpath)
        autoload -Uz compinit; compinit -C -u -d \$ZACHE_COMPDUMP
        for c in ta tb tc; do
            print -rn -- \"\$c:\${_comps[\$c]-no}\"
            [[ -z \${_comps[\$c]-} ]] || { print -rn -- ' '; \$_comps[\$c] }
            [[ -n \${_comps[\$c]-} ]] || print
        done
        # Marked inside: a new one may get the old one's inode.
        [[ \$(<\$ZACHE_COMPDUMP) == *'# seen' ]] && print dump kept || print dump new
        print '# seen' >> \$ZACHE_COMPDUMP"
}

follows() {
    local how=$1
    run comp "$how"
    assert_output 'ta:_a body-1
tb:no
tc:no
dump new'
    # A start that changes nothing costs no dump.
    sleep 1.1
    run comp "$how"
    assert_line 'dump kept'

    names='_a _b'
    run comp "$how"
    assert_output 'ta:_a body-1
tb:_b body-1
tc:no
dump new'

    echo 'ta tc' > "$h/c._a"
    run comp "$how"
    assert_output 'ta:_a body-1
tb:_b body-1
tc:_a body-1
dump new'

    # Another text under the same first line is read from the file itself.
    sleep 1.1
    echo 2 > "$h/b._a"
    run comp "$how"
    assert_output 'ta:_a body-2
tb:_b body-1
tc:_a body-2
dump kept'

    names=_a
    if [[ $how == at ]]; then
        zsh_run "$styles $load_plugin; zache clean completion \$HOME/at/_b" >/dev/null
    else
        zsh_run "$styles $load_plugin; zache clean completion _b" >/dev/null
    fi
    run comp "$how"
    assert_output 'ta:_a body-2
tb:no
tc:_a body-2
dump new'
}

@test "a completion added, renamed or removed is what compinit -C offers at that start" { follows store; }
@test "the same for completions kept at a path of the user's" { follows at; }
@test "the same with the compdump style's dump" { styles="zmodload zsh/zutil; zstyle ':zache:' compdump \$HOME/mine;"; follows store; }
@test "the same for a path of the user's and the compdump style's dump" { styles="zmodload zsh/zutil; zstyle ':zache:' compdump \$HOME/mine;"; follows at; }

# killed HOW: a completion's first line changes, and the start that sees it is
# killed at one of its commands, places spread over it. The next offers the
# new one.
killed() {
    local how=$1 n i total=0 line
    line="in=(--file \$HOME/c._a --file \$HOME/b._a)"
    if [[ $how == at ]]; then line+='; zache completion --at $HOME/at/_a $in -- gen _a'
    else line+='; zache completion $in _a -- gen _a'; fi
    cut() {
        zsh_run "path=(\$HOME/bin \$path); $styles $load_plugin
            integer n_cut=0
            trap '(( ++n_cut != $1 )) || kill -KILL \$\$' DEBUG
            $line
            trap - DEBUG
            print -r -- \$n_cut" 2>/dev/null || true
    }
    comp "$how" >/dev/null
    echo 'ta x' > "$h/c._a"
    total=$(cut 0)
    assert [ "$total" -gt 20 ]
    for ((i = 0; i < 20; i++)); do
        n=$((1 + i * (total - 1) / 19))
        echo ta > "$h/c._a"
        comp "$how" >/dev/null
        echo 'ta tc' > "$h/c._a"
        cut "$n" >/dev/null
        run comp "$how"
        assert_equal "cut at $n of $total: ${lines[2]}" "cut at $n of $total: tc:_a body-1"
    done
}

@test "a start killed while a completion changes: the next offers the new one" { killed store; }
@test "the same for one kept at a path of the user's" { killed at; }
@test "the same with the compdump style's dump, killed" { styles="zmodload zsh/zutil; zstyle ':zache:' compdump \$HOME/mine;"; killed store; }

@test "a --at file that a start without zache rewrote is offered as it is" {
    comp at >/dev/null
    echo 'ta tc' > "$h/c._a"
    contract_zsh run 'zache completion --at $HOME/at/_a -- gen _a' ZACHE_DISABLE=1
    run comp at
    assert_line 'tc:_a body-1'
}

@test "a bundle's completions are offered like their lines'" {
    printf '%s\n' "completion --file ~/c._a _a -- gen _a" "completion --file ~/c._b _b -- gen _b" > "$h/b.zache"
    offered() {
        zsh_run "path=(\$HOME/bin \$path); $load_plugin
            zache bundle \$HOME/b.zache; autoload -Uz compinit; compinit -C -u -d \$ZACHE_COMPDUMP
            print -r -- \${_comps[ta]-no} \${_comps[tb]-no} \${_comps[tc]-no}"
    }
    run offered
    assert_output '_a _b no'
    echo 'tb tc' > "$h/c._b"
    run offered
    assert_output '_a _b _b'
}

@test "a bundle's line whose value the call refuses is told, and the other lines' completions are offered" {
    local bad
    for bad in '--file rel' "--file ''" '--cmd --' '--file --' '--var --' '--var 1a' '--keep-failure --keep-failure'; do
        setup
        printf '%s\n' "completion --file ~/c._a _a -- gen _a" "completion $bad _b -- gen _b" > "$h/b.zache"
        run zsh_run "path=(\$HOME/bin \$path); $load_plugin
            zache bundle \$HOME/b.zache; autoload -Uz compinit; compinit -C -u -d \$ZACHE_COMPDUMP
            print -r -- offered \${_comps[ta]-no} \${_comps[tb]-no}" 2>&1
        assert_line --index 0 --partial 'zache: '
        assert_line --index 1 'offered _a no'
    done
}
