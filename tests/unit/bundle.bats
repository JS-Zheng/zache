#!/usr/bin/env bats
#
# bundle: a bundle ends as its lines run as calls, on and off, and runs none
# but those of which an input changed. Fake producers log each run to
# $HOME/log.

load '../lib/test_helper.bash'

# One bundle file a test, made here so that a single second ages them all: a
# file changed in the current second gets no record yet, and nothing can set a
# ctime back.
setup_file() {
    local i
    for i in {1..60}; do
        printf '%s\n' '# a comment' 'completion _ta -- ta x' '' 'completion _tb -- tb   # tb' \
            > "$BATS_FILE_TMPDIR/$i.zache"
    done
    sleep 1
}

setup() {
    h=$BATS_TEST_TMPDIR/home
    mkdir -p "$h/.config/zache/bundles"
    b=$h/.config/zache/bundles/b.zache
    producer ta
    producer tb
    ln -s "$BATS_FILE_TMPDIR/$BATS_TEST_NUMBER.zache" "$b"
}

# producer NAME [TEXT]: a completion's producer, its output holding TEXT.
producer() {
    bin_tool "$1" "echo $1 >> \"\$HOME/log\"" "printf '#compdef $1\n# %s\n' \"${2:-one}\""
}

# bundle_of LINE...: the bundle's file.
bundle_of() {
    rm -f "$b"
    printf '%s\n' "$@" > "$b"
}

# Waits until no bundle file nor completion was changed in the current second.
settled() {
    local f changed
    while IFS= read -r -d '' f; do
        changed=$(stat -L -c %Z "$f" 2>/dev/null || stat -L -f %c "$f")
        while (( changed >= $(date +%s) )); do sleep 0.1; done
    done < <(find -L "$h" \( -name '*.zache' -o -path '*/comp' -o -path '*/comp/*' \) -print0)
}

# b_start [LINE]: one start loading bundle b, or LINE, then the state it ends
# in: `ran` counts the lines run as calls, 0 when the record held.
b_start() {
    zsh_run "path=(\$HOME/bin \$path)
        $load_plugin
        $runs_fn
        integer ran=0; functions -c zache zache_real
        zache() { [[ \$1 != completion || \${+_zache_parse_only} == 1 ]] || ran+=1; zache_real \"\$@\" }
        ${1:-zache bundle b}
        print -r -- \"st=\$? ran=\$ran\"
        for f in _ta _tb; do
            l=(\$^fpath/\$f(N)); print -r -- \$f \${l:+\$(sed -n '\$p' \$l[1])}
        done
        runs" "${@:2}" </dev/null
}

# Starts until the record holds.
b_held() {
    b_start "$@" >/dev/null 2>&1
    settled
    b_start "$@" >/dev/null 2>&1
}

@test "a new bundle runs its lines as calls; the next start writes the record, and from then on no line runs, in the same state" {
    run b_start
    assert_output 'st=0 ran=2
_ta # one
_tb # one
runs 2'
    # In the file's order.
    run cat "$h/log"
    assert_output $'ta\ntb'
    settled
    run b_start
    assert_line 'st=0 ran=2'
    assert_line 'runs 2'
    run b_start
    assert_output 'st=0 ran=0
_ta # one
_tb # one
runs 2'
}

@test "a changed tool runs its own producer alone, at the start that meets it" {
    b_held
    producer tb two
    run b_start
    assert_output 'st=0 ran=1
_ta # one
_tb # two
runs 3'
    settled
    run b_start
    assert_line 'st=0 ran=1'
    run b_start
    assert_line 'st=0 ran=0'
    assert_line '_tb # two'
    assert_line 'runs 3'
}

@test "each input a line declares is judged, with use-hash and without" {
    local style n=0
    bin_tool tb 'echo tb >> "$HOME/log"' 'printf "#compdef tb\n# %s\n" "$(cat "$HOME/conf")-$X"'
    bin_tool other :
    bundle_of 'completion --cmd other --file ~/conf --var X _tb -- tb'
    for style in '' 'zstyle ":zache:" use-hash yes; '; do
        n=$((n + 1)); echo "conf$n" > "$h/conf"
        b_held "${style}zache bundle b" X=1
        run b_start "${style}zache bundle b" X=1
        assert_line 'st=0 ran=0'
        run b_start "${style}zache bundle b" X=2
        assert_line "_tb # conf$n-2"
        b_held "${style}zache bundle b" X=2
        echo new > "$h/conf"
        run b_start "${style}zache bundle b" X=2
        assert_line '_tb # new-2'
        b_held "${style}zache bundle b" X=2
        rm "$h/bin/other"
        run b_start "${style}zache bundle b" X=2
        assert_line 'st=0 ran=1'
        bin_tool other :
    done
}

@test "a tool found elsewhere on PATH is another state" {
    b_held
    mkdir "$h/first"
    bin_tool "$h/first/tb" 'printf "#compdef tb\n# first\n"'
    run b_start 'path=($HOME/first $path); zache bundle b'
    assert_line 'st=0 ran=1'
    assert_line '_tb # first'
}

@test "starts that alternate between two PATHs run the line that differs alone" {
    local i
    mkdir "$h/more"
    mv "$h/bin/tb" "$h/more/tb"
    b_held 'path=($HOME/more $path); zache bundle b'
    for i in 1 2; do
        run b_start
        assert_output 'st=0 ran=1
_ta # one
_tb # one
runs 2'
        run b_start 'path=($HOME/more $path); zache bundle b'
        assert_line 'st=0 ran=1'
        assert_line 'runs 2'
    done
}

@test "a completion made again at every start beside a bundle runs none of its lines" {
    local i
    bin_tool tc 'printf "#compdef tc\n"'
    b_held
    for i in 1 2; do
        run b_start "zache_real completion --var N _tc -- tc; zache bundle b; zache_real completion --var N _tc -- tc x" N=$i
        assert_line 'st=0 ran=0'
    done
}

@test "a completion another call replaced, one cleaned and one removed by hand are made again as their lines would" {
    b_held
    b_start 'zache_real completion _tb -- tb other >/dev/null'
    run b_start
    assert_line 'st=0 ran=1'
    assert_line 'runs 4'
    b_held
    run b_start 'zache clean completion _tb >/dev/null; zache bundle b'
    assert_line '_tb # one'
    assert_line 'runs 5'
    b_held
    rm "$h"/.cache/zache/*/comp/_tb
    run b_start
    assert_line '_tb # one'
    assert_line 'runs 6'
}

@test "a caller's IFS changes nothing: no line runs once held, and a changed line runs alone" {
    local m
    for m in '' --manual; do
        b_held "IFS=:; zache bundle $m b"
        run b_start "IFS=:; zache bundle $m b"
        assert_line 'st=0 ran=0'
    done
    b_held 'IFS=:; zache bundle b'
    producer tb two
    run b_start 'IFS=:; zache bundle b'
    assert_line 'st=0 ran=1'
    assert_line '_tb # two'
}

@test "a completion edited in place is seen as its line sees it" {
    b_held
    : > "$(echo "$h"/.cache/zache/*/comp/_tb)"
    run b_start
    assert_line 'st=0 ran=1'
    assert_line '_tb # one'
}

