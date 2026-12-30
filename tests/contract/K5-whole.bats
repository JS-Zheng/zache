#!/usr/bin/env bats
#
# K5: shells that start together, or are killed while they start, leave
# nothing half made, and none reads a half. A start is cut
# at commands, which every system can do.

load '../lib/test_helper.bash'
load '../lib/contract.bash'

setup() { contract_setup; }

# cut FORM N: a start whose shell is killed at its Nth command from the line
# on. Prints how many commands it had.
cut() {
    contract_zsh "$1" "integer n_cut=0
        trap '(( ++n_cut != $2 )) || kill -KILL \$\$' DEBUG
        line
        trap - DEBUG
        print -r -- \$n_cut" 2>/dev/null || true
}

# killed FORM COUNT: at COUNT places spread over a miss, on an empty store and
# over an older output, the next start gets the new output whole.
killed() {
    local f=$1 total n i when
    total=$(cut "$f" 0)
    assert [ "$total" -gt 20 ]
    for when in empty older; do
        for ((i = 0; i < $2; i++)); do
            n=$((1 + i * (total - 1) / ($2 - 1)))
            contract_setup
            if [[ $when == older ]]; then
                contract_start "$f" >/dev/null
                contract_tool v2
            fi
            cut "$f" "$n" >/dev/null
            [[ $when == older ]] || contract_tool v2
            rm -f "$h/log"
            run contract_start "$f"
            assert_equal "$when, cut at $n of $total: ${output#ran=? }" \
                "$when, cut at $n of $total: st=0 got=v2 x1 i1"
            contract_is "$when, cut at $n of $total, two starts after" \
                'ran=0 st=0 got=v2 x1 i1' "$f"
        done
    done
}

@test "run: killed anywhere in a miss, the next start is right" { killed run 25; }
@test "run --source: killed anywhere in a miss, the next start is right" { killed source 25; }
@test "call: killed anywhere in a miss, the next start is right" { killed call 25; }
@test "completion: killed anywhere in a miss, the next start is right" { killed completion 25; }
@test "completion --at: killed anywhere in a miss, the next start is right" { killed at 25; }

@test "twelve shells starting at once each get the whole output, and the next start runs nothing" {
    local f i
    local -a pids
    for f in $kept_forms; do
        contract_setup
        pids=()
        for ((i = 0; i < 12; i++)); do
            contract_zsh "$f" 'line; print -rn -- "st=$? "; got' >"$h/out.$i" 2>&1 3>&- &
            pids+=($!)
        done
        # Bats has a child of its own, so not a bare wait.
        wait "${pids[@]}"
        for ((i = 0; i < 12; i++)); do
            # A completion's --at line may say that it wrote the file.
            assert_equal "$f: $(grep -v '^zache: completion: updated ' "$h/out.$i")" "$f: st=0 got=v1 x1 i1"
        done
        # The last writer's file may not be the one its record tells of; one
        # start settles it.
        contract_start "$f" >/dev/null
        contract_is 'after them' 'ran=0 st=0 got=v1 x1 i1' "$f"
    done
}

@test "a file being rewritten is read whole, the old or the new" {
    # 4,000 lines that all end in one word, the word another at each run.
    printf '%s\n' '#!/bin/sh' 'n=$(cat $HOME/n); echo $((n + 1)) > $HOME/n' \
        'echo "#compdef t"' 'awk "BEGIN { for (i = 0; i < 4000; i++) print \"# line \" i \" $n\" }"' > "$h/bin/t"
    echo 1 > "$h/n"
    run contract_zsh at 'zache completion --at $HOME/at/_t -- t 2>/dev/null
        zache run -o $HOME/o -- t
        {
            repeat 40; do
                zache completion --force --at $HOME/at/_t -- t; zache run -o $HOME/o -- t
            done 2>/dev/null
            : > $HOME/done
        } &
        integer reads=0 bad=0
        while [[ ! -e $HOME/done ]]; do
            for x in $HOME/at/_t $HOME/o; do
                a=("${(@f)$(<$x)}"); (( ++reads ))
                (( $#a == 4001 )) && [[ ${a[2]##* } == ${a[-1]##* } ]] || (( ++bad ))
            done
        done
        wait
        print -r -- "reads $(( reads > 20 )) bad $bad"'
    assert_output 'reads 1 bad 0'
}

@test "whatever file of the store is cut short, the next start is right and silent" {
    local f file size to
    for f in run source path call completion at bundle; do
        contract_setup
        contract_start "$f" >/dev/null
        # A bundle holds its lines from the second start on.
        [[ $f != bundle ]] || { sleep 1.1; contract_start "$f" >/dev/null; }
        while IFS= read -r file; do
            size=$(($(wc -c < "$file")))
            for to in 0 $((size / 2)) $((size - 1)); do
                [[ -e $file ]] || contract_start "$f" >/dev/null
                # BSD's head takes no 0.
                { ((to == 0)) || head -c "$to" "$file"; } > "$h/part"
                chmod u+w "$file"
                cat "$h/part" > "$file"
                # Newer than a .zwc beside it, or zsh would not read it.
                touch -t 203501010000 "$file"
                run contract_start "$f"
                assert_equal "$f, $file at $to of $size: ${output#ran=? } $(grep -v 'completion: updated' "$h/err")" \
                    "$f, $file at $to of $size: st=0 got=v1 x1 i1 "
            done
        done < <(find "$h/.cache/zache" -type f ! -path '*/dump/*')
    done
}

@test "a write cut short is told, the text arrives whole, and what was kept stays" {
    # Past `ulimit -f` a write ends early, as on a full disk. zsh is told so at
    # the first size, and not at the second.
    local n s='zache run --var X k -- big && print -r -- "$#REPLY ${REPLY%%$'"'\n'"'*}"'
    for n in 4000 20000; do
        contract_setup
        bin_tool big 'echo run >> $HOME/log' "echo \"w=\$X\"; printf '#%0${n}d\n' 0"
        contract_zsh run "$s" X=1 >/dev/null
        run contract_zsh run "ulimit -f 1; $s" X=2
        assert_line --index 0 --partial 'zache: store write failed'
        assert_line --index 1 "$((n + 5)) w=2"
        assert_equal "${#lines[@]}" 2
        rm "$h/log"
        run contract_zsh run "$s" X=1
        assert_output "$((n + 5)) w=1"
        assert_equal "$(contract_runs)" 0
    done
}
