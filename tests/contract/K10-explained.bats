#!/usr/bin/env bats
#
# K10: a user learns, without reading the store, why a line runs what it could
# keep and why a setup is missing. What explain says is held against what the
# next start then did, by the tool's log.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

explain() {
    local what
    case $1 in
        (run) what='run k' ;; (path) what='run kp' ;; (source) what='run ks' ;;
        (keep) what='run kk' ;; (call) what='call k' ;; (completion) what='completion _t' ;;
        (at) what='completion --at $HOME/at/_t' ;;
    esac
    contract_zsh "$1" "zache explain $what" 2>&1
}

# told FORM WHY RAN TEXT: explain names TEXT, says `current` just when the
# next start runs nothing, and that start runs the tool RAN times.
told() {
    local said ran
    said=$(explain "$1")
    ran=$(contract_start "$1")
    ran=${ran%% *}
    assert_equal "$1, $2: $ran" "$1, $2: ran=$3"
    if [[ $3 == 0 ]]; then
        [[ ${said%%$'\n'*} == *': current for'* ]] || fail "$1, $2: it ran nothing, and explain said: $said"
    else
        [[ ${said%%$'\n'*} != *': current for'* ]] || fail "$1, $2: it ran, and explain said: $said"
    fi
    [[ $said == *"$4"* ]] || fail "$1, $2: explain does not name $4: $said"
}

@test "explain is right about the next start, and names what changed" {
    local f
    for f in run path source call completion at; do
        contract_setup
        told "$f" 'no record' 1 absent
        told "$f" 'nothing changed' 0 "$h/in: unchanged"
        contract_tool v2
        told "$f" 'the tool upgraded' 1 "$h/bin/t changed"
        contract_tool v3 bin2
        told "$f" 'another tool first' 1 "was $h/bin/t, now $h/bin2/t"
        echo i2 > "$h/in"
        told "$f" 'the file changed' 1 "$h/in: changed"
        rm "$h/in"
        told "$f" 'the file removed' 1 "$h/in: was present, now absent"
        in_env=(X=x2)
        told "$f" 'the variable changed' 1 'variable X: was'
        bin_tool u ':'
        told "$f" 'the command installed' 1 "u: was absent, now $h/bin/u"
        told "$f" 'nothing more changed' 0 "$h/bin/u, unchanged"
        in_env=(X=x1)
    done
    contract_setup
    contract_start call >/dev/null
    : > "$h/f2"
    told call 'the function edited' 1 'its code differs'
    contract_start at >/dev/null
    echo '# edited' >> "$h/at/_t"
    told at 'the file edited' 1 'changed since zache wrote it'
}

@test "explain names the reason a line's setup is missing" {
    contract_start run >/dev/null
    rm "$h/bin/t"
    run explain run
    assert_line --index 0 --partial 'producer is not found now'
    contract_tool fail
    contract_start keep >/dev/null
    run explain keep
    assert_line --index 0 --partial 'failed (status 3)'
}

@test "a line above the one that sets PATH: silent, and status names its tool in that shell" {
    local form
    for form in run source completion at; do
        contract_setup
        run contract_zsh "$form" 'p=$PATH; PATH=/usr/bin:/bin; line; PATH=$p
            zache status > $HOME/report; grep -c "^not on PATH.*: t (" $HOME/report
            line 2>/dev/null; got'
        assert_output '1
got=v1 x1 i1'
    done
}

@test "status lists a failure kept, and tells again what a call could not keep" {
    contract_tool fail
    contract_start keep >/dev/null
    run contract_zsh run 'mk() { typeset -gF V=inf }; zache call -v V k -- mk 2>$HOME/line
        zache status > $HOME/report; print -r -- $?
        grep -c "^failures remembered: *1" $HOME/report
        grep -cF -- "$(<$HOME/line)" $HOME/report'
    assert_output '0
1
1'
}

@test "a store that takes no writes: every line still works, is told, and status tells it again" {
    skip_root 'root writes in it'
    contract_start run >/dev/null
    contract_tool v2
    run contract_zsh run 'd=$ZACHE_COMPLETION_DIR:h; chmod 500 $d $d/*(/)
        line 2>$HOME/line; got
        zache status > $HOME/report
        l=("${(@M)${(@f)$(<$HOME/line)}:#zache: *}"); print -r -- $#l
        grep -cF -- "$l[1]" $HOME/report
        chmod 700 $d $d/*(/)'
    assert_output 'got=v2 x1 i1
1
1'
}