@test "a tool not found costs no line at a start, and its completion comes at the first start that finds it, auto and manual" {
    local m
    for m in '' --manual; do
        rm -f "$h/bin/tb"
        b_start 'zache clean --all'
        b_held "zache bundle $m b"
        run b_start "zache bundle $m b"
        assert_line 'st=0 ran=0'
        assert_line '_tb'
        producer tb "new$m"
        run b_start "zache bundle $m b"
        assert_line 'st=0 ran=1'
        assert_line "_tb # new$m"
    done
}

@test "a line whose tool fails is told at each start, the others served without a call; with --keep-failure it is told once and its tool not run" {
    local i
    bin_tool tb 'echo tb >> "$HOME/log"' 'exit 4'
    b_held
    for i in 1 2; do
        run b_start
        assert_line --partial 'zache: completion: _tb: failed '
        assert_line 'st=0 ran=1'
        assert_line '_ta # one'
    done
    bundle_of 'completion _ta -- ta x' 'completion --keep-failure _tb -- tb'
    b_held
    rm "$h/log"
    run b_start
    assert_output 'st=0 ran=1
_ta # one
_tb
runs 0'
    producer tb
    run b_start
    assert_line '_tb # one'
}

@test "a line the call itself refuses is told with its place at each start, on and off; the other lines load" {
    local off
    bundle_of '# a comment' 'completion _ta -- ta x' '' 'completion --var 1bad _tb -- tb'
    b_held
    for off in '' '' 1; do
        run b_start '' ZACHE_DISABLE=$off
        assert_line --index 0 "zache: bundle: $b:4: not a variable name, or one starting with _zache: 1bad"
        assert_line --index 1 "st=0 ran=${off:-0}"
        assert_line --index 2 '_ta # one'
    done
}

@test "a completion another start makes just before its line is called loads with no line of zsh's own" {
    # shellcheck disable=SC2016
    run b_start 'functions -c zache_real zache_once
        zache_real() { ( zache_once "$@" ) >/dev/null; zache_once "$@" }; zache bundle b'
    assert_output 'st=0 ran=2
_ta # one
_tb # one
runs 2'
}

@test "a line with a value the call refuses leaves the other lines' inputs their own, and runs nothing" {
    local bad
    for bad in "--cmd ''" "--file ''" "--var ''" "--var 'PATH[\$(touch pwned)1]'" "--var 'PATH[1/0]'"; do
        producer tb "one"
        bundle_of "completion $bad _ta -- ta x" 'completion --var X _tb -- tb'
        b_held 'cd; zache bundle b' X=1
        run b_start 'cd; zache bundle b' X=1
        assert_line 'st=0 ran=0'
        refute_output --partial 'zero'
        producer tb two
        run b_start 'cd; zache bundle b' X=2
        assert_line 'st=0 ran=1'
        assert_line '_tb # two'
    done
    assert [ ! -e "$h/pwned" ]
}

