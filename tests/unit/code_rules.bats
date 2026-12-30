#!/usr/bin/env bats

bats_require_minimum_version 1.13.0

load '../lib/test_helper.bash'

@test "test assertions fail the test on bash 3.2" {
    # On macOS's bash 3.2 a failing `[[ ]]` or `(( ))` fails a test only as its
    # last command. A line holding `||` or `&&` passes, as the zsh code in the
    # tests' strings uses that form rightly.
    bare_checks() {
        grep -rnE --include='*.bats' --exclude-dir=deps '^[[:space:]]+(\[\[|\(\()' "$1" |
            grep -vE '\|\||&&' || true
    }
    # A known violation, so the scan can fail; the scans below do the same.
    mkdir -p "$BATS_TEST_TMPDIR/fx"
    printf '@test "x" {\n    [[ a == b ]]\n    :\n}\n' > "$BATS_TEST_TMPDIR/fx/x.bats"
    assert_equal "$(bare_checks "$BATS_TEST_TMPDIR/fx" | grep -c .)" 1
    assert_equal "$(bare_checks "$ZACHE_ROOT/tests")" ''
}

@test "a heredoc script has at most one bare check" {
    # A heredoc script's status is its last command's, so an earlier bare check
    # tests nothing.
    heredoc_checks() {
        find "$1" -path "$ZACHE_ROOT/tests/deps" -prune -o -name '*.bats' -exec awk '
        FNR == 1 { tag = "" }
        # A here-string is no heredoc.
        tag == "" && match($0, /(^|[^<])<<-?[ \t]*["'\'']?[A-Za-z0-9_]+/) {
            tag = substr($0, RSTART, RLENGTH)
            sub(/^[^<]?<<-?[ \t]*["'\'']?/, "", tag)
            start = FNR; bare = 0
            next
        }
        tag != "" && $0 == tag {
            if (bare > 1) print FILENAME ":" start ": " bare " bare checks"
            tag = ""
            next
        }
        tag != "" && /^[[:space:]]*(\[\[|\(\()/ && !/\|\||&&/ { bare++ }
    ' {} +
    }
    # A known violation, so the scan can fail; the scans below do the same.
    mkdir -p "$BATS_TEST_TMPDIR/fx"
    printf '@test "x" {\n    run zsh <<ZSH\n[[ a == b ]]\n[[ c == d ]]\nprint ok\nZSH\n}\n' > "$BATS_TEST_TMPDIR/fx/x.bats"
    assert_equal "$(heredoc_checks "$BATS_TEST_TMPDIR/fx" | grep -c 'bare checks')" 1
    assert_equal "$(heredoc_checks "$ZACHE_ROOT/tests")" ''
}

@test "tests start the zsh under test by path, under env -i" {
    local found
    printf '@test "x" {\n    zsh -fc :\n    "$ZSH_TEST_BIN" -fc :\n}\n' > "$BATS_TEST_TMPDIR/x.bats"
    found="$(awk -f "$ZACHE_ROOT/tests/lib/zsh_test_starts.awk" "$BATS_TEST_TMPDIR/x.bats")"
    assert_equal "$(grep -c 'zsh by name' <<<"$found") $(grep -c 'no env -i' <<<"$found")" '1 1'
    found="$(find "$ZACHE_ROOT/tests" -path "$ZACHE_ROOT/tests/deps" -prune -o \( -name '*.bats' -o \
        -path '*/lib/*.bash' \) -exec awk \
        -f "$ZACHE_ROOT/tests/lib/zsh_test_starts.awk" {} +)"
    assert_equal "$found" ''
}

@test "a helper library defines no setup or teardown: a test file's own is the one it runs" {
    # A library's own setup silently replaces a file's, or is replaced by it.
    local found
    printf 'setup() {\n    :\n}\nteardown () { :; }\n' > "$BATS_TEST_TMPDIR/x.bash"
    found="$(grep -nE '^(setup|teardown)[[:space:]]*\(\)' "$BATS_TEST_TMPDIR/x.bash" | wc -l | tr -d ' ')"
    assert_equal "$found" 2
    found="$(grep -nE '^(setup|teardown)[[:space:]]*\(\)' "$ZACHE_ROOT"/tests/lib/*.bash || true)"
    assert_equal "$found" ''
}

@test "a message is spelt whole in its owner test alone" {
    # CONTRIBUTING, "Adding a test": only the owner of a line (`# Owns`)
    # holds its whole text, so a reword fails one test.
    local found
    printf '%s\n' '@test "a" {' '    # Owns the whole text of the x line.' \
        "    assert_line 'zache: x: k; the words a first clause does not carry'" '}' \
        '@test "b" {' '    assert_output "1' 'zache: x: k; the words a first clause does not carry' '2"' '}' \
        '@test "c" {' "    assert_line --regexp '^zache: x: k; the words a first clause does not carry'" '}' \
        '@test "d" {' '    # Owns the whole text of the y line.' \
        "    assert_line 'zache: y: k; words two owners share in one template'" '}' \
        '@test "e" {' '    # Owns the whole text of the z line.' \
        "    assert_line 'zache: z: k; words two owners share in one template'" '}' \
        > "$BATS_TEST_TMPDIR/x.bats"
    found="$(awk -f "$ZACHE_ROOT/tests/lib/whole_text_dups.awk" "$BATS_TEST_TMPDIR/x.bats")"
    assert_equal "$found" "the words a first clause does not carry: $BATS_TEST_TMPDIR/x.bats:1 $BATS_TEST_TMPDIR/x.bats:5"
    found="$(awk -f "$ZACHE_ROOT/tests/lib/whole_text_dups.awk" "$ZACHE_ROOT"/tests/unit/*.bats)"
    assert_equal "$found" ''
}

@test "the tests name the checkout by its resolved path, which test_helper alone sets" {
    # zache prints its directory resolved, so an unresolved root would fail
    # under a symlinked checkout.
    local helper found
    helper="$(grep -cF 'ZACHE_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd -P)"' \
        "$ZACHE_ROOT/tests/lib/test_helper.bash" || true)"
    assert_equal "$helper" 1
    found="$(grep -rnE --include='*.bats' --include='*.bash' --exclude-dir=deps \
        'ZACHE_[R]OOT(:[aAP]|=[^"$]|="[^$]|"? *&& *pwd)' "$ZACHE_ROOT/tests" |
        grep -v '/tests/lib/test_helper.bash:' || true)"
    assert_equal "$found" ''
}

@test "tests run tools by name, not by a system path" {
    # Missing where /usr is not merged.
    local found
    # A known violation, so the scan can fail; the scans below do the same.
    printf '@test "x" {\n    /usr/bin/grep -c x y\n}\n' > "$BATS_TEST_TMPDIR/x.bats"
    assert_equal "$(awk -f "$ZACHE_ROOT/tests/lib/system_tool_paths.awk" "$BATS_TEST_TMPDIR/x.bats")" \
        "$BATS_TEST_TMPDIR/x.bats:2: $(printf %s '/usr/bin/grep')"
    found="$(find "$ZACHE_ROOT/tests" -path "$ZACHE_ROOT/tests/deps" -prune -o \( -name '*.bats' -o \
        -path '*/lib/*.bash' \) -exec awk \
        -f "$ZACHE_ROOT/tests/lib/system_tool_paths.awk" {} +)"
    assert_equal "$found" ''
}

# zache's code lines, comments left out, as FILE:LINE:TEXT.
zache_code_lines() {
    (cd "$ZACHE_ROOT" && grep -nH --exclude='*.zwc' '' zache.plugin.zsh lib/*.zsh functions/* |
        grep -vE '^[^:]+:[0-9]+:[[:space:]]*#')
}

@test "zache's code splits and joins nothing by IFS" {
    # The caller's IFS changes these: "$*", ${=x}, $=x, "${a[*]}".
    local found
    found="$(zache_code_lines | grep -E -e '"\$\*"' -e '\$\{=' -e '\$=[A-Za-z_]' \
        -e '"[^"]*\$\{?[A-Za-z_][A-Za-z0-9_]*\[\*\]' || true)"
    assert_equal "$found" ''
}

@test "zache's code cuts no text by \${x#*c}, which takes time by the square of its length" {
    # 14 KB took 4 s. A path's own `/` and a word's `:` or `=` are short.
    # shellcheck disable=SC2016
    local rule='\$\{[^}]*[^#]#\*(\$'"'"'\\[nt0]'"'"'|\\n| )'
    grep -qE "$rule" <<<'x=${line#*$'"'"'\t'"'"'}'
    run bash -c 'grep -vhE "^ *#" "${@:2}" | grep -E "$1"' - "$rule" \
        "$ZACHE_ROOT"/lib/*.zsh "$ZACHE_ROOT"/functions/zache-{usage,failure,write,call,records,explain,status,clean,bundle}
    assert_output ''
}

@test "zache's code takes no lock" {
    local found
    found="$(zache_code_lines | grep -E -e 'flock' -e '\.lock\b' || true)"
    assert_equal "$found" ''
}

@test "zache's code reads no /dev/urandom" {
    # One state, one name.
    local found
    found="$(zache_code_lines | grep -e 'urandom' || true)"
    assert_equal "$found" ''
}

@test "zache's code judges no file by its age" {
    # A temporary file goes when its writer is gone, never by its age.
    local found
    found="$(zache_code_lines | grep -E 'm[mhdws][+-][0-9]' || true)"
    assert_equal "$found" ''
}

@test "nothing in zache's no_multibyte frames rebuilds the character table" {
    # The rule at the top of lib/zache-command.zsh. Not seen: a form built at run time
    # or inside an eval'ed string; boundary.bats's splits reach those. Allowed:
    # the loader's source, in its multibyte frame, which zache-reload runs in too.
    local v='(IFS|WORDCHARS|HISTCHARS|histchars)' s='(^|[[:space:];&|{(!])' found
    char_table_scan() {
        sed -E "s/'([A-Za-z_][A-Za-z0-9_.-]*)'/\1/g; s/'[^']*'//g; s/\"([^\"\\\\]|\\\\.)*\"//g" |
        grep -E -e "${s}(setopt|unsetopt)[[:space:]]+[^;&|)}[:space:]]" \
            -e "${s}set[[:space:]]+[-+]" \
            -e "${s}emulate[[:space:]][^;]*[[:space:]]-[A-Za-z]*c" \
            -e "${s}(source|\.)[[:space:]]" \
            -e "${s}${v}\+?=" -e "\{${v}::?=" \
            -e "${s}(local|typeset|unset|declare|readonly|integer|export|float)[[:space:]][^;]*[[:space:]]${v}([[:space:]=]|$)" |
        grep -v -x -e 'zache.plugin.zsh:[0-9]*: *builtin source  *\(|| builtin return\)\{0,1\}' \
            -e 'functions/zache-reload:[0-9]*: *builtin source $_zache_here/lib/zache-[a-z]*.zsh' || true
    }
    found="$(printf '%s\n' 'x:1:    setopt local_options' 'x:2:    set -o noglob' \
        'x:3:    emulate -L zsh -c true' 'x:4:    source f' 'x:5:    IFS= builtin read -r a' \
        'x:6:    local IFS=x' 'x:7:    : ${WORDCHARS::=x}' | char_table_scan)"
    assert_equal "$(grep -c . <<<"$found")" 7
    found="$(zache_code_lines | char_table_scan)"
    assert_equal "$found" ''
}

@test "zache calls kill and the module builtins with builtin" {
    # Without `builtin`, a user's function of that name would run.
    local found
    found="$(zache_code_lines | grep -v -e zmodload -e 'cannot load' |
        grep -E '(^|[^_[:alnum:]-])(kill|zstat|sysread|zf_chmod|zf_mkdir|zf_mv|zf_rm) ' |
        grep -vE 'builtin (kill|zstat|sysread|zf_chmod|zf_mkdir|zf_mv|zf_rm) ' || true)"
    assert_equal "$found" ''
}

@test "zache's code sets no locale" {
    local found
    found="$(zache_code_lines | grep -E '(^|[^A-Za-z_])(LC_[A-Z]+|LANG)=' || true)"
    assert_equal "$found" ''
}

@test "a usage line shows the value whole: nothing cuts it" {
    # A cut can hide the character the rule refuses. Not caught: a message on
    # another line than its `_zache_usage`.
    local cut
    cut="$(grep -nE '_zache_usage .*(\[[^]]*,[^]]*\]|\$\{[^}]*:[-0-9$(]|\([^)]*[lr]:)' \
        "$ZACHE_ROOT"/lib/*.zsh "$ZACHE_ROOT"/functions/* || true)"
    assert_equal "$cut" ''
}

@test "the copy table: zache-compile judges a .zwc whole as _zache_zwc_whole does" {
    assert_equal "$(sed -n '/^_zache_compile_whole() {/,/^}/p' "$ZACHE_ROOT/functions/zache-compile" | tail -n +2)" \
        "$(sed -n '/^_zache_zwc_whole() {/,/^}/p' "$ZACHE_ROOT/lib/zache-store.zsh" | tail -n +2 | sed 's/_zache_zwc_size/_zache_size/')"
}

@test "a file is made exclusively in one place, _zache_file_make, but zache-compile's stamp, of no build" {
    assert_equal "$(cd "$ZACHE_ROOT" && grep -c -- '-o no_clobber' lib/*.zsh functions/zache-*[a-z] | grep -v ':0$')" \
        "lib/zache-command.zsh:1
functions/zache-compile:1"
    assert_equal "$(sed -n '/^_zache_file_make() {/,/^}/p' "$ZACHE_ROOT/lib/zache-command.zsh" |
        grep -c -- '-o no_clobber')" 1
}

@test "the contract tests name nothing inside zache" {
    # They judge any zache, a rewrite too.
    local found
    inside() { grep -rnE '_zache_[a-z]|/(run_src|call|run|tmp)/' "$@" || true; }
    printf 'x=$_zache_part\nls $d/run_src/k\n' > "$BATS_TEST_TMPDIR/x.bats"
    assert_equal "$(inside "$BATS_TEST_TMPDIR/x.bats" | grep -c .)" 2
    found="$(inside "$ZACHE_ROOT/tests/contract" "$ZACHE_ROOT/tests/lib/contract.bash")"
    assert_equal "$found" ''
}

@test "every name zache hands to _zache_load is a file tests/stamp --list states" {
    # A new form of call must be added here, or this fails.
    local list names= site name arm
    list=$(cd "$ZACHE_ROOT" && tests/stamp --list | sed 's|^functions/||')
    while IFS= read -r site; do
        case $site in
            (*'_zache_load zache-$_zache_cmd '*)
                arm=$(awk '/^ *\([a-z|]+\)$/ { a = $0 } /_zache_load zache-\$_zache_cmd / { print a; exit }' "$ZACHE_ROOT/lib/zache-command.zsh" | tr -d ' ()')
                [[ -n $arm ]] || { echo "no case arm for: $site"; false; }
                names+=" $(sed 's/[^|]*/zache-&/g; s/|/ /g' <<<"$arm")" ;;
            (*'_zache_load zache-'[a-z]*' '*|*'_zache_load zache-'[a-z]*)
                name=${site#*_zache_load }
                names+=" ${name%% *}" ;;
            (*'_zache_defs zache-'[a-z]*)
                name=${site#*_zache_defs }
                names+=" ${name%%[ ;]*}" ;;
            (*) echo "a form this test does not read: $site"; false ;;
        esac
    done < <(cd "$ZACHE_ROOT" && grep -hE '_zache_(load|defs) [^$]' lib/zache-command.zsh $(tests/stamp --list) _zache |
        grep -vE '^[[:space:]]*#')
    [[ $names == *zache-failure* && $names == *zache-status* && $names == *zache-records* ]] || { echo "read: $names"; false; }
    for name in $names; do
        grep -qxF -- "$name" <<<"$list" || { echo "not in tests/stamp --list: $name"; false; }
    done
}

@test "a function of functions/ is called only where its file is loaded" {
    # A rare part (zache-usage, -failure, -write) by `_zache_from FILE` alone, as
    # a load above may be on another branch; zache-call and zache-bundle after a
    # load in the same function; the tools' helpers in a tool, whose last lines
    # load them. Not judged: a function of the store called while off, and `_zache`.
    unloaded_calls() (
        cd "$1"
        # shellcheck disable=SC2046
        set -- lib/*.zsh $(tests/stamp --list | grep '^functions/')
        awk '
        pass == 1 {
            if (match($0, /^_zache_[a-z_]+\(\) \{/)) home[substr($0, 1, index($0, "(") - 1)] = FILENAME
            if ($0 == "_zache_cli_load || return") tool[FILENAME] = 1
            next
        }
        FNR == 1 || /^}/ { split("", loaded) }
        /^[ \t]*#/ { next }
        {
            rest = $0
            while (match(rest, /_zache_[a-z_]+/)) {
                name = substr(rest, RSTART, RLENGTH)
                before = substr(rest, 1, RSTART - 1)
                rest = substr(rest, RSTART + RLENGTH)
                if (name ~ /^_zache_(from|defs|load)$/ && match(rest, /^ zache-[a-z]+/)) {
                    file = "functions/" substr(rest, 2, RLENGTH - 1)
                    if (name != "_zache_from") loaded[file] = 1
                    else { split(rest, w, " "); }
                    rest = substr(rest, RLENGTH + 1)
                    if (name == "_zache_from") {
                        if (home[w[2]] != file) print FILENAME ":" FNR ": " w[2] " is not in " file
                        sub(/^ [^ ]+/, "", rest)
                    }
                    continue
                }
                if (name == "_zache_cli_load") loaded["functions/zache-records"] = 1
                if (!(name in home) || before ~ /[$}{[]$/ || rest ~ /^(=|\+=|\[|\(\))/) continue
                h = home[name]
                if (h ~ /^lib/ || h == FILENAME) continue
                if (h in loaded && h !~ /zache-(usage|failure|write)$/) continue
                if (FILENAME in tool && h ~ /zache-(records|failure)$/) continue
                print FILENAME ":" FNR ": " name " of " h
            }
        }' pass=1 "$@" pass=2 "$@"
    )
    # Known violations: a call without its load, one after a load on another
    # branch, and a wrong file named.
    mkdir -p "$BATS_TEST_TMPDIR/fx"
    cp -R "$ZACHE_ROOT/lib" "$ZACHE_ROOT/functions" "$ZACHE_ROOT/tests" "$BATS_TEST_TMPDIR/fx/"
    sed -i.bak 's/_zache_from zache-failure _zache_fail_tell/_zache_fail_tell/' "$BATS_TEST_TMPDIR/fx/functions/zache-write"
    sed -i.bak 's/_zache_from zache-usage _zache_name_bad/_zache_from zache-write _zache_name_bad/' "$BATS_TEST_TMPDIR/fx/lib/zache-command.zsh"
    sed -i.bak 's/_zache_from zache-write _zache_give run/_zache_give run/' "$BATS_TEST_TMPDIR/fx/lib/zache-command.zsh"
    rm -f "$BATS_TEST_TMPDIR"/fx/*/*.bak
    run unloaded_calls "$BATS_TEST_TMPDIR/fx"
    assert_line --regexp '^functions/zache-write:[0-9]+: _zache_fail_tell of functions/zache-failure$'
    assert_line --regexp '^lib/zache-command.zsh:[0-9]+: _zache_name_bad is not in functions/zache-write$'
    assert_line --regexp '^lib/zache-command.zsh:[0-9]+: _zache_give of functions/zache-write$'
    assert_equal "${#lines[@]}" 3
    assert_equal "$(unloaded_calls "$ZACHE_ROOT")" ''
}

@test "every _zache global zache declares is declared +x" {
    # Without `+x` a name imported from the environment stays exported. The
    # build token's `+x` stands on the line before.
    local found
    found="$(zache_code_lines | awk -F: -f "$ZACHE_ROOT/tests/lib/global_decls.awk")"
    assert_equal "$found" "lib/zache-command.zsh: typeset -g _zache_build=$(sed -n 's/^typeset -g _zache_build=\([0-9]*\)$/\1/p' "$ZACHE_ROOT/lib/zache-command.zsh")"
    found="$(zache_code_lines | grep -cF 'typeset -g +x _zache_build' || true)"
    assert_equal "$found" 1
    run awk -F: -f "$ZACHE_ROOT/tests/lib/global_decls.awk" <<'EOF'
f:1:    'builtin' 'typeset' '-g' "_zache_a=${x}"
f:2:typeset -g -a _zache_b=()
f:3:typeset -gU _zache_c
f:4:integer -g _zache_d=0
f:5:float -g _zache_e
f:6:typeset -g _zache_f=1 \
f:7:    _zache_g=2
f:8:typeset -g +x _zache_h=1; typeset -g _zache_i=2
f:9:'builtin' 'typeset' '-g' '+x' "_zache_j=1"
f:10:typeset -gi +x _zache_k=0 _zache_l=0
f:11:typeset -g $_zache_back -- $1
f:12:local -A _zache_m
f:13:typeset -g +L +R +Z +l +u -- $1
f:14:typeset -gA +x _zache_n=() \
f:15:    _zache_o=()
EOF
    assert_output 'f:     builtin typeset -g _zache_a=${x}
f: typeset -g -a _zache_b=()
f: typeset -gU _zache_c
f: integer -g _zache_d=0
f: float -g _zache_e
f: typeset -g _zache_f=1      _zache_g=2
f: typeset -g +x _zache_h=1; typeset -g _zache_i=2'
}

@test "every off line is told by _zache_go_off" {
    # A cause setting `_zache_off` itself would tell no line. zache-write's
    # is a failure, in off.
    local found
    found="$(zache_code_lines | grep -v '^functions/zache-write:' | grep -F 'zache: off: ' | cut -d: -f3- || true)"
    assert_equal "$found" '    print -ru2 -- "zache: off: $1"'
}

@test "every entry point has the one prologue, and a helper's own prologue is the whole one" {
    # Counts every prologue, so none is lost or added unseen:
    # - the entry points: the loader, each file of functions/, _zache's frame,
    #   and in lib/ zache, each load and _zache_call_keep
    # - helpers that need another option, which repeat the whole prologue
    # A script's text is no frame of zache's.
    local found
    found="$(cd "$ZACHE_ROOT" && grep -nE --exclude='*.zwc' '(^[[:space:]]*|\{ )'"'"'?(builtin'"'"'? '"'"')?emulate'"'"'?[[:space:]]' \
        zache.plugin.zsh lib/zache-command.zsh functions/zache-compile $(tests/stamp --list) _zache | tr -d "'" |
        grep -v '_zache_script+=' |
        grep -vE ':[[:space:]]*(if ! \(\) \{ )?(builtin )?emulate -LR [z]sh -o (no_)?multibyte (-o (extended_glob|typeset_to_unset) )?-o no_aliases( -o no_clobber)?( -o local_options -o local_traps)?$' || true)"
    assert_equal "$found" ''
    # No test differs when zcompile runs without multibyte, so only this holds
    # it.
    local zc
    zc=$(awk '/emulate -LR/ { e = $0 } /builtin zcompile/ { print e }' "$ZACHE_ROOT/lib/zache-store.zsh")
    assert [ "$(grep -c . <<<"$zc")" -ge 1 ]
    assert_equal "$(grep -vc -- '-o multibyte' <<<"$zc")" 0
    local f first
    first=$(grep -vE '^[[:space:]]*(#|$)' "$ZACHE_ROOT/zache.plugin.zsh" | sed -n 2p | tr -d "'")
    [[ $first == *'builtin emulate -LR '[z]'sh -o multibyte -o no_aliases -o local_options -o local_traps' ]] ||
        fail "zache.plugin.zsh: its anonymous function does not start with the prologue: $first"
    for f in "$ZACHE_ROOT"/functions/zache-*; do
        # zache-reload is sourced in the loader's frame, which must stay.
        [[ $f != *.zwc && $f != */zache-reload ]] || continue
        first=$(grep -vE '^[[:space:]]*(#|$)' "$f" | head -1)
        # [z]sh, as another rule reads the plain word as a zsh started by name.
        [[ ${first% -o local_options -o local_traps} == 'emulate -LR '[z]'sh -o no_multibyte -o extended_glob -o no_aliases' ]] ||
            fail "${f##*/}: its first line of code is not the prologue: $first"
    done
}

@test "each frame entered from outside zache while the caller's ZERR is live follows its prologue with trap - ZERR" {
    # The other entry points run below one of these.
    local first
    first=$(grep -vE '^[[:space:]]*(#|$)' "$ZACHE_ROOT/zache.plugin.zsh" | sed -n 3p | tr -d "'")
    assert_equal "$first" "${first%builtin trap - ZERR}builtin trap - ZERR"
    after_prologue() {
        awk -v start="$1" '$0 == start { f = 1; next }
            f && /^[[:space:]]*emulate -LR / { getline; print; exit }' "$ZACHE_ROOT/lib/zache-command.zsh"
    }
    assert_equal "$(after_prologue 'zache() {')" '    trap - ZERR'
    assert_equal "$(after_prologue '() {')" '    trap - ZERR'
}

@test "lib/zache-store.zsh and every file of functions/ zache loads compares the build token before anything else" {
    local f second
    for f in $("$ZACHE_ROOT/tests/stamp" --list); do
        # The lib is sourced: it has no prologue of its own.
        second=$(grep -vE '^[[:space:]]*(#|$)|^emulate ' "$ZACHE_ROOT/$f" | head -1)
        [[ $second =~ ^'[[ ${_zache_build-} == '[0-9]+' ]] || { _zache_stale=1; return 2 }'$ ]] ||
            fail "${f##*/}: its second line of code is not the token's: $second"
    done
}

@test "no function declares a name twice in its own scope" {
    # A second local of a name a helper fills for its caller would silently
    # take the results.
    run zsh_run 'setopt extended_glob
        local f line fn joined w
        local -a scope seen words
        for f in $ZACHE_ROOT/lib/*.zsh \
            $ZACHE_ROOT/functions/*~*.zwc; do
            fn= joined= scope=()
            for line in "${(@f)$(<$f)}"; do
                if [[ -n $joined ]]; then line="$joined ${line##[[:space:]]#}" joined=; fi
                if [[ $line == *\\ ]]; then joined=${line%\\}; continue; fi
                if [[ $line == (#b)(_zache_[a-z0-9_]##|zache)\(\)\ \{* ]]; then
                    fn=$match[1] scope=("") seen=(); continue
                fi
                [[ -n $fn ]] || continue
                if [[ $line == "}"* ]]; then fn=; continue; fi
                if [[ $line == (#b)([[:space:]]#)*"() {"* && $line != *"() {"*"}"* ]]; then
                    scope+=("$match[1]"); continue
                fi
                if (( $#scope > 1 )) && [[ $line == "$scope[-1]}"* ]]; then
                    scope[-1]=(); continue
                fi
                (( $#scope > 1 )) && continue
                [[ $line == [[:space:]]#(local|typeset|integer|float)[[:space:]]* ]] || continue
                words=(${(z)${line##[[:space:]]#}})
                (( ${words[(I)-[a-zA-Z]#g[a-zA-Z]#]} )) && continue
                for w in $words[2,-1]; do
                    [[ $w == [-+]* ]] && continue
                    [[ $w == [\;\|\&]* ]] && break
                    w=${w%%=*}
                    [[ $w == [A-Za-z_][A-Za-z0-9_]# ]] || continue
                    if (( ${seen[(Ie)$w]} )); then
                        print -r -- "${f#$ZACHE_ROOT/}: $fn $w"
                    else
                        seen+=($w)
                    fi
                done
            done
        done'
    assert_success
    assert_output ''
}

@test "every file of functions/ the lib loads holds the lib's build token" {
    # Freshness is asked at a merge, by tests/stamp --check.
    run "$ZACHE_ROOT/tests/stamp" --agree
    assert_success
}

