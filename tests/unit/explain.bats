#!/usr/bin/env bats
#
# explain: a record's call and each of its inputs against now.

load '../lib/test_helper.bash'
load '../lib/cli.bash'

setup() {
    cli_setup
}

@test "explain prints the held words and each input against now: unchanged, a command changed or gone or still absent, a file, a variable; a producer not found runs nothing" {
    # Owns the whole text of the current, stale and producer-not-found
    # verdicts, and of a command's lines.
    run cli_run 'export X=1
        zache run --var X --file $HOME/f --cmd t --cmd na k -- p
        zache explain run k | home
        export X=2; print > $HOME/f
        command cp $HOME/bin/t $HOME/bin/t2; command mv $HOME/bin/t2 $HOME/bin/t
        zache explain run k | home
        command rm $HOME/bin/t
        zache explain run k | home
        command rm $HOME/bin/p
        zache explain run k | home; print -r -- $pipestatus[1]'
    assert_output "run k: current for the recorded call; a start making it uses the record
  call: zache run --var X --file HOME/f --cmd t --cmd na k -- p
  command p: HOME/bin/p, unchanged
  variable X: 1 in the environment, unchanged
  file HOME/f: absent, unchanged
  command t: HOME/bin/t, unchanged
  command na: absent, unchanged
  still wrong? an input not listed is not checked, and a line sharing the key replaces the record
run k: stale for the recorded call; a start making it runs the producer again
  call: zache run --var X --file HOME/f --cmd t --cmd na k -- p
  command p: HOME/bin/p, unchanged
  variable X: was 1 in the environment, now 2 in the environment
  file HOME/f: was absent, now present
  command t: HOME/bin/t changed (inode, size or time)
  command na: absent, unchanged
run k: stale for the recorded call; a start making it runs the producer again
  call: zache run --var X --file HOME/f --cmd t --cmd na k -- p
  command p: HOME/bin/p, unchanged
  variable X: was 1 in the environment, now 2 in the environment
  file HOME/f: was absent, now present
  command t: was HOME/bin/t, now absent
  command na: absent, unchanged
run k: its producer is not found now; a start making it runs nothing
  call: zache run --var X --file HOME/f --cmd t --cmd na k -- p
  command p: was HOME/bin/p, now absent
  variable X: was 1 in the environment, now 2 in the environment
  file HOME/f: was absent, now present
  command t: was HOME/bin/t, now absent
  command na: absent, unchanged
0"
}

@test "explain names each kind of difference: a file going or changed, a variable unset or newly set, a command recorded absent arriving" {
    # Owns the whole text of a file's and a producer's variable's lines.
    run cli_run 'print a > $HOME/f; print a > $HOME/g; export X=1
        zache run --file $HOME/f --file $HOME/g --var X --var Y --cmd nt k -- p
        command mv $HOME/f $HOME/f.gone; print bb >> $HOME/g
        unset X; export Y=2
        print -r -- "#!/bin/sh" > $HOME/bin/nt; chmod +x $HOME/bin/nt
        zache explain run k | home'
    brief current stale 'its producer'
    assert_output "run k: stale for the recorded call
  call: zache run --file HOME/f --file HOME/g --var X --var Y --cmd nt k -- p
  command p: HOME/bin/p, unchanged
  file HOME/f: was present, now absent
  file HOME/g: changed (inode, size or time)
  variable X: was 1 in the environment, now not in the environment
  variable Y: was not in the environment, now 2 in the environment
  command nt: was absent, now HOME/bin/nt"
}