@test "manual: a line's own tool that left while another it names was absent is seen to come back" {
    bundle_of 'completion --cmd other _tb -- tb'
    b_held 'zache bundle --manual b'
    rm "$h/bin/tb"
    bin_tool other :
    b_held 'zache bundle --manual b'
    producer tb back
    run b_start 'zache bundle --manual b'
    assert_line '_tb # back'
}

@test "a tool that leaves while the bundle's start runs is seen to come back, auto and manual" {
    local m
    for m in '' --manual; do
        b_start 'zache clean --all'
        # ta's producer takes tb away.
        # shellcheck disable=SC2016
        bin_tool ta 'mv "$HOME/bin/tb" "$HOME/away"' 'printf "#compdef ta\n# one\n"'
        b_start "zache bundle $m b"
        assert [ ! -e "$h/bin/tb" ]
        settled
        b_start "zache bundle $m b"
        mv "$h/away" "$h/bin/tb"
        b_start "zache bundle $m b"
        run b_start "zache bundle $m b"
        assert_line '_tb # one'
    done
}

@test "a tool that leaves as its line is called is seen to come back, though another it names is absent, auto and manual" {
    local m
    bundle_of 'completion --cmd absent _tb -- tb'
    for m in '' --manual; do
        b_start 'zache clean --all'
        settled
        # shellcheck disable=SC2016
        b_start 'functions -c zache_real once
            zache_real() {
                [[ $1 != completion ]] || command mv $HOME/bin/tb $HOME/away; once "$@" }; zache bundle '"$m b"
        mv "$h/away" "$h/bin/tb"
        run b_start "zache bundle $m b"
        assert_line '_tb # one'
    done
}

@test "a tool upgraded while the bundle's start runs is not held as it was" {
    b_held
    producer ta
    sed 's/one/two/' "$h/bin/tb" > "$h/new"
    chmod +x "$h/new"
    # Once ta's line has run, the state taken before it.
    # shellcheck disable=SC2016
    b_start 'functions -c zache_real once; zache_real() { once "$@"; local r=$?
        [[ $2 != _ta || ! -e $HOME/new ]] || command mv $HOME/new $HOME/bin/tb; return r }; zache bundle b'
    settled
    b_start
    run b_start
    assert_line '_tb # two'
}

@test "a tool replaced by one of the same size and mtime is seen" {
    b_held
    cp -p "$h/bin/tb" "$h/tb.old"
    sed 's/one/two/' "$h/tb.old" > "$h/bin/tb"
    touch -r "$h/tb.old" "$h/bin/tb"
    run b_start
    assert_line 'st=0 ran=1'
    assert_line '_tb # two'
}

@test "manual: an update made while a start is under way stands, the first or a second one" {
    b_held 'zache bundle --manual b'
    # ta's producer, in the start each time, upgrades tb and updates.
    # shellcheck disable=SC2016
    local mid='functions -c zache_real once; zache_real() { once "$@"; local r=$?
        [[ $2 != _ta ]] || ( once bundle update b ) >/dev/null; return r }; zache bundle --manual b'
    b_start 'zache bundle update b'
    b_start "$mid"
    settled
    producer tb two
    b_start 'zache bundle --manual b'
    run b_start 'zache bundle --manual b'
    assert_line '_tb # two'
}

@test "manual: an update or a clean made during the start that writes the first record stands, also after auto" {
    local how first
    bundle_of 'completion _tb -- tb' 'completion _ta -- ta'
    while IFS='|' read -r first how; do
        producer tb one
        b_start 'zache clean --all'
        b_start "zache bundle $first b"
        settled
        # Once ta's line has run, tb's is settled: tb is upgraded then.
        # shellcheck disable=SC2016
        b_start 'functions -c zache_real once; zache_real() { once "$@"; local r=$?
            [[ $2 != _ta ]] || { sed "s/one/two/" $HOME/bin/tb > $HOME/new
                chmod +x $HOME/new; command mv $HOME/new $HOME/bin/tb
                ( once '"$how"' ) >/dev/null }; return r }; zache bundle --manual b'
        settled
        b_start 'zache bundle --manual b'
        run b_start 'zache bundle --manual b'
        assert_line '_tb # two' || fail "$how after ${first:-auto}"
    done <<'EOF'
--manual|bundle update b
--manual|bundle update
--manual|clean completion _tb
|bundle update b
EOF
}

