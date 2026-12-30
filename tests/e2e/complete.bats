#!/usr/bin/env bats
#
# Tab after a partial `zache` line, in an interactive zsh in a pty
# (tests/lib/complete.zsh).

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    scratch_home "$h"
    bin_tool zt 'printf "#compdef zt\n"'
    bin_tool zp 'echo x=1'
    cat > "$h/rc" <<'ZSH'
path=($HOME/bin $path)
zstyle ':zache:' auto-compile no # The checkout is not the test's to write.
. $ZACHE_ROOT/zache.plugin.zsh
autoload -Uz compinit
compinit -u -d $HOME/zcompdump
mkf() { x=1 }
ZSH
}

# The matches Tab offers after each LINE.
tab() {
    env -i HOME="$h" PATH="$h/bin:/usr/bin:/bin" ZACHE_ROOT="$ZACHE_ROOT" \
        ZSH_BIN="$ZSH_TEST_BIN" "$ZSH_TEST_BIN" -f "$ZACHE_ROOT/tests/lib/complete.zsh" "$h/rc" "$@"
}

@test "tab offers the commands and the top-level flags" {
    run tab 'zache ' 'zache -'
    assert_output "=== 'zache '
brew
bundle
call
clean
compile
completion
explain
help
init
run
status
which
=== 'zache -'
--help
--version
-h"
}

@test "tab offers this store's keys to explain and clean, short names too, a key's : kept, and the subcommands first" {
    zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        zache run kr -- zp; zache run tool:init -- zp; mkf() { x=1 }; zache call -v x kc -- mkf; zache completion _zt -- zt' \
        PATH="$h/bin:/usr/bin:/bin"
    run tab 'zache explain ' 'zache explain run ' 'zache ex c ' 'zache clean comp ' 'zache clean '
    assert_output "=== 'zache explain '
call
completion
run
=== 'zache explain run '
kr
tool:init
=== 'zache ex c '
kc
=== 'zache clean comp '
_zt
=== 'zache clean '
call
completion
run"
}

@test "tab offers explain its key form only: help and completion's --at as the subcommand's one word, --at's path, nothing after a key" {
    run tab 'zache explain call -' 'zache explain run --' 'zache explain run k -' 'zache ex comp -'
    assert_output "=== 'zache explain call -'
--help
-h
=== 'zache explain run --'
--help
=== 'zache explain run k -'
=== 'zache ex comp -'
--at
--help
-h"
}

@test "tab offers each command the options its parser takes, and only those" {
    local taken got expected p
    local -a lines=()
    # -v is offered once -o is on completion's line, so that place is read
    # twice.
    taken=$(zsh_run '. $ZACHE_ROOT/tests/lib/cli_options.zsh $ZACHE_ROOT')
    [[ -n $taken ]] || { echo "no option from the parsers"; false; }
    while IFS= read -r p; do
        lines+=("zache $p -")
    done < <(cut -f1 <<<"$taken" | LC_ALL=C sort -u)
    lines+=('zache completion -o x -')
    run tab "${lines[@]}"
    assert_success
    # Option words only: `--` ends the options and `-` is which's operand.
    got=$(awk '/^=== / { p = substr($0, 6, length($0) - 6); sub(/^zache /, "", p)
            sub(/ -o x -$/, "", p); sub(/ -$/, "", p); next }
        /^--?[a-z]/ { print p "\t" $0 }' <<<"$output" | LC_ALL=C sort -u)
    expected=$(LC_ALL=C sort -u <<<"$taken")
    assert_equal "$got" "$expected"
}

