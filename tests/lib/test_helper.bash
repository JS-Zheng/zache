bats_require_minimum_version 1.13.0

# Shared by every test file. Assert with bats-assert: a bare `[[ ]]` or `(( ))`
# does not fail a test on macOS's bash 3.2. A hung zsh fails its test after
# this long.
: "${BATS_TEST_TIMEOUT:=120}"
export BATS_TEST_TIMEOUT
# Bats 1.13 keeps the countdown's pid in a variable that is gone when a test
# fails, and so waits for the whole of it after each failure. It is the test's
# first job.
bats_abort_timeout_countdown() {
    kill "${BATS_killer_pid:-%1}" 2>/dev/null || :
}

# Debian gives users 002, which would change the modes tests expect.
umask 022

bats_load_library bats-support
bats_load_library bats-assert
# Not from git, so a copy without .git works; resolved, as the paths zache
# prints are.
ZACHE_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd -P)"

# By path: the `env -i` PATH below does not hold it.
ZSH_TEST_BIN="$("$ZACHE_ROOT/tests/lib/zsh_test_bin")" || return 1

export ZACHE_ROOT ZSH_TEST_BIN

# Not read from the lib, so the store's fixture fails a number left behind.
zache_format=1

# load_store also declares the store's working variables, for tests that call
# its helpers directly.
load_plugin='. $ZACHE_ROOT/zache.plugin.zsh'
load_store="$load_plugin
    local _zache_record_name _zache_rec_buf _zache_rec_type _zache_rec_body"

# Lines many tests meet, by their first clause: one owner test (`# Owns`)
# holds each whole text, so a reword fails there alone.
store_line_re=$'zache: store [^\n]*'
stale_line_re=$'zache: off: zache was updated [^\n]*'

assert_store_line() {
    assert_line "$@" --regexp "^$store_line_re\$"
}
assert_stale_line() {
    assert_line "$@" --regexp "^$stale_line_re\$"
}

# `runs` prints how often the tests' producers ran.
runs_fn='runs() {
    local n=0
    [[ -e $HOME/log ]] && n=$(( $(wc -l < $HOME/log) ))
    print -r -- runs $n
}'

# other_build FILE...: makes each file one of another build. The sed copies
# the line forms of tests/stamp; $other_build_fn defines it in a script.
other_build_sed='s/^\[\[ \${_zache_build-} == [0-9]* /[[ ${_zache_build-} == 1 /'
other_build() {
    local f
    for f; do
        sed "$other_build_sed" "$f" > "$f.new" && mv "$f.new" "$f"
    done
}
other_build_fn="other_build() {
    local f
    for f; do
        sed '$other_build_sed' \$f > \$f.new && mv \$f.new \$f
    done
}"