@test "explain judges each kind's record by its own inputs: a completion, a call's function and --cmd, a --path run, an implicit key" {
    # Owns the whole text of a call's stale verdict (its function runs).
    tools_setup
    run cli_run 'print a > $HOME/f
        zache completion --file $HOME/f _t -- t
        zache call -v x --file $HOME/f --cmd t k -- mk
        zache run --path pk -- p >/dev/null
        zache run -- tool A b >/dev/null
        zache explain completion _t | home; zache explain call k | home
        zache explain run pk | home
        n=$(hashed "tool A b"); zache explain run $n | sed "s/$n/+H/" | home
        print bb >> $HOME/f
        zache explain completion _t | home; zache explain call k | home'
    assert_output "completion _t: current for the recorded call; a start making it uses the record
  call: zache completion --file HOME/f _t -- t
  command t: HOME/bin/t, unchanged
  file HOME/f: unchanged
  Tab does not offer it? compinit must run after the call, on \$ZACHE_COMPDUMP, and no earlier fpath directory hold the name
call k: current for the recorded call; a start making it uses the record
  call: zache call -v x --file HOME/f --cmd t k -- mk
  function mk: unchanged
  file HOME/f: unchanged
  command t: HOME/bin/t, unchanged
  still wrong? an input not listed is not checked, and a line sharing the key replaces the record
run pk: current for the recorded call; a start making it uses the record
  call: zache run --path pk -- p
  command p: HOME/bin/p, unchanged
  still wrong? an input not listed is not checked, and a line sharing the key replaces the record
run +H: current for the recorded call; a start making it uses the record
  call: zache run -- tool A b
  command tool: HOME/bin/tool, unchanged
  still wrong? an input not listed is not checked, and a line sharing the key replaces the record
completion _t: stale for the recorded call; a start making it runs the producer again
  call: zache completion --file HOME/f _t -- t
  command t: HOME/bin/t, unchanged
  file HOME/f: changed (inode, size or time)
call k: stale for the recorded call; a start making it runs the function again
  call: zache call -v x --file HOME/f --cmd t k -- mk
  function mk: unchanged
  file HOME/f: changed (inode, size or time)
  command t: HOME/bin/t, unchanged"
}

@test "explain judges a call's function by its code in this shell: changed, not defined, defined again" {
    # Owns the whole text of a function's lines. The edit keeps the code's
    # length, so only the code tells it.
    run cli_run 'mk2() { typeset -g y=w }; zache call -v y kf -- mk2
        mk2() { typeset -g y=v }; zache explain call kf | sed 2d
        unfunction mk2; zache explain call kf | sed 2d
        mk2() { typeset -g y=w }; zache explain call kf | head -1'
    # Owns the whole verdict where only variables or functions differ: a config
    # that unfunctions its probe hits at each start.
    local verdict='call kf: stale in this shell; a start making it runs the function again, unless the config changes what differs only after the call'
    assert_line --index 0 "$verdict"
    assert_line --index 2 "$verdict"
    brief current stale 'its producer'
    assert_output "call kf: stale in this shell
  function mk2: its code differs in this shell
call kf: stale in this shell
  function mk2: not defined in this shell
call kf: current for the recorded call"
}

@test "explain names a command found elsewhere now" {
    mkdir -p "$h/bin2"
    cp "$h/bin/p" "$h/bin2/p"
    run cli_run 'zache run k -- p
        path=($HOME/bin2 $path)
        zache explain run k | home'
    brief
    assert_output "run k: stale for the recorded call
  call: zache run k -- p
  command p: was HOME/bin/p, now HOME/bin2/p"
}

@test "explain of a record cut at its end is not valid" {
    # Owns the whole text of the verdict of a record the next call produces
    # again.
    run cli_run 'zache completion _t -- t
        f=$ZACHE_COMPLETION_DIR/_t; s=$(<$f); print -rn -- "${s[1,-3]}" > $f
        zache explain completion _t'
    assert_output "completion _t: not valid; the next call produces it again"
}

@test "explain of a producer now only a builtin says it is not found" {
    run cli_run 'print -r -- \#\!/bin/sh > $HOME/bin/dirs; chmod +x $HOME/bin/dirs
        zache run k -- dirs; rm $HOME/bin/dirs; zache explain run k | home'
    brief
    assert_output "run k: its producer is not found now
  call: zache run k -- dirs
  command dirs: was HOME/bin/dirs, now absent"
}

@test "explain during a start judges a file as it is now, not as the start found it" {
    run zsh_start "path=(\$HOME/bin \$path)
        $load_plugin
        zache run --file \$HOME/f k -- p
        print > \$HOME/f
        zache explain run k | sed \"s|\$HOME|HOME|g\"" '' </dev/null
    brief
    assert_output "run k: stale for the recorded call
  call: zache run --file HOME/f k -- p
  command p: HOME/bin/p, unchanged
  file HOME/f: was absent, now present"
}