@test "manual: a completion replaced or removed under the record is made again, and it alone; the record then holds" {
    local how rec=$h/record
    b_held 'zache bundle --manual b'
    for how in 'zache_real completion _tb -- tb other' 'command rm $_zache_part/comp/_tb' \
        'zache clean completion _tb | :'; do
        b_start "$how >/dev/null"
        : > "$h/log"
        run b_start 'zache bundle --manual b'
        assert_line 'st=0 ran=1'
        assert_line '_tb # one'
        assert_line 'runs 1'
        settled
        b_start 'zache bundle --manual b'
        settled
        # comp/ moved for another completion: one start notes it.
        b_start 'zache_real completion _tc -- ta >/dev/null'
        settled
        b_start 'zache bundle --manual b'
        cp -p "$h"/.cache/zache/*/bundle/+* "$rec"
        run b_start 'zache bundle --manual b'
        assert_line 'st=0 ran=0'
        run cmp "$h"/.cache/zache/*/bundle/+* "$rec"
        assert_success
        [[ ! $rec -nt $(ls "$h"/.cache/zache/*/bundle/+*) && ! $(ls "$h"/.cache/zache/*/bundle/+*) -nt $rec ]] ||
            fail "$how: the record is written at every start"
        # Its time and each of the two completions'.
        [[ $(tr '\0' '\n' < "$rec" | grep -cxE '[0-9]+\.[0-9]+') == 3 ]] ||
            fail "$how: no time of comp/ kept"
    done
}

@test "manual: an update stands against a slow start that began before it and ends after the new completion settled" {
    local slow
    # One line: with another settled, the slow start's own record would hide it.
    bundle_of 'completion _tb -- tb'
    b_held 'zache bundle --manual b'
    b_start 'zache bundle update b'
    # Two whole starts run inside the slow one, after its producer made the old text.
    bin_tool tb 'printf "#compdef tb\n# old\n"' ': > "$HOME/began"' 'until [ -e "$HOME/go" ]; do sleep 0.1; done'
    b_start 'zache bundle --manual b' >/dev/null 2>&1 3>&- &
    slow=$!
    until [[ -e $h/began ]]; do sleep 0.1; done
    producer tb new
    b_start 'zache bundle update b'
    b_held 'zache bundle --manual b'
    run b_start 'zache bundle --manual b'
    : > "$h/go"
    wait "$slow"
    assert_line 'st=0 ran=0'
    assert_line '_tb # new'
    run b_start 'zache bundle --manual b'
    assert_line '_tb # new'
}

@test "manual: a completion removed while its tool is gone is made again once the tool is back" {
    b_held 'zache bundle --manual b'
    b_start 'command rm $_zache_part/comp/_tb'
    mv "$h/bin/tb" "$h/tb"
    b_held 'zache bundle --manual b'
    mv "$h/tb" "$h/bin/tb"
    run b_start 'zache bundle --manual b'
    assert_line '_tb # one'
}

@test "a line whose --cmd is absent and whose own tool leaves during the start runs once the tool is back, auto and manual" {
    local m
    for m in '' --manual; do
        b_start 'zache clean --all'
        bundle_of 'completion _ta -- ta' 'completion --cmd absent _tb -- tb'
        settled
        mkdir -p "$h/opt"
        producer tb "back$m"
        mv "$h/bin/tb" "$h/opt/tb"
        # Moved with its directory, so its identity returns with it.
        # shellcheck disable=SC2016
        bin_tool ta '[ ! -e "$HOME/leave" ] || mv "$HOME/opt" "$HOME/away"' 'printf "#compdef ta\n# one\n"'
        : > "$h/leave"
        b_start 'path+=($HOME/opt); zache bundle '"$m b"
        rm "$h/leave"
        mv "$h/away" "$h/opt"
        run b_start 'path+=($HOME/opt); zache bundle '"$m b"
        assert_line "_tb # back$m"
        rm "$h/opt/tb"
    done
}

@test "manual: update says a record the store cannot take, 2" {
    skip_root 'root writes in any directory'
    b_held 'zache bundle --manual b'
    chmod 500 "$h"/.cache/zache/*/bundle
    run b_start 'zache bundle update b; print -r -- $?'
    chmod 700 "$h"/.cache/zache/*/bundle
    assert_store_line
    assert_line 2
    refute_line --partial 'judged again'
}

@test "manual: a changed tool is unseen until update, which has the next start judge each line and run the changed one" {
    b_held 'zache bundle --manual b'
    producer tb two
    run b_start 'zache bundle --manual b'
    assert_line 'st=0 ran=0'
    assert_line '_tb # one'
    run b_start 'zache bundle update b'
    assert_line --index 0 'zache: bundle: b: each line judged again at the next start'
    run b_start 'zache bundle --manual b'
    assert_line 'st=0 ran=2'
    assert_line '_tb # two'
    assert_line 'runs 3'
}

@test "manual: a tool removed or failing after update leaves what its line would leave, at every start" {
    local i
    b_held 'zache bundle --manual b'
    bin_tool tb 'exit 1'
    b_start 'zache bundle update'
    b_start 'zache bundle --manual b'
    for i in 1 2; do
        run b_start 'zache bundle --manual b'
        assert_line --partial 'zache: completion: _tb: failed '
        assert_line 'st=0 ran=1'
    done
}

