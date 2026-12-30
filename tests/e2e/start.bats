#!/usr/bin/env bats
#
# Whole starts in a scratch HOME: the second runs no producer and ends in the
# same state. The tools are stand-ins; the completion's is named zrg, as many hosts
# have one of a real tool's.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    scratch_home "$h"
    mkdir -p "$h/bin"
    cat > "$h/bin/direnv" <<'SH'
#!/bin/sh
echo "direnv $*" >> "$HOME/log"
printf '%s\n' '_direnv_hook() { print -r -- hook-ran; }'
SH
    cat > "$h/bin/fzf" <<'SH'
#!/bin/sh
echo "fzf $*" >> "$HOME/log"
case $1 in
    --version) echo '0.55.0 (brew)' ;;
    --zsh) echo 'typeset -g _fzf_loaded=1' ;;
esac
SH
    cat > "$h/bin/zrg" <<'SH'
#!/bin/sh
echo "zrg $*" >> "$HOME/log"
printf '%s\n' '#compdef zrg' "_arguments '--alpha[first]' '--beta[second]'"
SH
    chmod +x "$h/bin/direnv" "$h/bin/fzf" "$h/bin/zrg"
    # The README's quick start and the guide's two calls, read from them.
    {
        # The checkout is not the test's to write.
        printf '%s\n' 'path=($HOME/bin $path)' "zstyle ':zache:' auto-compile no"
        readme_block 'block: quick start' |
            sed -e 's|~/.local/share/zache/|$ZACHE_ROOT/|' -e 's/-- kubectl completion zsh/-- zrg --generate complete-zsh/' \
                -e '/^autoload -Uz compinit/d'
        printf '%s\n' 'zache run --source -- fzf --zsh && source "$REPLY"'
        readme_block 'block: fzf' docs/guide.md
        readme_block 'block: call' docs/guide.md
        # -i: compinit would ask about a system directory the test does not
        # own.
        printf '%s\n' 'autoload -Uz compinit && compinit -i -d $ZACHE_COMPDUMP' \
            "PS1='PROMPT> '"
    } > "$h/.zshrc"
}

# interactive SCRIPT [NAME=VALUE...]: runs SCRIPT after the config.
interactive() {
    local script=$1
    shift
    env -i HOME="$h" ZDOTDIR="$h" PATH=/usr/bin:/bin TERM=dumb "$@" \
        ZACHE_ROOT="$ZACHE_ROOT" "$ZSH_TEST_BIN" -i -c "$script" </dev/null 2>&1
}

start() {
    interactive '
        print -r -- "fzf: $_fzf_version ${(kv)_fzf_can} loaded=$_fzf_loaded"
        print -r -- "call: $FZF_VERSION"
        print -r -- "hook: $(_direnv_hook) zrg: $_comps[zrg]"
        print -r -- "fpath[1]: ${${fpath[1]:#$ZACHE_COMPLETION_DIR}:-ZACHE_COMPLETION_DIR}"'
}

runs() {
    zsh_run "$runs_fn
runs"
}

@test "a second start runs no producer and ends in the state of the first" {
    run start
    assert_success
    local first=$output
    assert_output "fzf: 0.55.0 zsh-flag 1 loaded=1
call: 0.55.0 (brew)
hook: hook-ran zrg: _zrg
fpath[1]: ZACHE_COMPLETION_DIR"
    # direnv hook, fzf --zsh, the two blocks' fzf --version, zrg.
    run runs
    assert_output 'runs 5'
    run start
    assert_equal "$output" "$first"
    run runs
    assert_output 'runs 5'
}

@test "the guide's list of a start's state: the same twice, and a dropped line shows" {
    local list=$BATS_TEST_TMPDIR/state.zsh
    readme_block 'block: state' docs/guide.md > "$list"
    interactive : >/dev/null
    interactive "source $list" > "$BATS_TEST_TMPDIR/before"
    interactive "source $list" > "$BATS_TEST_TMPDIR/again"
    run diff "$BATS_TEST_TMPDIR/before" "$BATS_TEST_TMPDIR/again"
    assert_success
    run grep -cxE 'function _direnv_hook|completion zrg|variable _fzf_loaded' "$BATS_TEST_TMPDIR/before"
    assert_output 3
    sed -i.bak '/direnv/d' "$h/.zshrc"
    interactive "source $list" > "$BATS_TEST_TMPDIR/after"
    run diff "$BATS_TEST_TMPDIR/before" "$BATS_TEST_TMPDIR/after"
    assert_line '< function _direnv_hook'
}

# Types `zrg --` and a Tab through zsh/zpty and prints what follows; each wait
# ends after 20 seconds.
zrg_tab() {
    cat > "$BATS_TEST_TMPDIR/tab.zsh" <<'ZSH'
zmodload zsh/zpty zsh/datetime zsh/zselect
zpty z env -i HOME=$HOME ZDOTDIR=$HOME PATH=/usr/bin:/bin TERM=xterm \
    ZACHE_ROOT=$ZACHE_ROOT $ZSH_TEST_BIN -i
out=
wait_for() {
    local chunk
    local -F end=$(( EPOCHREALTIME + 20 ))
    while (( EPOCHREALTIME < end )); do
        if zpty -rt z chunk 2>/dev/null; then
            out+=$chunk
            [[ $out == *$1* ]] && return 0
        else
            zselect -t 5
        fi
    done
    print -r -- "timeout waiting for $1: $out"
    return 1
}
wait_for "PROMPT> " || exit 1
out=
zpty -w -n z "zrg --"
zpty -w -n z $'\t'
wait_for "second" || exit 1
print -r -- ${(M)${(f)out//$'\r'}:#*--(alpha|beta)*}
zpty -w z $'\C-c'
zpty -w z exit
zpty -d z
ZSH
    env -i HOME="$h" PATH=/usr/bin:/bin ZACHE_ROOT="$ZACHE_ROOT" \
        ZSH_TEST_BIN="$ZSH_TEST_BIN" "$ZSH_TEST_BIN" -f "$BATS_TEST_TMPDIR/tab.zsh" </dev/null
}

@test "a real Tab completes from the completion zache made, on the first start and the next" {
    local i
    for i in 1 2; do
        run zrg_tab
        assert_success
        assert_output --partial -- '--alpha'
        assert_output --partial -- '--beta'
    done
    run grep -c '^zrg' "$h/log"
    assert_output 1
}
