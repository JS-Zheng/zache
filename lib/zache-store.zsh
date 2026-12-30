# The store: the state a record is judged by, records, what a miss keeps, and
# the store's place and trust. Sourced by zache.plugin.zsh after
# lib/zache-command.zsh, whose rules hold here too, unless zache is off.
# Refuses a zache-command.zsh of another build.
[[ ${_zache_build-} == 303963428 ]] || { _zache_stale=1; return 2 }

# Part of the partition's name. Raise it at any change to the bytes the record
# of an existing call holds, its state line's among them, or to what they mean.
typeset -g +x _zache_format=1

# Ranges, not [:alnum:], which depends on the locale.
typeset -g +x _zache_name_chars='A-Za-z0-9_.+-'
typeset -g +x _zache_name_part="([${_zache_name_chars}]##~[.-]*)"

# ======================================================================
# part: files
# ======================================================================

# What tells FILE from any other, or from itself once changed, in the caller's
# `_zache_id`: inode, size and time; `-` when it is not there.
_zache_file_id() {
    local -a _zache_nums
    if [[ -e $1 ]] && builtin zstat -A _zache_nums -F '%s.%N' -- $1; then
        _zache_id="$_zache_nums[2] $_zache_nums[8] $_zache_nums[10]"
    else
        _zache_id=-
    fi
}

# ======================================================================
# part: store
# ======================================================================

# run/<key>           records: r output, p --path, f --source, x failure
# run_src/            files kept by --path and --source
# call/<key>
# comp/<_name>        completions, on fpath; `.<_name>` a kept failure
# comp/+<path>        a --at's record, `/` spelt +s and `+` +p
# dump/               compinit's dump
# bundle/+<ino>.<name>  a bundle's record, <ino> its file's directory's
# bundle/update         replaced by each `bundle update`, for all
# bundle/update.<name>  the same, for the bundles of one name
# tmp/                files being written

# Each owner's directories, `_zache_<owner>_dirs`, also read by that built name
# in zache-records's `_zache_cli_judge`.
typeset -ga +x _zache_store_dirs=(tmp) _zache_bundle_dirs=(bundle)