@test "the same bundle loaded auto after manual is judged as auto" {
    b_held 'zache bundle --manual b'
    producer tb two
    run b_start
    assert_line '_tb # two'
}

@test "update names what it did not find, takes no option or path, and leaves auto bundles" {
    b_held
    run b_start 'zache bundle update; zache bundle update b nope; zache bundle update -x; print -r -- $?; zache bundle update a/b; print -r -- $?'
    assert_line --index 0 'zache: bundle: no record of a manual bundle (one not loaded twice yet has none)'
    assert_line --index 1 'zache: bundle: no record of a manual bundle: b, nope (one not loaded twice yet has none)'
    assert_line --index 3 3
    assert_line --index 5 3
    run b_start
    assert_line 'st=0 ran=0'
}

@test "off, a bundle is its lines: each producer runs at each start; update is off's line, 2" {
    local n
    for n in 2 4; do
        run b_start '' ZACHE_DISABLE=1
        assert_output "st=0 ran=2
_ta # one
_tb # one
runs $n"
    done
    run b_start 'zache bundle update; print -r -- $?' ZACHE_DISABLE=1
    assert_line --index 0 'zache: bundle: off: ZACHE_DISABLE is set'
    assert_line --index 1 2
}

@test "a file absent, a directory or unreadable, and a name no bundle has, on and off" {
    local off
    mkdir "$h/dir.zache"
    for off in '' 1; do
        run b_start 'for f in $HOME/dir.zache $HOME/none.zache nope; do zache bundle $f; print -r -- $?; done' ZACHE_DISABLE=$off
        assert_line --index 0 "zache: bundle: no bundle file: $h/dir.zache"
        assert_line --index 1 2
        assert_line --index 2 "zache: bundle: no bundle file: $h/none.zache"
        assert_line --index 3 2
        assert_line --index 4 "zache: bundle: no bundle nope: looked for $h/.config/zache/bundles/nope.zache and $h/.zache/nope.zache"
        assert_line --index 5 2
        run b_start 'for f in Upper "" .x a/b; do zache bundle $f; print -r -- $?; done; zache bundle; print -r -- $?
            zache bundle b b; print -r -- $?; zache bundle --manual; print -r -- $?; zache bundle --nope b; print -r -- $?' ZACHE_DISABLE=$off
        assert_equal "$(grep -cx 3 <<<"$output")" 8
        assert_line 'zache: bundle: takes [--manual] NAME, or an absolute path'
        assert_line 'zache: bundle: unknown option: --nope'
        assert_line 'runs 0'
    done
    skip_root 'root reads any file'
    bundle_of 'completion _ta -- ta'
    chmod 000 "$b"
    for off in '' 1; do
        run b_start 'zache bundle b; print -r -- $?' ZACHE_DISABLE=$off
        assert_line --index 0 "zache: bundle: $b: cannot be read"
        assert_line --index 1 2
    done
}

@test "a line that is no completion's, or has a word zsh would expand or run, is refused with its place, on and off, before any line runs" {
    local off l cases
    cases=('run k -- ta|a bundle holds completion lines: run' 'completion --force _x -- ta|not an option a bundle'"'"'s line takes: --force'
        'completion --at ~/x -- ta|not an option a bundle'"'"'s line takes: --at' 'completion -v X _x -- ta|not an option a bundle'"'"'s line takes: -v' 'completion _x --cmd|takes [_name] -- COMMAND [ARGS...]'
        'completion --cmd|--cmd needs a value' 'completion x -- ta|takes [_name] -- COMMAND [ARGS...]' 'completion _x -- |takes [_name] -- COMMAND [ARGS...]'
        'completion _ta -- tb|line 1 makes _ta too' 'completion -h|not an option a bundle'"'"'s line takes: -h'
        # shellcheck disable=SC2016
        'completion _x -- ta "$x"|a bundle runs no code: write the value, quoted, not '"'\"\$x\"'")
    # shellcheck disable=SC2016
    for l in '$HOME/x' '"$x"' '`x`' '"`x`"' 'a;b' 'a&' 'a|b' '<x' '>x' '(x)' '*' 'a?' '[x]' '{a,b}' 'a^b' 'a#b' '=ta' '~root' '~+' "'abc" '"abc' 'abc\'; do
        cases+=("completion _x -- ta $l|a bundle runs no code: write the value, quoted, not ")
    done
    for off in '' 1; do
        : > "$h/all"
        for l in "${cases[@]}"; do
            printf '%s\n' 'completion _ta -- ta' "${l%|*}" > "$h/c$((++n)).zache"
        done
        run b_start 'for f in $HOME/c<->.zache(n); do zache bundle $f; print -r -- $?; done' ZACHE_DISABLE=$off
        n=0
        for l in "${cases[@]}"; do
            assert_line --index $((2 * n)) --partial "zache: bundle: $h/c$((n + 1)).zache:2: ${l##*|}"
            assert_line --index $((2 * n + 1)) 2
            n=$((n + 1))
        done
        n=0
        assert_line 'runs 0'
    done
}