@test "explain reads the user's variables of any name, explain's own words among them" {
    run cli_run 'export line=x key=y kind=z now=n held=h
        zache run -V line -V key -V kind -V now -V held k -- p
        zache explain run k | sed 1,3d'
    brief current
    assert_output "  variable line: x in the environment, unchanged
  variable key: y in the environment, unchanged
  variable kind: z in the environment, unchanged
  variable now: n in the environment, unchanged
  variable held: h in the environment, unchanged"
}

@test "explain of an absent key names the keys sharing its prefix in its own subcommand alone, for run, call and completion; a call record current, then not valid" {
    # Owns the whole text of a call record's not-valid verdict and the absent
    # verdicts.
    run cli_run 'two() { typeset -ga a=(1); typeset -gA m=(k v) }
        zache call -v a -v m --cmd t app:can:1 -- two "1 2"; put app:ver; put app
        zache explain call app:can:1 | home; zache explain call app:ver | head -2
        zache explain call app:nope; zache explain call other
        print -n x >> $_zache_part/call/app:ver; zache explain call app:ver
        zache explain completion _u
        zache run -v o app:r -- p; zache run -v o app -- p; zache explain run app:nope'
    brief current stale 'its producer'
    assert_output "call app:can:1: current for the recorded call
  call: zache call -v a -v m --cmd t app:can:1 -- two '1 2'
  function two: unchanged
  command t: HOME/bin/t, unchanged
call app:ver: current for the recorded call
  call: zache call -v x app:ver -- mk
call app:nope: absent; a call making it runs the function and keeps a record
  made at a start but kept nothing? its function failed, or set what a call cannot keep
  keys sharing app: app, app:can:1, app:ver
call other: absent; a call making it runs the function and keeps a record
  made at a start but kept nothing? its function failed, or set what a call cannot keep
call app:ver: not valid; the next call runs the function, whose success replaces it; a failure keeps nothing, leaving it
completion _u: absent; a call making it runs the producer and keeps the file
  made at a start but kept nothing? its tool was not on PATH at the line (status 1, no message) or failed (status 2)
run app:nope: absent; a call making it runs the producer and keeps a record
  made at a start but kept nothing? its tool was not on PATH at the line (status 1, no message) or failed (status 2)
  keys sharing app: app, app:r"
}

@test "explain and the call give one verdict: a completion not valid beside its failure is the failure" {
    bin_tool "$h/bin/bad" 'exit 3'
    run cli_run 'zache completion --keep-failure _x -- bad 2>/dev/null
        print junk > $_zache_part/comp/_x
        zache explain completion _x | head -1
        zache completion --keep-failure _x -- bad; print -r -- completion $?'
    assert_line --index 0 --regexp '^completion _x: failed \(status 3\) for the recorded call; '
    assert_line --index 1 'completion 2'
    assert_equal "${#lines[@]}" 2
}

@test "explain tells an unreadable record or completion from an absent one, as status does" {
    # Absent to the reader, but it exists.
    skip_root 'root reads a file of mode 000'
    run cli_run 'put u:1; put u:2; zache completion _t -- t
        chmod 000 $_zache_part/call/u:1 $ZACHE_COMPLETION_DIR/_t
        zache explain call u:1 2>&1; zache explain completion _t 2>&1
        zache status 2>&1 | grep -E "^  (u:1|_t) |denied" | sed "s/  20[0-9-]* [0-9:]*//"
        chmod 600 $_zache_part/call/u:1 $ZACHE_COMPLETION_DIR/_t'
    # The next call, which cannot read it either, runs the function.
    assert_line --index 0 --partial "call u:1: unreadable; the next call runs the function"
    assert_line --index 1 --partial "completion _t: unreadable"
    assert_line --index 2 "  u:1  unreadable"
    assert_line --index 3 "  _t  unreadable"
    assert_equal "${#lines[@]}" 4
}

@test "an unreadable --at failure record: explain tells it by its verdict, as the call runs the producer; status lists it unreadable" {
    skip_root 'root reads a file of mode 000'
    tools_setup
    run cli_run 'zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null
        chmod 000 $_zache_part/comp/.+*
        zache explain completion --at $HOME/zf/_b 2>&1
        zache status 2>&1 | grep unreadable
        chmod 600 $_zache_part/comp/.+*'
    brief
    assert_line --index 0 --regexp "^completion --at .*/zf/_b: unreadable"
    assert_line --index 1 --regexp "^  [^ ]+  unreadable  "
    assert_equal "${#lines[@]}" 2
}

