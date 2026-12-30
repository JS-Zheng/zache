#!/usr/bin/env bats
#
# The help, and that it, Tab and the reference name the same options as the
# parsers.

load '../lib/test_helper.bash'

@test "zache help, -h and --help print the overview on stdout, status 0" {
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        for a in help -h --help; do
            zache $a 2>$HOME/err; print -r -- "st=$? err=$(<$HOME/err)"
        done' 2>&1
    assert_success
    assert_line --index 0 --regexp '^zache [0-9]+\.[0-9]+\.[0-9]+[^ ]*: a cache for the setup code your tools print$'
    assert_line 'Usage: zache <command> [args...]'
    assert_line --partial "Full reference: $ZACHE_ROOT/docs/reference.md"
    [[ $(grep -c '^st=0 err=$' <<<"$output") == 3 ]] ||
        { echo "output: $output"; false; }
}

@test "each command's help, by name, short name or --help (after explain's and clean's subcommand too), starts with its usage; it runs and assigns nothing" {
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        REPLY=keep
        for c in run completion call which status explain clean compile init brew bundle help; do
            print -r -- "$(zache help $c | head -1)"
        done
        for a in "r --help" "comp -h" "c --help" "w -h" "st --help" "ex -h" "clean --help" "compile -h" "init --help" "brew -h" "bundle --help" "help help" \
            "explain run --help" "ex comp -h" "clean call --help" "clean r -h"; do
            print -r -- "$(eval zache $a | head -1)"
        done
        zache run -v x --help k -- nosuch >/dev/null; print -r -- "st=$? REPLY=$REPLY x=${x-unset}"
        zache call -v y --help -- nosuch >/dev/null; print -r -- "st=$? y=${y-unset}"
        print -r -- "$(zache help run)" > $HOME/a; print -r -- "$(zache run --help)" > $HOME/b
        diff $HOME/a $HOME/b' 2>&1
    assert_output "Usage: zache run [options] [KEY] -- COMMAND [ARGS...]
Usage: zache completion [options] [_NAME] -- COMMAND [ARGS...]
Usage: zache call -v NAME... [options] [KEY] -- FUNCTION [ARGS...]
Usage: zache which [-v NAME] [--] COMMAND
Usage: zache status
Usage: zache explain run|call|completion KEY
Usage: zache clean run|call|completion [--] PATTERN...
Usage: zache compile [--check | --clean]
Usage: zache init
Usage: zache brew shellenv
Usage: zache bundle [--manual] NAME|/path/to/NAME.zache
Usage: zache help [COMMAND]
Usage: zache run [options] [KEY] -- COMMAND [ARGS...]
Usage: zache completion [options] [_NAME] -- COMMAND [ARGS...]
Usage: zache call -v NAME... [options] [KEY] -- FUNCTION [ARGS...]
Usage: zache which [-v NAME] [--] COMMAND
Usage: zache status
Usage: zache explain run|call|completion KEY
Usage: zache clean run|call|completion [--] PATTERN...
Usage: zache compile [--check | --clean]
Usage: zache init
Usage: zache brew shellenv
Usage: zache bundle [--manual] NAME|/path/to/NAME.zache
Usage: zache help [COMMAND]
Usage: zache explain run|call|completion KEY
Usage: zache explain run|call|completion KEY
Usage: zache clean run|call|completion [--] PATTERN...
Usage: zache clean run|call|completion [--] PATTERN...
st=0 REPLY=keep x=unset
st=0 y=unset"
}

@test "help is bad usage where it is no help: an unknown command, a second word, and after explain's key" {
    # Owns the whole text of the unknown command's line.
    run usage_run '. $ZACHE_ROOT/zache.plugin.zsh' '' \
        'help nope' "help ''" 'help run call' '--version x' 'status --help x' 'explain run k --help' 'explain run --help -- tool' 'clean run --help k'
    assert_output "3|1|zache: help: nope: no such command; the commands: run, completion, call, which, brew, bundle, status, explain, clean, compile, init, help|
3|1|zache: help: '': no such command; the commands: run, completion, call, which, brew, bundle, status, explain, clean, compile, init, help|
3|1|zache: help: takes one command at most|
3|1|zache: --version: takes no arguments|
3|1|zache: status: takes no arguments|
3|1|zache: explain: takes run|call|completion <key>, or completion --at <path>|
3|1|zache: explain: takes a key, not a whole call: run|call|completion <key>, or completion --at <path>, as status names the record|
3|1|zache: clean: unknown option: --help|"
}

