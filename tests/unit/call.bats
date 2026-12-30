#!/usr/bin/env bats
#
# call: a function run in this shell, its -v variables kept and restored.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/d1" "$h/d2"
    bin_tool "$h/d2/t" 'echo v1'
    printf 'a\n' > "$h/f"
}

# `cnt` counts its runs in X; `st ARGS` calls it with ARGS as inputs and prints
# X, so a number that moves is a miss. Across shells a function logs to
# $HOME/log, read by `runs`.
call_run() {
    zsh_run "path=(\$HOME/d1 \$HOME/d2 \$path)
        $load_plugin
        $runs_fn
        n=0
        cnt() { (( ++n )); typeset -g X=\$n }
        st() { unset X; zache call -v X \"\$@\" k -- cnt; print -r -- \$X }
        $1" "${@:2}" </dev/null
}

@test "a function that turns the shell off keeps nothing: its variables are its own, no store is written, the status is its" {
    run zsh_run "$load_plugin
        old=\$_zache_part
        f() { typeset -g V=1; ZACHE_DISABLE=1 zache init; return 0 }
        zache call -v V c -- f; print -r -- \"\$? \$V [\$_zache_part] \$(whence -w zache)\"
        print -r -- \$old/call/*(N:t)" </dev/null 2>&1
    assert_output "0 1 [] zache: function"
}

@test "each type is restored with its type, empty ones included, and a hit runs nothing" {
    local script='mk() { (( ++n )); s=hello e= a=(x "" "y z") z=(); typeset -gA m=(k v "" e) o=() }
        zache call -v s -v e -v a -v z -v m -v o k -- mk; print -r -- $? $n
        unset s e a z m o
        zache call -v s -v e -v a -v z -v m -v o k -- mk; print -r -- $? $n
        print -r -- ${(t)s} ${(qq)s} ${(t)e} ${(qq)e}
        print -r -- ${(t)a} ${(qq)a} ${(t)z} $#z
        print -r -- ${(t)m} ${(qqkv)m} ${(t)o} $#o'
    run call_run "$script"
    assert_output "0 1
0 1
scalar 'hello' scalar ''
array 'x' '' 'y z' array 0
association '' 'e' 'k' 'v' association 0"
}

@test "a hit restores into the caller's local, not a global" {
    run call_run 'mk() { a=(1 2) }
        zache call -v a k -- mk; unset a
        f() { local -a a; zache call -v a k -- mk; print -r -- ${(t)a} $a }
        f; print -r -- ${a-unset}'
    assert_output "array-local 1 2
unset"
}

@test "the function runs in this shell, under the caller's options, with its arguments" {
    run call_run 'f() { local w=(${=1}); x=$w[1]:$#w; typeset -g pid=$$ }
        setopt ksh_arrays
        g() { local -a w=(a b); typeset -g y=${w[1]} }
        zache call -v y ky -- g; print -r -- y=$y
        unsetopt ksh_arrays
        zache call -v x -v pid kx -- f "p q"; print -r -- x=$x same-shell=$(( pid == $$ ))'
    assert_output "y=b
x=p:2 same-shell=1"
}

@test "a failing function's status is the call's, silently, and nothing is kept" {
    run call_run 'f() { (( ++n )); return 7 }
        g() { (( ++n )); return 3 }
        zache call -v X k -- f; print -r -- $? $n
        zache call -v X k -- f; print -r -- $? $n
        zache call -v X k3 -- g; print -r -- $? $n
        print -r -- left: $_zache_part/run/*(N:t) $_zache_part/call/*(N:t)'
    assert_output "7 1
7 2
3 3
left:"
    run call_run 'f() { return 7 }
        zache call -v X k -- f; print -r -- $?' ZACHE_DISABLE=1
    assert_output 7
}

@test "what a call cannot keep is told once, kept never, the call 0: a variable tied or special after the function; an unset one is kept; off checks nothing" {
    # Owns the whole text of the lines of a variable tied or special after the
    # function.
    run call_run 'u() { : }; t() { typeset -gT TIE tie; TIE=a:b }; p() { zmodload zsh/mapfile }
        zache call -v NONE k -- u; print -r -- $? ${+NONE}
        zache call -v TIE kt -- t; print -r -- $? $TIE
        zache call -v mapfile kp -- p; print -r -- $?
        print -r -- left: $_zache_part/call/*(N:t)'
    assert_line --index 0 '0 0'
    assert_line --index 1 'zache: call: -v TIE is tied to another variable, which one -v cannot restore; nothing is kept, and the function runs at each call'
    assert_line --index 2 '0 a:b'
    # Loading zsh/mapfile makes a plain name special.
    assert_line --index 3 'zache: call: -v mapfile is special, which only the shell sets; nothing is kept, and the function runs at each call'
    assert_line --index 4 0
    assert_line --index 5 'left: k'
    assert_equal "${#lines[@]}" 6
    run call_run 'u() { : }; zache call -v NONE k -- u; print -r -- $?
        t() { typeset -gT TIE tie; TIE=a:b }; zache call -v TIE k -- t; print -r -- $?' ZACHE_DISABLE=1
    assert_output '0
0'
}

@test "a hit gives back what the miss left: a variable the function unset is unset over a caller's value" {
    run call_run 'u() { (( ++n )); unset NONE }
        zache call -v NONE k -- u; NONE=x; zache call -v NONE k -- u; print -r -- $? ${+NONE} $n'
    assert_output '0 0 1'
}

@test "a readonly target leaves the record as it was: the next shell hits the earlier result" {
    local u='u() { (( ++n )); [[ ${(t)NONE} == *readonly* ]] || unset NONE }'
    run call_run "$u"'
        zache call -v NONE k -- u
        typeset -r NONE=ro; zache call -v NONE k -- u 2>/dev/null; print -r -- $? $n'
    assert_output '0 2'
    run call_run "$u"'
        NONE=x; zache call -v NONE k -- u; print -r -- $? ${+NONE} $n'
    assert_output '0 0 0'
}

@test "a float holding inf or nan is delivered, told once and not kept, the call 0; -o writes no file, 2" {
    # Owns the whole text of the lines of a float whose precision cannot be
    # read.
    run call_run 'f() { (( ++n )); typeset -gF3 P=inf; typeset -gE5 M=-inf }
        zache call -v P -v M kf -- f; print -r -- $? $P $M $n
        zache call -v P -v M kf -- f; print -r -- $? $P $M $n
        g() { typeset -gF2 Q=nan }; zache call -o $HOME/o.zsh -v Q -- g; print -r -- $?
        print -r -- left: $_zache_part/call/*(N:t) $HOME/o.zsh(N)'
    assert_line --index 0 'zache: call: -v P is a float whose precision cannot be read (inf, nan or no value); nothing is kept, and the function runs at each call'
    assert_line --index 1 '0 Inf -Inf 1'
    assert_line --index 2 '0 Inf -Inf 2'
    assert_line --index 3 --regexp '^zache: call: -v Q is a float whose precision cannot be read \(inf, nan or no value\); no file is written: .*/o.zsh$'
    assert_line --index 4 '2'
    assert_line --index 5 'left:'
    assert_equal "${#lines[@]}" 6
}

@test "a value's words starting with - are no options: -U and readonly arrays, an exported scalar, by a hit and by -o's script" {
    local defs='mk() { print run >> $HOME/log
            typeset -gaU U=(--height 40% -x "-r -i"); typeset -gar R=(- -a --reverse)
            typeset -gx X="a -r -i --y"; typeset -gAr K=(-k -v) }
        show() { print -r -- ${(t)U} $U; print -r -- ${(t)R} $R
            print -r -- ${(t)X} $X; print -r -- ${(t)K} ${(kv)K}; print end }' i
    local expected='array-unique --height 40% -x -r -i
array-readonly - -a --reverse
scalar-export a -r -i --y
association-readonly -k -v
end'
    for i in miss hit; do
        run call_run "$defs"'; zache call -v U -v R -v X -v K k -- mk; show; runs'
        assert_output "$expected
runs 1"
    done
    run call_run "$defs"'; zache call -o $HOME/r.zsh -v U -v R -v X -v K -- mk'
    assert_output ''
    run call_run "$defs"'; source $HOME/r.zsh; show'
    assert_output "$expected"
}

