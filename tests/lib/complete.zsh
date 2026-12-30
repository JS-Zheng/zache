# complete.zsh RC LINE...: prints `=== LINE` and the matches a Tab offers
# there, for each LINE in a fresh interactive zsh in a zpty.
#
# compadd is wrapped to log what it adds. Tab completes and then leaves an
# end marker, so the log is never read after a guessed wait. 2 when a shell
# never gets ready or a completion never ends.
zmodload zsh/zpty zsh/zselect || exit 2
local rc=$1 line x out
integer i
shift
for line; do
    : > $HOME/hits
    zpty z "env -i HOME=${(q)HOME} PATH=${(q)PATH} ZACHE_ROOT=${(q)ZACHE_ROOT} TERM=xterm ${(q)ZSH_BIN} -f -i"
    zpty -w z "source ${(q)rc}"
    zpty -w z 'compadd() {
        if [[ ${@[1,(i)(-|--)]} == *-(O|A|D)\ * ]]; then builtin compadd "$@"; return; fi
        local -a hits; builtin compadd -A hits "$@"
        (( $#hits )) && print -rl -- $hits >> $HOME/hits
        builtin compadd "$@"
    }'
    zpty -w z 'tab-ended() { zle expand-or-complete; : >> $HOME/ended }
        zle -N tab-ended; bindkey "^I" tab-ended'
    zpty -w z "zstyle ':completion:*' list-prompt ''; LISTMAX=100000; PS1='READY> '; print SYNC"
    out=
    for (( i = 0; i < 3000; i++ )); do
        [[ $out == *SYNC*READY* ]] && break
        zpty -rt z x && out+=$x || zselect -t 1
    done
    if [[ $out != *SYNC*READY* ]]; then
        print -ru2 -- "complete.zsh: the shell never got ready: ${(q+)line}"
        exit 2
    fi
    command rm -f -- $HOME/ended
    zpty -w -n z "$line"$'\t'
    for (( i = 0; i < 3000; i++ )); do
        [[ -e $HOME/ended ]] && break
        zselect -t 1
    done
    if [[ ! -e $HOME/ended ]]; then
        print -ru2 -- "complete.zsh: the completion never ended: ${(q+)line}"
        exit 2
    fi
    print -r -- "=== ${(q+)line}"
    sort -u $HOME/hits
    zpty -d z
done