@test "help tells itself: help help, -h, --help and --version print help's text with its Returns line" {
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        zache help help > $HOME/help
        for a in -h --help --version; do
            zache help $a > $HOME/out 2>$HOME/err; print -r -- "$a st=$? err=$(<$HOME/err)"
            cmp -s $HOME/help $HOME/out || print -r -- "$a: not help'"'"'s text"
        done
        print -r -- "$(<$HOME/help)"' 2>&1
    assert_success
    assert_line --index 0 '-h st=0 err='
    assert_line --index 1 '--help st=0 err='
    assert_line --index 2 '--version st=0 err='
    assert_line --index 3 'Usage: zache help [COMMAND]'
    assert_line 'Returns 0 on success, 3 on bad usage.'
    refute_output --partial "not help's text"
}

@test "help init names init's check of the store, as the reference does" {
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh; zache help init' 2>&1
    assert_success
    assert_line --regexp '^Checks whether zache can be used \(the store is safe and ZACHE_DISABLE is$'
}

@test "zache --version names zache's version and the zsh it runs in, for a bug report" {
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh; zache --version'
    assert_success
    assert_line --index 0 --regexp '^zache [0-9]+\.[0-9]+\.[0-9]+(-[a-z0-9.]+)?$'
    assert_line --index 1 --regexp '^zsh [0-9]+\.[0-9]+'
}

commands() {
    sed -n 's/^_zache_commands=(\(.*\))$/\1/p' "$ZACHE_ROOT/functions/zache-help" | tr ' ' '\n'
}

# same NAME EXPECTED ACTUAL: fails naming each word only one list has.
same() {
    local missing extra
    missing=$(LC_ALL=C comm -23 <(LC_ALL=C sort -u <<<"$2") <(LC_ALL=C sort -u <<<"$3"))
    extra=$(LC_ALL=C comm -13 <(LC_ALL=C sort -u <<<"$2") <(LC_ALL=C sort -u <<<"$3"))
    [[ -z $missing && -z $extra ]] && return 0
    echo "$1: lacks [${missing//$'\n'/ }], has more [${extra//$'\n'/ }]"
    return 1
}

# arms FILE AFTER CASE: the patterns of the case statement on the first
# line holding CASE, past the one holding AFTER; its arms are the lines
# four columns deeper that open with `(`.
arms() {
    awk -v after="$2" -v c="$3" '
        !go { if (after == "" || index($0, after)) go = 1; if (after != "") next }
        !on && index($0, c) {
            n = match($0, /[^ ]/) - 1; ind = ""
            for (i = 0; i < n; i++) ind = ind " "
            on = 1; next
        }
        on && index($0, ind "esac") == 1 { exit }
        on && index($0, ind "    (") == 1 {
            sub(/^ *\(/, ""); sub(/\).*/, ""); print
        }' "$1" | tr '|' '\n'
}

synopsis() {
    awk '/^## Synopsis/ { on = 1 } on && /^```$/ { exit } on' "$ZACHE_ROOT/docs/reference.md"
}