@test "a bundle's file with CRLF line ends reads as one without, its lines' numbers too, on and off" {
    local off
    bin_tool tw 'printf "#compdef tw\n# "; printf "%s|" "$@"; echo'
    printf '%s\r\n' '' '# a comment' 'completion _ta -- tw a b' '' 'completion --file x _tb -- tw' > "$h/c.zache"
    for off in '' 1; do
        run b_start 'zache bundle $HOME/c.zache; cat $fpath[1]/_ta' ZACHE_DISABLE=$off
        assert_line '# a|b|'
        assert_line --partial "$h/c.zache:5: "
    done
}

@test "words are read as zsh reads them, a leading ~ the HOME of the load, on and off; another HOME is another state" {
    local off want="a b|c\$d|e'f|g h|*.x||$h/y|a~b|x=1|"
    # shellcheck disable=SC2016
    bin_tool tw 'printf "#compdef tw\n# "; printf "%s|" "$@"; echo'
    # shellcheck disable=SC2016
    bundle_of "completion _ta -- tw 'a b' 'c\$d' \"e'f\" g\\ h \"*.x\" '' ~/y a~b x=1"
    for off in '' 1; do
        run b_start '' ZACHE_DISABLE=$off
        assert_line "_ta # $want"
    done
    b_held
    run b_start 'f=$HOME/.config/zache/bundles/b.zache; HOME=/elsewhere; zache bundle $f'
    assert_line 'st=0 ran=1'
    assert_line --partial '|/elsewhere/y|'
}

@test "the file is looked for in XDG_CONFIG_HOME, then ZDOTDIR's or HOME's .zache; a relative XDG_CONFIG_HOME is ignored, on and off" {
    local off
    mkdir -p "$h/xdg/zache/bundles" "$h/zache/bundles" "$h/.zache" "$h/zd/.zache"
    producer tx xdg; producer te cwd; producer th home; producer tz zdotdir
    echo 'completion _ta -- tx' > "$h/xdg/zache/bundles/b.zache"
    echo 'completion _ta -- te' > "$h/zache/bundles/b.zache"
    echo 'completion _ta -- th' > "$h/.zache/n.zache"
    echo 'completion _ta -- tz' > "$h/zd/.zache/n.zache"
    for off in '' 1; do
        run b_start '' ZACHE_DISABLE=$off XDG_CONFIG_HOME="$h/xdg"
        assert_line '_ta # xdg'
        run b_start 'cd; zache bundle b' ZACHE_DISABLE=$off XDG_CONFIG_HOME=.
        assert_line '_ta # one'
        run b_start 'zache bundle n' ZACHE_DISABLE=$off
        assert_line '_ta # home'
        run b_start 'zache bundle n' ZACHE_DISABLE=$off ZDOTDIR="$h/zd"
        assert_line '_ta # zdotdir'
    done
}

@test "a file its group may write loads; one another user may write is refused, 2, on and off" {
    local off
    bundle_of 'completion _ta -- ta'
    for off in '' 1; do
        chmod 664 "$b"
        run b_start '' ZACHE_DISABLE=$off
        assert_line 'st=0 ran=1'
        # One bit, as 666 has both.
        chmod 602 "$b"
        run b_start 'zache bundle b; print -r -- $?' ZACHE_DISABLE=$off
        assert_line --index 0 "zache: bundle: another user owns or may write $b: it names what a start runs"
        assert_line --index 1 2
    done
}

@test "an edited file is judged anew, though its size and mtime are the same" {
    bundle_of 'completion _ta -- ta'
    touch -t 202001010000 "$b"
    b_held
    settled
    printf 'completion _ta -- tb\n' > "$b"
    touch -t 202001010000 "$b"
    run b_start
    assert_line 'st=0 ran=1'
    assert_line '_ta # one'
    assert_line 'runs 2'
}

