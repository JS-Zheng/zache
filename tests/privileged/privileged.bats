#!/usr/bin/env bats
#
# What only root or a second account can set up. Writes /etc/passwd, so it runs
# only when asked by name, as root in a throwaway container with a 64 KiB tmpfs
# at /zache-full:
#
# docker run --tmpfs /zache-full:size=64k ... \
#     ZACHE_PRIVILEGED=container tests/run tests/privileged

load '../lib/test_helper.bash'

on_off='print -r -- ${${_zache_part:+on}:-off}'

setup() {
    [[ ${ZACHE_PRIVILEGED-} == container ]] ||
        skip 'the privileged run changes /etc/passwd: set ZACHE_PRIVILEGED=container in a throwaway container'
    # A skip would pass CI.
    [[ $(id -u) == 0 ]] || fail 'ZACHE_PRIVILEGED=container needs root'
    command -v runuser >/dev/null || fail 'ZACHE_PRIVILEGED=container needs runuser'
    # A minimal image has no useradd.
    local u id=2001
    for u in zt1 zt2; do
        if ! id -u "$u" >/dev/null 2>&1; then
            printf '%s:x:%s:%s::/nonexistent:/bin/sh\n' "$u" "$id" "$id" >> /etc/passwd
            printf '%s:x:%s:\n' "$u" "$id" >> /etc/group
        fi
        id=$((id + 1))
    done
    b=$(mktemp -d /var/tmp/zache-privileged.XXXXXX)
    chmod 755 "$b"
}

teardown() {
    [[ -z ${b-} ]] || rm -rf -- "$b"
}

# as USER HOME SCRIPT [VAR=VALUE...]
as() {
    local user=$1 home=$2 script=$3
    shift 3
    runuser -u "$user" -- env -i HOME="$home" PATH=/usr/bin:/bin \
        ZACHE_ROOT="$ZACHE_ROOT" "$@" "$ZSH_TEST_BIN" -f -c "$script"
}

as_root() {
    local home=$1 script=$2
    shift 2
    env -i HOME="$home" PATH=/usr/bin:/bin \
        ZACHE_ROOT="$ZACHE_ROOT" "$@" "$ZSH_TEST_BIN" -f -c "$script"
}