@test "every surface names zache-help's commands, and only those: the dispatch, help, the overview, the bad-usage lines, _zache and the synopsis" {
    local list ok=1
    list=$(commands)
    [[ $(wc -l <<<"$list") -ge 10 ]] || { echo "commands: $list"; false; }
    # `call` is routed before the dispatch, which leaves what keeps nothing to
    # `_zache_other`.
    same dispatch "$list" "$(for fn in zache _zache_other; do
            arms "$ZACHE_ROOT/lib/zache-command.zsh" "$fn() {" 'case $_zache_cmd in'
        done | grep -vxE -- "_zache_call|-h|--help|--version|''|\*"; echo call)" || ok=0
    same "zache-help's arms" "$list" "$(arms "$ZACHE_ROOT/functions/zache-help" '' 'case ${_zache_short' |
        grep -vxE -- "-h|--help|--version|''|\*")" || ok=0
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh; zache help'
    same overview "$list" "$(sed -n 's/^  \([a-z][a-z]*\)  .*/\1/p' <<<"$output")" || ok=0
    local overview=$output name desc line
    while IFS=$'\t' read -r name desc; do
        line=$(sed -n "s/^  $name  *//p" <<<"$overview")
        [[ -n $desc && $line == "$desc"* ]] ||
            { echo "_zache's $name: '$desc'; the overview: '$line'"; ok=0; }
    done < <(awk -v q="'" '/^local -a _zache_cmds=\(/ { on = 1; next } on && /^\)/ { exit }
            on { s = $0; sub(/^ */, "", s); gsub(q "\"" q "\"" q, q, s)
                s = substr(s, 2, length(s) - 2); i = index(s, ":")
                print substr(s, 1, i - 1) "\t" substr(s, i + 1) }' "$ZACHE_ROOT/_zache")
    same "_zache's commands" "$list" "$(awk '/^local -a _zache_cmds=\(/ { on = 1; next } on && /^\)/ { exit }
            on { sub(/^ *'"'"'/, ""); sub(/:.*/, ""); print }' "$ZACHE_ROOT/_zache")" || ok=0
    same "_zache's arms" "$list" "$(arms "$ZACHE_ROOT/_zache" '(args)' 'case $_zache_cmd in')" || ok=0
    same synopsis "$list" "$(synopsis | sed -n 's/^zache \([a-z][a-z]*\) .*/\1/p; s/^zache \([a-z][a-z]*\)$/\1/p')" || ok=0
    (( ok )) || false
    run usage_run '. $ZACHE_ROOT/zache.plugin.zsh' '' '' 'nope'
    assert_output "3|1|zache: no command: the commands: $(paste -sd ',' - <<<"$list" | sed 's/,/, /g'); 'zache help' tells more|
3|1|zache: nope: no such command; the commands: $(paste -sd ',' - <<<"$list" | sed 's/,/, /g')|"
}

@test "the reference's synopsis, each command's help and its parser name the same options, in both directions; Tab knows each of them" {
    local cmd list taken ok=1 opts='(^|[^-A-Za-z0-9_])--?[a-z][-a-z]*'
    list=$(commands)
    taken=$(zsh_run '. $ZACHE_ROOT/tests/lib/cli_options.zsh $ZACHE_ROOT')
    [[ -n $taken ]] || { echo "no option from the parsers"; false; }
    # What follows ` -- ` is the producer's.
    for cmd in $list; do
        local parser ref help
        parser=$(awk -F '\t' -v c="$cmd" '$1 == c || index($1, c " ") == 1 { print $2 }' <<<"$taken" |
            grep -vxE -- '-h|--help' || true)
        ref=$(synopsis | grep -E "^zache $cmd( |\$)|^zache --version\$" |
            { if [[ $cmd == help ]]; then cat; else grep -v -- '--version$'; fi } |
            sed 's/ -- .*//' | grep -oE -- "$opts" | sed -E 's/^[^-]//' | grep -vxE -- '-h|--help' || true)
        help=$(zsh_run ". \$ZACHE_ROOT/zache.plugin.zsh; zache help $cmd" |
            sed 's/ -- .*//' | grep -oE -- "$opts" | sed -E 's/^[^-]//' | grep -vxE -- '-h|--help' || true)
        same "synopsis of $cmd" "$parser" "$ref" || ok=0
        same "help of $cmd" "$parser" "$help" || ok=0
    done
    # Of any command: which of them offers it is e2e/complete.bats's.
    local o
    while IFS= read -r o; do
        grep -qE -- "(^|[^-A-Za-z0-9_])$o([^-A-Za-z0-9_]|\$)" "$ZACHE_ROOT/_zache" || { echo "_zache lacks $o"; ok=0; }
    done < <(cut -f2 <<<"$taken" | sort -u)
    (( ok )) || false
}

@test "the completion's short names and the overview's are the lib's" {
    local lib comp names
    lib=$(grep -E '^_zache_short=' "$ZACHE_ROOT/lib/zache-command.zsh" | sed 's/.*=//')
    comp=$(grep -E '^ *local -A _zache_short=' "$ZACHE_ROOT/_zache" | sed 's/.*=//')
    [[ -n $lib ]] || { echo "no _zache_short table in the lib"; false; }
    assert_equal "$comp" "$lib"
    names=$(tr -d '()' <<<"$lib" | awk '{ for (i = 1; i <= NF; i += 2) printf "%s%s", (i > 1 ? ", " : ""), $i }')
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh; zache help'
    assert_line "Short names: $names."
}

@test "the guide's transcript is what zache prints" {
    # Every line of the transcript must match, `~` standing for HOME.
    local block
    block=$(awk '$0 == "```console" { i = 1; next } i && $0 == "```" { exit } i' "$ZACHE_ROOT/docs/guide.md")
    [[ -n $block ]] || { echo "no console block in the guide"; false; }
    run zsh_run 'mkdir -p $HOME/bin
        mk() { print -r -- "#!/bin/sh
echo \"typeset -g TOOL_VERSION=$1\"" > $HOME/bin/t.new && chmod +x $HOME/bin/t.new && mv $HOME/bin/t.new $HOME/bin/tool; }
        mk 1.0; path=($HOME/bin $path)
        . $ZACHE_ROOT/zache.plugin.zsh
        while IFS= read -r line; do
            case $line in
                ("\$ "*) print -r -- "$line"; eval "${line#\$ }" 2>&1 ;;
                ("# ... the tool is upgraded") print -r -- "$line"; mk 2.0 ;;
            esac
        done <<<"$BLOCK"' BLOCK="$block"
    assert_success
    assert_output "${block//\/home\/me/$BATS_TEST_TMPDIR/home}"
}

@test "explain's help says that a refused variable is the start's to tell, and that status repeats the line" {
    # As one line, whatever its wrapping.
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        h=$(zache explain --help) || exit; print -r -- ${(j: :)${=h}}' 2>&1
    assert_success
    assert_output --partial "It cannot see whether a start refused a variable a call sets: the start prints a line about it, and status repeats it."
}

@test "the reference lists every line zache prints, by its first words, and each style's off line" {
    # A line's first two or three words with no value among them. One with none
    # passes on words set elsewhere, most read here where they are set; a new one
    # that fails the count is to be looked at, then counted.
    run awk -v q="'" '
        function words(t,   w, n) {
            gsub(/\$\{_zache_told:-/, "", t); sub(/^zache: /, "", t)
            gsub(/\\\$/, "$", t)
            while (t != "") {
                sub(/^[:; ]+/, "", t)
                if (match(t, /^\$(\{[^}]*\}+|[A-Za-z0-9_]+)(\[[^]]*\]+)?/)) { t = substr(t, RLENGTH + 1); continue }
                n = match(t, /\$[A-Za-z0-9_{]/) ? RSTART - 1 : length(t)
                if (split(substr(t, 1, n), w, " ") > 1 && w[2] != "off:" && w[2] != "-v")
                    { n = w[1] " " w[2] (w[3] == "" ? "" : " " w[3]); sub(/[,;:]$/, "", n); return n }
                t = substr(t, n + 1)
            }
            return ""
        }
        /^ *#/ { next }
        match($0, "(print -ru2 -- |_zache_tell |_zache_go_off |_zache_cause=)[\"" q "]") ||
        (FILENAME ~ /functions/ && match($0, "_zache_why=[\"" q "]")) {
            t = substr($0, RSTART + RLENGTH); sub("[\"" q "][^\"" q "]*$", "", t)
            said = words(t)
            if (said == "") passed++
            # Bad usage, whose lines state their rule.
            else if (said !~ /^bundle: (takes|unknown)/) print said
        }
        END { print "passed on: " passed }
    ' "$ZACHE_ROOT"/lib/*.zsh "$ZACHE_ROOT"/functions/*
    assert_success
    local said=$output page head
    assert [ "$(printf '%s\n' "$said" | wc -l)" -gt 45 ]
    page=$(awk '/^## Messages/ { on = 1; next } on && /^## / { exit } on' "$ZACHE_ROOT/docs/reference.md")
    run awk 'NR == FNR { page = page $0 "\n"; next } /^passed on/ { print; next } !index(page, $0) { print "not in the reference: " $0 }' \
        <(printf '%s\n' "$page") <(printf '%s\n' "$said")
    assert_output "passed on: 17"
    while IFS= read -r head; do
        assert [ "${page#*"\`the $head style"}" != "$page" ]
    done < <(sed -n "s/.*zstyle -a ':zache:' \([a-z-]*\) .*/\1/p" "$ZACHE_ROOT"/lib/*.zsh)
}
