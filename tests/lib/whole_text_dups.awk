# Prints messages spelt whole in more than one test (CONTRIBUTING,
# "Adding a test"): an expected line whose part after its first `; ` is 25
# characters or more. --regexp and --partial lines do not count, nor do
# tests that each own their line (`# Owns`).

FNR == 1 { flush() }
/^@test / {
    flush()
    name = FILENAME ":" FNR
    owns = 0; asserting = 0; inquote = 0; n = 0
    next
}
name == "" { next }
/# Owns/ { owns = 1 }
/^}/ { flush(); next }
{
    line = $0
    if (line ~ /^[ \t]*assert_(line|output)/) {
        asserting = 1
        inquote = 0
        if (line ~ /--regexp|--partial/) next
        sub(/^[ \t]*assert_(line|output)([ \t]+(--index|-n)[ \t]+[0-9]+)?[ \t]+["']/, "", line)
        inquote = 1
    } else if (!(asserting && inquote && line !~ /^    /)) {
        next
    }
    i = index(line, "; ")
    if (!i) next
    rest = substr(line, i + 2)
    sub(/["']$/, "", rest)
    if (length(rest) < 25) next
    found[++n] = rest
}
function flush(   i) {
    if (name == "") return
    for (i = 1; i <= n; i++) {
        if (!((found[i], name) in seen)) {
            seen[found[i], name] = 1
            tests[found[i]] = tests[found[i]] " " name
            count[found[i]]++
            if (!owns) loose[found[i]] = 1
        }
    }
    name = ""; n = 0
}
END {
    flush()
    for (r in count)
        if (count[r] > 1 && (r in loose))
            print r ":" tests[r]
}
