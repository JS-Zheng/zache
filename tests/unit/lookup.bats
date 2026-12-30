#!/usr/bin/env bats
#
# The command lookup and `zache which`.

load '../lib/test_helper.bash'

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/d1" "$h/d2" "$h/cwd"
    bin_tool "$h/d2/t" 'echo d2'
}

hash_style="zstyle ':zache:' use-hash yes"

@test "which finds a tool on PATH, into REPLY or -v" {
    run zsh_run "path=(\$HOME/d1 \$HOME/d2 \$path)
        $load_plugin
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        zache which -v p t; print -r -- \$? \${p#\$HOME/}"
    assert_output "0 d2/t
0 d2/t"
}

@test "a tool in a directory that cannot be listed is found, as Android's /system/bin is to a Termux user" {
    # Searchable, not readable.
    mkdir -p "$h/sys"
    bin_tool "$h/sys/s" 'echo sys'
    chmod 111 "$h/sys"
    run zsh_run "path=(\$HOME/sys \$HOME/d2 \$path)
        $load_plugin
        zache which s; print -r -- \$? \${REPLY#\$HOME/}
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        zache run k -- s; print -r -- \$? \$REPLY"
    chmod 755 "$h/sys"
    assert_output "0 sys/s
0 d2/t
0 sys"
}

@test "an earlier file without x, or a directory of the name, is skipped" {
    printf 'x\n' > "$h/d1/t"
    mkdir -p "$h/cwd/d0/t"
    run zsh_run "path=(\$HOME/cwd/d0 \$HOME/d1 \$HOME/d2 \$path)
        $load_plugin
        print -r -- \${commands[t]#\$HOME/}
        zache which t; print -r -- \$? \${REPLY#\$HOME/}"
    assert_output "cwd/d0/t
0 d2/t"
}

@test "a table entry with no executable left gives 1" {
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        print -r -- \$+commands[t]
        command rm \$HOME/d2/t
        REPLY=kept
        zache which t; print -r -- \$? \$REPLY"
    assert_output "1
1 kept"
}

@test "a tool installed after the table was filled is found" {
    run zsh_run "path=(\$HOME/d1 \$path)
        $load_plugin
        print -r -- \$+commands[t]
        command cp \$HOME/d2/t \$HOME/d1/t
        print -r -- \$+commands[t]
        zache which t; print -r -- \$? \${REPLY#\$HOME/}"
    assert_output "0
0
0 d1/t"
}

@test "a tool in the current directory, or reached through a relative or empty PATH entry, is never run (reference Inputs, SECURITY.md)" {
    bin_tool "$h/cwd/t" 'echo cwd'
    run zsh_run "cd \$HOME/cwd
        path=(. '' \$HOME/d2 \$path)
        $load_plugin
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        path=(. '')
        REPLY=kept
        zache which t; print -r -- \$? \$REPLY
        zache run k -- t; print -r -- \$? \$REPLY" </dev/null
    assert_output "0 d2/t
1 kept
1 kept"
    mkdir "$h/cwd/rel"
    bin_tool "$h/cwd/rel/u" 'echo cwd'
    chmod 111 "$h/cwd/rel"
    run zsh_run "cd \$HOME/cwd
        path=(. rel \$HOME/d2 \$path)
        $hash_style
        $load_plugin
        hash t=./t
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        : \${commands[zz]}; REPLY=kept
        zache which u; print -r -- \$? \$REPLY" </dev/null
    chmod 755 "$h/cwd/rel"
    assert_output "0 d2/t
1 kept"
}

@test "the lookup leaves zsh's command table unfilled" {
    # Its first read would fill the table; `hash` lists it without.
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        zache which t; print -r -- \$?
        zache run k -- t; print -r -- \$?
        print -r -- hashed \$(( \$(hash | wc -l) ))"
    assert_output "0
0
hashed 0"
}

@test "during a start each call looks the name up afresh: a tool removed or added is seen by the next call" {
    bin_tool "$h/d1/t" 'echo d1'
    run zsh_start "path=(\$HOME/d1 \$HOME/d2 \$path)
        $load_plugin
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        command mv \$HOME/d1/t \$HOME/t.away
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        command mv \$HOME/t.away \$HOME/d1/t
        zache which t; print -r -- \$? \${REPLY#\$HOME/}" '' </dev/null
    assert_output "0 d1/t
0 d2/t
0 d1/t"
}

@test "a function or an alias of the name is not the tool" {
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        t() { :; }
        alias t=true
        zache which t; print -r -- \$? \${REPLY#\$HOME/}"
    assert_output '0 d2/t'
}

@test "an absolute path is found only as an executable regular file" {
    printf 'x\n' > "$h/d1/plain"
    run zsh_run "$load_plugin
        zache which \$HOME/d2/t; print -r -- \$? \${REPLY#\$HOME/}
        REPLY=kept
        zache which \$HOME/d1/plain; print -r -- \$? \$REPLY
        zache which \$HOME/d1; print -r -- \$? \$REPLY
        zache which \$HOME/none; print -r -- \$? \$REPLY"
    assert_output "0 d2/t
1 kept
1 kept
1 kept"
}

@test "a name may start with - after --" {
    bin_tool "$h/d2/-t"
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        zache which -- -t; print -r -- \$? \${REPLY#\$HOME/}"
    assert_output '0 d2/-t'
}

@test "which writes the caller's local, not a global" {
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        f() { local p; zache which -v p t; print -r -- \${p#\$HOME/} }
        f; print -r -- \${p-unset}"
    assert_output "d2/t
unset"
}

@test "which works in the off mode" {
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        zache which t; print -r -- \$? \${REPLY#\$HOME/}" ZACHE_DISABLE=1
    assert_output '0 d2/t'
}

@test "with use-hash, the table answers: a tool as the walk finds it, an absent one 1, the table filled" {
    # Only the test's own directories: a system one may be unlistable.
    bin_tool "$h/d1/other"
    run zsh_run "path=(\$HOME/d1 \$HOME/d2 \$path)
        $hash_style
        $load_plugin
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        REPLY=kept
        zache which no-such-tool; print -r -- \$? \$REPLY
        hash | grep -q '^other=' && print -r -- filled"
    assert_output "0 d2/t
1 kept
filled"
}

@test "with use-hash, a name the table lacks is absent, in a directory zsh cannot list too, until hash names it" {
    skip_root 'root lists any directory'
    # zsh fills the table by listing, so a directory of mode 111 is left out.
    mkdir -p "$h/sys"
    bin_tool "$h/sys/s" 'echo sys'
    chmod 111 "$h/sys"
    run zsh_run "path=(\$HOME/d1 \$HOME/sys \$HOME/d2 \$path)
        $hash_style
        $load_plugin
        REPLY=kept; zache which s; print -r -- \$? \$REPLY \${commands[s]-none}
        zache run k -- s; print -r -- \$?
        hash s=\$HOME/sys/s
        zache which s; print -r -- \$? \${REPLY#\$HOME/}
        zache run k -- s; print -r -- \$? \$REPLY
        printf '#!/bin/sh\n' > \$HOME/d1/new; chmod +x \$HOME/d1/new
        REPLY=kept; zache which new; print -r -- \$? \$REPLY"
    chmod 755 "$h/sys"
    assert_output "1 kept none
1
0 sys/s
0 sys
1 kept"
}

@test "with use-hash, an entry that names no executable file is walked again; one that does is followed" {
    bin_tool "$h/cwd/x" 'echo x'
    printf 'x\n' > "$h/d1/t"
    run zsh_run "path=(\$HOME/d1 \$HOME/d2 \$path)
        $hash_style
        $load_plugin
        print -r -- table \${commands[t]#\$HOME/}
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        hash t=\$HOME/gone
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        hash t=\$HOME/cwd/x
        zache which t; print -r -- \$? \${REPLY#\$HOME/}"
    assert_output "table d1/t
0 d2/t
0 d2/t
0 cwd/x"
}

@test "with use-hash, a tool installed after the table was filled is absent until rehash" {
    run zsh_run "path=(\$HOME/d1 \$path)
        $hash_style
        $load_plugin
        print -r -- \$+commands[t]
        command cp \$HOME/d2/t \$HOME/d1/t
        zache which t; print -r -- \$?
        rehash
        zache which t; print -r -- \$? \${REPLY#\$HOME/}"
    assert_output "0
1
0 d1/t"
}

@test "status names the lookup, read again at each load" {
    run zsh_run "$load_plugin
        zache status | grep '^lookup:'
        $hash_style
        $load_plugin
        zache status | grep '^lookup:'
        zstyle -d ':zache:' use-hash
        $load_plugin
        zache status | grep '^lookup:'"
    assert_output "lookup: path
lookup: hash
lookup: path"
}

@test "off, use-hash follows the table, read at the load as on reads it" {
    bin_tool "$h/cwd/x" 'echo x'
    run zsh_run "path=(\$HOME/d2 \$path)
        $hash_style
        $load_plugin
        hash t=\$HOME/cwd/x
        zache which t; print -r -- \$? \${REPLY#\$HOME/}" ZACHE_DISABLE=1
    assert_output "0 cwd/x"
    run zsh_run "path=(\$HOME/d2 \$path)
        $load_plugin
        $hash_style
        hash t=\$HOME/cwd/x
        zache which t; print -r -- \$? \${REPLY#\$HOME/}
        $load_plugin
        zache which t; print -r -- \$? \${REPLY#\$HOME/}" ZACHE_DISABLE=1
    assert_output "0 d2/t
0 cwd/x"
}
