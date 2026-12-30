#!/usr/bin/env bats
#
# Longer ways to write a config, each a mix of commands: it ends as the same
# config with no zache in it, at the start that runs the tools, at the next,
# which runs none, and off, and again after each change. The tools are stand-ins.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    scratch_home "$h"
    mkdir -p "$h/bin" "$h/plain" "$h/zache"
    how=(-i -c :)
}

# config KIND: standard input is that config, its end told in $HOME/state.
config() {
    {
        printf '%s\n' "PS1='% '" 'path=($HOME/bin $path)'
        [[ $1 == plain ]] ||
            printf '%s\n' "zstyle ':zache:' auto-compile no" 'source $ZACHE_ROOT/zache.plugin.zsh'
        cat
    } > "$h/$1/.zshrc"
}

# start KIND [NAME=VALUE...]: one start of that config; prints its state.
start() {
    local kind=$1
    shift
    rm -f "$h/state"
    env -i HOME="$h" ZDOTDIR="$h/$kind" PATH=/usr/bin:/bin TERM=dumb \
        ZACHE_ROOT="$ZACHE_ROOT" ZSH_TEST_BIN="$ZSH_TEST_BIN" "$@" "$ZSH_TEST_BIN" "${how[@]}" \
        </dev/null >"$h/out" 2>&1 || :
    cat "$h/state"
}

# same WHAT RUNS: the zache config ends as the plain one does; the tools run
# RUNS times at the first start (`-`: however often), and at the next not once.
same() {
    local plain
    # Later than the tick a file system's clock may have.
    sleep 0.05
    plain=$(start plain)
    [[ -n $plain ]] || fail "$1: the plain config told no state: $(cat "$h/out")"
    : > "$h/log"
    assert_equal "$1: $(start zache)" "$1: $plain"
    [[ $2 == - ]] || assert_equal "$1: runs $(grep -c . "$h/log")" "$1: runs $2"
    : > "$h/log"
    assert_equal "$1, the next start: $(start zache)" "$1, the next start: $plain"
    [[ $2 == - ]] ||
        assert_equal "$1, the next start: runs $(grep -c . "$h/log")" "$1, the next start: runs 0"
    assert_equal "$1, off: $(start zache ZACHE_DISABLE=1)" "$1, off: $plain"
}

# tool VERSION: a tool that tells it.
tool() { bin_tool tool 'echo "tool $*" >> "$HOME/log"' "echo 'tool $1 (build 7)'"; }

@test "a probe that finds its tool by which, fills a table and is then removed: as with no zache, whatever happens to the tool" {
    local kind find call
    for kind in plain zache; do
        if [[ $kind == plain ]]; then
            find='p=${commands[tool]-}; [[ -n $p ]] || return'
            call=_probe
        else
            find='zache which -v p tool || return'
            call='zache call -v can --cmd tool tool:can -- _probe'
        fi
        config $kind <<ZSH
_probe() {
    local p out name first REPLY
    local -a table=(color 2.0  icons 3.1  'odd name' 3.1)
    typeset -gA can=()
    $find
    out=\$(ARGV0=tool "\$p" --version </dev/null) || return
    _number() { local -a n=(\${(s:.:)1} 0); REPLY=\$(( n[1] * 1000 + n[2] )) }
    _number "\${\${out#tool }%% *}"
    local -i have=\$REPLY
    for name first in "\${table[@]}"; do
        _number \$first
        (( have < REPLY )) || can[\$name]=1
    done
    unfunction _number
}
$call
print -r -- "\$? \${(kvqq@o)can} \${+functions[_probe]}\${+functions[_number]}" > \$HOME/state
unfunction _probe
ZSH
    done
    tool 2.4
    same 'the tool there' 1
    run cat "$h/state"
    assert_output "0 '1' 'color' 10"
    tool 3.1
    same 'the tool upgraded' 1
    run cat "$h/state"
    assert_output "0 '1' '1' '1' 'color' 'icons' 'odd name' 10"
    tool 1.9
    same 'an older one put back' 1
    bin_tool tool 'exit 4'
    same 'the tool broken' -
    rm "$h/bin/tool"
    same 'the tool removed' 0
    tool 2.4
    same 'the tool installed again' 1
}