@test "explain takes a key, never a whole call: an option or -- after the subcommand is 3, its line naming the key form" {
    # Owns the whole text of the key form's option and whole-call lines.
    run usage_run '. $ZACHE_ROOT/zache.plugin.zsh' '' \
        'explain run --force k' 'explain r -o /x k' 'explain call --nope k' \
        'explain run k -- tool z' 'explain run -- tool a b' \
        'explain call -v y -- mk2' 'explain completion --at /x/_t -- t' \
        'explain run --cmd t k -- p'
    assert_output "3|1|zache: explain: unknown option: --force|
3|1|zache: explain: unknown option: -o|
3|1|zache: explain: unknown option: --nope|
3|1|zache: explain: takes a key, not a whole call: run|call|completion <key>, or completion --at <path>, as status names the record|
3|1|zache: explain: takes a key, not a whole call: run|call|completion <key>, or completion --at <path>, as status names the record|
3|1|zache: explain: takes a key, not a whole call: run|call|completion <key>, or completion --at <path>, as status names the record|
3|1|zache: explain: takes a key, not a whole call: run|call|completion <key>, or completion --at <path>, as status names the record|
3|1|zache: explain: takes a key, not a whole call: run|call|completion <key>, or completion --at <path>, as status names the record|"
}

@test "explain takes an unknown option as 3, and an implicit key by the hashed name status shows" {
    run cli_run 'unset x; zache call -v x -- mk
        zache explain -x; print -r -- $?
        zache explain call -x; print -r -- $?
        k=$(keys); zache explain call $k | sed "s/^call $k: /call KEY: /"; print -r -- $pipestatus[1]'
    brief
    assert_output "zache: explain: unknown option: -x
3
zache: explain: unknown option: -x
3
call KEY: current for the recorded call
  call: zache call -v x -- mk
  function mk: unchanged
0"
}

@test "explain of an absent record under a refused tmp/ names the directory, for each subcommand, and tells no 2" {
    run cli_run 'zache run k -- p
        zache explain run new:k | head -1
        rmdir $_zache_part/tmp; print x > $_zache_part/tmp
        zache explain run new:k
        zache explain completion _new; zache explain call new:c'
    # Owns the whole text of the absent verdict under a refused tmp/.
    assert_line --index 0 --regexp '^run new:k: absent; '
    assert_line --index 1 'run new:k: absent; a call making it runs the producer but keeps nothing, as the store refuses its tmp/ directory:'
    assert_line --index 2 --regexp "^  the store's tmp directory is not a directory: .*/tmp; "
    assert_line --index 3 'completion _new: absent; a call making it runs the producer but keeps nothing, as the store refuses its tmp/ directory:'
    assert_line --index 4 "${lines[2]}"
    assert_line --index 5 'call new:c: absent; a call making it runs the function but keeps nothing, as the store refuses its tmp/ directory:'
    assert_line --index 6 "${lines[2]}"
    assert_equal "${#lines[@]}" 7
    refute_line --partial 'returns 2'
}

@test "explain takes a _name by the call's rule and finds it only among comp/'s names; a path points at --at" {
    # Owns the whole text of explain's _name lines.
    run cli_run 'put k; zache completion _t -- t
        zache explain completion ../s/k; print -r -- $?
        zache explain completion _T; print -r -- $?
        zache explain completion "_a b"; print -r -- $?
        zache explain completion t; print -r -- $?
        zache explain completion d; print -r -- $?
        zache explain completion _t | head -2' 2>&1
    brief current stale 'its producer'
    assert_output "zache: explain: a _name is lower-case letters, digits and _ + -, starting with _; a file of your own is explain completion --at PATH: ../s/k
3
zache: explain: a _name is lower-case letters, digits and _ + -, starting with _: _T
3
zache: explain: a _name is lower-case letters, digits and _ + -, starting with _: '_a b'
3
completion t: absent; no call makes it, as a _name is lower-case letters, digits and _ + -, starting with _
  a completion's name starts with _: _t
0
completion d: absent; no call makes it, as a _name is lower-case letters, digits and _ + -, starting with _
0
completion _t: current for the recorded call
  call: zache completion _t -- t"
}