@test "every byte 0x00-0xff comes back whole, by a hit and by -o's script sourced in a new shell: a scalar, array elements, association keys and values, U+009C" {
    # Printed as hex: `typeset -p`'s quoting loses some bytes.
    local defs='mk() { print run >> $HOME/log
            () { emulate -L zsh -o no_multibyte; local i; typeset -g S=; typeset -ga A=(); typeset -gA K=()
                 for (( i = 0; i < 256; i++ )); do S+=${(#)i}; A+=("${(#)i}"); K[${(#)i}]=${(#)i}x; done }
            typeset -g C=$'"'"'\u009c­\x1c\x9c'"'"' }
        hex() { print -rn -- "$@" | od -An -tx1 | tr -d " \n"; print }
        show() { local k v; integer n=0
            for k v in "${(@kv)K}"; do [[ $v == ${k}x ]] && (( n++ )); done
            hex $S; hex "${(j::)A}"; hex $C; print -r -- ${#A} ${#K} $n }'
    local all
    all=$(printf '%02x' $(seq 0 255))
    local expected="$all
$all
c29cc2ad1c9c
256 256 256"
    utf8_locale
    run call_run "$defs"'; zache call -v S -v A -v K -v C k -- mk; print -r -- $?; show; runs' LC_ALL=$utf
    assert_output "0
$expected
runs 1"
    run call_run "$defs"'; zache call -v S -v A -v K -v C k -- mk; print -r -- $?; show; runs' LC_ALL=$utf
    assert_output "0
$expected
runs 1"
    run call_run "$defs"'; zache call -o $HOME/r.zsh -v S -v A -v K -v C -- mk; print -r -- $?' LC_ALL=$utf
    assert_output 0
    run call_run "$defs"'; source $HOME/r.zsh; print -r -- $?; show' LC_ALL=$utf
    assert_output "0
$expected"
}

@test "a long list comes back whole, by a hit and by -o's script: empty and odd words, a NUL among them or not, readonly, a caller's local" {
    local defs='big() { local i; (( ++n )); typeset -ga A=(""); typeset -gA H=()
            for i in {1..700}; do A+=("w $i"$'"'"'\n\xff"$x`'"'"'); H[k$i]="v
$i"; done; A+=("" "" $Z ""); typeset -gr A }
        show() { print -r -- $n ${(t)A} $#A $#H "${(@qqqq)A[1,2]}" ${(qqqq)A[-1]} "$(typeset -p A H | cksum)" }'
    local z want
    # shellcheck disable=SC2016
    for z in one $'a\\0b'; do
        run call_run "$defs"'; print -v Z "$ZZ"; big; show' ZZ="$z"
        want=$output
        call_run "$defs"'; print -v Z "$ZZ"; zache call --force -v A -v H k -- big' ZZ="$z"
        run call_run "$defs"'; print -v Z "$ZZ"; n=1; zache call -v A -v H k -- big; show' ZZ="$z"
        assert_output "$want"
        run call_run "$defs"'; print -v Z "$ZZ"; zache call -o $HOME/o -v A -v H -- big; exec $ZSH_BIN -fc "$D; n=1; . $HOME/o; show"' ZZ="$z" D="$defs" ZSH_BIN="$ZSH_TEST_BIN"
        assert_output "$want"
        run call_run "$defs"'; f() { local A=x; n=1; zache call -v A -v H k -- big; }; f; print -r -- ${+A} $n'
        assert_output '0 1'
    done
}

@test "-h, -H and -l come back by a hit and by -o's script, which typeset -p does not print; a hidden value is given back" {
    local defs='mk() { print run >> $HOME/log; typeset -gh HH=h; typeset -gH HV=secret
            typeset -gl LO=ABC; typeset -gxH XH=s; typeset -gZ 4 -l LZ=AB; typeset -gaH AH=(p q) }
        show() { print -r -- "${(t)HH} $HH ${(t)HV} $HV ${(t)LO} $LO ${(t)XH} $XH [$(command printenv XH)] ${(t)LZ} [$LZ] ${(t)AH} $AH" }'
    local expected='scalar-hide h scalar-hideval secret scalar-lower abc scalar-export-hideval s [s] scalar-right_zeros-lower [  ab] array-hideval p q'
    run call_run "$defs"'; zache call -v HH -v HV -v LO -v XH -v LZ -v AH k -- mk; show; runs'
    assert_output "$expected
runs 1"
    run call_run "$defs"'; zache call -v HH -v HV -v LO -v XH -v LZ -v AH k -- mk; show; runs'
    assert_output "$expected
runs 1"
    run call_run "$defs"'; zache call -v HH -v HV -v LO -v XH -v LZ -v AH k -- mk; show' ZACHE_DISABLE=1
    assert_output "$expected"
    run call_run "$defs"'; zache call -o $HOME/r.zsh -v HH -v HV -v LO -v XH -v LZ -v AH -- mk'
    assert_success
    run call_run "$defs"'; source $HOME/r.zsh; show'
    assert_output "$expected"
}

# For zsh 5.9's typeset_to_unset; prints `no option` where it is missing.
no_value='setopt typeset_to_unset 2>/dev/null || { print -r -- no option; exit }
    d() { (( ++n )); typeset -gi 16 -Z 6 I; typeset -gL 5 S; typeset -ga Y; typeset -gA H; typeset -gu U }'

@test "a declaration with no value under typeset_to_unset is kept and a hit declares it again" {
    run call_run "$no_value"'
        zache call -v I -v S -v Y -v H -v U k -- d; print -r -- $? $n
        unset I S Y H U; zache call -v I -v S -v Y -v H -v U k -- d; print -r -- $? $n
        print -r -- ${+I} ${+S} ${+Y} ${+H} ${+U} ${(t)I} ${(t)S} ${(t)Y} ${(t)H} ${(t)U}
        I=255 S=abcdefg U=ab; print -r -- $I $S $U'
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    assert_output '0 1
0 1
0 0 0 0 0 integer-right_zeros scalar-left array association scalar-upper
16#0FF abcde AB'
}

@test "a float declared with no value is told, not kept, the call 0" {
    run call_run "$no_value"'
        f() { (( ++n )); typeset -gF 3 F }
        zache call -v F kf -- f; print -r -- $?
        unset F; zache call -v F kf -- f 2>/dev/null; print -r -- $? $n
        print -r -- left: $_zache_part/call/*(N:t)'
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    assert_line --index 0 --regexp '^zache: call: -v F is a float whose precision cannot be read '
    assert_line --index 1 '0'
    assert_line --index 2 '0 2'
    assert_line --index 3 'left:'
    assert_equal "${#lines[@]}" 4
}

@test "call -o refuses a declaration with no value: no file is written, 2" {
    # Owns the whole text of -o's line for a declaration.
    run call_run "$no_value"'
        zache call -o $HOME/o.zsh -v Y -- d; print -r -- $?
        print -r -- left: $HOME/o.zsh(N)'
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    assert_line --index 0 --regexp '^zache: call: -v Y is a declaration with no value, which a script does not carry; no file is written: .*/o.zsh$'
    assert_line --index 1 '2'
    assert_line --index 2 'left:'
    assert_equal "${#lines[@]}" 3
}

@test "a hit declares a no-value declaration again readonly and exported, as the miss left it (zsh 5.9)" {
    # The miss runs in a subshell, so the hit meets no readonly target.
    run call_run 'setopt typeset_to_unset 2>/dev/null || { print -r -- no option; exit }
        d() { (( ++n )); typeset -gr R; typeset -gx X; typeset -gxr B }
        ( zache call -v R -v X -v B k -- d; print -r -- miss $? $n ${(t)R} ${(t)X} ${(t)B} )
        zache call -v R -v X -v B k -- d; print -r -- hit $? $n ${+R} ${+X} ${+B} ${(t)R} ${(t)X} ${(t)B}'
    [[ $output != 'no option' ]] || skip 'no typeset_to_unset (zsh before 5.9)'
    assert_output 'miss 0 1 scalar-readonly scalar-export scalar-readonly-export
hit 0 0 0 0 0 scalar-readonly scalar-export scalar-readonly-export'
}

@test "a width or precision past 65535 is kept and restored by a hit, with no store line" {
    local script='mk() { (( ++n )); typeset -gL S; S=${(l:70000::x:)}y
            typeset -gaL70000 A=(x); typeset -gF 70000 F=1.5 }
        zache call -v S -v A -v F k -- mk; print -r -- $?
        print -r -- ${(t)S} ${#S} $S[-1] ${(t)A} ${#A[1]} ${(t)F} ${#F} $n
        typeset -p A | sed "s/^typeset -g /typeset /"
        unset S A F
        zache call -v S -v A -v F k -- mk; print -r -- $?
        print -r -- ${(t)S} ${#S} $S[-1] ${(t)A} ${#A[1]} ${(t)F} ${#F} $n
        typeset -p A | sed "s/^typeset -g /typeset /"'
    run call_run "$script"
    assert_output "0
scalar-left 70001 y array-left 1 float 70002 1
typeset -aL70000 A=( x )
0
scalar-left 70001 y array-left 1 float 70002 1
typeset -aL70000 A=( x )"
}

@test "a hit gives each variable as the miss left it: its type, every attribute and its value" {
    local script='mk() { print run >> $HOME/log
            export X=1; typeset -gi 16 -Z 8 N=255; typeset -gF 2 F=1.23456
            typeset -gE 3 E=-0.000123; typeset -gE 1 E1=12345; typeset -gR 4 R=abcdef
            typeset -gL 4 M=$'"'"'\u4e2d\u6587'"'"'; typeset -gu U=abc; typeset -gr RO=ro
            typeset -gxaU A=(a b a); typeset -gL 3 -a AW=(abcdef x); typeset -gxA H=(k v)
            typeset -gH HV=secret; typeset -gt T=t; typeset -gh HH=h; P=plain
            typeset -gi I=-7; typeset -gi 10 -Z 5 I10=3; typeset -gi -Z 5 ID=3
            typeset -gr -H RH=x; typeset -gaU RA=(p q p); typeset -gr RA }
        setopt c_bases
        zache call -v X -v N -v F -v E -v E1 -v R -v M -v U -v RO -v A -v AW -v H -v HV \
            -v T -v HH -v P -v I -v I10 -v ID -v RH -v RA k -- mk; print -r -- $? ${(t)RH} ${(t)RA}
        typeset -p X N F E E1 R M U RO A AW H HV T HH P I I10 ID | sed "s/^typeset -g /typeset /"
        print -r -- "$(runs) $(( F*100 )) $(( E )) [$M] [$R] [$U] [$E1]"
        command env | command grep -E "^(X|N|U|A|H)=" | command sort'
    utf8_locale
    run call_run "$script" LC_ALL=$utf
    assert_success
    local miss=$output
    run call_run "$script" LC_ALL=$utf
    assert_equal "$output" "$miss"
    # Against the plain code, for a fault the miss and the hit share.
    rm -f "$h/log"
    run call_run "$script" LC_ALL=$utf ZACHE_DISABLE=1
    assert_equal "$output" "$miss"
    run call_run "$script" LC_ALL=$utf
    assert_line --index 0 '0 scalar-readonly-hideval array-readonly-unique'
    assert_line --index 1 'export X=1'
    assert_line --index 2 'typeset -i16 -Z8 N=255'
    assert_line --index 5 'typeset -E E1=1e+04'
    assert_line --index 20 'runs 1 123.45600000000002 -0.00012300000000000001 [中文  ] [cdef] [ABC] [1e+04]'
    assert_line --index 21 'X=1'
    local vars='-v X -v N -v F -v E -v E1 -v R -v M -v U -v RO -v A -v AW -v H -v HV -v T -v HH -v P -v I -v I10 -v ID -v RH -v RA'
    run call_run "${script%%setopt c_bases*}zache call -o \$HOME/r.zsh $vars -- mk" LC_ALL=$utf
    assert_success
    run call_run 'setopt c_bases; source $HOME/r.zsh; print -r -- $? ${(t)RH} ${(t)RA}
        typeset -p X N F E E1 R M U RO A AW H HV T HH P I I10 ID | sed "s/^typeset -g /typeset /"
        print -r -- "runs 1 $(( F*100 )) $(( E )) [$M] [$R] [$U] [$E1]"
        command env | command grep -E "^(X|N|U|A|H)=" | command sort' LC_ALL=$utf
    assert_equal "$output" "$miss"
}

@test "a justified float keeps its precision on a hit, and one holding nan is told whatever its width" {
    # -E's default 10 digits under -L3 read `1.2`.
    local script='mk() { print run >> $HOME/log
            typeset -gEL3 EL=1.23e+04; typeset -gFR4 FR=3.14159; typeset -gEZ12 EZ=-2.5 }
        zache call -v EL -v FR -v EZ k -- mk; print -r -- $?
        typeset +L EL; typeset +R FR; typeset +Z EZ
        print -r -- "$(runs) [$EL] [$FR] [$EZ]"
        nr() { float -gR2 NR=nan }; zache call -v NR k2 -- nr 2>&1; print -r -- $?'
    run call_run "$script"
    assert_success
    local miss=$output
    run call_run "$script"
    assert_equal "$output" "$miss"
    assert_line --index 0 0
    assert_line --index 1 'runs 1 [1.230000000e+04] [3.1415900000] [-2.500000000e+00]'
    assert_line --index 2 --regexp '^zache: call: -v NR is a float whose precision cannot be read '
    assert_line --index 3 0
}

@test "an integer holding the least 64-bit value comes back whole, with no warning: miss, hit and -o's script alike" {
    # Its magnitude is one past the largest, so zsh cannot read it back.
    local script='mk() { print run >> $HOME/log; typeset -gi N=-9223372036854775807-1
            typeset -gi 16 B=N }
        zache call -v N -v B k -- mk 2>&1; print -r -- $? $N $B; runs'
    run call_run "$script"
    assert_output '0 -9223372036854775808 -16#8000000000000000
runs 1'
    run call_run "$script"
    assert_output '0 -9223372036854775808 -16#8000000000000000
runs 1'
    run call_run 'mk() { typeset -gi N=-9223372036854775807-1; typeset -gi 16 B=N }
        zache call -o $HOME/r.zsh -v N -v B -- mk; unset N B
        source $HOME/r.zsh 2>&1; print -r -- $? $N $B'
    assert_output '0 -9223372036854775808 -16#8000000000000000'
}

@test "allexport around a call: what the function sets comes back exported on a hit" {
    run call_run 'mk() { S=s; AR=(1 2) }
        setopt allexport; zache call -v S -v AR k -- mk; unsetopt allexport
        print -r -- "$? ${(t)S} ${(t)AR}"; command env | command grep -E "^S=|^_zache"'
    assert_output "0 scalar-export array-export
S=s"
    run call_run 'mk() { S=s; AR=(1 2) }; zache call -v S -v AR k -- mk
        print -r -- "$? ${(t)S} ${(t)AR}"; command env | command grep "^S="'
    assert_output "0 scalar-export array-export
S=s"
}

@test "an exported target given -u and assigned again: a child gets the same text off, on a miss and on a hit" {
    local script='again() { typeset -gx Y=abc; typeset -gu Y; Y=$Y }
        zache call -v Y j -- again
        print -r -- "$Y [$(command printenv Y)]"'
    run call_run "$script" ZACHE_DISABLE=1
    assert_output 'ABC [ABC]'
    run call_run "$script"
    assert_output 'ABC [ABC]'
    run call_run "$script"
    assert_output 'ABC [ABC]'
}

@test "--var with a width, stated or not, leaves a non-ASCII value reading as it did, on the miss and the hit" {
    local utf script
    utf8_locale
    text script <<'EOS'
f() { typeset -g X="[$V]" }
for a in -L -R -Z -L4 -R4 -Z4 -L1; do
    V=文é; typeset $a V; was="[$V]"
    for i in 1 2; do
        X=; zache call --var V -v X k${(L)a} -- f
        [[ "[$V]" == "$was" && $X == "$was" ]] || print -r -- "$a $i: $was, then [$V], $X"
    done
    zache explain call k${(L)a} | head -1; unset V
done
EOS
    run call_run "$script" LC_ALL="$utf"
    assert_equal "$(grep -c ': current for' <<<"$output")" 7
    assert_equal "${#lines[@]}" 7
}

@test "a hit gives a width the function did not state back unstated: a longer value assigned later is not cut" {
    # shellcheck disable=SC2016
    local script='mk() { L=ab; typeset -gL L; R=ab; typeset -gxR R; typeset -gi16 Z=9; typeset -gZ Z; typeset -gL3 W=ab }
        zache call -v L -v R -v Z -v W k -- mk; print -r -- "$? [$L] [$R] [$Z] [$W]"
        typeset -p L R W; L=abcdef R=abcdef W=abcdef; print -r -- "[$L] [$R] [$W]"'
    local expected='0 [ab] [ab] [16#9] [ab ]'
    run call_run "$script" ZACHE_DISABLE=1
    assert_line --index 0 "$expected"
    assert_line "[abcdef] [abcdef] [abc]"
    local plain=$output
    run call_run "$script"
    assert_output "$plain"
    run call_run "$script"
    assert_output "$plain"
    # The script -o writes restores them the same way.
    run call_run "${script/zache call -v L -v R -v Z -v W k -- mk/zache call -o \$HOME/w.zsh -v L -v R -v Z -v W -- mk; unset L R Z W; . \$HOME/w.zsh}"
    assert_output "$plain"
}

@test "a set target is made as the function left it: a type changed, an attribute taken away, a caller's local kept local" {
    # The call inside the function has other targets, so another state.
    local script='mk() { print run >> $HOME/log; typeset -ga c=(a b); typeset -g +x E; E=2 }
        c=str; export E=1
        zache call -v c -v E k -- mk; print -r -- $?
        typeset -p c E | sed "s/^typeset -g /typeset /"; command env | command grep -c "^E="
        () { local c=loc; zache call -v c -v E k2 -- mk; typeset -p c }
        print -r -- "global c: ${(t)c} $c"; runs'
    run call_run "$script"
    assert_output "0
typeset -a c=( a b )
typeset E=2
0
typeset -a c=( a b )
global c: array a b
runs 2"
    run call_run "$script"
    assert_output "0
typeset -a c=( a b )
typeset E=2
0
typeset -a c=( a b )
global c: array a b
runs 2"
}

@test "a target set before the call with display attributes keeps them through the function: miss, hit and off alike" {
    local script='f() { print run >> $HOME/log; Z=3; U=ab; H=255 }
        typeset -gZ5 Z=1; typeset -gu U=x; typeset -gi16 -Z8 H=1
        zache call -v Z -v U -v H k -- f
        print -r -- "$? ${(t)Z} $Z ${(t)U} $U ${(t)H} $H"; runs'
    run call_run "$script"
    assert_output '0 scalar-right_zeros 00003 scalar-upper AB integer-right_zeros 16#000FF
runs 1'
    run call_run "$script"
    assert_output '0 scalar-right_zeros 00003 scalar-upper AB integer-right_zeros 16#000FF
runs 1'
    run call_run "$script" ZACHE_DISABLE=1
    assert_output '0 scalar-right_zeros 00003 scalar-upper AB integer-right_zeros 16#000FF
runs 2'
}

@test "a target's type before the call is no input: a pre-set target of another type hits, the hit restoring the recorded state" {
    local script='f() { print run >> $HOME/log; FOO=new; N=5 }
        [[ -n ${PRE-} ]] && typeset -gi10 N=1
        zache call -v FOO -v N k -- f
        print -r -- "$? ${(t)FOO} [$(command printenv FOO)] $(typeset -p N)"; runs'
    run call_run "$script"
    assert_output '0 scalar [] typeset N=5
runs 1'
    run call_run "$script" FOO=old PRE=1
    assert_output '0 scalar [] typeset N=5
runs 1'
    run call_run "$script" FOO=old PRE=1 ZACHE_DISABLE=1
    assert_output '0 scalar-export [new] typeset -i10 N=5
runs 2'
}

@test "a float holding inf before the call is replaced as any target is, off too" {
    local script='f() { FOO=1 }; typeset -gF2 FOO=inf
        zache call -v FOO k2 -- f; print -r -- "$? ${(t)FOO} $FOO"'
    run call_run "$script"
    assert_output "0 float 1.00"
    run call_run "$script" ZACHE_DISABLE=1
    assert_output "0 float 1.00"
}

@test "a target a hit cannot replace, readonly, tied or special, is told once: the function runs, nothing is kept; any other type is replaced" {
    run call_run 'mk() { (( ++n )); a=new; b=(new) }
        zache call -v a -v b k -- mk
        () { local -i b=7; local a=keep
             zache call -v a -v b k -- mk; print -r -- "integer $? $a $b ${(t)b} $n" }
        () { local -a a=(old); local -U b=x
             zache call -v a -v b k -- mk; print -r -- "array $? $a $b ${(t)a} ${(t)b} $n" }
        typeset -r RO=1; typeset -T TIED tied
        zache call -v RO k2 -- mk 2>/dev/null; print -r -- "readonly $? $RO $n"
        zache call -v tied k2 -- mk 2>/dev/null; print -r -- "tied $? $n"
        zache call -v path k2 -- mk; print -r -- "special $?"
        zache call -v PS4 k2 -- mk; print -r -- "special $? $n"
        print -r -- left: $_zache_part/call/*(N:t)'
    # Owns the whole text of the line of a target a hit cannot replace.
    assert_line --index 0 'integer 0 new new array-local 1'
    assert_line --index 1 'array 0 new new scalar-local array-local 1'
    assert_line --index 2 'readonly 0 1 2'
    assert_line --index 3 'tied 0 3'
    assert_line --index 4 --regexp '^zache: call: -v path is array-.*special before the call, which a hit cannot replace; nothing is kept, and the function runs at each call$'
    assert_line --index 5 'special 0'
    assert_line --index 6 'zache: call: -v PS4 is scalar-special before the call, which a hit cannot replace; nothing is kept, and the function runs at each call'
    assert_line --index 7 'special 0 5'
    assert_line --index 8 'left: k'
}

@test "--var: a call's variable is its value and type in the shell, exported or not; an array's elements, an association's pairs built in any order" {
    # With 30 keys zsh's own order depends on the order of insertion.
    run call_run 'v() { st --var Y }
        unset Y; v; Y=1; v; v; export Y; v; Y=2; v
        unset Y; typeset -i Y=2; v
        unset Y; typeset -a Y=(p "q r"); v; Y=(p "q r"); v; Y=(p q r); v
        unset Y; typeset -A Y; for i in {1..30}; do Y[$i]=v; done; v
        unset Y; typeset -A Y; for i in {30..1}; do Y[$i]=v; done; v; Y[1]=w; v'
    assert_output "1
2
2
3
4
5
6
6
7
8
8
9"
}

@test "the function's words and the variables kept are in the state line" {
    run call_run 'f() { (( ++n )); X=$n Y=$n }
        c() { unset X Y; zache call "$@" }
        c -v X k -- f a; c -v X k -- f a; print -r -- $n
        c -v X k -- f b; print -r -- $n
        c -v X -v Y k -- f b; print -r -- $n
        g() { (( ++n )); X=$n }
        c -v X k -- g b; print -r -- $n
        c -v X k -- g b; print -r -- $n'
    assert_output "1
2
3
4
4"
}

@test "call --force runs the function on a current record and keeps its variables; a failure keeps the earlier record" {
    run call_run 'cnt() { (( ++n )); [[ -z $FAIL ]] || return 4; typeset -g X=$n }
        c() { unset X; zache call "$@" -v X k -- cnt }
        c; c; print -r -- $X $n
        c --force; print -r -- $X $n
        c; print -r -- $X $n
        FAIL=1 c --force; print -r -- $? $n
        c; print -r -- $X $n'
    assert_output "1 1
2 2
2 2
4 3
2 3"
}

@test "the state is taken before the function runs: an input changed while it runs misses next" {
    run call_run 'w() { (( ++n )); X=$n; print b >> $HOME/f }
        zache call -v X -f $HOME/f k -- w; zache call -v X -f $HOME/f k -- w
        zache call -v X -f $HOME/f k2 -- cnt; zache call -v X -f $HOME/f k2 -- cnt
        print -r -- $n'
    assert_output 3
}

@test "an mtime moved within one second, a written or replaced file, a changed mode move the state" {
    tenth_second "$h/f"
    run call_run 'st -f $HOME/f; st -f $HOME/f
        command touch -d 2023-01-01T00:00:00.2 $HOME/f; st -f $HOME/f
        print b >> $HOME/f; st -f $HOME/f
        command cp $HOME/f $HOME/g; command mv $HOME/g $HOME/f; st -f $HOME/f
        st --cmd $HOME/f; command chmod +x $HOME/f; st --cmd $HOME/f'
    assert_output "1
1
2
3
4
5
6"
}

@test "--cmd states the file the lookup finds and follows its upgrade; an absent one is a state, which its arrival and removal change" {
    run call_run 'st --cmd t
        printf "#!/bin/sh\necho v2\n" > $HOME/d2/t.new
        command chmod +x $HOME/d2/t.new; command mv $HOME/d2/t.new $HOME/d2/t
        st --cmd t; st --cmd t
        st --cmd none; st --cmd none
        print "#!/bin/sh" > $HOME/d1/none; command chmod +x $HOME/d1/none
        st --cmd none; st --cmd none
        command rm $HOME/d1/none; st --cmd none'
    assert_output "1
2
2
3
3
4
4
5"
}

@test "a call with an absent --cmd runs its function, keeps its fallback and hits at the next start; the tool's arrival and its removal each miss" {
    local script='probe() {
            echo run >> $HOME/log
            local p
            if zache which -v p tl; then typeset -g V=tool; else typeset -g V=fallback; fi
        }
        zache call -v V --cmd tl k -- probe; print -r -- $? $V; runs'
    run call_run "$script"
    assert_output '0 fallback
runs 1'
    run call_run "$script"
    assert_output '0 fallback
runs 1'
    bin_tool "$h/d1/tl"
    run call_run "$script"
    assert_output '0 tool
runs 2'
    run call_run "$script"
    assert_output '0 tool
runs 2'
    rm "$h/d1/tl"
    run call_run "$script"
    assert_output '0 fallback
runs 3'
}

@test "two links to one file at two paths, and a directory's entries, state apart" {
    ln -s "$h/d2/t" "$h/d1/py"
    mkdir "$h/d3" "$h/dir"
    ln -s "$h/d2/t" "$h/d3/py"
    run call_run 'st -f $HOME/d1/py; zache call -v X -f $HOME/d3/py k -- cnt; print -r -- $X
        st -f $HOME/dir; print x > $HOME/dir/new; st -f $HOME/dir'
    assert_output "1
2
3
4"
}

@test "a zstat failing after [[ -e ]] passed states the item absent" {
    # disable makes zstat fail as a file removed after the test would.
    run call_run 'st -f $HOME/g; : > $HOME/g
        disable zstat
        unset X; zache call -v X -f $HOME/g k -- cnt 2>/dev/null; print -r -- $? $X'
    assert_output "1
0 1"
}

@test "the function's code is an input: an edit runs it again, the same code hits, in this shell and the next" {
    local script='f() { print run >> $HOME/log; X=a }
        unset X; zache call -v X k -- f; print -r -- $X $(runs)
        unset X; zache call -v X k -- f; print -r -- $X $(runs)
        f() { print run >> $HOME/log; X=b }
        unset X; zache call -v X k -- f; print -r -- $X $(runs)
        eval "f() { print run >> \$HOME/log; X=b }"
        unset X; zache call -v X k -- f; print -r -- $X $(runs)'
    run call_run "$script"
    assert_output "a runs 1
a runs 1
b runs 2
b runs 2"
    run call_run 'f() { print run >> $HOME/log; X=a }
        unset X; zache call -v X k -- f; print -r -- $X $(runs)
        unset X; zache call -v X k -- f; print -r -- $X $(runs)'
    assert_output "a runs 3
a runs 3"
}

@test "the internal word typed outside a call is 3" {
    run zsh_run "$load_plugin
        g() { typeset -g W=w }
        zache _zache_call -v W k2 -- g; print -r -- \$? \${+W}" </dev/null
    assert_line -n 0 --regexp '^zache: _zache_call: no such command; '
    assert_line -n 1 '3 0'
    assert_equal "${#lines[@]}" 2
}

@test "off, --this is no option either: 3 with one line, and nothing runs" {
    run call_run 'unset X; zache call -v X --this k -- cnt; print -r -- $? $n ${X-unset}' \
        ZACHE_DISABLE=1
    assert_line --index 0 'zache: call: unknown option: --this'
    assert_line --index 1 '3 0 unset'
    assert_equal "${#lines[@]}" 2
}

@test "an implicit key names the record by the function's words, joined by :; an autoloaded function counts" {
    mkdir -p "$h/fn"
    printf 'X=auto\n' > "$h/fn/lazy"
    run call_run 'unset X; zache call -v X -- cnt; unset X; zache call -v X -- cnt; print -r -- $? $X
        f=($_zache_part/call/*(N:t)); print -r -- $#f $f[1]
        fpath=($HOME/fn $fpath); autoload -Uz lazy
        unset X; zache call -v X -- lazy; print -r -- $? $X'
    assert_output "0 1
1 cnt
0 auto"
}

@test "a call inside a call's function is its own" {
    run call_run 'inner() { (( ++n )); I=$n }
        outer() { zache call -v I ki -- inner; O=outer:$I }
        zache call -v O ko -- outer; print -r -- $O
        unset O I
        zache call -v O ko -- outer; print -r -- $O ${I-unset} $n'
    assert_output "outer:1
outer:1 unset 1"
}

@test "off: the function runs at every call, an absent --cmd too, nothing is kept, silently; bad usage is still 3" {
    # st prints X, the function's count: each call runs it.
    run call_run 'st; st; print -r -- ${_zache_part:-no store}
        zache call -v X k; print -r -- usage $?
        print -r -- absent-cmd $(st --cmd none)' ZACHE_DISABLE=1
    assert_line --index 0 1
    assert_line --index 1 2
    assert_line --index 2 'no store'
    assert_line --index 3 --regexp '^zache: call: takes '
    assert_line --index 4 'usage 3'
    assert_line --index 5 'absent-cmd 3'
    assert_equal "${#lines[@]}" 6
}

@test "a cut record, or one of the right length whose script does not parse or is zeroed, is a miss, no line of zache's" {
    local script
    text script <<'ZSH'
st >/dev/null; f=$_zache_part/call/k
print -rn -- "$(head -c 20 $f)" > $f
X=kept; zache call -v X k -- cnt; print -r -- $? $X
for body in $'X=(a\n' $'\000\000\000\000'; do
    put_call_body $f $body
    zache call -v X k -- cnt 2>/dev/null; print -r -- $? $X
done
X=kept; zache call -v X -v Y k -- cnt 2>/dev/null
ZSH
    run call_run "$put_record_fn
        $script"
    refute_output --partial 'zache:'
    assert_output --partial "0 2
0 3
0 4"
}

@test "a record not valid stays at its miss, silently, when the function fails: the next publish replaces it" {
    run call_run 'st >/dev/null; f=$_zache_part/call/k
        print -rn -- "$(head -c 20 $f)" > $f'
    assert_success
    local script='bad() { return 1 }
        zache call -v X k -- bad; print -r -- $?'
    run call_run "$script; [[ -e \$_zache_part/call/k ]] && print -r -- stays
        zache status | grep -c 'not valid'"
    assert_output '1
stays
1'
}

@test "a record not valid with stderr closed still runs the function, status 0" {
    # The store line cannot print with stderr closed.
    run call_run 'st >/dev/null; f=$_zache_part/call/k
        print -rn -- "$(head -c 20 $f)" > $f
        unset X; zache call -v X k -- cnt 2>&-; print -r -- $? $n $X'
    assert_line "0 2 2"
}

@test "a file changed during the start is seen by the start's next call, as after the start" {
    printf '%s\n' 'unset X; zache call -v X -f $HOME/f k -- cnt; print -r -- sourced-later $X' > "$h/later.zsh"
    run zsh_start "$load_plugin
        precmd_functions=()
        n=0; cnt() { (( ++n )); X=\$n }
        unset X; zache call -v X -f \$HOME/f k -- cnt
        print b >> \$HOME/f
        unset X; zache call -v X -f \$HOME/f k -- cnt; print -r -- start \$X
        later() { unset X; zache call -v X -f \$HOME/f k -- cnt; print -r -- called-later \$X }" \
        'print c >> $HOME/f; unset X; zache call -v X -f $HOME/f k -- cnt; print -r -- after-the-start $X
        print d >> $HOME/f; later; print e >> $HOME/f; source $HOME/later.zsh'
    assert_output "start 2
after-the-start 3
called-later 4
sourced-later 5"
}

@test "a tool the config installs during the start is found by a later call" {
    run zsh_start "path=(\$HOME/d1 \$path)
        $load_plugin
        zache which late; print -r -- before \$?
        print '#!/bin/sh' > \$HOME/d1/late; chmod +x \$HOME/d1/late
        zache which late; print -r -- after \$? \${REPLY:t}" ''
    assert_output "before 1
after 0 late"
}

@test "a file the config makes later in the start is seen by later calls, at every start" {
    local script="$load_plugin
        rd() { typeset -g X=\$(<\$HOME/new) }
        unset X; zache call -v X -f \$HOME/new k1 -- cnt
        print -r -- \$GEN > \$HOME/new
        unset X; zache call -v X -f \$HOME/new k2 -- rd; print -r -- k2 \$X
        command mv \$HOME/new \$HOME/old"
    run zsh_start "n=0; cnt() { (( ++n )); typeset -g X=\$n }
        $script" '' GEN=1
    assert_output 'k2 1'
    run zsh_start "n=0; cnt() { (( ++n )); typeset -g X=\$n }
        $script" '' GEN=2
    assert_output 'k2 2'
}

@test "a PATH changed during the start is followed by the next call" {
    bin_tool "$h/d1/t"
    run zsh_start "path=(\$HOME/d2 \$path)
        $load_plugin
        n=0; cnt() { (( ++n )); X=\$n }
        zache call -v X --cmd t k -- cnt
        path=(\$HOME/d1 \$path)
        zache call -v X --cmd t k -- cnt; print -r -- followed \$X" ''
    assert_output "followed 2"
}

# The plain code, then the guide's block NAME, each followed by the variables
# it left.
block_script() {
    printf '%s\n' "$(cat "$BATS_TEST_TMPDIR/home/plain.zsh")" \
        'plain; print -r -- "plain $_fzf_version ${(t)_fzf_can} ${(kv)_fzf_can}"' \
        'unset _fzf_version _fzf_can' \
        "$(readme_block "block: $1" docs/guide.md)" \
        'print -r -- "block ${_fzf_version-unset} ${(t)_fzf_can} ${(kv)_fzf_can} ${+functions[_fzf_probe]}"' \
        > "$BATS_TEST_TMPDIR/home/block.zsh"
}

@test "the guide's fzf call leaves what its plain code leaves, on a miss and a hit, and off" {
    bin_tool fzf 'echo run >> "$HOME/log"' 'echo "0.55.0 (brew)"'
    cat > "$h/plain.zsh" <<'ZSH'
plain() {
    local out
    out=$(command fzf --version) || return
    typeset -g _fzf_version=${${out%%$'\n'*}%% *}    # the first line's first word
    [[ -n $_fzf_version ]] || return
    local -a v=(${(s:.:)_fzf_version})
    typeset -gA _fzf_can=(zsh-flag $(( v[1] > 0 || v[2] >= 48 )))
}
ZSH
    block_script fzf
    local mode
    for mode in on on off; do
        run zsh_run "path=(\$HOME/bin \$path); $load_plugin; . \$HOME/block.zsh" \
            $([[ $mode == off ]] && echo ZACHE_DISABLE=1)
        assert_line --index 0 'plain 0.55.0 association zsh-flag 1'
        assert_equal "${lines[1]}" "block ${lines[0]#plain } 0"
    done
    run zsh_run "$runs_fn
        runs"
    assert_output 'runs 5'
}

@test "the guide's fzf call keeps nothing when fzf did not run: 126, 127" {
    mkdir -p "$h/bin"
    printf 'plain() { :; }\n' > "$h/plain.zsh"
    block_script fzf
    local interpreter want
    # 126 or 127 by the zsh version: fzf did not run.
    for interpreter in "$h" "$h/none"; do
        want=126
        [[ $interpreter == "$h" ]] || want='12[67]'
        printf '#!%s\necho "0.55.0"\n' "$interpreter" > "$h/bin/fzf"
        chmod +x "$h/bin/fzf"
        run zsh_run "path=(\$HOME/bin \$path); $load_plugin; . \$HOME/block.zsh 2>/dev/null
            print -r -- left: \$_zache_part/run/*(N:t)
            command fzf --version >/dev/null 2>&1; print -r -- status \$?"
        assert_line --index 1 'block unset   0'
        assert_line --index 2 'left:'
        assert_line --index 3 --regexp "^status $want\$"
    done
}

@test "an autoloaded function with no file, or one that does not parse, fails as its plain call does and nothing is kept" {
    mkdir -p "$BATS_TEST_TMPDIR/fn"
    echo 'if then ((' > "$BATS_TEST_TMPDIR/fn/bad"
    local f
    for f in none bad; do
        run zsh_run "$load_plugin; fpath=($BATS_TEST_TMPDIR/fn \$fpath); autoload -Uz $f
            V=0; zache call -v V -- $f; print \"st \$? V \$V\"
            zache call -v V -- $f; print \"st \$? V \$V\"
            print -r -- \$_zache_part/call/*(N)"
        assert_line 'st 1 V 0'
        refute_line --partial 'st 0'
        refute_line --partial /call/
    done
}