@test "tab offers a hashed name only where a record is named, to explain and clean, never as a call's key" {
    local runh callh
    run zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        zache run kr -- zp; zache run -- zp A; mkf() { x=1 }; zache call -v x kc -- mkf; zache call -v x -- mkf A
        zache status' PATH="$h/bin:/usr/bin:/bin"
    assert_success
    runh=$(awk '/^  \+[^ ]+  -- zp / { print $1; exit }' <<<"$output")
    callh=$(awk '/^  \+[^ ]+  -- mkf / { print $1; exit }' <<<"$output")
    assert [ -n "$runh" ]
    assert [ -n "$callh" ]
    run tab 'zache run ' 'zache c -v x ' 'zache explain run ' 'zache clean call '
    assert_output "=== 'zache run '
--
kr
=== 'zache c -v x '
--
kc
=== 'zache explain run '
$runh
kr
=== 'zache clean call '
$callh
kc"
}

@test "tab offers clean's help and -- right after the subcommand, nothing after its help" {
    zsh_run '. $ZACHE_ROOT/zache.plugin.zsh; zache run kr -- zp' PATH="$h/bin:/usr/bin:/bin"
    run tab 'zache clean run -' 'zache clean run --help ' 'zache clean r -h ' 'zache clean run -- '
    assert_output "=== 'zache clean run -'
--
--all
--help
-h
=== 'zache clean run --help '
=== 'zache clean r -h '
=== 'zache clean run -- '
kr"
}