@test "a store under a root-owned sticky directory is made and used; a name another user made first is off" {
    mkdir "$b/scratch"
    chmod 1777 "$b/scratch"
    run as zt1 "$b" "zstyle ':zache:' dir '$b/scratch/zt1'; $load_plugin
        mk() { typeset -g x=v }; zache call -v x k -- mk
        print -r -- \$_zache_part/call/*(N:t); $on_off"
    assert_output "k
on"
    # zt2 took zt1's name first.
    runuser -u zt2 -- mkdir -m 700 "$b/scratch/taken"
    run as zt1 "$b" "zstyle ':zache:' dir '$b/scratch/taken'; $load_plugin
        $on_off"
    assert_line --index 0 --regexp "^zache: off: the store's root must be yours"
    assert_line --index 1 off
    run find "$b/scratch/taken" -mindepth 1
    assert_output ''
}

@test "a parent root owns that its group may write is refused, and nothing is made" {
    mkdir "$b/g"
    chmod 775 "$b/g"
    chown zt1 "$b"
    run as zt1 "$b" "zstyle ':zache:' dir '$b/g/zache'; $load_plugin
        $on_off"
    assert_line --index 0 --regexp "^zache: off: .*another user.*set zstyle ':zache:' dir to your own directory\$"
    assert_line --index 1 off
    run find "$b/g" -mindepth 1
    assert_output ''
}

@test "a root shell keeping the user's HOME never makes the user's store its own" {
    mkdir -p "$b/home/.cache"
    chown -R zt1 "$b/home"
    chmod 700 "$b/home/.cache"
    run as_root "$b/home" "$load_plugin
        $on_off"
    assert_line --index 0 --regexp '^zache: off: .*another user.*'
    assert_line --index 1 off
    run find "$b/home/.cache" -mindepth 1
    assert_output ''
    run as zt1 "$b/home" "$load_plugin
        mk() { typeset -g x=v }; zache call -v x k -- mk; $on_off"
    assert_output on
    run as_root "$b/home" "$load_plugin
        mk() { typeset -g x=v }; zache call -v x k2 -- mk; print -r -- \$? \$x; $on_off"
    assert_line --index 1 '0 v'
    assert_line --index 2 off
    run find "$b/home" -user root
    assert_output ''
    run as zt1 "$b/home" "$load_plugin
        print -r -- \$_zache_part/call/*(N:t); $on_off"
    assert_output "k
on"
}

@test "-o over another user's file in a sticky directory: the producer runs, the system refuses the rename, 2 with the write's line" {
    mkdir -p "$b/home" "$b/st"
    chown zt1 "$b/home"
    chmod 1777 "$b/st"
    echo theirs > "$b/st/p"
    chown zt2 "$b/st/p"
    chmod 666 "$b/st/p"
    run as zt1 "$b/home" "$load_plugin
        zache run -o $b/st/p -- sh -c 'echo ran > \$HOME/ran; echo mine'; print -r -- \$? \$(<\$HOME/ran) \$(<$b/st/p)"
    assert_line --index 0 --regexp "^zache: run: cannot write $b/st/p: ([Oo]peration not permitted|[Pp]ermission denied)$"
    assert_line --index 1 "2 ran theirs"
    assert_equal "${#lines[@]}" 2
}

@test "a partition another user owns at this shell's path is refused" {
    mkdir -p "$b/home/.cache"
    chown -R zt1 "$b/home"
    chmod 700 "$b/home/.cache"
    run as zt1 "$b/home" "$load_plugin
        print -r -- \$_zache_part"
    local part=$output
    chown zt2 "$part"
    run as zt1 "$b/home" "$load_plugin
        $on_off"
    assert_line --index 0 --regexp "^zache: off: the store's directory for this host and zsh must be yours"
    assert_line --index 1 off
}

@test "a directory of a partition's shape another user owns is never listed or removed" {
    mkdir -p "$b/home/.cache"
    chown -R zt1 "$b/home"
    chmod 700 "$b/home/.cache"
    run as zt1 "$b/home" "$load_plugin
        print -r -- \$_zache_part"
    local part=$output
    # Of this format, or it would never reach the owner's rule.
    local name=${part##*/}
    local old=${part%/*}/${name%%-*}-old-x86_64-5.0
    mkdir -m 700 "$old"
    chown zt2 "$old"
    run as zt1 "$b/home" "$load_plugin
        zache status | grep -E '^(other partitions|not removed|other formats)'
        zache clean --others; print -r -- \$?"
    assert_line --index 0 "other partitions: 0"
    assert_line --index 1 --partial "not removed"
    assert_line --index 2 --partial "removed nothing"
    assert_line --index 2 --partial "1 to remove by hand"
    assert_line --index 3 "0"
    assert_equal "${#lines[@]}" 4
    [[ -d $old ]] || { echo "not a directory: $old"; false; }
}

@test "a root shell keeping the user's HOME leaves zache's own files there uncompiled, and root's own; the user's start compiles them" {
    local z=$b/z start
    mkdir -p "$z" "$b/home"
    (cd "$ZACHE_ROOT" && tar --exclude='*.zwc' -cf - zache.plugin.zsh lib functions) | (cd "$z" && tar -xf -)
    chown -R zt1 "$b/home" "$z"
    start="zache which sh; print -r -- \$?"
    # Its files must be some seconds old.
    sleep 11
    run env -i HOME="$b/home" PATH=/usr/bin:/bin "$ZSH_TEST_BIN" -fic ". $z/zache.plugin.zsh; $start" </dev/null
    assert_line 0
    run find "$z" -name '*.zwc'
    assert_output ''
    run runuser -u zt1 -- env -i HOME="$b/home" PATH=/usr/bin:/bin "$ZSH_TEST_BIN" -fic ". $z/zache.plugin.zsh; $start" </dev/null
    assert_line 0
    run find "$z" -name '*.zwc' ! -user zt1
    assert_output ''
    assert [ -e "$z/lib/zache-command.zsh.zwc" ]
    # A system package: root's own files, read by all.
    rm -f "$z"/lib/*.zwc "$z"/functions/*.zwc
    chown -R 0 "$z"
    mkdir "$b/root"
    sleep 11
    env -i HOME="$b/root" PATH=/usr/bin:/bin "$ZSH_TEST_BIN" -fic ". $z/zache.plugin.zsh" </dev/null
    run find "$z" -name '*.zwc'
    assert_output ''
}

@test "a root shell keeping the user's HOME never makes a missing ~/.cache, which the user's start makes" {
    mkdir -p "$b/home"
    chown zt1 "$b/home"
    run as_root "$b/home" "$load_plugin
        $on_off"
    assert_line --index 0 --partial "zache: off: the store's parent directory is missing: $b/home/.cache"
    assert_line --index 1 off
    [[ ! -e $b/home/.cache ]] || { echo "exists: $b/home/.cache"; false; }
    run as zt1 "$b/home" "$load_plugin
        $on_off"
    assert_output on
    run find "$b/home" -user root
    assert_output ''
}

@test "-o in / names / itself, never //, in the written path" {
    run as_root "$b" "$load_plugin
        zache run -o /zache-o-test -- echo x; print -r -- \$? \$REPLY"
    local made=no
    [[ ! -e /zache-o-test ]] || { made=yes; rm -f /zache-o-test; }
    assert_output "0 /zache-o-test"
    [[ $made == yes ]] || false
}

@test "a .zwc cut short by a full disk is a failed write for run --source: the store line, no record, no .zwc and no text, delivered by a file outside the store" {
    # The output fits the disk and its .zwc does not. The lines differ, as
    # zcompile stores a repeated string once.
    grep -q ' /zache-full tmpfs ' /proc/mounts ||
        fail 'the privileged run needs docker run --tmpfs /zache-full:size=64k'
    mkdir -p "$b/bin" /zache-full/home/.cache
    printf '#!/bin/sh\ni=0; while [ $i -lt 400 ]; do echo "typeset -g V$i=$i; f$i() { print $i }"; i=$((i+1)); done\n' > "$b/bin/bigs"
    chmod 755 "$b/bin/bigs"
    run as_root /zache-full/home "path=($b/bin \$path)
        $load_plugin
        zache run --source ks -- bigs 2>&1; print -r -- source \$? \${#REPLY}
        print -r -- record \${#\${(M)\$(print -l \$_zache_part/run/*(N)):#*/ks}}
        f=(\$_zache_part/run_src/*(N:t)); print -r -- run_src \$#f
        print -r -- tmp \${#\${(f)\"\$(print -rl -- \$_zache_part/tmp/*(N))\"}}"
    rm -rf /zache-full/home
    assert_line --index 0 --regexp "^zache: store .*/tmp; "
    [[ ${lines[1]} == 'source 0 '[1-9]* ]] || fail "delivery: ${lines[1]}"
    assert_equal "${lines[*]:2}" "record 0 run_src 0 tmp 0"
}