@test "inputs held in an array, directories among them: a plugin added, given a command or removed runs the tool again, once" {
    # What the tool prints depends on the commands of its plugins.
    bin_tool tool 'echo "tool $*" >> "$HOME/log"' \
        'printf "typeset -ga cmds=(root=$ROOT"' \
        'for f in "$HOME"/root/plugins/*/bin/*; do [ ! -e "$f" ] || printf " %s" "${f##*/}"; done' \
        'echo ")"'
    mkdir -p "$h/root/plugins"
    config plain <<'ZSH'
eval "$(tool init zsh)"
print -r -- "$? $cmds" > $HOME/state
ZSH
    config zache <<'ZSH'
inputs=(--var ROOT --file $HOME/root/plugins)
for p in $HOME/root/plugins/*(N/); do inputs+=(--file $p/bin); done
zache run $inputs tool:init -- tool init zsh && eval "$REPLY"
print -r -- "$? $cmds" > $HOME/state
ZSH
    same 'no plugin' 1
    mkdir -p "$h/root/plugins/one/bin"
    touch "$h/root/plugins/one/bin/go"
    same 'a plugin added' 1
    touch "$h/root/plugins/one/bin/stop"
    same 'the plugin given a command' 1
    run cat "$h/state"
    assert_output '0 root= go stop'
    mkdir -p "$h/root/plugins/two words/bin"
    touch "$h/root/plugins/two words/bin/more"
    same 'a second one, its name with a space' 1
    rm -r "$h/root/plugins/one"
    same 'the first removed' 1
}

@test "run --source with the plain line as its else: as with no zache when the tool fails, is mended, or the store cannot be used" {
    config plain <<'ZSH'
source <(tool init zsh)
print -r -- "${V-unset} ${+functions[f]} $(f 2>/dev/null)" > $HOME/state
ZSH
    config zache <<'ZSH'
if zache run --source tool:init -- tool init zsh; then
    source "$REPLY"
else
    source <(tool init zsh)
fi
print -r -- "${V-unset} ${+functions[f]} $(f 2>/dev/null)" > $HOME/state
ZSH
    local text='echo "V=$W; f() { print -r -- in f \$V }"'
    bin_tool tool 'echo "tool $*" >> "$HOME/log"' W=1 "$text"
    same 'the tool works' 1
    bin_tool tool 'echo "tool $*" >> "$HOME/log"' 'echo V=half' 'exit 3'
    same 'the tool fails midway' -
    bin_tool tool 'echo "tool $*" >> "$HOME/log"' W=2 "$text"
    same 'the tool mended' 1
    run cat "$h/state"
    assert_output '2 1 in f 2'
    mv "$h/.cache/zache" "$h/kept"
    ln -s "$h/nowhere" "$h/.cache/zache"
    same 'the store is a link to nothing' -
    rm "$h/.cache/zache"
    mv "$h/kept" "$h/.cache/zache"
    : > "$h/log"
    run start zache
    assert_output '2 1 in f 2'
    run cat "$h/log"
    assert_output ''
}

@test "a script read from the files a tool came with, by cat: an edit, a file gone or another tool runs it again, once" {
    bin_tool cat 'echo "cat $*" >> "$HOME/log"' "exec $(type -P cat) \"\$@\""
    tool 1.0
    mkdir -p "$h/share"
    echo 'keys=1' > "$h/share/keys.zsh"
    echo 'comp=1' > "$h/share/comp.zsh"
    config plain <<'ZSH'
for f in $HOME/share/{keys,comp}.zsh(N); do source $f; done
print -r -- "${keys-unset} ${comp-unset}" > $HOME/state
ZSH
    config zache <<'ZSH'
() {
    local f
    local -a scripts=($HOME/share/{keys,comp}.zsh(N)) inputs=(--cmd tool)
    for f in $scripts; do inputs+=(--file $f); done
    zache run --source $inputs tool:scripts -- cat -- $scripts && source "$REPLY"
}
print -r -- "${keys-unset} ${comp-unset}" > $HOME/state
ZSH
    same 'both files' 1
    # The same size: only the times and the file tell.
    echo 'keys=2' > "$h/share/keys.zsh"
    same 'one edited' 1
    run cat "$h/state"
    assert_output '2 1'
    rm "$h/share/comp.zsh"
    same 'one gone' 1
    tool 2.0
    same 'the tool upgraded' 1
}

# In a zpty, as `zle -F` works at a terminal only; 20 seconds at most.
in_terminal='zmodload zsh/zpty zsh/zselect
zpty z env -i HOME=$HOME ZDOTDIR=$ZDOTDIR PATH=/usr/bin:/bin TERM=dumb ZACHE_ROOT=$ZACHE_ROOT ZACHE_DISABLE=$ZACHE_DISABLE $ZSH_TEST_BIN -i
for (( i = 0; i < 2000; i++ )); do
    zpty -rt z x 2>/dev/null && print -rn -- $x
    [[ ! -e $HOME/state.done ]] || break
    zselect -t 1
done
zpty -d z'

@test "loaded after the first prompt, by a precmd hook or by zle -F, or with no input and its output dropped: as with no zache" {
    local kind when lines
    local load='load_tools >/dev/null </dev/null; told'
    bin_tool tool 'echo "tool $*" >> "$HOME/log"' \
        '[ "$1" = init ] || { echo "tool $*"; exit; }' \
        'echo "typeset -g V=1; f() { print -r -- in f; }; autoload -Uz add-zsh-hook; add-zsh-hook chpwd f"'
    for when in quiet precmd zle; do
        rm -rf "$h/.cache/zache"
        for kind in plain zache; do
            if [[ $kind == plain ]]; then
                lines='eval "$(tool init zsh)"; _probe'
            else
                lines='zache run -- tool init zsh && eval "$REPLY"; zache call -v can --cmd tool -- _probe'
            fi
            config $kind <<ZSH
_probe() { typeset -gA can=(a "\$(tool --version)") }
load_tools() { $lines; unfunction _probe }
told() {
    print -r -- "\$V \${+functions[f]} \${(qqkv)can} \$chpwd_functions \${+functions[_probe]}" > \$HOME/state
    : > \$HOME/state.done
}
case $when in
    (quiet) $load ;;
    (precmd)
        once() { precmd_functions=(\${precmd_functions:#once}); $load }
        precmd_functions+=(once)
        ;;
    (zle)
        exec {late}< <(echo now)
        once() { zle -F \$1; exec {1}<&-; $load }
        zle -F \$late once
        ;;
esac
ZSH
        done
        if [[ $when == zle ]]; then
            how=(-f -c "rm -f \$HOME/state.done; $in_terminal")
        else
            how=(-i)
        fi
        same "$when" 2
        run cat "$h/state"
        assert_output "1 1 'a tool --version' f 0"
    done
}