@test "a file changed in this second gets no record, though its mtime was set back, nor is a line held whose completion was; a file dated ahead gets one" {
    # Tried again when the second ends in between.
    local count='n=($_zache_part/bundle/*(N)); [[ $s == ${(%):-%D{%s}} ]] && break; done; print -r -- records=$#n tries ended: $(( i < 20 ))'
    b_start
    settled
    # shellcheck disable=SC2016
    run b_start 'f=$HOME/f.zache; for i in {1..20}; do
        command rm -f $_zache_part/bundle/*(N); print "completion _ta -- ta x # $i" > $f; command touch -t 202001010000 $f
        s=${(%):-%D{%s}}; zache bundle $f; '"$count"
    assert_line 'records=0 tries ended: 1'
    # _ta is run by both loads, _tb by the first.
    # shellcheck disable=SC2016
    run b_start 'for i in {1..20}; do
        command rm -f $_zache_part/bundle/*(N); command touch -t 202001010000 $_zache_part/comp/_ta; ran=0
        s=${(%):-%D{%s}}; zache bundle b; zache bundle b; [[ $s == ${(%):-%D{%s}} ]] && break; done; print -r -- tries ended: $(( i < 20 ))'
    assert_line 'tries ended: 1'
    assert_line 'st=0 ran=3'
    echo 'completion _ta -- ta x' > "$h/ahead.zache"
    touch -t 209901010000 "$h/ahead.zache"
    settled
    # shellcheck disable=SC2016
    run b_start 'zache bundle $HOME/ahead.zache; n=($_zache_part/bundle/*.ahead(N)); print -r -- records=$#n'
    assert_line 'records=1'
}

@test "a damaged record is a silent miss: cut, or its fields run together" {
    b_held
    local r how
    r=$(echo "$h"/.cache/zache/*/bundle/*)
    cp "$r" "$h/good"
    # shellcheck disable=SC2016
    for how in 'head -c 40' "tr '\\000' ' ' <" ':'; do
        eval "LC_ALL=C $how \"\$h/good\"" > "$r"
        run b_start
        assert_line --index 0 'st=0 ran=2'
        assert_line 'runs 2'
    done
}

@test "a line's number damaged in the record is a miss, and runs no code" {
    b_held
    local r n
    r=$(echo "$h"/.cache/zache/*/bundle/*)
    cp "$r" "$h/good"
    # Read once a line has changed.
    producer tb two
    for n in 0 x; do
        # shellcheck disable=SC2016
        zsh_run 'zmodload zsh/mapfile; f=$mapfile[$HOME/good]
            mapfile[$HOME/bad]=${f/$'"'\\0'1\$'\\n'2/\$'\\0'$n\$'\\n'2}"
        run cmp "$h/good" "$h/bad"
        assert_failure
        cp "$h/bad" "$r"
        run b_start
        assert_line --index 0 'st=0 ran=2'
        assert_line '_tb # two'
    done
}

@test "a record the store cannot take: the store line, the lines still run, 0 under ERR_EXIT" {
    skip_root 'root writes in any directory'
    b_held
    chmod 500 "$h"/.cache/zache/*/bundle
    producer tb two
    b_start
    settled
    run b_start 'setopt err_exit; zache bundle b; print -r -- after'
    chmod 700 "$h"/.cache/zache/*/bundle
    assert_store_line
    assert_line after
    assert_line '_tb # two'
}

@test "a completion comp/ does not take is made again at every start, auto and manual, and held once comp/ takes it" {
    skip_root 'root writes in any directory'
    local m i
    for m in '' --manual; do
        b_start 'zache clean --all'
        chmod 500 "$h"/.cache/zache/*/comp
        settled
        for i in 1 2; do
            run b_start "zache bundle $m b"
            assert_line 'st=0 ran=2'
            refute_line '_tb # one'
        done
        chmod 700 "$h"/.cache/zache/*/comp
        b_held "zache bundle $m b"
        run b_start "zache bundle $m b"
        assert_line 'st=0 ran=0'
        assert_line '_tb # one'
    done
}

@test "a changed tool's completion that comp/ does not take is made again at every start, and the earlier one keeps serving" {
    skip_root 'root writes in any directory'
    local i
    b_held
    producer tb two
    chmod 500 "$h"/.cache/zache/*/comp
    for i in 1 2 3; do
        run b_start
        assert_line '_tb # one'
        assert_line 'st=0 ran=1'
    done
    chmod 700 "$h"/.cache/zache/*/comp
    run b_start
    assert_line '_tb # two'
}

@test "a line that delivers nothing ends no start under ERR_EXIT and fires no ZERR trap, on and off" {
    local off i
    rm "$h/bin/tb"
    for off in '' 1; do
        for i in 1 2; do
            run b_start 'setopt err_exit; TRAPZERR() { print trapped }; zache bundle b; print -r -- "after $?"' ZACHE_DISABLE=$off
            refute_line trapped
            assert_line 'after 0'
            settled
        done
    done
}

@test "a bundle leaves nothing of zache's in the caller's scope, keeps the caller's options and REPLY, and warns of no global, on and off" {
    local off
    for off in '' 1; do
        run b_start 'f() { setopt local_options warn_create_global ksh_arrays; local REPLY=mine; zache bundle b
                print -r -- "$REPLY $([[ -o ksh_arrays ]] && print on)"; }; f 2>&1
            print -r -- "left ${(k)parameters[(I)_zache_(def|mode|lines|cmds)]} ${+EPOCHSECONDS}"' ZACHE_DISABLE=$off
        assert_line --index 0 'mine on'
        assert_line --index 1 'left  0'
    done
}

@test "two files of one name in two directories, and names of any characters, are records of their own that status and update know" {
    local names=(.foo 'a*' 'a[b]' 'a~b' 'a b' 'a@m' 'a-b' ab) n
    mkdir "$h/other"
    for n in "${names[@]}" 'other/ab'; do echo 'completion _ta -- ta x' > "$h/$n.zache"; done
    # shellcheck disable=SC2016
    local all='for f in $HOME/*.zache(D) $HOME/other/ab.zache; do zache bundle --manual $f; done'
    b_held "$all"
    run b_start "$all; zache status"
    assert_line 'bundles: 9, 9 manual: judged again only after zache bundle update'
    run b_start "$all"
    assert_line 'st=0 ran=0'
    run b_start "zache bundle update .foo 'a*' ab; zache status"
    # In the order of the records' names, which start with an inode: `ab`, of
    # two directories, may come first.
    assert_line --index 0 --regexp '^zache: bundle: ([.]foo, a[*], ab|ab, [.]foo, a[*]): each line judged again at the next start$'
    assert_line --regexp "^  a@m  manual  \+[0-9]+[.]a@m\$"
}

@test "status lists each bundle and its mode; explain says a manual one judges a stale completion only after update" {
    b_held
    run b_start 'zache status'
    # In the summary, and in the details below it.
    [[ ${output%%details:*} == *$'\nbundles: 1\n'* ]] || fail "summary: $output"
    assert_line 'bundles: 1'
    assert_line --regexp '^  b  auto  \+[0-9]+[.]b$'
    producer tb two
    run b_start 'zache explain completion _tb'
    refute_line --partial 'manual bundle'
    producer tb
    b_start
    b_held 'zache bundle --manual b'
    run b_start 'zache status'
    assert_line 'bundles: 1, 1 manual: judged again only after zache bundle update'
    producer tb two
    run b_start 'zache explain completion _tb'
    assert_line '  if a manual bundle holds this line, it judges it again only after zache bundle update'
}

@test "clean --all takes the bundles' records; a completion cleaned is made again at the next start" {
    # shellcheck disable=SC2016
    local ls='print -rl -- $_zache_part/bundle/*(N:t:e)'
    b_held 'zache bundle --manual b'
    run b_start "zache run k -- echo; cf() { CV=1; }; zache call -v CV ck -- cf; zache clean call ck; zache clean run k
        mkdir -m 700 \$_zache_part.9; zache clean --others; $ls"
    assert_line --partial 'removed partition'
    refute_line --partial 'bundle records'
    assert_line b
    run b_start "zache clean completion _tb; zache bundle --manual b"
    refute_line --partial 'bundle records'
    assert_line '_tb # one'
    b_held
    run b_start "zache clean --all; $ls"
    assert_line 'removed bundle records: 1'
    refute_line b
    run b_start 'zache clean --all'
    assert_line 'removed nothing: no record or completion'
}

@test "a file where the bundles' directory goes: the store line, the lines still run; status and clean say why and leave it" {
    b_start
    local d
    d=$(ls -d "$h"/.cache/zache/*/)
    echo mine > "${d}bundle"
    settled
    run b_start
    assert_store_line --index 0
    assert_line 'st=0 ran=2'
    run b_start 'zache status; zache clean --all'
    assert_line --partial 'bundles'
    assert_line --partial 'zache: clean: '
    refute_line --partial 'removed bundle records'
    assert_equal "$(cat "${d}bundle")" mine
}

