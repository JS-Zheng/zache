#!/usr/bin/env zsh
# layers.zsh ROOT: who calls whom among the parts of zache is what the table here
# says, no more and no less, and each part alone sets the variables named after
# it, but for a client that declares its own. Read from the text: one line for
# each breach, and 1:
#   PART calls PART's FUNCTION     a call the table does not have
#   PART never calls PART          one it has for nothing
#   PART sets PART's VARIABLE
#   FILE has PART twice            a heading between rules; the parse's, inside
#                                  `zache`, has none
#
# A part is what follows a `# part: NAME` line, across files; before the first, a
# file of functions/ is the part of its own name.
emulate -L zsh -o extended_glob
local root=$1 line mod fn v key rest before file
local -A below home seen used
local -a files
local -A own
local joined= rule=
local -i bad=0

# What each part calls, itself aside. Every part may also call `text` and `load`,
# which are below all: load calls text, and text nothing.
#
# Two go back up, and no other may. The parse stands in `zache`'s own frame, as
# another costs every call some microseconds, so request asks `zache` for it. A
# bundle's line is a call, so bundle makes it as one.
below=(
    status     'records record'
    explain    'records record request'
    clean      'records record miss files'
    records    'record observe request store'
    bundle     'records record observe request store command'
    help       ''
    compile    ''
    start      'store'
    command    'bundle miss record observe start'
    miss       'produce record observe store files'
    request    'command'
    observe    'files'
    produce    ''
    record     'store'
    store      'files'
    files      ''
    load       ''
    text       ''
    usage      ''
    failure    ''
    write      ''
    call       ''
)
files=($root/lib/*.zsh $root/functions/zache-*~*.zwc)
home[zache]=command
layers_calls() { # FUNCTION
    key=$home[$1]
    [[ -n $key && $key != $mod ]] || return 0
    v="$mod $key" used[$v]=1
    [[ $key == text || $key == load && $mod != text ||
       " $below[$mod] " == *" $key "* ]] ||
        { v="$mod calls $key's $1"; seen[$v]=1 }
}
layers_part() {
    if [[ $line == '# part: '* ]]; then
        mod=${${line#\# part: }%% *}
        (( ${+below[$mod]} )) || { print -r -- "no such part: $mod"; bad=1 }
    fi
}
for f in $files; do
    mod=${${f:t}#zache-}
    for line in "${(@f)$(<$f)}"; do
        layers_part
        if [[ $rule == '# ='* && $line == '# part: '* ]]; then
            v="${f#$root/} has $mod"
            (( ! ${+own[$v]} )) || { fn="$v twice"; seen[$fn]=1 }
            own[$v]=1
        fi
        rule=$line
        [[ $line == (#b)(_zache_[a-z_]##)'() {' ]] && home[$match[1]]=$mod
        if [[ -n $joined || $line == [[:blank:]]##local\ * ]]; then
            for v in ${(M)${(s: :)line}:#_zache_[a-z_]##*}; do
                key="$mod ${v%%[^a-z_]*}" own[$key]=1
            done
            joined=${(M)line:#*\\}
        fi
    done
done
for f in $files; do
    mod=${${f:t}#zache-}
    for line in "${(@f)$(<$f)}"; do
        layers_part
        [[ $line == [[:blank:]]#'#'* ]] && continue
        # Not in zache-help, whose text has such lines.
        [[ $mod == help || $line != [[:blank:]]##zache\ [a-z_\$]* ]] || layers_calls zache
        rest=$line
        while [[ $rest == (#b)(*[^a-z_]|)(_zache_[a-z_]##)(*) ]]; do
            before=$match[1] fn=$match[2]
            [[ $match[3] == (=|+=|\(\)|\[|:|\})* || $before == *([\$\{]|\`|\$\{[^ ]#) ]] ||
                layers_calls $fn
            rest=$before
        done
        for v key in req request obs observe rec record; do
            [[ $mod != $key ]] || continue
            [[ $line == (*[^\$a-z_]|)(#b)(_zache_${v}(_[a-z]##)##)(\[*\]|)(+|)=* ||
               $line == *'${'(#b)(_zache_${v}(_[a-z]##)##)::=* ]] || continue
            [[ $mod != command && -n ${own[$mod $match[1]]-} ]] && continue
            fn="$mod sets $key's $match[1]"
            seen[$fn]=1
        done
    done
done
for mod key in "${(@kv)below}"; do
    for v in ${=key}; do
        (( ${+used[$mod $v]} )) || { fn="$mod never calls $v"; seen[$fn]=1 }
    done
done
print -rl -- ${(ko)seen}
(( ! $#seen && ! bad ))