@test "tab offers completion's -v once -o is given, and not before" {
    run tab 'zache completion -' 'zache completion -o x -'
    assert_success
    local plain with_o
    plain=$(awk '/^=== / { on = ($0 == "=== '\''zache completion -'\''"); next } on' <<<"$output")
    with_o=$(awk '/^=== / { on = ($0 == "=== '\''zache completion -o x -'\''"); next } on' <<<"$output")
    assert [ -n "$plain" ]
    assert_equal "$(grep -cx -- -v <<<"$plain") $(grep -cx -- -v <<<"$with_o")" '0 1'
}

@test "tab offers a completion's failures to explain and clean, and clean an --at failure's place" {
    # _describe takes `\` as an escape and `:` as the description's start.
    mkdir "$h/z\\f"
    zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        zache completion _zt -- zt; zache completion --keep-failure _bad -- false; zache completion --keep-failure --at $HOME/z\\f/_ab -- false; :' \
        PATH="$h/bin:/usr/bin:/bin" 2>/dev/null
    run tab 'zache explain completion ' 'zache clean completion '
    assert_output "=== 'zache explain completion '
_bad
_zt
=== 'zache clean completion '
$(cd "$h" && pwd -P)/z\\\\f/_ab
_bad
_zt"
}

@test "tab offers explain's --at the store's own --at places, and files" {
    mkdir "$h/at"
    zsh_run '. $ZACHE_ROOT/zache.plugin.zsh
        zache completion _zt -- zt; zache completion --at $HOME/at/_za -- zt; :' \
        PATH="$h/bin:/usr/bin:/bin" 2>/dev/null
    local at
    at=$(cd "$h" && pwd -P)/at
    run tab 'zache explain completion --at '
    assert_line --index 1 "$at/_za"
    refute_line _zt
    run tab "zache explain completion --at $h/at/"
    assert_line _za
}

@test "after --, tab completes the producer as a file on PATH, not a builtin, and a call's function; --cmd and which's name too" {
    # In braces: else _arguments passes its own options first.
    local line
    for line in 'zache run k -- z' 'zache run --cmd z' 'zache which z'; do
        run tab "$line"
        assert_line zp
        refute_line zmodload
    done
    run tab 'zache call -v x -- mk'
    assert_line --index 1 mkf
}

@test "tab offers -- where the key or the _name may be left out, beside the options and the keys" {
    run tab 'zache run -' 'zache call -v x ' 'zache completion --at /tmp/_q -' 'zache completion -'
    assert_line --index 1 -- --
    assert_line --index 2 -- --cmd
    local line block
    for line in 'zache run -' 'zache call -v x ' 'zache completion --at /tmp/_q -' 'zache completion -'; do
        block=$(awk -v hd="=== '$line'" '$0 == hd { on = 1; next } /^===/ { on = 0 } on' <<<"$output")
        grep -qx -- -- <<<"$block" || fail "tab offers no -- after $line"
    done
}

@test "tab says the off line when loading the tools' helpers meets zache updated on disk" {
    # _message is wrapped to log what it shows. zache-records is of another build,
    # as after an update.
    local z=$h/z
    mkdir -p "$z"
    copy_zache "$z" zache.plugin.zsh _zache lib functions
    {
        printf '%s\n' "$other_build_fn"
        cat <<'ZSH'
path=($HOME/bin $path)
. $HOME/z/zache.plugin.zsh
autoload -Uz compinit
compinit -u -d $HOME/zcompdump
autoload +X _message
functions[_zache_test_message]=$functions[_message]
_message() { print -r -- "message: ${@[-1]}" >> $HOME/hits; _zache_test_message "$@" }
other_build $HOME/z/functions/zache-records
ZSH
    } > "$h/rc"
    run tab 'zache clean completion '
    assert_output --regexp "^=== 'zache clean completion '
message: $stale_line_re\$"
}

@test "tab offers neither of two options the call refuses together, either way round: _zache's exclusions, a copy of the call's rules" {
    # Each pair runs on both: the call is 3, and Tab offers not the other.
    local -a pairs=('run -o --path' 'run -o --source' 'run -o --force'
        'run -o --keep-failure' 'completion -o --at' 'completion -o --force'
        'completion -o --keep-failure' 'call -o --force')
    local p cmd a b x y block pr vx vy
    local -a script=() tabs=()
    for p in "${pairs[@]}"; do
        read -r cmd a b <<<"$p"
        for x in "$a $b" "$b $a"; do
            read -r x y <<<"$x"
            case $cmd in (run) pr=zp ;; (completion) pr=zt ;; (*) pr="-v x -- mkf" ;; esac
            vx= vy=
            case $x in (-o) vx="$h/o " ;; (--at) vx="$h/_a " ;; esac
            case $y in (-o) vy="$h/o " ;; (--at) vy="$h/_a " ;; esac
            [[ $pr == -v* ]] || pr="-- $pr"
            script+=("zache $cmd $x $vx$y $vy$pr 2>/dev/null; print -r -- \$?")
            tabs+=("zache $cmd $x $vx-")
        done
    done
    run zsh_run ". \$ZACHE_ROOT/zache.plugin.zsh; mkf() { x=1 }
        $(printf '%s\n' "${script[@]}")" PATH="$h/bin:/usr/bin:/bin"
    assert_equal "$output" "$(printf '3\n%.0s' "${script[@]}")"
    run tab "${tabs[@]}"
    for p in "${pairs[@]}"; do
        read -r cmd a b <<<"$p"
        for x in "$a $b" "$b $a"; do
            read -r x y <<<"$x"
            block=$(awk -v hd="=== 'zache $cmd $x " 'index($0, hd) == 1 { on = 1; next } /^===/ { on = 0 } on' <<<"$output")
            [[ -n $block ]] || fail "tab offers nothing after zache $cmd $x"
            ! grep -qx -- "$y" <<<"$block" || fail "tab offers $y after zache $cmd $x"
        done
    done
}

@test "tab offers a bundle file by its absolute path only, as a bundle is named" {
    touch "$h/x1.zache" "$h/x2.zache"
    run tab "zache bundle $h/x" "zache bundle --manual $h/x" 'zache bundle x'
    assert_output "=== 'zache bundle $h/x'
x1.zache
x2.zache
=== 'zache bundle --manual $h/x'
x1.zache
x2.zache
=== 'zache bundle x'"
}

@test "tab offers the bundles' names after update, each word, and no file" {
    mkdir -p "$h/.config/zache/bundles"
    # The last two are names no call takes.
    touch "$h/.config/zache/bundles/"{one,two,Upper,update}.zache
    run tab 'zache bundle update ' 'zache bundle update one '
    assert_output "=== 'zache bundle update '
one
two
=== 'zache bundle update one '
one
two"
}
