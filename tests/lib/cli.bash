
# Fixtures of cli.bats, explain.bats and clean.bats.
cli_setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/bin"
    printf '#!/bin/sh\nprintf "#compdef t\\n_t() { :; }\\n"\n' > "$h/bin/t"
    printf '#!/bin/sh\necho "x=1"\n' > "$h/bin/p"
    chmod +x "$h/bin/t" "$h/bin/p"
}

tools_setup() {
    printf '#!/bin/sh\necho "$@"\n' > "$h/bin/tool"
    printf '#!/bin/sh\nexit 4\n' > "$h/bin/bad"
    chmod +x "$h/bin/tool" "$h/bin/bad"
    mkdir -p "$h/zf"
    chmod 755 "$h" "$h/zf"
}

# cli_run SCRIPT [VAR=VALUE...]: SCRIPT after the plugin, with helpers:
#   put KEY      makes a call record
#   keys         the run and call names status shows
#   st           status without its times and sizes, nor the line on
#                compiling, which depends on the checkout
#   home         a filter naming the scratch HOME `HOME`
#   hashed TEXT  the hashed name on the first entry line holding TEXT
cli_run() {
    zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        mk() { typeset -g x=v }
        put() { unset x; zache call -v x \"\$1\" -- mk }
        st() { zache status | sed \"s/  20[0-9-]* [0-9:]*//; s/  [0-9]*K\\\$/  SIZE/; /^not compiled, /d\" }
        home() { sed \"s|/[^ ']*/home/|HOME/|g\" }
        hashed() {
            local l=\${\${(M)\${(f)\"\$(zache status)\"}:#  [^ ]*\$1*}[1]}
            l=\${l#  }; print -r -- \${l%% *}
        }
        keys() { zache status | awk '/^completions:/ { exit } /^  [^ ]/ { print \$1 }' }
        $1" "${@:2}" </dev/null
}

# brief [WORD...]: cuts each verdict in $output (those starting with a WORD)
# at its first clause, for tests that do not own its text.
brief() {
    local l w
    (($#)) || set -- current stale 'its producer' absent 'not valid' unreadable
    w=$(IFS='|'; printf '%s' "$*")
    output=$(sed -E "s/^([^ ][^;]*: (${w})( [^;]*)?); .*/\\1/" <<<"$output")
    # The hints an absent and a current verdict end with go with the rest.
    [[ "|$w|" != *'|absent|'* ]] ||
        output=$(sed '/^  made at a start but kept nothing? /d' <<<"$output")
    [[ "|$w|" != *'|current|'* ]] ||
        output=$(sed -E '/^  (still wrong|Tab does not offer it)\? /d' <<<"$output")
    lines=()
    while IFS= read -r l; do
        lines+=("$l")
    done <<<"$output"
}