@test "off, a run's file the cache home's full disk cannot take goes to TMPDIR" {
    grep -q ' /zache-full tmpfs ' /proc/mounts ||
        fail 'the privileged run needs docker run --tmpfs /zache-full:size=64k'
    mkdir -p "$b/bin" "$b/home" /zache-full/c
    printf '#!/bin/sh\nhead -c 100000 /dev/zero | tr "\\0" x\n' > "$b/bin/big"
    chmod 755 "$b/bin/big"
    # The home the system knows would take it first.
    run as_root "$b/home" "path=($b/bin \$path); XDG_CACHE_HOME=/zache-full/c TMPDIR=$b ZACHE_DISABLE=1
        hash -d \$USERNAME=/nonexistent
        $load_plugin
        zache run --path k -- big; print -r -- \$? \${REPLY#$b/} \$(wc -c < \$REPLY)
        print -r -- left /zache-full/c/zache-off/run/*(N)"
    rm -rf /zache-full/c
    assert_output --regexp '^0 zache-off(-0)?/run/[^ ]* 100000
left ?$'
}

@test "a .zwc cut short by a full disk is never put in place by zache compile: the line, 2, no .zwc and no temporary file" {
    grep -q ' /zache-full tmpfs ' /proc/mounts ||
        fail 'the privileged run needs docker run --tmpfs /zache-full:size=64k'
    # The lib without its comments fits the disk; with its .zwc it does not.
    local z=/zache-full/z
    mkdir -p "$z/lib" "$b/home"
    cp "$ZACHE_ROOT/zache.plugin.zsh" "$z"
    grep -v '^ *#' "$ZACHE_ROOT/lib/zache-store.zsh" > "$z/lib/zache-store.zsh"
    ln -s "$ZACHE_ROOT/lib/zache-command.zsh" "$z/lib"
    mkdir "$b/functions"
    cp "$ZACHE_ROOT"/functions/* "$b/functions"
    ln -s "$b/functions" "$z/functions"
    run as_root "$b/home" ". $z/zache.plugin.zsh; zache compile 2>&1; print -r -- st \$?
        print -r -- left $z/lib/*.zwc(DN:t)"
    rm -rf "$z"
    assert_line "zache: compile: cannot compile $z/lib/zache-store.zsh"
    assert_line 'st 2'
    refute_output --regexp 'left.*zache\.zsh\.zwc'
    refute_output --partial '.zache-compile-'
}

@test "-o through another user's symlink in a sticky directory: P is resolved by :P (:A below zsh 5.3), which reads the link itself, so its target is written; fs.protected_symlinks guards the open only" {
    # The kernel's protection of links applies to opening one, not to the file
    # it names.
    [[ $(cat /proc/sys/fs/protected_symlinks) == 1 ]] ||
        fail 'the privileged run needs fs.protected_symlinks on'
    mkdir -p "$b/home" "$b/st"
    chown zt1 "$b/home"
    chmod 1777 "$b/st"
    echo mine > "$b/home/f"
    chown zt1 "$b/home/f"
    ln -s "$b/home/f" "$b/st/l"
    chown -h zt2 "$b/st/l"
    run as zt1 "$b/home" "$load_plugin
        zache run -o $b/st/l -- echo new; print -r -- \$? \$(<\$HOME/f) \$([[ -L $b/st/l ]] && print link)"
    assert_output "0 new link"
}

@test "-o never touches another user's temporary file beside P, in a directory both can write" {
    mkdir -p "$b/home1" "$b/home2" "$b/sh"
    chown zt1 "$b/home1"; chown zt2 "$b/home2"
    chmod 777 "$b/sh"
    run as zt2 "$b/home2" "$load_plugin
        : > $b/sh/.p.zache.1; print -r -- made"
    assert_output made
    run as zt1 "$b/home1" "$load_plugin
        zache run -o $b/sh/p -- echo x; print -r -- \$? \$(<$b/sh/p)
        print -r -- left: $b/sh/.*(DN:t)"
    assert_output "0 x
left: .p.zache.1"
}

@test "a publish never removes another user's tmp/ file in the partition, its writer alive" {
    # kill -0 fails on another user's live process as on a gone one.
    mkdir -p "$b/home1"; chown zt1 "$b/home1"
    sleep 60 & local live=$!
    run as zt1 "$b/home1" "$load_plugin
        zache run k -- echo x >/dev/null; print -r -- \$_zache_part/tmp \$_zache_tmp_host"
    local tmp=${output% *} me=${output##* }
    : > "$tmp/$me.$live.1"
    run as zt1 "$b/home1" "$load_plugin
        zache run k2 -- echo y >/dev/null; print -r -- \$?"
    kill "$live"
    assert_output 0
    assert [ -e "$tmp/$me.$live.1" ]
}
