# How it works

`zoxide init zsh` prints the same script every time, unless zoxide or its settings change.
zache saves the script together with a record of what it depends on. The next time, it
compares that record instead of running zoxide.

```text
zache run --var _ZO_ECHO -- zoxide init zsh && eval "$REPLY"
                │
                ▼
   find zoxide on PATH ─────────── not there ──▶ return 1, silently
                │
                ▼
   collect what it depends on:
     zoxide's path, size, inode, times
     its arguments
     the value of _ZO_ECHO
                │
                ▼
   same as in the record? ── yes ──▶ HIT: return the saved script
                │
                no
                ▼
   MISS: run zoxide ── it fails ──▶ print an error, save nothing, return 2
                │
                ▼
   save the new script and return it
```

A hit takes a few `stat` calls and one file read, all inside zsh. It doesn't fork or start
a program.

## Why not use an expiry time?

With a short expiry time, you run tools for no reason. With a long one, you get an outdated
script after an upgrade. zache ignores the age of an entry and only checks whether something
changed.

The downside is that it can only check what it knows about. The tool and its arguments are
always included, but you have to [declare](reference.md#inputs) other files and variables.

## What if two shells start at once?

zache writes each record to a temporary file and then renames it, so another shell sees
either the old record or the new one, never a partial one. If two shells need to update the
same record, both run the tool and either result is fine. There are no locks.

Each record also contains its own length, so zache can detect and discard one that was cut
short by a full disk.

## What if a tool fails?

`eval "$(tool)"` runs whatever the tool printed before it failed. zache discards that
output, prints a one-line error and tries again in the next shell. If you already had a
working completion, it stays in place.

## Where is the cache?

Everything is in one directory, which these docs call the *store*:

```text
~/.cache/zache/
  <format>-<host>-<arch>-<zsh version>/     only readable by you
    run/      scripts
    comp/     completions, on your fpath
    call/     your functions' variables
    dump/     compinit's dump
```

Each combination of host, CPU architecture and zsh version has its own directory, so shared
home directories and zsh upgrades work without any configuration.

## Is it safe to run code from a cache?

It's as safe as your `.zshrc`, as long as nobody else can write to it. zache checks this
once per shell and turns itself off if another user could change the store. See
[SECURITY.md](../SECURITY.md) for details.

When zache is off, for this or any other reason, your tools run normally on every start, so
your config still works.
