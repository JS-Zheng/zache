# zache: a cache for the setup code your tools print.
#
# Parsed under the user's aliases, so every command word is quoted, and the rest
# is sourced with aliases off. Off (ZACHE_DISABLE, or a zsh below 5.8, where
# 5.0 cannot even parse the store's code) lib/zache-store.zsh is not read. multibyte
# is named because `source` must not run in a no_multibyte frame: see the top
# of lib/zache-command.zsh.
() {
    # The options -L sets are named: zsh 5.0 lets -o undo them.
    'builtin' 'emulate' '-LR' 'zsh' '-o' 'multibyte' '-o' 'no_aliases' '-o' 'local_options' '-o' 'local_traps'
    'builtin' 'trap' '-' 'ZERR'
    # _zache_stale is set by a file of another build.
    'builtin' 'local' "_zache_here=${(%):-%x}" '_zache_stale='
    # `%x` rewrites bytes the locale cannot print; the trace does not, but
    # needs a module.
    'builtin' 'test' '-f' "$_zache_here" || _zache_here=${funcsourcetrace[1]%:*}
    _zache_here=${_zache_here:A:h}
    'builtin' 'source' "$_zache_here/lib/zache-command.zsh" || 'builtin' 'return'
    # An expansion, as an `if` is a word an alias could replace.
    'builtin' 'test' '-n' "${ZACHE_DISABLE-}${ZSH_VERSION:#(5.<8->*|<6->.*)}" ||
        'builtin' 'source' "$_zache_here/lib/zache-store.zsh"
    # Unquoted is safe: no alias expands in an arithmetic test or a value.
    (( _zache_build == 303963428 && ! _zache_stale )) ||
        'builtin' 'source' "$_zache_here/functions/zache-reload"
    '_zache_init'
    (( ${fpath[(Ie)$_zache_here]} )) || fpath+=("$_zache_here")
}
