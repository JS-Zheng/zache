# The `zache` command: what a call says, the lookup, the run, the delivery.
# Off (ZACHE_DISABLE, a zsh below 5.8, a store that cannot be used) this file is
# all there is: each command does what its plain line does. On, lib/zache-store.zsh
# adds the store: `_zache_part`, its directory, is set, and a call is first
# judged against its record. The rest is loaded from functions/ at need.
#
# Rules for all code here:
# - Every entry point starts with `emulate -LR zsh -o no_multibyte
#   -o no_aliases`; a helper needing another option repeats it whole. An
#   entry the caller's ZERR trap can reach adds `trap - ZERR`.
# - What off runs, this file and what it loads then, must parse and run on
#   zsh 5.0: `-o local_options -o local_traps` in each prologue, as 5.0 lets -o undo -L's; no
#   `local -a NAME=()`; a value is quoted by `_zache_quote`; and what 5.0
#   cannot expand (`${name:P}`) stays behind a test.
# - A no_multibyte frame must never make zsh rebuild its character table:
#   the caller's next split of a value holding a NUL would loop forever.
#   So no `set`, `setopt`, `emulate -c`, `source` or `.`, also through
#   eval, and no assigning or localising of IFS, WORDCHARS or HISTCHARS.
# - Every local starts with `_zache_`: `-v NAME` assigns by dynamic scope,
#   and a local of that name would catch it.
# - Every global is `typeset -g +x`: a name imported from the environment
#   stays exported otherwise, and would reach every producer.

# Refused by every other file of zache's when it is not theirs. Written by
# tests/stamp, which rewrites the whole line.
typeset -g +x _zache_build
typeset -g _zache_build=303963428

# As the usage lines word them; `_zache_request` judges.
typeset -g +x _zache_key_rule='lower-case letters, digits and : _ . -, not starting with . or -'
typeset -g +x _zache_name_rule='lower-case letters, digits and _ + -, starting with _'

# What no -v and no --var may name.
typeset -g +x _zache_place_bad='(|[^/]*|*/|*'$'\0''*)'
typeset -g +x _zache_var_bad='(|[0-9]*|*[^A-Za-z0-9_]*|_zache*)'

typeset -g +x _zache_compdef_start='\#compdef(|[[:blank:]'$'\n''])'

# Copied by `_zache`; a test compares them.
typeset -gA +x _zache_short
_zache_short=(r run comp completion c call w which st status ex explain)

# ======================================================================
# part: command
# ======================================================================