@test "explain leaves the caller's REPLY, and reads REPLY for --var REPLY as the start does" {
    # explain's lookup uses REPLY too.
    bin_tool "$h/bin/third"
    run cli_run 'zache run --cmd third k -- p
        () { integer REPLY=5; zache explain run k | head -1 }
        REPLY=keep; zache explain run k >/dev/null; print -r -- $REPLY
        export REPLY=abc; zache run --var REPLY v -- p
        REPLY=abc; zache explain run v | sed -n 1,4p
        REPLY=xyz; zache explain run v | sed -n 1p'
    brief
    assert_output "run k: current for the recorded call
keep
run v: current for the recorded call
  call: zache run --var REPLY v -- p
  command p: $BATS_TEST_TMPDIR/home/bin/p, unchanged
  variable REPLY: abc in the environment, unchanged
run v: stale in this shell"
}

@test "explain shows a variable by its reader: a producer's text in the environment, none for an array; a call's value, type and text as assigned" {
    # Owns the whole text of a call's variable lines.
    run cli_run 'typeset -xL3 Y=abcdef; typeset -a A=(p "q r")
        zache run --var Y --var A k -- p; zache call -v x --var Y --var A kc -- mk
        Y=abcxyz; A=(p); zache explain run k | sed 1,3d; zache explain call kc | sed 1,3d'
    assert_output "  variable Y: was abcdef in the environment, now abcxyz in the environment
  variable A: not in the environment, unchanged
  variable Y: was abc (scalar-left-export), assigned as abcdef, now abc (scalar-left-export), assigned as abcxyz
  variable A: was (p 'q r') (array), now (p) (array)"
}

@test "explain keeps a value with a newline on its line" {
    run cli_run 'zache run --var Y k -- p
        Y=c; zache explain run k | sed 1,3d' Y=$'a\nb'
    assert_output "  variable Y: was \$'a\\nb' in the environment, now c in the environment"
}

@test "explain reads a call's variable whose text as assigned holds a TAB, which parts a state line's items" {
    run cli_run "typeset -L2 Y=\$'a\\tb'; zache call -v x --var Y kc -- mk
        zache explain call kc | sed 1,3d"
    assert_output --partial 'variable Y: '
    assert_output --partial 'unchanged'
}

@test "explain quotes a run failure record's status as status does" {
    # A body edited by hand is shown quoted.
    tools_setup
    run cli_run "$put_record_fn"'
        zache run k -- tool x >/dev/null
        put_record $_zache_part/run/k "a b" x
        zache explain run k | head -1
        zache status | grep "^  k  "' 2>&1
    assert_line --index 0 --regexp "^run k: failed \(status 'a b'\) for the recorded call; "
    assert_line --index 1 --regexp "^  k  run failed \(status 'a b'\)"
}

@test "explain and clean say what the call would: a gone kept file, a completion's _" {
    tools_setup
    run cli_run 'zache run --source sk -- tool x >/dev/null; rm $REPLY
        zache explain run sk
        zache completion _tool -- tool "#compdef tool"
        zache clean completion tool; zache explain completion tool' 2>&1
    brief
    assert_line --index 0 --regexp "^run sk: its kept file cannot be found or reached \\(removed outside zache, or past a path limit\\); .*$"
    assert_line --index 1 --regexp "^matched nothing: completion tool$"
    assert_line --index 2 --regexp "^  .*: _tool$"
    assert_line --index 3 --regexp "^completion tool: absent"
    assert_line --index 4 --regexp "^  .*: _tool\$"
    assert_equal "${#lines[@]}" 5
}

@test "explain and clean take the short names of their subcommands, by the one table; a command's short name is no subcommand" {
    tools_setup
    run cli_run 'zache r --keep-failure k -- tool a; zache explain r k | head -1; zache ex comp _none | head -1
        zache clean r k; zache clean comp _none; zache explain st k; print -r -- $?' 2>&1
    brief
    assert_output "run k: current for the recorded call
completion _none: absent
removed run k
matched nothing: completion _none
zache: explain: unknown subcommand: st; takes run|call|completion <key>, as status names the record
3"
}

