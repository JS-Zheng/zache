# cli_options.zsh ROOT: prints `PLACE<TAB>OPTION` for each option zache's
# parsers take, asked of the parsers themselves.
#
# PLACE is the words before the option (`run`, `explain completion`). The
# candidates are every option word the docs, _zache and the code spell; one
# counts unless its line is a refusal. Loads a copy of the plugin, as
# `compile --clean` and `clean --all` really run.
emulate -L zsh -o extended_glob -o no_unset
. ${1:-.}/tests/lib/scratch_loaded.zsh
local root=$1 plug=$HOME/cli-options f place o err cmd
local -a listed places words candidates taken

for f in "${(@f)$(<$root/functions/zache-help)}"; do
    [[ $f == (#b)'_zache_commands=('(*)')' ]] && listed=(${(z)match[1]})
done
if (( ! $#listed )); then
    print -ru2 -- 'cli_options.zsh: no _zache_commands list in zache-help'
    exit 2
fi
places=(run completion call which brew 'brew shellenv' bundle status explain
    'explain completion' clean 'clean run' compile init help)
for cmd in $listed; do
    (( ${places[(I)$cmd(| *)]} )) && continue
    print -ru2 -- "cli_options.zsh: no place for the command $cmd"
    exit 2
done
for place in $places; do
    (( ${listed[(Ie)${place%% *}]} )) && continue
    print -ru2 -- "cli_options.zsh: a place for no listed command: $place"
    exit 2
done

# By tr: zsh's own substitution takes seconds here.
for f in $root/docs/reference.md $root/_zache $root/lib/*.zsh \
        $root/functions/zache-*~*.zwc; do
    candidates+=(${(M)${(s: :)"$(tr -c -- '-a-zA-Z0-9' ' ' < $f)"}:#-(-|)[a-z][-a-z]#})
done
candidates=(${(u)candidates} -h --help --version)
candidates=(${(u)candidates})

mkdir -p $plug/lib $plug/functions || exit 2
cp $root/zache.plugin.zsh $plug/ && cp $root/lib/*.zsh $plug/lib/ &&
    cp $root/functions/zache*~*.zwc $plug/functions/ || exit 2
. $plug/zache.plugin.zsh 2>$HOME/scratch-load.err || exit 2
scratch_loaded cli_options.zsh || exit 2
for place in $places; do
    cmd=${place%% *}
    words=(${(s: :)place})
    for o in $candidates; do
        zache $words $o </dev/null >/dev/null 2>$HOME/cli-options.err
        if (( $? == 3 )); then
            err=$(<$HOME/cli-options.err)
            [[ $err == ("zache: $cmd: unknown option: $o"|"zache: $cmd: takes no arguments"|"zache: brew: takes shellenv, "*|"zache: brew: shellenv takes no arguments"|"zache: help: $o: no such command;"*) ]] &&
                continue
        fi
        taken+=("$place"$'\t'"$o")
    done
done
print -rl -- ${(o)taken}