@test "a zache-bundle of another build, or missing: 2 with its line, no line run, on and off" {
    local z=$h/z off
    copy_zache "$z"
    other_build "$z/functions/zache-bundle"
    for off in '' 1; do
        # shellcheck disable=SC2016
        run zsh_run '. $HOME/z/zache.plugin.zsh; path=($HOME/bin $path); zache bundle b; print -r -- $?' ZACHE_DISABLE=$off
        assert_line --index 0 --partial 'zache was updated '
        assert_line --index 1 2
    done
    rm "$z/functions/zache-bundle"
    # shellcheck disable=SC2016
    run zsh_run '. $HOME/z/zache.plugin.zsh; path=($HOME/bin $path); zache bundle b; print -r -- $?' ZACHE_DISABLE=1
    assert_line --index 0 --regexp "^zache: off: cannot read zache's own file: .*/zache-bundle\$"
    assert_line --index 1 2
    assert [ ! -e "$h/log" ]
}

@test "auto: a change reaches the line that declares the input, not a line of another kind of input" {
    bundle_of 'completion --file ~/f _ta -- ta' 'completion --var V _tb -- tb'
    printf 1 > "$h/f"
    b_held 'export V=1; zache bundle b'
    : > "$h/log"
    b_start 'export V=2; zache bundle b'
    assert_equal "$(<"$h/log")" tb
    settled
    b_start 'export V=2; zache bundle b'
    printf 22 > "$h/f"
    : > "$h/log"
    b_start 'export V=2; zache bundle b'
    assert_equal "$(<"$h/log")" ta
}