# The one entry point: the order of a call's steps, and no other rule.
# Statuses: 1 a command not found, 2 a failure or a refusal, 3 bad usage.
#
# A part's results are the variables named after it, declared here and set by it
# alone: `_zache_req_*` by `_zache_request`, `_zache_obs_*` by
# `_zache_observe`, `_zache_rec_*` by `_zache_rec_read`.
zache() {
    # call runs the function in this frame, under the caller's options and ZERR
    # trap, so all this comes before the prologue. The nested zache leaves the
    # function's words here on a miss. The function must not stand left of
    # `||`, which would turn ERR_EXIT and ZERR off in it.
    local _zache_cmd=${_zache_short[${1-}]:-${1-}}
    if [[ $_zache_cmd == call ]]; then
        local _zache_call_line= _zache_call_said= _zache_call_key= \
            _zache_call_dest= _zache_call_code= _zache_call_stub=
        # `=()` for TYPESET_TO_UNSET, apart for zsh 5.0; `${#…[@]}` for
        # POSIX_IDENTIFIERS and KSH_ARRAYS.
        local -a _zache_call_words _zache_call_vars
        _zache_call_words=() _zache_call_vars=()
        shift
        zache _zache_call "$@" || return
        # Its function was still to be autoloaded: here, as its text is read
        # under the caller's options. One with no file, or a broken one, fails as
        # its run would; run after that, zsh would do nothing and return 0.
        if [[ -n $_zache_call_stub ]]; then
            builtin autoload +X -- "$_zache_call_stub" || return
            zache _zache_call "$@" || return
        fi
        (( ${#_zache_call_words[@]} )) || return 0
        "${_zache_call_words[@]}"
        local -i _zache_call_status=$?
        (( _zache_call_status == 0 )) || return $_zache_call_status
        _zache_call_keep || return
        return 0
    fi
    emulate -LR zsh -o no_multibyte -o no_aliases -o local_options -o local_traps
    trap - ZERR
    case $_zache_cmd in
        (which|run|completion) shift ;;
        (_zache_call)
            # Internal: only call's frame above may use this word.
            if (( ! ${+_zache_call_words} )); then
                _zache_load zache-help nocmd "$_zache_cmd" || return
                return 3
            fi
            _zache_cmd=call
            shift
            local _zache_obs_code _zache_rec_code _zache_rec_script
            ;;
        (brew)
            local -a _zache_brew
            _zache_brew_line "${@[2,-1]}" || return
            (( $#_zache_brew )) || return 0
            _zache_cmd=run
            argv=("${_zache_brew[@]}")
            ;;
        (*)
            _zache_other "${@[2,-1]}" || return
            return 0
            ;;
    esac
# part: request
    # In this frame, as zsh pays some 7 µs for another one; the tools reach it by
    # `_zache_request`.
    # Every call pays for each of these; those of one form alone are declared
    # above, and read as unset, the same as empty, elsewhere. A tool that asks for
    # the parse alone (`_zache_request`) has its own.
    if (( ! ${+_zache_parse_only} )); then
        local _zache_req_key _zache_req_name _zache_req_var _zache_req_form \
            _zache_req_dest _zache_req_at _zache_req_at_path _zache_req_force \
            _zache_req_keep _zache_obs_line _zache_obs_tool
        local -a _zache_req_in _zache_req_words _zache_req_vars
    fi
    local -a _zache_argv
    _zache_argv=("$@")

    local _zache_x _zache_name _zache_why _zache_bad= _zache_digest
    while (( $# )); do
        case $_zache_cmd:$1 in
            (*:[^-]*|*:--) break ;;
            ((which|run|call|completion):-v|(run|completion|call):(-c|--cmd|-f|--file|-V|--var|-o)|completion:--at)
                # Told here, so they stay bad usage when zache-usage cannot load.
                (( $# >= 2 )) ||
                    _zache_usage $_zache_cmd "$1 needs a value" || return
                # A value of `--` is taken for a forgotten value.
                [[ $2 != -- ]] ||
                    _zache_bad=${_zache_bad:-"$1 needs a value: it took '--' as one"}
                case $1 in
                    (-c|--cmd) _zache_req_in+=(c "$2") ;;
                    (-f|--file) _zache_req_in+=(f "$2") ;;
                    (-V|--var) _zache_req_in+=(V "$2") ;;
                    (-v)
                        if (( ${_zache_req_vars[(Ie)$2]} )); then
                            local _zache_q
                            _zache_quote "$2"
                            _zache_usage $_zache_cmd "-v $_zache_q is given twice"
                            return
                        fi
                        [[ $_zache_cmd == call ]] || (( ! $#_zache_req_vars )) ||
                            _zache_usage $_zache_cmd '-v is given once at most' || return
                        _zache_req_vars+=("$2")
                        ;;
                    (*)
                        [[ $2 != ${~_zache_place_bad} ]] || [[ $2 == -- ]] || _zache_request_place "$1" "$2" ||
                            _zache_usage $_zache_cmd $_zache_why || return
                        if [[ $1 == -o ]]; then
                            [[ -z $_zache_req_dest ]] ||
                                _zache_usage $_zache_cmd "$1 is given twice" || return
                            _zache_req_dest=$2
                        else
                            [[ -z $_zache_req_at ]] ||
                                _zache_usage $_zache_cmd "$1 is given twice" || return
                            _zache_req_at=$2
                        fi
                        ;;
                esac
                shift 2
                ;;
            (run:(--path|--source))
                _zache_x=${1[3]}
                [[ $_zache_req_form != *$_zache_x* ]] ||
                    _zache_usage $_zache_cmd "$1 is given twice" || return
                _zache_req_form+=$_zache_x
                shift
                ;;
            ((run|completion):--keep-failure)
                [[ -z $_zache_req_keep ]] ||
                    _zache_bad=${_zache_bad:-"$1 is given twice"}
                _zache_req_keep=1
                shift
                ;;
            ((run|completion|call):--force)
                [[ -z $_zache_req_force ]] ||
                    _zache_usage $_zache_cmd "$1 is given twice" || return
                _zache_req_force=$#
                shift
                ;;
            (*:-?*)
                _zache_from zache-usage _zache_other_option "$@"
                return
                ;;
            (*) break ;;
        esac
    done
    if [[ -n $_zache_bad ]]; then
        # With its words, as a bundle's line refused for a value is still a line.
        if [[ ${1-} == -- ]]; then
            _zache_req_key=_${${2-}:t} _zache_req_words=("${@:2}")
        elif [[ ${2-} == -- ]]; then
            _zache_req_key=$1 _zache_req_words=("${@:3}")
        fi
        _zache_usage $_zache_cmd $_zache_bad
        return
    fi
    _zache_req_var=${_zache_req_vars[1]-REPLY}
    [[ -z $_zache_req_dest ]] ||
        _zache_from zache-usage _zache_dest_rules || return

    # The form, its key and its record's name.
    case $_zache_cmd in
        (run|call)
            if [[ $_zache_cmd == call ]]; then
                _zache_req_form=v
            elif [[ -z $_zache_req_form ]]; then
                _zache_req_form=r
            elif [[ $_zache_req_form == *s* ]]; then
                _zache_req_form=f
            fi
            if [[ ${1-} == -- ]] && (( $# >= 2 )); then
                shift
                # The words themselves, as a key a reader knows again; two calls
                # of one name only replace each other's record, as the state line
                # holds the whole command line.
                _zache_x=${(j.:.)@}
                if [[ $_zache_x == (|.*|-*|*[^a-z0-9:_.-]*) ]] || (( $#_zache_x > 100 )); then
                    # Words holding a NUL are quoted first, so `p $'a\0b'` and
                    # `p a b` get two names; the leading NUL keeps such a name
                    # apart from any plain join.
                    if [[ $_zache_x == *$'\0'* ]]; then
                        _zache_x=$'\0'${(j: :)${(@qqqq)@}}
                    else
                        _zache_x=${(pj:\0:)@}
                    fi
                    _zache_hash "$_zache_x"
                    _zache_x=+$_zache_digest
                fi
                _zache_req_name=$_zache_x _zache_req_key=$_zache_x
            elif (( $# >= 3 )) && [[ $2 == -- ]]; then
                _zache_req_key=$1 _zache_req_name=$1
                shift 2
                # A record's file name: lower case only, for case-insensitive
                # file systems; `+` marks a hashed name and `@` separates a kept
                # file's.
                [[ $_zache_req_key != (|.*|-*|*[^a-z0-9:_.-]*) ]] ||
                    _zache_from zache-usage _zache_key_bad || return
            else
                _zache_from zache-usage _zache_operands_bad "$@"
                return
            fi
            ;;
        (completion)
            _zache_req_form=c
            (( ! $#_zache_req_vars )) || [[ -n $_zache_req_dest ]] ||
                _zache_usage completion '-v names the file -o writes: it needs -o' || return
            if [[ -n $_zache_req_dest$_zache_req_at ]]; then
                [[ ${1-} == -- ]] && (( $# >= 2 )) ||
                    _zache_from zache-usage _zache_place_operands "$@" || return
                shift
                if [[ -n $_zache_req_at ]]; then
                    _zache_req_key=${_zache_req_at:t}
                    if [[ -n $_zache_part ]]; then
                        # The record's name is the path resolved, `+` spelt +p
                        # and `/` +s so no two share one; its hash when a file
                        # name cannot hold it.
                        _zache_req_at_path=${${_zache_req_at:h:P}%/}/${_zache_req_at:t}
                        _zache_req_in+=(a $_zache_req_at_path)
                        _zache_req_name=+${${_zache_req_at_path//+/+p}//\//+s}
                        if (( $#_zache_req_name > 254 )); then
                            _zache_hash $_zache_req_at_path
                            _zache_req_name=+$_zache_digest
                        fi
                    fi
                else
                    _zache_req_key=${_zache_req_dest:t}
                fi
            elif [[ ${1-} == -- ]] && (( $# >= 2 )); then
                shift
                _zache_req_key=_${1:t} _zache_req_name=_${1:t}
            elif (( $# >= 3 )) && [[ $2 == -- ]]; then
                _zache_req_key=$1 _zache_req_name=$1
                shift 2
            else
                _zache_from zache-usage _zache_operands_bad "$@"
                return
            fi
            ;;
        (which)
            [[ ${1-} != -- ]] || shift
            (( $# == 1 )) || _zache_usage which 'takes one name' || return
            ;;
    esac
    _zache_req_words=("$@")

    # The values. compinit reads only files named so.
    [[ $_zache_cmd != completion || $_zache_req_key == _* && $_zache_req_key != *[^a-z0-9_+-]* ]] ||
        _zache_from zache-usage _zache_name_bad || return
    if [[ $_zache_cmd == call ]]; then
        (( $#_zache_req_vars )) ||
            _zache_usage call 'needs -v NAME, the variables to keep, one or more' || return
        (( ${+functions[$1]} )) ||
            _zache_usage call "not a function:" "$1" || return
        _zache_req_in=(F "$1" "${_zache_req_in[@]}")
    else
        # Such a word would hide the tool, as the producer runs as a file.
        [[ $_zache_cmd == which || $1 != (-|builtin|command|exec|noglob|nocorrect) ]] ||
            _zache_usage $_zache_cmd "$1 is a precommand word; name the tool itself" || return
        _zache_req_in=(c "$1" "${_zache_req_in[@]}")
    fi
    for _zache_x _zache_name in "${_zache_req_in[@]}"; do
        case $_zache_x in
            (c)
                [[ -n $_zache_name && ( $_zache_name != */* || $_zache_name == /* ) ]] ||
                    _zache_usage $_zache_cmd "a command is a name (no /) or an absolute path:" "$_zache_name" || return
                ;;
            (f)
                [[ $_zache_name == /* ]] ||
                    _zache_usage $_zache_cmd "a file is an absolute path:" "$_zache_name" || return
                # A system call cuts a path at a NUL, naming another file.
                [[ $_zache_name != *$'\0'* ]] ||
                    _zache_usage $_zache_cmd "--file holds a NUL byte, which no path can:" "$_zache_name" || return
                ;;
            (V)
                [[ $_zache_name != ${~_zache_var_bad} ]] ||
                    _zache_from zache-usage _zache_var_refused "$_zache_name" || return
                ;;
        esac
    done
    for _zache_x in "${_zache_req_vars[@]}"; do
        [[ $_zache_x != ${~_zache_var_bad} ]] ||
            _zache_from zache-usage _zache_var_refused "$_zache_x" || return
        # Assigning these rebuilds the character table (see the top).
        [[ $_zache_x != (IFS|WORDCHARS|HISTCHARS|histchars) ]] ||
            _zache_usage $_zache_cmd "-v $_zache_x: zache delivers into no special variable" || return
    done
    (( ! ${+_zache_parse_only} )) || return 0
# part: command

    # The target. Assigning into any other type would convert, fail midway or
    # change the shell.
    if [[ $_zache_cmd != call && ${(Pt)_zache_req_var} != (|scalar(|-local)(|-export)) ]] &&
       [[ $_zache_cmd != completion || -n $_zache_req_dest ]]; then
        _zache_from zache-usage _zache_target_bad "${_zache_req_vars[1]:+-v }$_zache_req_var" ${(Pt)_zache_req_var} 'plain scalar'
        return
    fi

    # Outside the store: which, -o, and all of them off.
    if [[ -z $_zache_part || -n $_zache_req_dest || $_zache_cmd == which ]]; then
        [[ $_zache_cmd == call ]] || _zache_observe tool || { _zache_absent; return }
        case ${_zache_req_dest:+-o}$_zache_cmd in
            (which) : ${(P)_zache_req_var::=$_zache_obs_tool} ;;
            (-o*) _zache_from zache-write _zache_unstored || return ;;
            (call) _zache_call_words=("${_zache_req_words[@]}") ;;
            (*) _zache_miss "${_zache_argv[@]}" || return ;;
        esac
        return 0
    fi
    # A call's targets: one that cannot take a hit runs the function, nothing
    # kept. zache-call's `_zache_call_render` repeats this rule in -o's script.
    if [[ $_zache_cmd == call ]]; then
        for _zache_x in $_zache_req_vars; do
            [[ -${(Pt)_zache_x}- == *-(readonly|tied|special)-* ]] || continue
            _zache_from zache-usage _zache_target_bad "-v $_zache_x" ${(Pt)_zache_x} ||
                return
            _zache_call_words=("${_zache_req_words[@]}")
            return 0
        done
        # A stub would state the same whatever its file holds.
        if [[ -z $_zache_call_stub &&
              ${functions[$_zache_req_words[1]]} == 'builtin autoload -X'* ]]; then
            _zache_call_stub=$_zache_req_words[1]
            return 0
        fi
    fi

    _zache_observe || { _zache_absent; return }

    # The verdict: is a record of this state there, and of what type?
    # `_zache_read` is of the first read: 1 no record, 2 one not valid.
    local _zache_rec_buf _zache_rec_type _zache_rec_state _zache_rec_body_at \
        _zache_rec_body
    local -i _zache_read
    _zache_rec_read ${_zache_cmd/#completion/comp} $_zache_req_name ||
        _zache_read=$?
    # A completion's failure lies beside the file, under a `.` name, which
    # compinit never reads, so an earlier file keeps serving.
    if [[ -n $_zache_req_keep && $_zache_cmd == completion &&
          $_zache_rec_state != "$_zache_obs_line" ]]; then
        _zache_rec_read comp .$_zache_req_name
    fi
    # The state is empty when no valid record was read.
    if [[ $_zache_rec_state == "$_zache_obs_line" && -z $_zache_req_force &&
          $_zache_rec_code == "$_zache_obs_code" ]]; then
        # `eval` copies a large output once, `: ${(P)…::=…}` twice. The name was
        # judged by the parse, and the value is never parsed.
        case $_zache_rec_type:$_zache_req_form$_zache_req_keep in
            (r:r*)
                eval "$_zache_req_var=\${_zache_rec_buf:\$_zache_rec_body_at}"
                return 0
                ;;
            (p:p*|f:f*)
                eval "$_zache_req_var=\$_zache_part/run_src/\${_zache_rec_body%% *}"
                return 0
                ;;
            (c:*) return 0 ;;
            # Damaged text that does not parse ran nothing: a miss.
            (v:*) ! eval "$_zache_rec_script" || return 0 ;;
            # Told when it was kept, so silent.
            (x:?1)
                (( _zache_read != 2 )) || _zache_from zache-failure _zache_comp_invalid
                return 2
                ;;
        esac
    fi
    _zache_miss "${_zache_argv[@]}" || return
    return 0
}

# `zache brew shellenv` as the run it is, its words in the caller's `_zache_brew`;
# none when help was printed. It prints by the PATH it sees and changes with a
# `brew update`, which rewrites the checkout's git index: the two inputs.
_zache_brew_line() {
    if [[ $# -eq 1 && ${1-} == (-h|--help) ||
          $# -eq 2 && ${1-} == shellenv && ${2-} == (-h|--help) ]]; then
        _zache_load zache-help help brew
        return
    fi
    [[ ${1-} == shellenv ]] ||
        _zache_usage brew 'takes shellenv, the one brew command zache holds' || return
    (( $# == 1 )) ||
        _zache_usage brew 'shellenv takes no arguments' || return
    # Homebrew's own rule. Only this system's prefix is looked at: a lookup
    # under /home is slow on macOS (autofs).
    local _zache_x
    case $OSTYPE:$CPUTYPE in
        (darwin*:arm64) _zache_x=/opt/homebrew ;;
        (linux*:*) _zache_x=/home/linuxbrew/.linuxbrew ;;
        (*) _zache_x=/usr/local ;;
    esac
    _zache_x+=/bin/brew
    # With no index an update cannot be seen, so brew runs at every call.
    local _zache_index=${_zache_x:A:h:h}/.git/index
    [[ -f $_zache_index ]] || _zache_brew=(--force)
    # Its output depends on PATH, which differs between a new window, a nested
    # shell and a project's: the key, one of 64 by PATH's length, lets each keep
    # its record.
    _zache_brew+=(--var PATH --file $_zache_index
        brew:shellenv:$(( $#PATH % 64 )) -- $_zache_x shellenv zsh)
}

# The commands that keep nothing of their own.
_zache_other() {
    case $_zache_cmd in
        (init)
            if [[ ${1-} == (-h|--help) ]] && (( $# == 1 )); then
                _zache_load zache-help help init
                return
            fi
            (( ! $# )) || _zache_usage init 'takes no arguments' || return
            # An off shell stays off.
            [[ -z $_zache_part ]] || _zache_init
            ;;
        (compile)
            if [[ $# -eq 1 && $1 == (-h|--help) ]]; then
                _zache_load zache-help help compile
                return
            fi
            # It mends the files of an update that left zache off.
            [[ -n $_zache_go_off_why ]] || _zache_needs_store || return
            _zache_compile "$@"
            ;;
        (status|explain|clean)
            if [[ $# -eq 1 && $1 == (-h|--help) ||
                  $# -eq 2 && $_zache_cmd == (explain|clean) &&
                  $2 == (-h|--help) &&
                  ${_zache_short[$1]:-$1} == (run|call|completion) ]]; then
                _zache_load zache-help help $_zache_cmd
                return
            fi
            _zache_needs_store || return
            _zache_load zache-$_zache_cmd "$@"
            ;;
        (bundle)
            if [[ $# -eq 1 && ${1-} == (-h|--help) ]]; then
                _zache_load zache-help help bundle
            elif [[ ${1-} == update ]]; then
                _zache_needs_store || return
                _zache_load zache-bundle _zache_bundle_update "${@[2,-1]}"
            else
                _zache_load zache-bundle _zache_bundle_load "$@"
            fi
            ;;
        (help|-h|--help) _zache_load zache-help help "$@" ;;
        (--version)
            (( ! $# )) ||
                _zache_usage --version 'takes no arguments' || return
            _zache_load zache-help version
            ;;
        (*)
            _zache_load zache-help nocmd "$_zache_cmd" || return
            return 3
            ;;
    esac
}

# 1, as for a tool not installed, and silent as a guard is: status lists it. 3
# for one that is only a builtin, which 1 would misreport. A machine without
# Homebrew has nothing of it to set, 0.
_zache_absent() {
    if (( ${#_zache_brew} )); then
        REPLY=
        return 0
    fi
    # `which` is how a config asks whether a tool is there.
    [[ $_zache_cmd != which ]] || return 1
    local _zache_q
    if (( ${+builtins[$_zache_req_words[1]]} )); then
        _zache_quote "$_zache_req_words[1]"
        _zache_usage $_zache_cmd "$_zache_q is a shell builtin, not a program on PATH; name a program"
        return
    fi
    _zache_q="$_zache_cmd ${_zache_req_at:-${_zache_req_dest:-$_zache_req_key}}"
    _zache_missed[$_zache_q]=$_zache_req_words[1]
    return 1
}

# ======================================================================
# part: request
# ======================================================================

# The words after the subcommand, judged and made normal; 3, told, when they are
# no call. The one place that knows an option: the tools and a bundle ask it too.
#   _zache_req_in    the inputs in their order, in pairs of a kind and a name:
#                      c a command, the producer first    f a file
#                      F call's function, first           V a variable
#                      a --at's file, resolved, last, when on
#   _zache_req_words the producer's or function's words. Set once the call's
#                    form is right, so a refusal with these set is of a value;
#                    empty with 0, help was printed
#   _zache_req_key   as given, or the hashed name of the words; with -o or
#                    --at, the file's name
#   _zache_req_name  the record's file name
#   _zache_req_vars  the -v names; _zache_req_var the first, or REPLY
#   _zache_req_form  the type of record a hit needs: r, p (--path), f (--source),
#                    v (call), c (completion)
#   _zache_req_dest, _zache_req_at    -o's and --at's paths;
#   _zache_req_at_path                the `a` above
#   _zache_req_force the place of --force, from the last word, or empty
#   _zache_req_keep  1 for --keep-failure
_zache_request() {
    # Named, as `zache call` would run the function.
    local _zache_parse_only=1
    local -a _zache_call_words
    zache ${_zache_cmd/#%call/_zache_call} "$@"
}

# 1 when OPTION, -o or --at, may not name PATH, why in the caller's
# `_zache_why`.
_zache_request_place() {
    [[ $2 == ${~_zache_place_bad} ]] || return 0
    case $2 in
        ('')
            _zache_why="$1 needs a value"
            return 1
            ;;
        (*/) _zache_why="$1 names a file:" ;;
        (*$'\0'*) _zache_why="$1 holds a NUL byte, which no path can:" ;;
        (*)
            [[ $1 == --at ]] || return 0
            _zache_why='--at takes an absolute path:'
            ;;
    esac
    local _zache_q
    _zache_quote "$2"
    _zache_why+=" $_zache_q"
    return 1
}

# ======================================================================
# part: observe
# ======================================================================

# What a request's inputs are now, in `_zache_obs_line`, call's function's code
# in `_zache_obs_code`, and where the producer is, in `_zache_obs_tool`; 1 when
# it is nowhere. With `tool`, only the last. Also called by the tools, with a
# record's inputs, and by zache-bundle, with every line's and no words, as the
# command `bundle`.
#
# The line is items joined by TABs, which no quoted word holds: the store's
# identity, the words, then:
#   v NAME...            call's -v names
# and an item an input, in the request's order, its kind and name first:
#   F NAME LENGTH        call's function; its code is in the record's body
#   c NAME PATH STAT     a command
#   f NAME STAT          a file
#   V NAME VALUE         a --var
#   a NAME STAT          --at's file, by `_zache_file_id`
# with `-` for the rest of one not found, so its arrival is a change.
_zache_observe() {
    local _zache_kind _zache_name _zache_path _zache_dir _zache_shown
    # 1 until the producer is found, 2 until it is stated.
    local -i _zache_need=1
    local -a _zache_stat _zache_ctime
    [[ $_zache_cmd != (call|bundle) ]] || _zache_need=0
    if [[ -z ${1-} ]]; then
        _zache_obs_line=$_zache_ident$'\t'"${(j: :)${(@qqqq)_zache_req_words}}"
        [[ $_zache_cmd != call ]] || _zache_obs_line+=$'\t'"v ${(j: :)_zache_req_vars}"
    fi
    for _zache_kind _zache_name in "${_zache_req_in[@]}"; do
        _zache_path= _zache_shown=
        case $_zache_kind in
            # In PATH's order as zsh does it, so a tool installed during the
            # start is found. `$commands` only under use-hash: its first read
            # fills the whole table. A relative PATH entry is skipped, as the
            # record would depend on the directory a shell starts in; asked after
            # `-f`, which most directories fail.
            (c)
                if [[ $_zache_name == /* ]]; then
                    [[ ! -f $_zache_name || ! -x $_zache_name ]] || _zache_path=$_zache_name
                elif (( _zache_use_hash )) && _zache_dir=${commands[$_zache_name]-} &&
                     [[ -z $_zache_dir || $_zache_dir == /* && -f $_zache_dir && -x $_zache_dir ]]; then
                    _zache_path=$_zache_dir
                else
                    for _zache_dir in $path; do
                        if [[ -f $_zache_dir/$_zache_name && $_zache_dir == /* &&
                              -x $_zache_dir/$_zache_name ]]; then
                            _zache_path=$_zache_dir/$_zache_name
                            break
                        fi
                    done
                fi
                if (( _zache_need )); then
                    _zache_need=2 _zache_obs_tool=$_zache_path
                    [[ -n $_zache_path ]] || return 1
                    [[ -z ${1-} ]] || return 0
                fi
                _zache_shown=" ${(qqqq)_zache_path}"
                ;;
            (a)
                local _zache_id
                _zache_file_id $_zache_name
                _zache_obs_line+=$'\t'"a ${(qqqq)_zache_name} $_zache_id"
                continue
                ;;
            (f) [[ ! -e $_zache_name ]] || _zache_path=$_zache_name ;;
            (V)
                _zache_dir=${(Pt)_zache_name}
                # Not there: the most common, as a config names what a tool may
                # read, so without the helper's frame.
                if [[ -z $_zache_dir ]]; then
                    _zache_shown=-
                elif [[ $_zache_dir != (scalar|integer)(|-local)(|-tied)(|-export)(|-special) ]] ||
                   (( ! ${(P)+_zache_name} )); then
                    _zache_observe_var $_zache_name
                elif [[ $_zache_cmd == call ]]; then
                    _zache_shown="${(qqqq)_zache_dir} - ${(qqqq)${(P)_zache_name}}"
                elif [[ $_zache_dir == *-export* ]]; then
                    _zache_shown="=${(P)_zache_name}"
                    _zache_shown=${(qqqq)_zache_shown}
                else
                    _zache_shown=-
                fi
                _zache_obs_line+=$'\t'"V $_zache_name $_zache_shown"
                continue
                ;;
            # The code in the line would be quoted and scanned at each read.
            (F)
                _zache_shown=-
                if (( ${+functions[$_zache_name]} )); then
                    _zache_obs_code=${functions[$_zache_name]}
                    _zache_shown=$#_zache_obs_code
                fi
                _zache_obs_line+=$'\t'"F ${(qqqq)_zache_name} $_zache_shown"
                continue
                ;;
        esac
        if [[ -n $_zache_path ]] &&
           builtin zstat -A _zache_stat -- $_zache_path &&
           builtin zstat -A _zache_ctime -F '%N' +ctime -- $_zache_path; then
            _zache_obs_line+=$'\t'"$_zache_kind ${(qqqq)_zache_name}$_zache_shown $_zache_stat[2] $_zache_stat[8] $_zache_stat[10] $_zache_stat[11].$_zache_ctime[1]"
        elif (( _zache_need )); then
            return 1
        else
            _zache_obs_line+=$'\t'"$_zache_kind ${(qqqq)_zache_name} -"
        fi
        _zache_need=0
    done
}

# The items of LINE, one an input, of a request with no -v names, in
# `_zache_obs_items`; and the line of no words that has ITEMS.
_zache_observe_items() {
    _zache_obs_items=("${(@)${(@ps:\t:)1}[3,-1]}")
}
_zache_observe_line() {
    argv[1,0]=($_zache_ident '')
    _zache_obs_line=${(pj:\t:)@}
}

# States --at's file, the line's last item, by the ID of what a miss has just
# written.
_zache_observe_at() {
    _zache_obs_line=${_zache_obs_line%$'\t'a *}$'\t'"a ${(qqqq)_zache_req_at_path} $1"
}

# ======================================================================
# part: produce
# ======================================================================

# Runs the producer, by the path its lookup found, so its output is never kept
# under another file's state. Ends its shell: only in a subshell, which `exec`
# makes the producer itself, where `command` would fork again.
_zache_exec() {
    ARGV0=$_zache_req_words[1] exec $_zache_obs_tool "${(@)_zache_req_words[2,-1]}" </dev/null
}

# The producer's output, in the caller's `_zache_out`; its status in
# `_zache_pst`. Returns 1 when it failed, which the caller tells, 2 when it did
# not run or was killed, told here.
_zache_produce() {
    # `--path` and `--source` keep every byte; a completion ends in one newline.
    if [[ $_zache_req_form == [pf] ]]; then
        # A sentinel keeps the trailing newlines `$(…)` would drop. `return`, as
        # `exit` runs the user's zshexit hooks.
        _zache_out=$( ( _zache_exec )
                     _zache_pst=$?; print -rn x; return $_zache_pst)
        _zache_pst=$?
        # Not last when a process the producer left wrote after it.
        [[ $_zache_out[-1] != x ]] || _zache_out=$_zache_out[1,-2]
    else
        _zache_out=$(_zache_exec)
        _zache_pst=$?
        [[ $_zache_cmd != completion ]] || _zache_out+=$'\n'
    fi
    (( _zache_pst )) || return 0
    (( _zache_pst >= 126 )) || return 1
    _zache_from zache-failure _zache_fail_tell 0 $_zache_pst
    return 2
}

# ======================================================================
# part: miss
# ======================================================================

# The miss of each subcommand, from the call's words. A call's words go back to
# call's frame, which runs the function. An invalid completion file is removed
# first, so compinit never loads it; other records wait to be replaced.
_zache_miss() {
    # The call as the config holds it, for the tools.
    [[ -z $_zache_req_force ]] || argv[-_zache_req_force]=()
    local _zache_said
    [[ -z $_zache_part ]] || _zache_said=${(j: :)${(@q+)@}}
    case $_zache_cmd in
        (run) _zache_run_miss ;;
        (call)
            _zache_call_words=("${_zache_req_words[@]}") \
                _zache_call_vars=("${_zache_req_vars[@]}") \
                _zache_call_line=$_zache_obs_line \
                _zache_call_code=$_zache_obs_code \
                _zache_call_said=$_zache_said _zache_call_key=$_zache_req_name
            ;;
        (*)
            (( _zache_read != 2 )) ||
                _zache_from zache-failure _zache_comp_invalid || return
            _zache_comp_miss
            ;;
    esac
}

# A run's output into its target, as text or by a file. Delivery never waits on
# the store: what it cannot take is delivered all the same, 0.
_zache_run_miss() {
    local _zache_out _zache_src_file= _zache_cause
    local -i _zache_pst
    # What a delivery outside the store needs, before anything runs.
    [[ -n $_zache_part ]] || [[ $_zache_req_form == r ]] || _zache_defs zache-write ||
        return 2
    _zache_produce
    case $? in
        (0) ;;
        (1) _zache_from zache-failure _zache_fail $_zache_pst || return ;;
        (*) return 2 ;;
    esac
    if [[ $_zache_req_form == [pf] ]]; then
        if [[ -n $_zache_part ]]; then
            _zache_run_keep
            if (( $? == 2 )); then
                print -ru2 -- "zache: run: $_zache_req_key: zcompile cannot compile the output; nothing is kept"
                return 2
            fi
        fi
        [[ -n $_zache_src_file ]] || _zache_from zache-write _zache_give run "$_zache_out" ||
            return 2
        _zache_out=$_zache_src_file
    elif [[ -n $_zache_part ]]; then
        _zache_rec_write run $_zache_req_name r $_zache_obs_line "$_zache_said" "$_zache_out"
    fi
    eval "$_zache_req_var=\$_zache_out"
    # Written as the plain line is, `eval "$(zache run …)"`, REPLY is lost with the
    # subshell and nothing says so. Told at a miss alone: a new line's first call is
    # one, and a hit pays nothing. --path is left out, as its path is often printed.
    [[ -z $_zache_part || $_zache_req_var != REPLY || $_zache_req_form == p ||
       $ZSH_EVAL_CONTEXT != *subst:shfunc:shfunc:shfunc ]] ||
        _zache_from zache-failure _zache_run_lost
    return 0
}

# A completion's output to its file: --at's, the store's, or off, one in the
# user's cache home. One that cannot be written leaves the earlier file, 2.
_zache_comp_miss() {
    local _zache_out _zache_cause
    local -i _zache_pst
    [[ -n $_zache_part && -z $_zache_req_at ]] || _zache_defs zache-write || return 2
    _zache_produce
    case $? in
        (0) ;;
        (1) _zache_from zache-failure _zache_fail $_zache_pst || return ;;
        (*) return 2 ;;
    esac
    # Only the start of the output is matched: a pattern walks all of it.
    if [[ $_zache_out[1,9] != ${~_zache_compdef_start} ]]; then
        _zache_from zache-failure _zache_fail 0 || return
    fi
    if [[ -n $_zache_part ]]; then
        _zache_comp_keep
    elif [[ -n $_zache_req_at ]]; then
        _zache_from zache-write _zache_put_data completion $_zache_req_at "$_zache_out"
    else
        _zache_from zache-write _zache_give completion "$_zache_out"
    fi
}

# Keeps a call's variables once its function returned 0, or writes -o's file.
# The state was taken before the function ran, so an input changed meanwhile
# misses next time. What cannot be kept is told and the call is still 0; only
# -o's file not written is 2.
_zache_call_keep() {
    emulate -LR zsh -o no_multibyte -o no_aliases -o local_options -o local_traps
    [[ -n $_zache_call_key$_zache_call_dest ]] || return 0
    # Asked first, or `_zache_load` would tell the off line again.
    if [[ -n $_zache_go_off_why ]] || ! _zache_defs zache-call; then
        if [[ -n $_zache_call_dest ]]; then
            print -ru2 -- "zache: call: cannot write $_zache_call_dest: $_zache_go_off_why"
            return 2
        fi
        _zache_tell "call: off: $_zache_go_off_why; nothing is kept"
        return 0
    fi
    if [[ -n $_zache_call_dest ]]; then
        _zache_call_out
        return
    fi
    # The function may have turned the shell off.
    [[ -n $_zache_part ]] || return 0
    local _zache_x _zache_script= _zache_why=
    if ! _zache_call_read; then
        _zache_tell "call: -v $_zache_x $_zache_why; nothing is kept, and the function runs at each call"
        return 0
    fi
    local _zache_data=${(l:10::0:)#_zache_call_code}$_zache_script$_zache_call_code
    _zache_rec_write call $_zache_call_key v $_zache_call_line \
        "$_zache_call_said" "$_zache_data"
    return 0
}

# ======================================================================
# part: files
# ======================================================================

# Makes FILE, empty, only when nothing has its name: 1, with the system's
# reason, when something has or it cannot be made.
_zache_file_make() {
    emulate -LR zsh -o no_multibyte -o no_aliases -o no_clobber -o local_options -o local_traps
    : > $1
}

# Makes PREFIX<n>, a new file at the first <n> free, holding DATA; its path in
# the caller's `_zache_made`. 1 when it cannot be made, the system's line in
# `_zache_why`; 2 when it was written short, and is removed. Two writers can
# share a pid: containers sharing a home, or two writes in one shell.
#
# A name whose `.zwc` exists is passed over: zcompile would write over it.
# Redirection, not sysopen, which zsh 5.9 hands its internal form of a path:
# most CJK names fail.
_zache_file_new() {
    local -i _zache_try=0
    local -a _zache_size
    _zache_why=
    while (( _zache_try < 10000 )); do
        _zache_made=$1$(( ++_zache_try ))
        [[ ! ( -e $_zache_made.zwc || -L $_zache_made.zwc ) ]] || continue
        _zache_file_make $_zache_made 2>/dev/null && break
        [[ ! ( -e $_zache_made || -L $_zache_made ) ]] || continue
        # Again, for the system's line.
        _zache_why=$( { _zache_file_make $_zache_made } 2>&1 ) || return 1
        break
    done
    (( _zache_try < 10000 )) || return 1
    (( $# > 1 )) || return 0
    # Past `ulimit -f`, a builtin's write would end the user's shell.
    trap '' XFSZ
    if { (( $# < 3 )) || builtin zf_chmod -- $3 $_zache_made } 2>/dev/null &&
       { print -rn -- "$2" >> $_zache_made } 2>/dev/null; then
        # The size is read back, as a write cut short reports no error: by zstat
        # where it is loaded (on), as `wc` costs a fork.
        { builtin zstat -A _zache_size +size -- $_zache_made } 2>/dev/null ||
            _zache_size=(${$( { command wc -c < $_zache_made } 2>/dev/null )//[^0-9]/})
        [[ ${_zache_size[1]-} != $#2 ]] || return 0
    fi
    _zache_file_rm $_zache_made
    return 2
}

# Puts `_zache_made` at TARGET by a rename. 1 when it cannot, the system's line
# in `_zache_why`; the new file is then removed.
_zache_file_place() {
    # The rename would move it into a directory.
    if [[ -d $1 ]]; then
        _zache_why='it is a directory'
    elif _zache_file_move $_zache_made $1; then
        return 0
    fi
    _zache_file_rm $_zache_made
    return 1
}

# By zsh/files' builtin where one is loaded, as a program costs a fork; by the
# program where it is not, or fails, for the system's line. In braces, as a
# builtin that is missing is told before its own redirection.
_zache_file_move() {
    { builtin zf_mv -f -- $1 $2 } 2>/dev/null || _zache_why=$(command mv -f -- $1 $2 2>&1)
}

_zache_file_rm() {
    { builtin zf_rm -f -- "$@" || command rm -f -- "$@" } 2>/dev/null
}

# ======================================================================
# part: text
# ======================================================================

# 2, told, when zache is off, for a command that is about the store.
_zache_needs_store() {
    [[ -z $_zache_part ]] || return 0
    print -ru2 -- "zache: $_zache_cmd: off: $_zache_off"
    return 2
}

# The line of bad usage, VALUE quoted after it; 3.
_zache_usage() {
    local _zache_q=
    (( $# < 3 )) || _zache_quote "$3"
    print -ru2 -- "zache: $1: $2${_zache_q:+ $_zache_q}"
    return 3
}

# VALUE for the terminal, in the caller's `_zache_q`. `(q+)` is from zsh 5.3;
# expanding it before is an error.
_zache_quote() {
    if [[ $ZSH_VERSION == (5.<3->*|<6->*) ]]; then
        _zache_q=${(q+)1}
    else
        _zache_q=${(q)1}
    fi
}

# 32-bit FNV-1a of TEXT, in the caller's `_zache_digest`.
_zache_hash() {
    local _zache_c
    local -i _zache_sum=2166136261
    for _zache_c in ${(s::)1}; do
        (( _zache_sum = ((_zache_sum ^ #_zache_c) * 16777619) & 0xffffffff ))
    done
    _zache_digest=${(L)${(l:8::0:)$(( [##16] _zache_sum ))}}
}

# Tells each text once a shell; status repeats them.
_zache_tell() {
    (( ! ${_zache_told[(Ie)$1]} )) || return 0
    _zache_told+=("$1")
    print -ru2 -- "zache: $1"
}

# ======================================================================
# part: load
# ======================================================================

# Makes the definitions of functions/NAME, once a shell.
_zache_defs() {
    [[ ${_zache_fn_loaded[$1]-} != called ]] || return 0
    _zache_load $1 || return 2
    _zache_fn_loaded[$1]=called
}

# Runs FUNCTION of functions/FILE.
_zache_from() {
    _zache_defs $1 || return 2
    "${@[2,-1]}"
}

# Loads functions/NAME at its first need and calls it. A file of another build
# means zache was updated under this shell: the shell then loads no more of them
# (the go-off state), 2.
#
# By `builtin`, as zinit defines its own autoload while it loads.
_zache_load() {
    local _zache_q
    if [[ -n $_zache_go_off_why ]]; then
        _zache_go_off "$_zache_go_off_why"
        return 2
    fi
    # The config may have defined or autoloaded this name itself.
    if [[ -z ${_zache_fn_loaded[$1]-} ]]; then
        if [[ ! -r $_zache_plugin/functions/$1 ]]; then
            _zache_quote $_zache_plugin/functions/$1
            _zache_enter_go_off "cannot read zache's own file: $_zache_q"
            return 2
        fi
        builtin unfunction -- $1 2>/dev/null || :
        # By fpath, as zsh 5.0 autoloads no path; its own frame, as what is
        # loaded may change the shell's.
        if ! () {
            local -a fpath
            fpath=($_zache_plugin/functions)
            builtin autoload -Uz +X $1
        } $1; then
            _zache_enter_go_off $_zache_updated_why
            return 2
        fi
        _zache_fn_loaded[$1]=loaded
    fi
    local -i _zache_stale=0
    "$@" && return 0
    local -i _zache_status=$?
    (( _zache_stale )) || return $_zache_status
    _zache_enter_go_off $_zache_updated_why
    return 2
}

# `zache compile`, by its source and with nothing else of zache's, as it mends
# `.zwc` files of two builds, which stop all the rest.
_zache_compile() {
    emulate -LR zsh -o no_multibyte -o extended_glob -o no_aliases -o local_options -o local_traps
    local _zache_source=$_zache_plugin/functions/zache-compile _zache_text= _zache_q
    [[ ! -r $_zache_source ]] || _zache_text=$(<$_zache_source)
    # Its last line, so a file cut short runs nothing.
    if [[ $_zache_text != *$'\nreturn $_zache_failed' ]]; then
        _zache_quote $_zache_source
        print -ru2 -- "zache: compile: cannot read zache's own file: $_zache_q"
        return 2
    fi
    {
        eval "_zache_compile_run() {"$'\n'$_zache_text$'\n'"}" || return 2
        _zache_compile_run $_zache_plugin "$@"
    } always {
        builtin unfunction -- _zache_compile_run 2>/dev/null
    }
}

# From here on no file of functions/ loads, so one shell never mixes two
# versions. The definitions made by `_zache_defs` go on, being of the lib's
# build; a tool, loaded or not, is refused.
_zache_enter_go_off() {
    _zache_go_off_why=$1
    _zache_go_off "$1"
}

# Tells the off line, and keeps it for the tools and Tab to repeat.
_zache_go_off() {
    _zache_off=$1
    print -ru2 -- "zache: off: $1"
}

# ======================================================================
# part: start
# ======================================================================

# Judges the store, and puts its completions on fpath; or goes off, undoing what
# an earlier init set. Off is a mode: always 0, and for the shell's life.
_zache_init() {
    emulate -LR zsh -o no_multibyte -o extended_glob -o no_aliases -o local_options -o local_traps
    # Ones inherited from a parent shell must not outlive an init that ends off.
    unset ZACHE_COMPLETION_DIR ZACHE_COMPDUMP
    typeset -g +x _zache_part= _zache_off=
    if [[ -n ${ZACHE_DISABLE-} ]]; then
        _zache_off='ZACHE_DISABLE is set'
    elif [[ -n $_zache_store_loaded ]]; then
        if _zache_init_store; then
            # The last `.zwc` a compile makes.
            [[ $_zache_plugin/lib/zache-command.zsh.zwc -nt $_zache_plugin/lib/zache-command.zsh ]] ||
                _zache_compile_load
            return 0
        fi
    elif [[ $ZSH_VERSION != (5.<8->*|<6->.*) ]]; then
        _zache_go_off "zsh $ZSH_VERSION is older than 5.8, the oldest zache keeps its promises on"
    elif [[ -n $_zache_stale ]]; then
        _zache_enter_go_off $_zache_updated_why
    else
        _zache_go_off "cannot read zache's own file: $_zache_here/lib/zache-store.zsh"
    fi
    # An earlier init's or, from a parent's exported FPATH, another shell's.
    fpath=("${(@)fpath:#${~_zache_comp_place}}")
    return 0
}

() {
    emulate -LR zsh -o no_multibyte -o extended_glob -o no_aliases -o local_options -o local_traps
    trap - ZERR
    typeset -g +x _zache_plugin=$_zache_here
    # A call reads these unset, and the environment could set them.
    unset _zache_call_words _zache_parse_only _zache_brew _zache_obs_code _zache_rec_code _zache_around _zache_read
    # An exported one is the environment's, not an earlier load's.
    [[ ${(t)_zache_part-} != *-export* ]] || unset _zache_part
    typeset -g +x _zache_part=${_zache_part-} _zache_off= _zache_store_loaded= _zache_no_compile=

    # A reload drops the files an earlier load brought in, or an updated zache
    # would run old ones.
    if [[ ${(t)_zache_fn_loaded-} == association* ]] &&
        (( ${#_zache_fn_loaded} )); then
        builtin unfunction -- ${(k)_zache_fn_loaded} 2>/dev/null || :
    fi
    # zache's files in this shell: `loaded` as a function, or `called` once to
    # make its definitions.
    typeset -gA +x _zache_fn_loaded
    _zache_fn_loaded=()
    typeset -g +x _zache_go_off_why=
    typeset -g +x _zache_updated_why='zache was updated on disk since this shell loaded it; start a new shell, or run zache compile with zache on if a new one tells this too'
    typeset -ga +x _zache_told
    _zache_told=()
    # The calls whose tool was not found, by command and name.
    typeset -gA +x _zache_missed
    _zache_missed=()
    typeset -g +x _zache_comp_dump=dump/zcompdump
    # A partition's comp/, as `_zache_init_partition` names it; a year is no format.
    typeset -g +x _zache_comp_place='*/<1-99>-[^/]##-[^/]##-<->.<->[^/]#/comp'
    # A style not set means zsh/zutil may not be loaded; zache does not load it.
    typeset -gi +x _zache_use_hash=0
    if zmodload -e zsh/zutil && builtin zstyle -t ':zache:' use-hash; then
        _zache_use_hash=1
    fi
}
