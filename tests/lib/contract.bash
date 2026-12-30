# Shared by tests/contract: one tool, one config line for each way of using
# zache, and a start of it. It names nothing inside zache, so the tests hold
# for any zache that keeps the documents.

# Ways that keep what the tool printed. `bundle` is an auto one.
kept_forms='run implicit path source call completion at bundle'
# Ways that write a file and keep nothing.
file_forms='run-o completion-o call-o'

# contract_setup: a new HOME, as no two forms may share a completion's name;
# a test calls it again before each form.
contract_setup() {
    h=$BATS_TEST_TMPDIR/home
    rm -rf "$h"
    scratch_home "$h"
    mkdir -p "$h/bin" "$h/bin2" "$h/at"
    # The declared inputs besides the tool: a file, a variable, a command.
    in_env=(X=x1)
    echo i1 > "$h/in"
    contract_tool v1
    printf '%s\n' 'completion --file ~/in --var X --cmd u _t -- t comp' > "$h/b.zache"
    chmod 600 "$h/b.zache"
    # `got`: what the lines after this one see. Forks nothing.
    cat > "$h/rc" <<'ZSH'
arg=()
[[ ! -e $HOME/arg ]] || arg=(more)
in=(--file $HOME/in --var X --cmd u)
f() { local o; o=$(t init $arg) && eval "$o" }
[[ ! -e $HOME/f2 ]] || f() { local o; o=$(t init $arg) && eval "$o" && A="$A f2" }
[[ ! -e $HOME/f3 ]] || f() { local o; o=$(t init $arg) && eval "$o" && A="$A f3" }
REPLY=before
line() {
    case $form in
        (run) zache run $in k -- t init $arg && eval "$REPLY" ;;
        (implicit) zache run $in -- t init $arg && eval "$REPLY" ;;
        (path) zache run --path $in kp -- t init $arg && source "$REPLY" ;;
        (source) zache run --source $in ks -- t init $arg && source "$REPLY" ;;
        (call) zache call -v A $in --cmd t k -- f ;;
        (completion) zache completion $in _t -- t comp $arg ;;
        (at) zache completion --at $HOME/at/_t $in -- t comp $arg ;;
        (bundle) zache bundle $HOME/b.zache ;;
        (keep) zache run --keep-failure $in kk -- t init $arg && eval "$REPLY" ;;
        (keep-completion) zache completion --keep-failure $in _t -- t comp $arg ;;
        (run-o) zache run -o $HOME/o -- t init && source $HOME/o ;;
        (completion-o) zache completion -o $HOME/at/_t -- t comp ;;
        (call-o) zache call -o $HOME/o -v A -- f && { unset A; source $HOME/o } ;;
        (*) print -ru2 -- "no form: $form"; return 99 ;;
    esac
}
# A completion is what compinit would list first.
got() {
    if [[ $form == (completion*|at|bundle|keep-completion) ]]; then
        local d l
        for d in $fpath $HOME/at; do
            [[ -e $d/_t ]] || continue
            while IFS= read -r l; do
                [[ $l != 'got '* && $l != '# got '* ]] || { print -r -- "got=${l#*got }"; return }
            done < $d/_t
        done
        print -r -- got=none
    else
        print -r -- "got=${A-none}"
    fi
}
ZSH
}

# contract_tool WORD [DIR]: the tool, moved into place as an upgrade does.
# It prints WORD and every declared input, each log line one run. `fail`
# prints half of its output and fails with 3.
contract_tool() {
    local f=$h/${2:-bin}/t
    {
        printf '%s\n' '#!/bin/sh' 'echo t >> "$HOME/log"'
        case $1 in
            (fail)
                printf '%s\n' '[ "$1" = init ] && echo A=half || printf "#compdef t\n# got half\n"' 'exit 3' ;;
            (exit*)
                printf '%s\n' "exit ${1#exit}" ;;
            (*)
                printf '%s\n' "w=$1" \
                    'i=none; [ ! -e "$HOME/in" ] || i=$(cat "$HOME/in")' \
                    '[ ! -e "$HOME/note" ] || w=$(cat "$HOME/note")' \
                    '[ ! -e "$HOME/broken" ] || { echo A=half; exit 3; }' \
                    's="$w ${X-none} $i${2:+ $2}"' \
                    '[ "$1" = init ] && echo "A='"'"'$s'"'"'" || printf "#compdef t\n# got %s\n" "$s"' ;;
        esac
    } > "$f.new"
    chmod 755 "$f.new"
    mv "$f.new" "$f"
}

# contract_zsh FORM SCRIPT [NAME=VALUE...]: SCRIPT with zache loaded and the
# form's `line` and `got` defined.
contract_zsh() {
    local form=$1 script=$2
    shift 2
    zsh_run "form=$form; path=(\$HOME/bin2 \$HOME/bin \$path); $load_plugin
source \$HOME/rc
$script" "${in_env[@]}" "$@"
}

# contract_start FORM [NAME=VALUE...]: one start of the form's config. Prints
# how often the tool ran, the line's status and what the config got; its
# stderr is in $h/err.
contract_start() {
    local form=$1 out
    shift
    rm -f "$h/log"
    # No newline of `$(...)` lost matters: the state is one line.
    out=$(contract_zsh "$form" 'line; st=$?; print -rn -- "st=$st "; got' "$@" 2>"$h/err") || true
    printf 'ran=%s %s\n' "$(contract_runs)" "$out"
}

contract_runs() {
    if [[ -e $h/log ]]; then
        printf '%s\n' "$(($(wc -l < "$h/log")))"
    else
        echo 0
    fi
}

# contract_is WHAT EXPECTED FORM [NAME=VALUE...]: one start must print
# EXPECTED; a failure names the form and what came before.
contract_is() {
    local what=$1 want=$2 have
    shift 2
    have=$(contract_start "$@")
    [[ $have == "$want" ]] ||
        fail "$1, $what
expected: $want
actual:   $have
stderr:   $(cat "$h/err")"
}