# 0 when each PART/NAME is absent or a directory (a symlink to one too: only
# this user can have put it there). -m makes an absent one, and is 0 too when
# it could not: a writer looks again.
#
# Another shell may make the directory at any moment, so each NAME is judged by
# one stat, and looked at again when absent. The second look uses no zstat,
# which the config may have unloaded.
_zache_store_dir() {
    local _zache_make= _zache_parent _zache_sub
    local -a _zache_mode
    if [[ $1 == -m ]]; then
        _zache_make=1
        shift
    fi
    _zache_parent=$1
    [[ -n $_zache_parent ]] || return 1
    shift
    for _zache_sub; do
        if ! builtin zstat -A _zache_mode +mode -- \
            $_zache_parent/$_zache_sub 2>/dev/null; then
            if [[ -n $_zache_make ]]; then
                # A module that cannot load is told by the write that follows.
                zmodload -F zsh/files b:zf_mkdir 2>/dev/null &&
                    builtin zf_mkdir -m 700 -- $_zache_parent/$_zache_sub 2>/dev/null &&
                    continue
            fi
            if ! builtin zstat -A _zache_mode +mode -- \
                $_zache_parent/$_zache_sub 2>/dev/null; then
                [[ -d $_zache_parent/$_zache_sub ||
                   ! ( -e $_zache_parent/$_zache_sub ||
                       -L $_zache_parent/$_zache_sub ) ]] || return 1
                continue
            fi
        fi
        (( (_zache_mode[1] & 8#170000) == 8#040000 )) || return 1
    done
}

# Loads the writing features once a shell. By feature: a plain `zmodload
# zsh/files` would turn the user's rm, mv and mkdir into builtins.
typeset -ga +x _zache_write_tools=(chmod mkdir mv rm)
_zache_store_writes() {
    (( _zache_writes )) && return 0
    zmodload -F zsh/files b:zf_$^_zache_write_tools 2>/dev/null &&
        zmodload -F zsh/system p:sysparams 2>/dev/null &&
        _zache_writes=1
}

# Publishes DATA as DIR/NAME: written in tmp/, then renamed over. No lock is
# needed, as shells publishing one state write the same output. The words of the
# caller's `_zache_around` run the rename. 1, told.
_zache_store_publish() {
    local _zache_made _zache_why
    _zache_store_new "$@" && $_zache_around _zache_store_place $1 $2
}

# The first half: DATA in a file of tmp/, in the caller's `_zache_made`, to be
# DIR/NAME. 1, told in full, when the store takes no such file.
_zache_store_new() {
    local _zache_in= _zache_f
    _zache_why=
    if ! _zache_store_dir -m "$_zache_part" $1; then
        _zache_in=$1
    elif [[ -d $_zache_part/$1/$2 ]]; then
        _zache_in=$1/$2
    elif ! _zache_store_writes; then
        _zache_from zache-failure _zache_writes_line
        return 1
    elif [[ ! -d $_zache_part/$1 ]]; then
        _zache_in=$1
    elif ! _zache_store_dir -m "$_zache_part" tmp || [[ ! -d $_zache_part/tmp ]]; then
        _zache_in=tmp
    else
        # `<host>.<pid>.<n>`, by its writer's pid and never its age: a paused
        # writer keeps its file.
        if (( ! _zache_tmp_cleaned )); then
            _zache_tmp_cleaned=1
            for _zache_f in $_zache_part/tmp/${(b)_zache_tmp_host}.<->.*(N.U,N/U); do
                builtin kill -0 ${${_zache_f:t}[$#_zache_tmp_host+2,-1]%%.*} 2>/dev/null ||
                    builtin zf_rm -rf -- $_zache_f 2>/dev/null || :
            done
        fi
        ! _zache_file_new $_zache_part/tmp/$_zache_tmp_host.$sysparams[pid]. "$3" 600 ||
            return 0
        _zache_in=tmp
    fi
    _zache_from zache-failure _zache_store_failed $_zache_part/$_zache_in
}

# The second half. 1, told, with nothing changed.
_zache_store_place() {
    _zache_file_place $_zache_part/$1/$2 ||
        _zache_from zache-failure _zache_store_failed $_zache_part/$1
}

# 0 when no other user can replace the directory stat'ed in `_zache_stat`:
# `own`, one zache writes in, or `parent`, one above it, which may be sticky or
# root's. A group's write is allowed: the user chose the group. `closed`, a
# partition, is closed to all others, so nothing inside needs judging.
_zache_dir_safe() {
    if [[ $1 == closed ]]; then
        (( _zache_stat[uid] == EUID && !(_zache_stat[mode] & 8#077) ))
    elif [[ $1 == own ]]; then
        (( _zache_stat[uid] == EUID && !(_zache_stat[mode] & 8#002) ))
    else
        (( (_zache_stat[uid] == EUID || _zache_stat[uid] == 0) &&
           ((_zache_stat[mode] & 8#1000) ||
            !((_zache_stat[mode] & 8#002) ||
              (_zache_stat[uid] == 0 && (_zache_stat[mode] & 8#020)))) ))
    fi
}

# Says in the caller's `_zache_why` that WHAT is wrong with the directory PATH,
# one zache makes.
_zache_dir_why() {
    _zache_why="$1: ${(q+)2}; remove it, and zache makes the directory again"
}

# ======================================================================
# part: record
# ======================================================================

# Publishes a record of TYPE as DIR/NAME, for the state LINE and the call SAID.
# With FIRST, a completion's first line, the header follows it as a comment.
#
# A record is its header, then its body:
#   <type> <LINE's length> <SAID's> <the body's> <LINE><SAID>\n
# each length 10 digits, so a reader finds every part by its place and none by
# a search, and a record cut short is seen.
_zache_rec_write() {
    local _zache_first=
    (( $# < 7 )) || _zache_first=$7$'\n# zache '
    _zache_store_publish $1 $2 \
        "$_zache_first$3 ${(l:10::0:)#4} ${(l:10::0:)#5} ${(l:10::0:)#6} $4$5"$'\n'"$6"
}

# Reads and validates record DIR/NAME: 0 valid, 1 absent or unreadable, 2 not
# valid. Sets
#   _zache_rec_buf      the record, a completion's without its body
#   _zache_rec_type     its type
#   _zache_rec_state    its state line
#   _zache_rec_body_at  the bytes before its body, which a run's hit copies once
#   _zache_rec_body     the body of one that names or tells something: x p f b
#   _zache_rec_code, _zache_rec_script  a call's body
#
# A completion is a file compinit reads: its first line, then the record behind
# `# zache `, whose body is not read here.
_zache_rec_read() {
    local _zache_chunk _zache_file=$_zache_part/$1/$2
    local -i _zache_got _zache_n _zache_ask=65536
    local -a _zache_head
    _zache_rec_buf= _zache_rec_type= _zache_rec_state= _zache_rec_body=
    [[ -e $_zache_file ]] || return 1
    [[ $1$2 != comp[^.]* ]] || _zache_ask=1024
    {
        builtin sysread -s $_zache_ask -c _zache_got _zache_rec_buf
        if (( _zache_ask == 1024 )); then
            [[ $_zache_rec_buf[1,9] == ${~_zache_compdef_start} ]] || return 2
            # No index by pattern, (SB) or (i): zsh counts there some bytes over
            # 0x7f, in UTF-8 text, as two.
            while _zache_n=${#_zache_rec_buf[(f)1]}
                  (( _zache_n == $#_zache_rec_buf )); do
                builtin sysread -s 65536 _zache_chunk || return 2
                _zache_rec_buf+=$_zache_chunk
            done
            _zache_n+=9
            if (( $#_zache_rec_buf < _zache_n + 35 )) &&
               builtin sysread -s 4096 _zache_chunk; then
                _zache_rec_buf+=$_zache_chunk
            fi
            [[ $_zache_rec_buf[_zache_n-7,_zache_n] == '# zache ' ]] || return 2
            _zache_rec_buf=${_zache_rec_buf:$_zache_n}
            builtin zstat -A _zache_head -f 0 +size || return 2
            _zache_got=$(( _zache_head[1] - _zache_n ))
        else
            # Each full read doubles what is held and asked for.
            while (( _zache_got == _zache_ask )) &&
                  builtin sysread -s $_zache_got -c _zache_n _zache_chunk; do
                _zache_rec_buf+=$_zache_chunk
                (( _zache_got += _zache_n, _zache_ask *= 2 ))
            done
        fi
        # Its type and three lengths.
        _zache_head=(${(s: :)_zache_rec_buf[1,35]})
        [[ $#_zache_head -eq 4 && $_zache_head[2]$_zache_head[3]$_zache_head[4] == <-> ]] ||
            return 2
        (( _zache_rec_body_at = 36 + 10#$_zache_head[2] + 10#$_zache_head[3],
           _zache_got == _zache_rec_body_at + 10#$_zache_head[4] )) || return 2
        if (( $#_zache_rec_buf < _zache_rec_body_at )) &&
           builtin sysread -s $(( _zache_rec_body_at - $#_zache_rec_buf )) _zache_chunk; then
            _zache_rec_buf+=$_zache_chunk
        fi
    } < $_zache_file || return 1
    _zache_rec_type=$_zache_head[1]
    case $1/$2:$_zache_rec_type in
        (run/*:r|comp/[^.]*:c|bundle/*:b) ;;
        (run/*:x|comp/.*:x) _zache_rec_body=${_zache_rec_buf:$_zache_rec_body_at} ;;
        (run/*:[pf])
            # `NAME SIZE [SIZE of its .zwc]`: a file in run_src/, whole while
            # it has that size.
            _zache_rec_body=${_zache_rec_buf:$_zache_rec_body_at}
            local -a _zache_kept _zache_size
            _zache_kept=(${(s: :)_zache_rec_body})
            [[ $_zache_kept[1] != (|*/*|.|..) && $_zache_rec_type$#_zache_kept == (p2|f3) &&
               $_zache_kept[2] == <-> ]] || return 2
            _zache_file=$_zache_part/run_src/$_zache_kept[1]
            [[ -f $_zache_file ]] &&
                builtin zstat -A _zache_size +size -- $_zache_file &&
                (( _zache_size[1] == 10#$_zache_kept[2] )) || return 2
            [[ $_zache_rec_type == p ]] || {
                [[ $_zache_kept[3] == <-> && -f $_zache_file.zwc ]] &&
                    builtin zstat -A _zache_size +size -- $_zache_file.zwc &&
                    (( _zache_size[1] == 10#$_zache_kept[3] ))
            } || return 2
            ;;
        # Body: `<code length, 10 digits><script><code>`, the script zache-call's
        # lines that restore the variables. The code comes last because zsh
        # walks a string to reach an offset.
        (call/*:v)
            _zache_chunk=$_zache_rec_buf[_zache_rec_body_at+1,_zache_rec_body_at+10]
            [[ $_zache_chunk == <-> ]] || return 2
            (( _zache_n = _zache_got - 10#$_zache_chunk,
               _zache_n >= _zache_rec_body_at + 10 )) || return 2
            _zache_rec_script=$_zache_rec_buf[_zache_rec_body_at+11,_zache_n]
            _zache_rec_code=$_zache_rec_buf[_zache_n+1,_zache_got]
            ;;
        (*) return 2 ;;
    esac
    _zache_rec_state=$_zache_rec_buf[36,35+10#$_zache_head[2]]
}

# ======================================================================
# part: observe
# ======================================================================

# Takes the display attributes (-L -R -Z -l -u) off NAME, so it reads as last
# assigned; `_zache_back` gets the options that restore them, and `_zache_value`,
# when it is cut to a width, the value justified by characters, as a function
# reads it, which fills the width.
_zache_display_off() {
    # Not nested: inside `(s:-:)`, `(Pt)` gives the value.
    local _zache_x _zache_type=${(Pt)1}
    local -a _zache_words=(${(s:-:)_zache_type})
    local -i _zache_width=0
    [[ $_zache_type != *-(left|right_blanks|right_zeros)(-*|) ]] ||
        () {
            emulate -LR zsh -o multibyte -o no_aliases
            _zache_value=${(P)1} _zache_width=${#_zache_value}
        } $1
    _zache_back=()
    (( ${_zache_words[(Ie)lower]} )) && _zache_back+=(-l)
    (( ${_zache_words[(Ie)upper]} )) && _zache_back+=(-u)
    for _zache_x in left:L right_blanks:R right_zeros:Z; do
        (( ${_zache_words[(Ie)${_zache_x%:*}]} )) &&
            _zache_back+=(-${_zache_x#*:}$_zache_width)
    done
    (( ! $#_zache_back )) || typeset -g +L +R +Z +l +u -- $1
}

# What the variable NAME is to who reads it, in the caller's `_zache_shown`, for
# the cases `_zache_observe` leaves here.
#
# A producer sees only the environment: `-`, or the text as last assigned, after
# `l=`, `u=` or `=` for its case, as zsh applies display justification on read,
# not in the environment. zsh 5.9 breaks on some non-ASCII text when it converts
# bytes, so none is converted.
#
# Call's function sees the variable itself: its type and `unset`; or its type,
# `-` or the text as last assigned when the value may be cut, and the value's
# words, a float's also with its 17 digits. An association's keys are sorted, as
# their order means nothing.
_zache_observe_var() {
    local _zache_type=${(Pt)1} _zache_raw=- _zache_k _zache_value
    local -a _zache_back _zache_w
    local -A _zache_pairs
    _zache_shown=-
    [[ $_zache_cmd == call || $_zache_type == (scalar|integer|float)*-export(-*|) ]] || return 0
    # Reading its text would assign it.
    if (( ! ${(P)+1} )); then
        [[ $_zache_cmd != call ]] || _zache_shown="${(qqqq)_zache_type} unset"
        return 0
    fi
    case $_zache_type in
        (association*)
            _zache_pairs=("${(@Pkv)1}")
            for _zache_k in "${(@Pok)1}"; do
                _zache_w+=("$_zache_k" "${_zache_pairs[(e)$_zache_k]}")
            done
            ;;
        (array*) _zache_w=("${(@P)1}") ;;
        (*)
            _zache_display_off $1
            if (( $#_zache_back )); then
                _zache_raw=+${(P)1}
            else
                _zache_value=${(P)1}
            fi
            _zache_w=("$_zache_value")
            if [[ $_zache_cmd != call ]]; then
                _zache_shown="=${(P)1}"
                (( ! ${_zache_back[(I)-u]} )) || _zache_shown=u$_zache_shown
                (( ! ${_zache_back[(I)-l]} )) || _zache_shown=l$_zache_shown
                _zache_shown=${(qqqq)_zache_shown}
            fi
            (( ! $#_zache_back )) || typeset -g $_zache_back -- $1
            [[ $_zache_cmd == call ]] || return 0
            # The options stand for the value of one converted.
            [[ $_zache_type != *-(lower|upper)(-*|) ]] || _zache_w=("$_zache_back")
            ;;
    esac
    [[ $_zache_raw == - ]] || _zache_raw=${(qqqq)_zache_raw}
    _zache_shown="${(qqqq)_zache_type} $_zache_raw ${(j: :)${(@qqqq)_zache_w}}"
    # A float reads rounded to its precision.
    [[ $_zache_type != float* ]] || _zache_shown+=" ${(qqqq)$(( $1 ))}"
}

# ======================================================================
# part: miss
# ======================================================================

typeset -ga +x _zache_run_dirs=(run run_src) _zache_call_dirs=(call) _zache_comp_dirs=(comp)

# Keeps the output as a file for --path and --source, then publishes the record
# that names it; sets the caller's `_zache_src_file`.
#
# The name holds a hash of the state, so a path a shell holds never changes its
# content. Files of other states stay for that reason, until clean.
#
# Returns 1 when a write fails, told; 2 when --source's output is no zsh code.
_zache_run_keep() {
    local _zache_name _zache_text _zache_digest _zache_made _zache_why
    local -a _zache_zwc_size
    _zache_hash "$_zache_req_form $_zache_obs_line"
    _zache_name=$_zache_req_name@$_zache_digest
    _zache_text="$_zache_name $#_zache_out"
    _zache_store_new run_src $_zache_name "$_zache_out" || return 1
    if [[ $_zache_req_form == f ]]; then
        _zache_zwc_make $_zache_name || return
        _zache_text+=" $_zache_zwc_size[1]"
    fi
    _zache_store_place run_src $_zache_name || return 1
    _zache_rec_write run $_zache_req_name $_zache_req_form $_zache_obs_line "$_zache_said" $_zache_text ||
        return 1
    _zache_src_file=$_zache_part/run_src/$_zache_name
    return 0
}

# Compiles the output in `_zache_made`, to be run_src/NAME, and publishes the
# `.zwc`, its size in `_zache_zwc_size`; first, as `source` takes a newer `.zwc`
# over an older text or none. Until it is whole nothing at the name changes.
#
# Returns 1 when a write fails, told; 2 when the output is no zsh code.
_zache_zwc_make() {
    # A `.zwc` serves only a file of the name it was compiled from, so in a
    # directory; `_zache_file_new` passes over this name while it is there.
    local _zache_dir=$_zache_made.zwc _zache_failed=$_zache_part/tmp
    local -i _zache_st=1
    {
        if ! builtin zf_mkdir -m 700 -- $_zache_dir 2>/dev/null; then
            :
        # It fails for a name run_src/ would not take either.
        elif ! _zache_file_move $_zache_made $_zache_dir/$1; then
            _zache_failed=$_zache_part/run_src
        # In a subshell, which an interrupt ends at once. By relative names: zsh
        # 5.9's zcompile hands the system its internal form of a path, which fails
        # for most CJK names, and the `.zwc` holds the name given, so its size,
        # which the record states, is every shell's.
        elif ! () {
                emulate -LR zsh -o multibyte -o no_aliases
                ( builtin cd -q -- $1 && builtin zcompile -U out $2 )
              } $_zache_dir $1 2>/dev/null; then
            # zcompile's status is one for both; parsed again only here.
            _zache_code_parses "$_zache_out" || _zache_st=2
        elif _zache_zwc_whole $_zache_dir/out.zwc; then
            _zache_failed=$_zache_part/run_src
            _zache_file_move $_zache_dir/out.zwc $_zache_part/run_src/$1.zwc &&
                _zache_file_move $_zache_dir/$1 $_zache_made && _zache_st=0
        fi
    } always {
        # On an interrupt too.
        builtin zf_rm -rf -- $_zache_dir 2>/dev/null
    }
    (( _zache_st )) || return 0
    builtin zf_rm -f -- $_zache_made 2>/dev/null
    (( _zache_st == 2 )) || _zache_from zache-failure _zache_store_failed $_zache_failed
    return $_zache_st
}

# 0 when TEXT is zsh code. Assigning a function parses it and runs nothing; an
# empty one, or only comments, is no function without the `:`.
_zache_code_parses() {
    ( functions[_zache_parsed]=$':\n'"$1"
      (( ${+functions[_zache_parsed]} )) ) 2>/dev/null
}

# 0 when FILE, a `.zwc`, is whole: zcompile returns 0 on a full disk. The file
# holds two copies of the code, and header bytes 5-7 give one copy's length
# (`fdsetother`, zsh's Src/parse.c). Sets `_zache_zwc_size`.
_zache_zwc_whole() {
    local _zache_header= _zache_lo _zache_mid _zache_hi
    { builtin sysread -s 8 _zache_header <$1 } 2>/dev/null
    (( $#_zache_header == 8 )) || return 1
    builtin zstat -A _zache_zwc_size +size -- $1 2>/dev/null || return 1
    _zache_lo=${_zache_header[6]} _zache_mid=${_zache_header[7]} \
        _zache_hi=${_zache_header[8]}
    (( _zache_zwc_size[1] == 2 * (#_zache_lo + 256 * #_zache_mid + 65536 * #_zache_hi) ))
}

# Runs WORDS, which change what compinit's dump holds, a completion's name or
# its first line, with the dump removed on both sides, so the next compinit
# lists fpath again: before, as after it nothing would tell the next start that a
# killed one had left the dump; after, for a compinit that ran in between.
_zache_comp_change() {
    local -i _zache_st
    _zache_comp_dump_drop
    "$@"
    _zache_st=$?
    _zache_comp_dump_drop
    return $_zache_st
}

# A dump that cannot be removed is told, not a failure. The partition's goes also
# where the style names another, as a shell without the style reads it.
_zache_comp_dump_drop() {
    [[ -z ${_zache_style_compdump[1]-} ]] ||
        _zache_comp_dump_drop_own $_zache_style_compdump[1]
    local _zache_f=$_zache_part/$_zache_comp_dump
    [[ -d ${_zache_f:h} && -x ${_zache_f:h} && ! -e $_zache_f && ! -e $_zache_f.zwc ]] &&
        return 0
    _zache_store_writes || return 0
    # `zf_rm -f` returns 0 on a refusal.
    if ! _zache_store_dir "$_zache_part" ${_zache_comp_dump:h} ||
       [[ -e ${_zache_f:h} && ! -w ${_zache_f:h} ]]; then
        _zache_from zache-failure _zache_store_line ${_zache_f:h} || :
        return 0
    fi
    builtin zf_rm -f -- $_zache_f $_zache_f.zwc 2>/dev/null
    return 0
}

# The same for FILE, the user's own: only a dump goes, by the words compdump
# starts one with, whatever else the style may name.
_zache_comp_dump_drop_own() {
    local _zache_head=
    # `-f` first: opening a FIFO would block.
    [[ -f $1 ]] && { builtin sysread -s 7 _zache_head < $1 } 2>/dev/null
    [[ $_zache_head == '#files:' ]] && _zache_store_writes || return 0
    builtin zf_rm -f -- $1 $1.zwc 2>/dev/null
    [[ ! -e $1 ]] || _zache_from zache-failure _zache_dump_line $1 || :
}

# Publishes a completion with zache's header after its first line; for --at,
# writes the output alone at the path and the record in comp/. One of another
# state keeps serving when this fails, told, 2.
_zache_comp_keep() {
    local _zache_compdef _zache_old_first _zache_f
    local -a _zache_around
    _zache_compdef=${_zache_out[1,1024]%%$'\n'*}
    (( $#_zache_compdef < 1024 )) || _zache_compdef=${_zache_out%%$'\n'*}
    # The dump stays only when each first line it may hold is the new one: the
    # last this partition wrote, and for --at the path's, which others write
    # too. By sysread, as `read` depends on IFS. A user's path may be a FIFO,
    # which would block.
    for _zache_f in $_zache_part/comp/$_zache_req_name $_zache_req_at_path; do
        _zache_old_first=
        [[ -f $_zache_f ]] &&
            { { builtin sysread -s 1024 _zache_old_first } < $_zache_f } 2>/dev/null || :
        [[ ${_zache_old_first%%$'\n'*} == "$_zache_compdef" ]] ||
            _zache_around=(_zache_comp_change)
    done
    if [[ -n $_zache_req_at_path ]]; then
        # The path first, then its state, by the temporary file's stat before
        # the rename: another start may replace the file at any moment.
        local _zache_id _zache_made _zache_why _zache_put_path
        # The record will need it, and it spares the path's write a fork.
        _zache_store_writes || :
        _zache_from zache-write _zache_put_new completion $_zache_req_at "$_zache_out" ||
            return 2
        _zache_file_id $_zache_made
        # A directory there is refused, so nothing changes.
        [[ ! -d $_zache_req_at_path ]] || _zache_around=()
        $_zache_around _zache_from zache-write _zache_put_place completion $_zache_req_at || return 2
        # Told only outside a sourced file, so a start stays quiet.
        (( ${zsh_eval_context[(I)file(|code)]} )) ||
            print -ru2 -- "zache: completion: updated ${(q+)_zache_req_at}"
        # compinit does not list the record.
        _zache_around=()
        [[ $_zache_id != - ]] || return 0
        _zache_observe_at $_zache_id
    fi
    if ! _zache_rec_write comp $_zache_req_name c $_zache_obs_line "$_zache_said" \
        "${_zache_out:$#_zache_compdef+1}" $_zache_compdef; then
        [[ -z $_zache_req_at_path ]] || return 0
        # The store line is told once a shell, for the first of them.
        _zache_tell "completion: $_zache_req_key: not written"
        return 2
    fi
    [[ -e $_zache_part/comp/.$_zache_req_name ]] &&
        _zache_from zache-failure _zache_store_rm comp .$_zache_req_name
    return 0
}

# ======================================================================
# part: load
# ======================================================================

# For the tools: what two or more of them share.
_zache_cli_load() {
    _zache_defs zache-failure || return 2
    _zache_load zache-records || return 2
}

# ======================================================================
# part: start
# ======================================================================

# Judges the root's parent, the root and the partition, making what is missing.
# zache runs what the store holds, so whoever can replace a part of this path
# could run code in the user's shell. Returns 1, told.
_zache_store_trust() {
    local _zache_root=$1 _zache_partition=$2 _zache_dir _zache_what \
        _zache_tried= _zache_why
    local -A _zache_stat
    for _zache_dir in ${_zache_root:h} $_zache_root $_zache_partition; do
        case $_zache_dir in
            ($_zache_root:h) _zache_what="the store's parent directory" ;;
            ($_zache_root)   _zache_what="the store's root" ;;
            (*)       _zache_what="the store's directory for this host and zsh" ;;
        esac
        # -L: a symlink at the partition is refused, as the root's group may
        # have put it there.
        if ! builtin zstat -L -H _zache_stat -- $_zache_dir 2>/dev/null; then
            # A failed mkdir is judged as if found: starts race. The parent is
            # made only for the default root and only under this user's own
            # directory, so a root shell keeping the user's HOME never owns
            # ~/.cache.
            if [[ $_zache_dir == $_zache_root:h ]]; then
                [[ -n ${3-} ]] &&
                    builtin zstat -H _zache_stat -- $_zache_dir:h 2>/dev/null &&
                    (( _zache_stat[uid] == EUID )) &&
                    _zache_tried=1
            else
                _zache_tried=1
            fi
            if [[ -n $_zache_tried ]]; then
                if zmodload -F zsh/files b:zf_mkdir 2>/dev/null; then
                    builtin zf_mkdir -m 700 -- $_zache_dir 2>/dev/null
                else
                    _zache_tried=module
                fi
            fi
            if ! builtin zstat -L -H _zache_stat -- $_zache_dir 2>/dev/null; then
                if [[ $_zache_tried == module ]]; then
                    _zache_go_off "$_zache_what is missing, and zache cannot load zf_mkdir (zsh/files) to make it: ${(q+)_zache_dir}; use a zsh with its standard modules"
                else
                    _zache_go_off "$_zache_what is missing${_zache_tried:+ and cannot be made}: ${(q+)_zache_dir}; make it, or set zstyle ':zache:' dir to your own directory"
                fi
                return 1
            fi
        fi
        if (( (_zache_stat[mode] & 8#170000) != 8#040000 )); then
            _zache_what+=' is a symlink or not a directory'
            if [[ $_zache_dir == $_zache_root:h ]]; then
                _zache_why="$_zache_what: ${(q+)_zache_dir}; set zstyle ':zache:' dir to your own directory"
            else
                _zache_dir_why "$_zache_what" $_zache_dir
            fi
            _zache_go_off $_zache_why
            return 1
        fi
        case $_zache_dir in
            ($_zache_root:h)
                if ! _zache_dir_safe parent; then
                    _zache_go_off "$_zache_what may let another user replace the store: ${(q+)_zache_dir}; set zstyle ':zache:' dir to your own directory"
                    return 1
                fi
                ;;
            ($_zache_root)
                if ! _zache_dir_safe own; then
                    _zache_go_off "$_zache_what must be yours and writable by no other user outside its group: ${(q+)_zache_dir}; chmod o-w it if yours, else remove it, or set zstyle ':zache:' dir to your own directory"
                    return 1
                fi
                ;;
            (*)
                if ! _zache_dir_safe closed; then
                    _zache_go_off "$_zache_what must be yours and reachable by no one else: ${(q+)_zache_dir}; chmod 700 it if yours, else remove it"
                    return 1
                fi
                ;;
        esac
    done
}

_zache_init_store() {
    local _zache_dir _zache_xdg=xdg _zache_host _zache_partition
    _zache_init_shell && _zache_init_root && _zache_init_name &&
        _zache_init_compdump && _zache_init_partition || return 1
    _zache_part=$_zache_partition
}

_zache_init_shell() {
    # By feature: a plain `zmodload zsh/stat` hides /usr/bin/stat.
    local -i _zache_can_stat=0 _zache_can_read=0
    {
        zmodload -F zsh/stat b:zstat && _zache_can_stat=1
        zmodload -F zsh/system b:sysread && _zache_can_read=1
    } 2>/dev/null
    if (( ! _zache_can_stat || ! _zache_can_read )); then
        _zache_go_off 'cannot load zstat (zsh/stat) or sysread (zsh/system)'
        return 1
    fi
}

# 1, off, when the style NAME was given more than one of VALUES.
_zache_init_one() {
    (( $# > 2 )) || return 0
    _zache_go_off "the $1 style takes one value: ${(j: :)${(@q+)@[2,-1]}}"
    return 1
}

_zache_init_root() {
    _zache_init_one dir "${_zache_style_dir[@]}" || return
    # A relative XDG_CACHE_HOME is ignored, as its specification says.
    if [[ -n ${_zache_style_dir[1]-} ]]; then
        _zache_dir=$_zache_style_dir[1] _zache_xdg=
    elif [[ $_zache_load_xdg == /* ]]; then
        _zache_dir=$_zache_load_xdg/zache
    elif [[ $_zache_load_home == /* ]]; then
        _zache_dir=$_zache_load_home/.cache/zache
    else
        _zache_go_off "HOME is not an absolute path: ${(q+)_zache_load_home}"
        return 1
    fi
    if [[ $_zache_dir != /* || /$_zache_dir/ == */./* ||
          /$_zache_dir/ == */../* ]]; then
        _zache_go_off "the store's root must be absolute, without . or ..: ${(q+)_zache_dir}"
        return 1
    fi
}

_zache_init_name() {
    _zache_init_one host "${_zache_style_host[@]}" || return
    local _zache_what _zache_x
    _zache_host=${_zache_style_host[1]:-$_zache_load_host}
    for _zache_what _zache_x in host "$_zache_host" \
        version "$_zache_load_version"; do
        [[ $_zache_x == ${~_zache_name_part} ]] && continue
        if [[ $_zache_what == host ]]; then
            _zache_go_off "the host name has characters zache cannot use in a directory name: ${(q+)_zache_x}; set zstyle ':zache:' host to letters, digits or _ . + -, not starting with - or ."
        else
            _zache_go_off "the zsh version has characters zache cannot use in a directory name: ${(q+)_zache_x}; report it"
        fi
        return 1
    done
}

_zache_init_compdump() {
    _zache_init_one compdump "${_zache_style_compdump[@]}" || return
    [[ ${_zache_style_compdump[1]-} == (|/*) ]] && return 0
    _zache_go_off "the compdump style must be an absolute path: ${(q+)_zache_style_compdump[1]}"
    return 1
}

_zache_init_partition() {
    # Resolved once, so no symlink judged here can be swapped later. Slashes
    # are joined first, as zsh 5.9's `:P` keeps them on a path not yet made.
    _zache_dir=${${_zache_dir//\/##//}%/}
    # `/` would be its own parent.
    if [[ -z $_zache_dir ]]; then
        _zache_go_off "the store's root cannot be /"
        return 1
    fi
    # `:P` treats a dangling symlink differently in 5.8.1 and 5.9.
    if [[ -L $_zache_dir && ! -e $_zache_dir ]]; then
        _zache_go_off "the store's root is a symlink to nothing: ${(q+)_zache_dir}; make the directory it names"
        return 1
    fi
    # `:P` can give `//rest`, a network share on Cygwin and MSYS2.
    _zache_dir=${${_zache_dir:P}//\/##//}
    # zache-records's `_zache_cli_partitions` parses this name.
    _zache_partition=$_zache_dir/$_zache_format-$_zache_host-$_zache_arch-$_zache_load_version
    # Leads every state line, so a record copied to another partition misses.
    typeset -g +x _zache_ident=@$_zache_format:$_zache_host:$_zache_arch:$_zache_load_version
    _zache_store_trust $_zache_dir $_zache_partition $_zache_xdg || return 1
    # Made here because compinit silently writes no dump into a missing
    # directory. A refused comp/ still lets dump/ be made.
    [[ -d $_zache_partition/comp && -d $_zache_partition/${_zache_comp_dump:h} ]] ||
        _zache_store_dir -m "$_zache_partition" comp ${_zache_comp_dump:h} ||
        _zache_store_dir -m "$_zache_partition" ${_zache_comp_dump:h} || :
    typeset -g ZACHE_COMPLETION_DIR=$_zache_partition/comp
    # +x: a child shell without zache must not write its dump here. A framework's
    # ZSH_COMPDUMP is the user's to set, before or after this, and is not read.
    typeset -g +x ZACHE_COMPDUMP=${_zache_style_compdump[1]:-$_zache_partition/$_zache_comp_dump}
    # In front, and once: an exported FPATH (Homebrew's script exports it) may
    # hold it, or another zsh's. The whole pattern takes some 2 µs an entry, so
    # it is tried only where an entry ends as one of them does.
    (( ! ${fpath[(I)*/comp]} )) || fpath=("${(@)fpath:#${~_zache_comp_place}}")
    fpath=($ZACHE_COMPLETION_DIR "${fpath[@]}")
}

# Compiles zache in the start that finds it new or updated, so the next ones
# parse nothing; silently, and only where it is the user's to do: not a script's,
# nor in a directory another user owns or a package manager keeps read-only.
_zache_compile_load() {
    emulate -LR zsh -o no_multibyte -o extended_glob -o no_aliases
    trap - ZERR
    local _zache_x _zache_text
    local -a _zache_files _zache_times
    # Nor root's: its files are a system package's, whose update may keep older
    # times, and no other user could remove the `.zwc` left.
    [[ -o interactive && -z $_zache_no_compile && $EUID != 0 ]] || return 0
    ! zmodload -e zsh/zutil || builtin zstyle -T ':zache:' auto-compile || return 0
    for _zache_x in $_zache_plugin $_zache_plugin/lib $_zache_plugin/functions; do
        [[ -O $_zache_x && -w $_zache_x ]] || return 0
    done
    # An update may be under way: files changed just now, or of two builds. A time
    # to come would leave each `.zwc` older than its file, and every start compile.
    _zache_files=($_zache_plugin/zache.plugin.zsh $_zache_plugin/lib/zache-{command,store}.zsh
        $_zache_plugin/functions/zache-[a-z-]##(N))
    for _zache_x in mtime ctime; do
        builtin zstat -A _zache_times +$_zache_x -- $_zache_files 2>/dev/null || return 0
        _zache_times=(${(On)_zache_times})
        (( _zache_times[1] < ${(%):-%D{%s\}} - 10 )) || return 0
    done
    for _zache_x in ${_zache_files:#*/zache-(compile|reload)}; do
        { builtin sysread -s 65536 _zache_text < $_zache_x } 2>/dev/null
        [[ $_zache_text == *"$_zache_build"* ]] || return 0
    done
    # A failed fork is an error, which would end the caller's load too.
    { _zache_compile >/dev/null 2>&1 } always { TRY_BLOCK_ERROR=0 }
    return 0
}

() {
    emulate -LR zsh -o no_multibyte -o extended_glob -o no_aliases
    trap - ZERR
    typeset -gi +x _zache_tmp_cleaned=0 _zache_writes=0
    typeset -ga +x _zache_told_stores=()

    # Two names for file names, their other characters made `_`. CPUTYPE before
    # MACHTYPE, which is wrong under Rosetta.
    local _zache_cpu=${CPUTYPE-} _zache_x
    [[ -z $_zache_cpu || $_zache_cpu == unknown ]] && _zache_cpu=${MACHTYPE-}
    # Read now: a later `zache init` inside a function would see its locals.
    typeset -g +x _zache_load_host=${HOST%%.*} _zache_load_version=$ZSH_VERSION
    typeset -g +x _zache_load_xdg=${XDG_CACHE_HOME-} _zache_load_home=${HOME-}
    local -a _zache_spelled=()
    for _zache_x in "${_zache_load_host:-_}" "${_zache_cpu:-unknown}"; do
        _zache_x=${_zache_x//[^${~_zache_name_chars}]/_}
        [[ $_zache_x == ${~_zache_name_part} ]] || _zache_x=_$_zache_x
        _zache_spelled+=($_zache_x)
    done
    typeset -g +x _zache_tmp_host=${_zache_spelled[1][1,64]} _zache_arch=$_zache_spelled[2]

    # `-a`, as `-s` would join two values into one path.
    typeset -ga +x _zache_style_dir=() _zache_style_host=() _zache_style_compdump=()
    # Unset gives 1 or 2, which must not be the load's status.
    if zmodload -e zsh/zutil; then
        builtin zstyle -a ':zache:' dir _zache_style_dir || :
        builtin zstyle -a ':zache:' host _zache_style_host || :
        builtin zstyle -a ':zache:' compdump _zache_style_compdump || :
    fi
    typeset -g +x _zache_store_loaded=1
}