@test "explain's key form takes an implicit key by its hashed name, the first word status shows; its words name nothing" {
    tools_setup
    run cli_run 'zache run -- tool A b
        n=$(hashed "tool A b"); zache explain run "$n" | sed "s/$n/+H/" | head -2; print -r -- $pipestatus[1]
        zache explain run "-- tool A b"; print -r -- $?' 2>&1
    brief
    assert_output "run +H: current for the recorded call
  call: zache run -- tool A b
0
zache: explain: unknown option: '-- tool A b'
3"
}

@test "explain's key form takes a keyless call by its hashed name" {
    tools_setup
    run cli_run 'ma() { typeset -g V=1 }; zache call -v V -- ma A
        n=$(hashed "ma A"); zache explain call "$n" | sed "s/$n/+H/"; print -r -- $pipestatus[1]
        zache explain call "${n[1,5]}"; print -r -- $?
        zache explain call "$n  -- ma A"; print -r -- $?' 2>&1
    brief
    assert_line --index 0 "call +H: current for the recorded call"
    assert_line --index 1 "  call: zache call -v V -- ma A"
    assert_line --index 2 "  function ma: unchanged"
    assert_line --index 3 "0"
    assert_line --index 4 --regexp "^zache: explain: a key is .*, or a hashed name from status: [+][0-9a-f]{4}$"
    assert_line --index 5 "3"
    assert_line --index 6 --regexp "^zache: explain: a key is .*, or a hashed name from status: '[+][0-9a-f]{8}  -- ma A'$"
    assert_line --index 7 "3"
    assert_equal "${#lines[@]}" 8
}

@test "explain completion --at P: by the place; a file at P with no record, a failure, an absent place" {
    # Owns the whole text of a failed verdict at a place.
    tools_setup
    run cli_run 'zache completion --keep-failure --at $HOME/zf/_t -- t 2>/dev/null
        zache explain completion --at $HOME/zf/_t | home
        print "#compdef x" > $HOME/zf/_x; zache explain completion --at $HOME/zf/_x | home
        print "#compdef u" > $HOME/zf/_u; chmod 000 $HOME/zf/_u; zache explain completion --at $HOME/zf/_u | home
        zache completion --keep-failure --at $HOME/zf/_b -- bad 2>/dev/null; zache explain completion --at $HOME/zf/_b | home
        zache explain completion --at $HOME/zf/_n | home
        zache explain completion --at zf/_n; print -r -- $?
        zache explain completion --at $HOME/zf/_n/ 2>&1 | home; print -r -- $pipestatus[1]
        zache explain completion --at zf/_n/; print -r -- $?' 2>&1
    brief
    assert_output "completion --at HOME/zf/_t: current for the recorded call
  call: zache completion --keep-failure --at HOME/zf/_t -- t
  command t: HOME/bin/t, unchanged
  file HOME/zf/_t: as zache wrote it, unchanged
completion --at HOME/zf/_x: absent
completion --at HOME/zf/_u: absent
completion --at HOME/zf/_b: failed (status 4) for the recorded call; later calls return 2 silently until an input changes; retry: zache clean completion HOME/zf/_b, or --force once
  call: zache completion --keep-failure --at HOME/zf/_b -- bad
  command bad: HOME/bin/bad, unchanged
  file HOME/zf/_b: absent, unchanged
completion --at HOME/zf/_n: absent
zache: explain: --at takes an absolute path: zf/_n
3
zache: explain: --at names a file: HOME/zf/_n/
3
zache: explain: --at names a file: zf/_n/
3"
}

@test "explain completion --at P: a P changed, removed, or a copy of zache's file at another place" {
    # Owns the whole text of --at's lines.
    tools_setup
    run cli_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        print junk >> $HOME/zf/_t; zache explain completion --at $HOME/zf/_t | home
        rm $HOME/zf/_t; zache explain completion --at $HOME/zf/_t | sed 1,3d | home
        zache completion --at $HOME/zf/_t -- t 2>/dev/null
        mkdir -m 755 $HOME/zg; cp $HOME/zf/_t $HOME/zg/_t; zache explain completion --at $HOME/zg/_t | home' 2>&1
    brief current stale 'its producer'
    assert_output "completion --at HOME/zf/_t: stale for the recorded call
  call: zache completion --at HOME/zf/_t -- t
  command t: HOME/bin/t, unchanged
  file HOME/zf/_t: changed since zache wrote it (inode, size or time)
  file HOME/zf/_t: gone since zache wrote it
completion --at HOME/zg/_t: absent; a call making it runs the producer and writes the file
  made at a start but kept nothing? its tool was not on PATH at the line (status 1, no message) or failed (status 2)"
}

