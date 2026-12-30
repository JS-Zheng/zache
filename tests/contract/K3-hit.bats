#!/usr/bin/env bats
#
# K3: a start whose inputs did not change runs no tool and forks nothing, the
# plugin's load included.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

@test "the starts after the first run no tool, for every way to keep an output" {
    local f
    for f in $kept_forms; do
        contract_setup
        contract_is 'the first start' 'ran=1 st=0 got=v1 x1 i1' "$f"
        contract_is 'the second' 'ran=0 st=0 got=v1 x1 i1' "$f"
        contract_is 'the third' 'ran=0 st=0 got=v1 x1 i1' "$f"
    done
}

@test "words outside ASCII, spaces and newlines in a line hit as any other" {
    bin_tool say 'echo run >> $HOME/log; printf "#compdef say\n# %s\n" "$1"'
    local w n
    for w in 'é文 à' $'a\nb\tc' '--' "it's \$x \`y\`" ''; do
        rm -f "$h/log"
        for n in miss hit; do
            run contract_zsh run 'zache run r -- say "$W" && print -r -- "$REPLY"
                zache completion _s -- say "$W"
                mk() { print run >> $HOME/log; typeset -g G=$1 }; zache call -v G g -- mk "$W"
                print -r -- "$? $G"' W="$w"
            assert_output "#compdef say
# $w
0 $w"
        done
        assert_equal "$(contract_runs)" 3
    done
}

@test "a start that keeps everything forks nothing, its load included" {
    # Past `ulimit -u 1` a fork fails, which ends the script.
    skip_root 'root is not held by RLIMIT_NPROC'
    local f
    # A bundle settles no line changed in the second a start began in.
    for f in $kept_forms; do contract_start "$f" >/dev/null; done
    sleep 1.1
    for f in $kept_forms; do contract_start "$f" >/dev/null; done
    for f in $kept_forms; do
        run zsh_run "form=$f; path=(\$HOME/bin2 \$HOME/bin \$path); ulimit -u 1
            $load_plugin
            source \$HOME/rc; line; print -rn -- \"st=\$? \"; got" "${in_env[@]}"
        assert_output 'st=0 got=v1 x1 i1'
    done
    # The limit holds: a start that must run the tool cannot.
    contract_tool v2
    run zsh_run "form=run; path=(\$HOME/bin \$path); ulimit -u 1
        $load_plugin
        source \$HOME/rc; line; print -rn -- \"st=\$? \"; got" "${in_env[@]}"
    refute_output --partial 'got=v2'
}
