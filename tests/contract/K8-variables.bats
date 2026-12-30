#!/usr/bin/env bats
#
# K8: a call leaves its variables as calling its function leaves them, at a
# miss and at a hit; what cannot be kept whole is told once and not kept.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

# state HOW BODY: the state of V after `mk() { BODY }`, called plainly or by
# zache, in a shell of its own: its declaration, the attributes zsh prints in
# no declaration, its text in the environment, and its bytes.
state() {
    zsh_run "
        [[ $1 == plain ]] || { $load_plugin }
        mk() { print x >> \$HOME/log; $2 }
        if [[ $1 == plain ]]; then mk; else zache call -v V k -- mk; fi
        print -r -- \"status \$?\"
        typeset -p V 2>&1; print -r -- \"type \${(t)V-unset} set \${+V}\"
        # Text wider than it is shown, by a float's own precision.
        [[ \${(t)V} != float* ]] || print -r -- \"text \$V\"
        print -rn -- \"\$V\" | od -An -tx1
        printenv V || print -r -- 'not in the environment'" \
        LC_ALL="${utf:-C}" 2>"$h/err"
}

# kept BODY: the same three times over, the function run by the miss alone.
kept() {
    local want
    want=$(state plain "$1")
    rm -rf "$h/log" "$h/.cache/zache"
    assert_equal "$1, a miss: $(state zache "$1")" "$1, a miss: $want"
    assert_equal "$1, stderr: $(cat "$h/err")" "$1, stderr: "
    assert_equal "$1, a hit: $(state zache "$1")" "$1, a hit: $want"
    assert_equal "$1: runs $(contract_runs)" "$1: runs 1"
}

@test "every type and value comes back" {
    utf8_locale
    local body
    while IFS= read -r body; do
        [[ -z $body ]] || kept "$body"
    done <<'ZSH'
typeset -g V=
typeset -g V='a  b * $x "q" \ '
typeset -g V=$'a\nb\n\n'
typeset -g V=$'\0a\x80\xff\C-[é文'
typeset -g V="'"
typeset -ga V=()
typeset -ga V=(a '' 'b c' $'d\ne' '')
typeset -ga V=(--height 40% -x)
typeset -gaU V=(--height 40% -x --)
typeset -gA V=()
typeset -gA V=(k v 'a b' '' '' empty $'n\nl' '*' '[x]' '$y')
typeset -gi V=-7
typeset -gF V=1.5
typeset -gE V=1.5e30
unset V
ZSH
}

@test "every attribute comes back" {
    local body
    while IFS= read -r body; do
        [[ -z $body ]] || kept "$body"
    done <<'ZSH'
typeset -gx V=exported
typeset -gr V=readonly
typeset -grx V=both
typeset -gi 16 V=255
typeset -gix 8 V=9
typeset -gF 3 V=1.23456
typeset -gE 4 V=123.456
typeset -gL 6 V=ab
typeset -gR 6 V=ab
typeset -gZ 6 V=42
typeset -gL V=ab
typeset -gR V=ab
typeset -gZ V=07
typeset -gl V=ABC
typeset -gu V=abc
typeset -gt V=tagged
typeset -gH V=hidden
typeset -gh V=hide
typeset -gU V; V=a
typeset -gaU V=(a b a c)
typeset -gar V=(a b)
typeset -gAr V=(a b)
typeset -gRux 5 V=abc
ZSH
}

@test "a value assigned after the call is cut and padded as after the plain one" {
    local body how
    local -a seen
    for body in 'typeset -gL V=ab' 'typeset -gR V=ab' 'typeset -gZ V=07' \
        'V=ab; typeset -gL V' 'V=ab; typeset -gR V' 'typeset -gL4 V=ab' 'typeset -gZ4 V=7'; do
        rm -rf "$h/.cache/zache"
        seen=()
        for how in plain miss hit; do
            seen+=("$(zsh_run "$load_plugin
                mk() { $body }
                if [[ $how == plain ]]; then mk; else zache call -v V k -- mk; fi
                V=12345678; print -r -- \"[\$V]\"")")
        done
        assert_equal "$body: ${seen[*]}" "$body: ${seen[0]} ${seen[0]} ${seen[0]}"
    done
}

@test "several variables of one call come back together, from the caller's options too" {
    local n
    for n in miss hit; do
        run zsh_run "$load_plugin
            setopt ksh_arrays sh_word_split no_glob
            mk() { print x >> \$HOME/log; A=1; typeset -ga B=(x y); typeset -gA C=(k v); unset D }
            D=old
            zache call -v A -v B -v C -v D k -- mk
            print -r -- \"\$? \$A \${B[0]} \${C[k]} \${D-unset}\""
        assert_output '0 1 x v unset'
    done
    assert_equal "$(contract_runs)" 1
}

@test "a hit replaces what the caller had, whatever its type" {
    local before
    zsh_run "$load_plugin
        mk() { typeset -g V=new }; zache call -v V k -- mk"
    for before in 'typeset -g V=old' 'typeset -ga V=(o l d)' 'typeset -gA V=(o ld)' \
        'typeset -gi V=3' 'typeset -gxu V=old' 'typeset -gL2 V=old'; do
        run zsh_run "$load_plugin
            mk() { typeset -g V=new }
            $before
            zache call -v V k -- mk; print -r -- \"\$? \${(t)V} \$V\""
        assert_equal "$before: $output" "$before: 0 scalar new"
    done
}

@test "a function that fails: its status, its changes, and nothing kept" {
    local n
    for n in 1 2; do
        run zsh_run "$load_plugin
            mk() { print x >> \$HOME/log; typeset -g V=set; return 7 }
            zache call -v V k -- mk; print -r -- \"\$? \$V\""
        assert_output '7 set'
        assert_equal "$(contract_runs)" "$n"
    done
}

@test "what cannot be kept whole: the value is right, one line tells it, and the function runs at each start" {
    local body want n
    while IFS= read -r body; do
        rm -f "$h/log"
        want=$(state plain "$body")
        for n in 2 3; do
            assert_equal "$body: $(state zache "$body")" "$body: $want"
            assert_equal "$body: $(contract_runs) runs, $(grep -c '^zache: call: -v V ' "$h/err") line" \
                "$body: $n runs, 1 line"
        done
    done <<'ZSH'
typeset -gT V v=(a b)
typeset -gF V=inf
typeset -gE V=nan
ZSH
    # Once a shell, however often the call is made.
    run zsh_run "$load_plugin
        mk() { typeset -gF V=inf }
        repeat 3 { zache call -v V k -- mk }; print -r -- \"\$? \$V\"" 2>&1
    assert_equal "${#lines[@]}" 2
    assert_line --index 1 '0 Inf'
}

@test "a target the caller made readonly is not written over: the function runs, as the plain call would" {
    run zsh_run "$load_plugin
        mk() { print x >> \$HOME/log; typeset -g V=new }
        zache call -v V k -- mk; print -r -- \$V"
    assert_output new
    run zsh_run "$load_plugin
        mk() { print x >> \$HOME/log; [[ \$V == mine ]] }
        typeset -r V=mine
        zache call -v V k2 -- mk; print -r -- \"\$? \$V\""
    assert_line '0 mine'
}