@test "explain completion --at P: a record made at P spelt in another case names both" {
    tools_setup
    mkdir -p "$h/zf"
    [[ -d $h/ZF ]] || skip 'the file system tells case apart'
    [[ $(zsh_run 'print -r -- ${:-$HOME/ZF}(:P:t)') == ZF ]] || skip 'this :P gives the case on disk'
    run cli_run 'zache completion --at $HOME/zf/_t -- t 2>/dev/null
        zache explain completion --at $HOME/ZF/_t | sed 2,3d | home' 2>&1
    brief current stale 'its producer'
    assert_output "completion --at HOME/ZF/_t: stale for the recorded call
  place: was HOME/zf/_t, now HOME/ZF/_t
  file HOME/ZF/_t: as zache wrote it, unchanged"
}

@test "explain names a completion failure's cause beside a valid file it made stale, in the store and at a place" {
    # Owns the whole text of the failed verdict beside an earlier file.
    tools_setup
    bin_tool "$h/bin/w" '[ -n "$FAIL" ] && exit 5' 'echo "#compdef w"'
    run cli_run 'zache completion --keep-failure _w -- w; zache completion --keep-failure --at $HOME/zf/_w -- w 2>/dev/null
        print "# changed" >> $HOME/bin/w
        FAIL=1 zache completion --keep-failure _w -- w 2>/dev/null; FAIL=1 zache completion --keep-failure --at $HOME/zf/_w -- w 2>/dev/null
        zache explain completion _w | head -1
        zache explain completion --at $HOME/zf/_w | head -1 | sed "s|/[^ :]*/zf/_w|P|g"
        zache explain completion _w | grep -c "kept beside"'
    assert_output "completion _w: failed (status 5) for the recorded call; later calls return 2 silently until an input changes (the earlier file serves); retry, also removing it: zache clean completion _w, or --force once
completion --at P: failed (status 5) for the recorded call; later calls return 2 silently until an input changes (the earlier file serves); retry, also removing it unless it changed since zache wrote it: zache clean completion P, or --force once
0"
}

@test "explain names a kept failure beside a file: one beside a current file, one of another state beside a stale file" {
    # Owns the whole text of the two lines for a failure beside a file.
    tools_setup
    bin_tool "$h/bin/w" '[ -n "$FAIL" ] && exit 5' 'echo "#compdef w"'
    printf x > "$h/cf"
    run cli_run 'zache completion _w -- w; zache completion --at $HOME/zf/_w -- w 2>/dev/null
        FAIL=1 zache completion --keep-failure -f $HOME/cf _w -- w 2>/dev/null
        FAIL=1 zache completion --keep-failure -f $HOME/cf --at $HOME/zf/_w -- w 2>/dev/null
        zache explain completion _w | home
        zache explain completion --at $HOME/zf/_w | sed 1,3d | home
        print "# changed" >> $HOME/bin/w; print y > $HOME/cf
        zache explain completion _w | sed 1,2d | home
        zache clean completion _w >/dev/null; zache completion _w -- w
        zache explain completion _w | grep -c "kept beside"'
    brief current stale 'its producer'
    assert_output "completion _w: current for the recorded call
  call: zache completion _w -- w
  command w: HOME/bin/w, unchanged
  a failure is kept beside it, of another call or state, not read by the recorded call
  file HOME/zf/_w: as zache wrote it, unchanged
  a failure is kept beside it, of another call or state, not read by the recorded call
  command w: HOME/bin/w changed (inode, size or time)
  a failure of another state is kept beside it, failed (status 5)
0"
}

