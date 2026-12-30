# Prints each global `_zache_` name declared without `+x`, from lines of
# FILE:LINE:TEXT, with quotes dropped and continuations joined. A name given
# by expansion is a caller's variable. The build token's line is printed
# too: its `+x` stands on the line before.
function judge(where, text,    n, w, i, j, cmd, glob, plus, names) {
    gsub(/['"]/, "", text)
    n = split(text, w, /[ \t]+/)
    for (i = 1; i <= n; i++) {
        if (w[i] != "typeset" && w[i] != "declare" && w[i] != "integer" && w[i] != "float")
            continue
        glob = 0; plus = 0; names = 0
        for (j = i + 1; j <= n; j++) {
            if (w[j] ~ /^(;|&&|\|\||\||\})$/ || w[j] ~ /;$/) {
                if (w[j] ~ /;$/ && w[j] ~ /^_zache_/) names = 1
                break
            }
            if (w[j] ~ /^-[a-zA-Z]*g[a-zA-Z]*$/) glob = 1
            else if (w[j] ~ /^\+[a-zA-Z]*x[a-zA-Z]*$/) plus = 1
            else if (w[j] ~ /^_zache_[a-z0-9_]*(=|$)/) names = 1
        }
        if (glob && names && !plus) print where ": " text
        i = j
    }
}
{
    site = $1 ":" $2
    text = substr($0, length(site) + 2)
    if (held != "") {
        text = held " " text
        held = ""
    } else {
        file = $1
    }
    if (text ~ /\\$/) {
        held = substr(text, 1, length(text) - 1)
        next
    }
    judge(file, text)
}
END {
    if (held != "") judge(file, held)
}