# copy_zache DIR [PATH...]: a copy without .zwc files, which `cp` would
# make newer than their sources.
copy_zache() {
    local dir=$1
    shift
    (( $# )) || set -- zache.plugin.zsh lib functions
    mkdir -p "$dir"
    (cd "$ZACHE_ROOT" && tar --exclude='*.zwc' -cf - "$@") | (cd "$dir" && tar -xf -)
}

# The record format, for scripts that write or change a record:
#   rec_of TYPE STATE WORDS BODY  prints one
#   rec_part FILE PART            prints its type, state, words or body
#   put_record FILE BODY          gives it another body, and with a third and
#                                 a fourth word another type and state
#   put_call_body FILE SCRIPT     gives a call's record another script
read -r -d '' put_record_fn <<'ZSH' || true
rec_of() {
    emulate -L zsh -o no_multibyte
    print -rn -- "$1 ${(l:10::0:)#2} ${(l:10::0:)#3} ${(l:10::0:)#4} $2$3"$'\n'"$4"
}
rec_part() {
    emulate -L zsh -o no_multibyte
    zmodload zsh/system
    local buf
    integer s w
    sysread -s 1048576 buf < $1
    s=10#$buf[3,12] w=10#$buf[14,23]
    case $2 in
        (type) print -rn -- $buf[1] ;;
        (state) print -rn -- $buf[36,35+s] ;;
        (words) print -rn -- $buf[36+s,35+s+w] ;;
        (body) print -rn -- "${buf:$(( 36 + s + w ))}" ;;
    esac
}
put_record() {
    local new="$(rec_of ${3:-$(rec_part $1 type)} "${4-$(rec_part $1 state)}" "$(rec_part $1 words)" "$2"; print -n x)"
    print -rn -- "${new%x}" > $1
}
put_call_body() {
    emulate -L zsh -o no_multibyte
    local rest="$(rec_part $1 body; print -n x)"
    rest=${rest%x}
    put_record $1 "${rest[1,10]}$2${rest[$#rest-10#${rest[1,10]}+1,-1]}"
}
ZSH

# The .cache zache's default root lives in, private to the user.
scratch_home() {
    mkdir -p "$1/.cache"
    chmod 700 "$1/.cache"
}

# zsh_test_env [NAME=VALUE...] CMD...: runs CMD under `env -i` with the
# scratch HOME. In the test's directory, as a relative store path must not
# land in the checkout. A HOME given is given in both places: of a name twice,
# Android's env hands on both, and zsh takes the first.
zsh_test_env() {
    local a home=HOME=$BATS_TEST_TMPDIR/home
    for a; do
        [[ $a == *=* ]] || break
        [[ $a != HOME=* ]] || home=$a
    done
    [[ -d $BATS_TEST_TMPDIR/home/.cache ]] || scratch_home "$BATS_TEST_TMPDIR/home"
    (cd "$BATS_TEST_TMPDIR" && exec env -i "$home" PATH=/usr/bin:/bin \
        TMPDIR="$BATS_TEST_TMPDIR" ZACHE_ROOT="$ZACHE_ROOT" "$@")
}

# Off's files go to the home the system knows when HOME's cannot take them:
# never the developer's. On the script's first line, whose number stays.
no_real_home='hash -d $USERNAME=$HOME/none; '

# zsh_run SCRIPT [NAME=VALUE...]: runs SCRIPT in the zsh under test. $styles,
# when set, goes before it, as styles are read at the load.
zsh_run() {
    local script="$no_real_home${styles:+$styles$'\n'}$1"
    shift
    zsh_test_env "$@" "$ZSH_TEST_BIN" -f -c "$script"
}

store_run() {
    zsh_run "$load_store
        $1" "${@:2}"
}

# Linked in, a feature loads whatever module_path holds (Termux).
built_in() {
    [[ $(zsh_run "module_path=(\$HOME/none); zmodload -F $1 $2 2>/dev/null && print yes" || true) == yes ]]
}

# zsh_start SCRIPT AFTER [NAME=VALUE...]: SCRIPT as a startup file, then
# AFTER as the -c command.
zsh_start() {
    local script="$no_real_home${styles:+$styles$'\n'}$1" after=${2:-:} zdot=$BATS_TEST_TMPDIR/zdot
    shift 2
    mkdir -p "$zdot"
    printf '%s\n' "$script" > "$zdot/.zshenv"
    zsh_test_env ZDOTDIR="$zdot" "$@" "$ZSH_TEST_BIN" -d -c "$after"
}

# Root passes the permission checks a test relies on.
skip_root() {
    [[ $(id -u) != 0 ]] || skip "$1"
}

# tenth_second FILE: gives FILE a time of a tenth of a second, or skips where
# touch or the file system keeps whole seconds.
tenth_second() {
    touch -d 2023-01-01T00:00:00.1 "$1" 2>/dev/null ||
        skip 'this touch takes no fraction of a second'
    [[ $(zsh_run 'zmodload -F zsh/stat b:zstat; zstat -F %N +mtime -- $F' F="$1") == 100000000 ]] ||
        skip 'the file system keeps whole seconds'
}

# Sets `utf` to a UTF-8 locale of this host, or skips the test.
utf8_locale() {
    local loc
    utf=
    for loc in C.UTF-8 en_US.UTF-8; do
        if [[ $(zsh_run 'print -r -- ${#${:-é}}' LC_ALL=$loc) == 1 ]]; then
            utf=$loc
            return 0
        fi
    done
    skip 'no UTF-8 locale is installed'
}

# usage_run SETUP CHECK CASE... [-- NAME=VALUE...]: runs each `zache CASE`
# in one zsh and prints `status|stderr lines|first line|CHECK expanded`.
# A case may quote but holds no newline.
usage_run() {
    local setup=$1 check=$2 cases=
    local -a env=()
    shift 2
    while (( $# )) && [[ $1 != -- ]]; do
        cases+=$1$'\n'
        shift
    done
    (( $# )) && shift && env=("$@")
    zsh_run "$setup
        for _zache_t_case in \"\${(@f)ZACHE_T_CASES}\"; do
            eval \"zache \$_zache_t_case\" 2>\$HOME/usage.err
            _zache_t_st=\$?
            _zache_t_err=\$(<\$HOME/usage.err)
            _zache_t_lines=()
            [[ -n \$_zache_t_err ]] && _zache_t_lines=(\"\${(@f)_zache_t_err}\")
            print -r -- \"\$_zache_t_st|\$#_zache_t_lines|\${_zache_t_lines[1]-}|\${(e)ZACHE_T_CHECK}\"
        done" ZACHE_T_CASES="${cases%$'\n'}" ZACHE_T_CHECK="$check" "${env[@]}" </dev/null
}

# readme_block NAME [FILE]: the code block after `<!-- NAME -->`.
readme_block() {
    awk -v name="$1" -f "$ZACHE_ROOT/tests/lib/readme_block.awk" \
        "$ZACHE_ROOT/${2:-README.md}"
}

# text VAR <<'ZSH': a script holding quotes.
text() {
    IFS= read -r -d '' "$1" || :
}

# bin_tool NAME|/PATH LINE...: a sh script in the scratch HOME's bin/, or at
# PATH.
bin_tool() {
    local f=$1
    [[ $f == /* ]] || f=$BATS_TEST_TMPDIR/home/bin/$f
    shift
    mkdir -p "${f%/*}"
    printf '#!/bin/sh\n' > "$f"
    (( ! $# )) || printf '%s\n' "$@" >> "$f"
    chmod +x "$f"
}

# die_when TEST: the shell is killed at the first command after TEST, a
# condition's words, holds. By a DEBUG trap, so it names no function of zache's.
# `first FILE` puts FILE's first line in $l, with no fork.
die_when_fn='first() { l=; [[ ! -f $1 ]] || read -r l < $1 }
die_when() { trap "if $1; then kill -KILL \$\$; fi" DEBUG }'
