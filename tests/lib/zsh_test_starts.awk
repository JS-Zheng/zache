# Prints statements that start a zsh by name, not as "$ZSH_TEST_BIN", or
# outside `env -i`. Skips heredoc bodies, which zsh reads.
FNR == 1 { st = ""; quotes = 0; tag = "" }
tag != "" {
    if ($0 == tag) tag = ""
    next
}
{
    st = st $0 "\n"
    line = $0
    gsub(/\\./, "", line)
    gsub(/'[^']*'/, "", line)
    quotes += gsub(/"/, "", line)
}
/\\$/ || quotes % 2 { next }
st !~ /^[ \t]*#/ {
    # Not a zsh to start.
    s = st
    gsub(/emulate( +-[LR])* +zsh/, "", s)
    if (s ~ /(^|[ ;(|&])(\/bin\/|\/usr\/local\/bin\/)?zsh -[a-zA-Z]/)
        print FILENAME ":" FNR ": zsh by name: " st
    else if (st ~ /\$ZSH_TEST_BIN"? -[a-zA-Z]/ &&
        st !~ /env -i|zsh_test_env/)
        print FILENAME ":" FNR ": no env -i: " st
}
{
    # `<<<` is a here-string.
    if (match(st, /(^|[^<])<<-?[ \t]*["']?[A-Za-z_]+/)) {
        tag = substr(st, RSTART, RLENGTH)
        sub(/^[^<]?<<-?[ \t]*["']?/, "", tag)
    }
    st = ""
    quotes = 0
}