@test "explain --at takes one path: none is 3, a word after it is 3, and a file name outside the _name rule is 3, as in the call" {
    run cli_run 'zache explain completion --at; print -r -- $?
        zache explain completion --at /x/_a extra; print -r -- $?
        zache explain completion --at /x/BAD; print -r -- $?
        zache explain completion --at /x/_A; print -r -- $?' 2>&1
    assert_output "zache: explain: --at needs a value
3
zache: explain: --at takes one path, and nothing after it: extra
3
zache: explain: with --at the file's name is the _name: lower-case letters, digits and _ + -, starting with _: BAD
3
zache: explain: with --at the file's name is the _name: lower-case letters, digits and _ + -, starting with _: _A
3"
}

@test "explain --at refuses a place by the call's rules, worded as the call: a directory, a NUL, a relative path" {
    # The tools' copy of the parser's rules, on the same values.
    tools_setup
    run cli_run 'for v in $HOME/zf/_n/ $HOME/zf/a$'"'"'\0'"'"'b/_n zf/_n zf/_n/; do
            zache completion --at $v -- t 2>&1 | home; print -r -- $pipestatus[1]
            zache explain completion --at $v 2>&1 | home; print -r -- $pipestatus[1]
        done' 2>&1
    local i call explain
    assert_equal "${#lines[@]}" 16
    for (( i = 0; i < 16; i += 4 )); do
        call=${lines[i]#zache: completion: } explain=${lines[i+2]#zache: explain: }
        assert_equal "$explain" "$call"
        assert_equal "${lines[i+1]} ${lines[i+3]}" '3 3'
    done
    assert_line --index 4 "zache: completion: --at holds a NUL byte, which no path can: \$'HOME/zf/a\\C-@b/_n'"
}

@test "explain --at of a gone directory finds no record by a producer's words: only a record's --at item names its place" {
    # A producer's own words may hold `a P`.
    tools_setup
    run cli_run 'p=${HOME:P}/gone/_x
        zache completion --at $HOME/zf/_y -- t a $p 2>/dev/null
        zache explain completion --at $p | home' 2>&1
    brief
    assert_output "completion --at HOME/gone/_x: absent"
}

@test "explain restates a record's call by the words its miss was given: a kept completion failure's --keep-failure, words with a newline and a TAB" {
    tools_setup
    run cli_run 'zache completion --keep-failure _no -- bad 2>/dev/null
        zache explain completion _no | sed -n 2p
        zache run k -- tool $'"'"'a\nb'"'"' $'"'"'c\td'"'"'; print -r -- "$? ${(q+)REPLY}"
        zache run k -- tool $'"'"'a\nb'"'"' $'"'"'c\td'"'"'; print -r -- "$? ${(q+)REPLY}"
        zache explain run k | sed -n 2p' 2>&1
    assert_success
    assert_line --index 0 "  call: zache completion --keep-failure _no -- bad"
    assert_line --index 1 "0 \$'a\\nb c\\td'"
    assert_line --index 2 "0 \$'a\\nb c\\td'"
    assert_line --index 3 "  call: zache run k -- tool \$'a\\nb' \$'c\\td'"
    assert_equal "${#lines[@]}" 4
}

@test "explain prints a record made with --force without it: a one-time replacement is no part of the call" {
    # A value may be spelt --force.
    tools_setup
    bin_tool "$h/bin/--force"
    run cli_run 'zache run k -- tool a; zache run --force k -- tool a
        zache explain run k | head -2
        zache completion --at $HOME/zf/_t -- t 2>/dev/null
        zache completion --force --at $HOME/zf/_t -- t 2>/dev/null
        zache explain completion --at $HOME/zf/_t | head -2 | home
        zache run --force -c --force kc -- tool a >/dev/null
        zache explain run kc | sed -n 2p' 2>&1
    brief
    assert_output "run k: current for the recorded call
  call: zache run k -- tool a
completion --at HOME/zf/_t: current for the recorded call
  call: zache completion --at HOME/zf/_t -- t
  call: zache run -c --force kc -- tool a"
}

@test "explain of a kept failure whose input changed: stale, with the failure it recorded" {
    # Owns the whole text of a stale failure's verdict.
    tools_setup
    run cli_run 'zache run --keep-failure --var X k -- bad 2>/dev/null
        export X=1; zache explain run k | head -1'
    assert_output 'run k: stale in this shell, which failed (status 4); a start making it runs the producer again, unless the config changes what differs only after the call'
}
