# Prints lines that run a tool by a system path, which differs between systems.
# Only /bin/sh and /usr/bin/env are fixed. Skips comments and single-quoted
# strings.
BEGIN { tool = "(^|[^A-Za-z0-9_./$-])/(usr/(local/)?)?s?bin/[A-Za-z0-9_.+-]+" }
/^[ \t]*#/ { next }
{
    line = $0
    gsub(/'[^']*'/, "", line)
    while (match(line, tool)) {
        path = substr(line, RSTART, RLENGTH)
        sub(/^[^\/]/, "", path)
        line = substr(line, RSTART + RLENGTH)
        if (path != "/bin/sh" && path != "/usr/bin/env")
            print FILENAME ":" FNR ": " path
    }
}
