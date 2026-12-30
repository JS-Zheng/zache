# scratch_loaded NAME [off]: 2 with a line unless the copy just sourced is
# on (or off by ZACHE_DISABLE alone): a copy that went off by accident
# would answer every probe alike.
scratch_loaded() {
    local err=$(<$HOME/scratch-load.err)
    if [[ ${2-} == off ]]; then
        if [[ -n $err ]] || (( ${+functions[_zache_rec_read]} )) ||
           [[ ${_zache_off-} != 'ZACHE_DISABLE is set' ]]; then
            print -ru2 -- "$1: the copy did not load off as asked: ${err:-off: ${_zache_off-}}"
            return 2
        fi
        return 0
    fi
    zache status >/dev/null 2>&1
    if [[ -n $err ]] || [[ ${_zache_fn_loaded[zache-failure]-} != called ]] || [[ -n ${_zache_off-} ]]; then
        print -ru2 -- "$1: the copy did not load as asked: ${err:-off: ${_zache_off-}}"
        return 2
    fi
    return 0
}
