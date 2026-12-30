# Reference

This page lists every command, option, setting and message. If you're new to zache, start
with the [README](../README.md) or the [guide](guide.md).

**Commands** · [run](#run) · [completion](#completion) · [call](#call) · [which](#which) · [brew shellenv](#brew-shellenv) · [bundle](#bundle)<br>
**Maintenance** · [status](#status) · [explain](#explain) · [clean](#clean) · [compile](#compile) · [init](#init) · [help and --version](#help-and---version)<br>
**Rules** · [exit statuses](#exit-statuses) · [keys](#keys) · [inputs](#inputs) · [files of your own](#files-of-your-own) · [settings](#settings) · [turning zache off](#turning-zache-off) · [the store](#the-store)<br>
**When something is wrong** · [messages](#messages) · [limits](#limits) · [compatibility](#compatibility)

## Synopsis

```text
zache run     [-v NAME] [--path|--source] [--force] [--keep-failure] [-c|--cmd NAME]… [-f|--file PATH]… [-V|--var NAME]… [<key>] -- <command> [args…]
zache run     -o PATH [-v NAME] -- <command> [args…]
zache completion [--force] [--keep-failure] [-c|--cmd NAME]… [-f|--file PATH]… [-V|--var NAME]… [<_name>] -- <command> [args…]
zache completion --at /dir/_name [--force] [--keep-failure] [-c|--cmd NAME]… [-f|--file PATH]… [-V|--var NAME]… -- <command> [args…]
zache completion -o PATH/_name [-v NAME] -- <command> [args…]
zache call    -v NAME… [--force] [-c|--cmd NAME]… [-f|--file PATH]… [-V|--var NAME]… [<key>] -- <function> [args…]
zache call    -o PATH -v NAME… -- <function> [args…]
zache which   [-v NAME] [--] <name>
zache brew shellenv
zache bundle  [--manual] <name>|<path>
zache bundle  update [<name>…]
zache status
zache explain run|call|completion <key>
zache explain completion --at PATH
zache clean   run|call|completion [--] <pattern>…
zache clean   run|call|completion --all
zache clean   --all | --others
zache compile [--check | --clean]
zache init
zache help [COMMAND]    (also: zache -h, zache --help, zache COMMAND --help)
zache --version
```

Options come before the key: `zache run --var X k -- tool`.

Short names: `r` (run), `comp` (completion), `c` (call), `w` (which), `st`
(status), `ex` (explain). They also work after `explain` and `clean`:
`zache ex r k`.

### Common options

| option | what it does |
| --- | --- |
| `-f`, `--file PATH` | run the tool again when this file changes |
| `-V`, `--var NAME` | run the tool again when this variable changes |
| `-c`, `--cmd NAME` | run the tool again when this program changes |
| `-v NAME` | store the result in `NAME` instead of `REPLY` |
| `--force` | run the tool now, even if the cache is up to date |
| `--keep-failure` | cache a failure until an input changes |
| `-o PATH` | write the output to a file every time, without caching |

You can repeat `--file`, `--var`, `--cmd` and, for `call`, `-v`. Other options can only be
used once.

If nothing has changed, the call is a **hit**: zache returns the cached result without
forking or running a program. Otherwise it's a **miss**: zache runs the tool and caches the
result.

## run

Caches a command's output.

```zsh
zache run --var _ZO_ECHO -- zoxide init zsh && eval "$REPLY"
```

The output is stored in `REPLY`, exactly as `$(…)` would return it, and you evaluate it
yourself.

- The tool is looked up on `PATH`, or you can give an absolute path. Functions and aliases
  with the same name are ignored. Its stdin is `/dev/null`.
- If the tool fails, zache discards its output, prints an error and returns 2. The next
  shell tries again.
- Anything the tool writes to stderr only appears when it runs.

| option | when to use it |
| --- | --- |
| `--source` | for large scripts, like fzf's. zache stores the output as a compiled file and `REPLY` contains its path: `… && source "$REPLY"` |
| `--path` | when you need the output as a file. `REPLY` contains its path |
| `--keep-failure` | when the tool always fails on this host (for example because it's too old for a flag) and you only want to see the error once |

Sourcing a script is slightly different from evaluating it: `return` only ends the script,
`$0` is the file name, and aliases aren't expanded. If zsh can't compile the output, that
counts as a failure. After an update, `--source` and `--path` keep the old file, because
shells that are still open may be using it. `zache clean run KEY` removes these files.

A cached failure isn't reported again until an input changes, you use `--force`, or you run
the `zache clean …` command from the message. Failures caused by a signal, or by a command
that couldn't be started (status 126 and up), are never cached.

## completion

Saves a generated completion as a file for compinit.

```zsh
zache comp -- rg --generate complete-zsh
```

Put it before compinit, and run compinit as `compinit -d "$ZACHE_COMPDUMP"`
([why](guide.md#completions-and-compinit)).

- The file is named after the command, `_rg` in this example. To use another name, put it
  before the `--`: `zache comp _name -- …`. It must start with `_` and can contain lower-case
  letters, digits and `_ + -`. You need this if you run the tool through a shell or launcher,
  or the file is named after the launcher: `zache comp --cmd foo _foo -- sh -c '…'`.
- The output must start with `#compdef`. If it doesn't, or if the tool fails, zache prints an
  error, returns 2 and keeps the existing file.
- If you remove a line from your config, run `zache clean completion _name` to delete the file.
- `--at /dir/_name` saves the file [somewhere else](#files-of-your-own).

## call

Runs one of your functions once and caches the variables it sets.

```zsh
zache call -v _fzf_version -v _fzf_can --cmd fzf -- _fzf_probe
```

On a hit, zache restores each `-v` variable the way the function left it, including its type
and attributes, or unset. If you edit the function, it runs again. See the guide for
[examples](guide.md#caching-your-own-functions).

- Only the `-v` variables are restored. Do everything else (defining helpers, setting
  options, exporting) outside the function.
- Declare every tool the function checks for with `--cmd`, even if it isn't installed.
- Changes to other functions that it calls aren't detected. Declare the file that contains
  them with `--file`.
- The variables should be unset before the call. Their previous values aren't checked.
- If the function fails, zache returns its status without printing anything and caches
  nothing.
- Tied and special variables (like `PATH`) can't be cached, and neither can floats that are
  `inf`, `nan` or have no value. zache tells you once per shell, and the function runs every
  time.

## which

Finds the path of a program without forking.

```zsh
zache which -v p fzf || return
```

The path is stored in `REPLY`, or in `NAME` with `-v`. If the program isn't installed, it
returns 1 without an error message. Functions, aliases and builtins are ignored.

## brew shellenv

Caches Homebrew's `brew shellenv`. You don't have to declare anything.

```zsh
zache brew shellenv && eval "$REPLY"
```

It looks in `/opt/homebrew` (Apple silicon), `/home/linuxbrew/.linuxbrew`
(Linux) or `/usr/local` (Intel). If Homebrew isn't installed, `REPLY` is empty and the
status is 0, so you can use the same config on every machine. brew runs again when `PATH` is
different or after `brew update`. If your Homebrew isn't a git checkout, zache can't detect
updates and runs brew on every start.

The keys are `brew:shellenv:N`, where `N` depends on the length of `PATH`. That way, a new
terminal and a nested shell, which have different `PATH`s, each have their own entry.

If Homebrew is installed somewhere else, use `zache run --var PATH brew:env --
PREFIX/bin/brew shellenv zsh`. If `PATH` is different in every shell (because of `fnm env`,
for example), put this line before whatever changes it, or brew will run on every start.

## bundle

Loads a list of completions from a file. This is faster than separate lines if you have a
dozen or more.

```zsh
zache bundle comp      # ~/.config/zache/bundles/comp.zache
```

```text
completion _rg -- rg --generate complete-zsh
completion --file ~/.config/tool.toml _tool -- tool completion zsh
```

- **Location**: `${XDG_CONFIG_HOME:-~/.config}/zache/bundles/NAME.zache`, else
  `${ZDOTDIR:-~}/.zache/NAME.zache`, or an absolute path. The file must be owned by you
  or root and not world-writable.
- **Format**: `completion` lines without `zache`. You can use `--cmd`, `--file`, `--var` and
  `--keep-failure`. Blank lines and `#` comments are allowed. A leading `~` is expanded to
  your home directory. `$VAR`, backticks, pipes and glob patterns are rejected, because a
  bundle doesn't run code.
- **By default**, zache checks every line on each start and only runs the ones that changed.
- **`--manual`** skips these checks. Run `zache bundle update [NAME…]` after upgrading tools,
  and the next shell checks every line. zache still notices if you edit the file, if a
  completion is missing, or if a missing tool gets installed. Run the update for each zsh
  version and on each host that uses the bundle.

Use each `_name` only once, including outside of bundles, or the lines will overwrite each
other's file. If a line fails, zache prints an error and loads the others.

## status

Shows what is in the cache. The first lines tell you if something needs attention:

| line | meaning |
| --- | --- |
| `zache: on` | or the reason why it's off |
| `failures remembered:` | cached failures, and the command to retry them |
| `not on PATH at its line: TOOL (…)` | a tool that wasn't found when its line ran |
| `writes: refused: …` | why zache can't write to the cache |
| `not compiled, or updated since: …` | run [`zache compile`](#compile) |

Below that, `details:` lists every entry with its command and inputs, followed by the caches
of other hosts and zsh versions. The values of `--var` variables are shown in plain text.

## explain

Shows whether the next shell will use a cache entry, and which of its inputs have changed. It
doesn't run anything. *Producer* in the output means the tool or function that the line runs.

```text
run tool:init: stale for the recorded call; a start making it runs the producer again
  call: zache run --file /home/me/.config/tool.toml -- tool init
  command tool: /home/me/bin/tool changed (inode, size or time)
  file /home/me/.config/tool.toml: unchanged
```

| result | meaning |
| --- | --- |
| `current` | the next shell will use it |
| `stale` | the tool will run again in the next shell with this line; for a `--manual` bundle, only after `zache bundle update` |
| `stale in this shell` | only variables or a function are different in this shell; a new shell may still use it |
| `failed (status N)` | a cached failure, and how to retry |
| `its producer is not found now` | the tool is not on this shell's `PATH` |
| `absent` | there is no such entry; the following lines explain why and list similar keys |

The result is for the call shown after `call:`. If that's different from the line in your
config, you've edited the line since, or two lines use the same key.

## clean

Deletes cache entries. The next shell creates them again.

```zsh
zache clean run fzf:--zsh          # one entry
zache clean completion '_k*'       # a pattern (quote it)
zache clean run --all              # all entries of one type
zache clean --all                  # everything for this host and zsh version
zache clean --others               # everything for other hosts and zsh versions
```

If several hosts share your home directory, `--others` also deletes the caches they are
currently using. If a shell is starting while you do this, it may fail to find a file. Just
open it again.

## compile

Compiles zache's own files so that it loads faster. You rarely need this, because zache
does it in the first interactive shell you open ten seconds or more after an install or update.

Run it yourself if zache is in a directory you don't own, if you're root, after upgrading
zsh, or if you use [`auto-compile no`](#settings). `--check` lists missing or outdated files
and returns 1 if there are any. `--clean` removes the compiled files.

The compiled files only work with one zsh version. If several versions share a clone, the
others load the uncompiled files.

## init

Checks whether the store is safe to use and sets up `fpath`. The plugin runs this for you when it loads.

## help and --version

`zache help` lists the commands and `zache help COMMAND` shows how to use one.
`zache --version` prints the versions of zache and zsh, which is useful for bug reports.

Tab completion works for commands, options and your keys.

---

## Exit statuses

| status | meaning |
| --- | --- |
| 0 | done |
| 1 | the tool is not installed (silent); for `compile --check`, a file is missing or old |
| 2 | failed: the tool failed, a file couldn't be written, or a command like `status` or `clean` was used while zache is off |
| 3 | usage error |

If the function of a `zache call` fails, its own status is returned.

Unless the status is 0, `REPLY` and the `-v` variables aren't changed (except for what a
failing `call` function has already set). So always use `&& eval "$REPLY"`, not
`; eval "$REPLY"`.

`REPLY`, or the variable you pass to `run` or `which` with `-v`, must be unset or a plain
string. Names starting with `_zache` are reserved.

## Keys

A key is the name of a cache entry. You can set it before the `--`, using lower-case letters,
digits and `: _ . -`. It can't start with `.` or `-`. Each line needs its own key. If two
lines use the same one, they overwrite each other on every start. `run`, `call` and
`completion` have separate keys.

If you don't set a key, zache joins the words of the command with `:`, so
`zache run -- zoxide init zsh` becomes `zoxide:init:zsh`. If the command contains characters
that aren't allowed (as in a path or an upper-case letter) or is longer than 100 characters,
zache uses a short hash like `+1a2b3c4d`. `zache status` lists all keys.

Set a key yourself if the arguments change over time, for example because they contain a
version number. Otherwise old entries pile up. You also need one if two lines run the same
command with different zache options, or if two `call`s use the same function.

If a variable switches between a few values, like `TERM` inside and outside tmux, include it
in the key (`tool:init:$TERM`) so that each value has its own entry.

## Inputs

These determine whether a cache entry is up to date:

| input | how to declare it | counts as changed when |
| --- | --- | --- |
| the tool | automatic | its path, size, inode or time changes |
| its arguments | automatic | they are different |
| a file | `--file /absolute/path` | its path, size, inode or time changes, or it's created or deleted |
| a directory | `--file` | an entry is added, removed or renamed |
| a variable | `--var NAME` | its value changes; for `run` and `completion`, the variable must be exported, or the tool can't see it |
| another program | `--cmd NAME` | same as the tool, or it's installed or removed |
| the function of a `call` | automatic | its code changes |

- Entries don't expire. They stay valid until an input changes.
- If you run a tool through `sh -c` or `env`, declare the tool with `--cmd`.
- Don't cache output that depends on the current directory. If it depends on the locale, add
  `--var LANG` (and `LC_ALL`).
- zache only searches the absolute directories in `PATH`, so it never runs a tool from the
  current directory.
- Don't declare variables that contain secrets. The values are stored in the cache and shown
  by `zache status`.

## Files of your own

With `-o` and `--at`, you choose where the file goes. The directory must exist. zache writes to
a temporary file next to it and then renames it, so if something fails, your existing file
isn't touched. The new file is created with your umask, and symlinks are followed. If the disk
fills up while a tool is writing with `-o`, zache only notices if the tool reports an error.

**`-o PATH`** writes the output every time and doesn't cache anything. This is useful in
install scripts, or for files that you commit.

```zsh
zache run -o ~/.config/fzf/init.zsh -- fzf --zsh
zache completion -o ~/.local/share/zsh/site-functions/_gh -- gh completion -s zsh
zache call -o ~/.cache/probe.zsh -v _fzf_version -- _fzf_probe    # source it later
```

`run` and `completion` put the path in `REPLY`.

**`zache completion --at /dir/_name`** saves a completion at an absolute path and checks it on
each start like any other. You have to add the directory to `fpath` yourself, before compinit.
An existing file is overwritten, and so are any edits you make to it.
`zache clean completion /dir/_name` deletes the file. If several hosts or zsh versions share
your home directory, use a different path for each.

## Settings

Set these before the plugin loads:

<!-- block: styles -->
```zsh
zstyle ':zache:' dir /tmp/zache-$UID    # the store; default $XDG_CACHE_HOME/zache or ~/.cache/zache
zstyle ':zache:' host cluster1          # the host's name in the store; default: the short hostname
zstyle ':zache:' compdump ~/.zcompdump  # your own compinit dump; default: one in the store
zstyle ':zache:' use-hash yes           # look commands up in zsh's command table instead of walking PATH
zstyle ':zache:' auto-compile no        # no start compiles zache itself; the default is yes
```

- **`dir`**: an absolute path. zache creates this directory, but its parent must exist.
- **`host`**: a name made of letters, digits and `_ . + -`. Set this to share a cache between
  identical machines, or if your Mac's host name changes with the network.
- **`compdump`**: an absolute path in an existing directory. zache deletes this file and its
  `.zwc` when a completion changes ([details](guide.md#using-your-own-dump-file)).
- **`use-hash`**: only helps if your config fills `$commands` before the first `zache` line and
  doesn't change `PATH` after that. If you install a tool, zache finds it in the next shell.

zache sets two variables: `ZACHE_COMPDUMP`, the dump file to pass to compinit, and
`ZACHE_COMPLETION_DIR`, the directory with your completions. It doesn't change your shell
options, or `ZSH_COMPDUMP`, which belongs to your framework.

## Turning zache off

```zsh
ZACHE_DISABLE=1 zsh
```

Any non-empty value turns zache off, including `0`. zache also turns itself off, and prints the
reason, if zsh is older than 5.8 or if [the store](#the-store) isn't safe to use.

While zache is off, your config still works, but every tool runs on every start. Completions
and `--source` files go to `zache-off` in your cache directory. The store isn't read or
written, and `status`, `explain`, `clean`, `compile` and `bundle update` print the reason and
return 2.

## The store

The store is the directory that contains the cache. It's `~/.cache/zache` by default, or
`$XDG_CACHE_HOME/zache` if that variable is set. Each host, CPU architecture and zsh version
has its own subdirectory, so sharing a home directory doesn't need any configuration. You can
delete the store at any time. Open new shells afterwards.

Because your shell runs code from the store, zache checks once per shell that nobody else can
change it:

- The store must be owned by you and not world-writable.
- Its parent directory must be owned by you or root and not writable by others, unless it's
  sticky like `/tmp`.
- The subdirectory must be accessible only to you (0700).

If a check fails, zache turns itself off and tells you how to fix it. If you want the store in
`/tmp`, put it directly inside (`/tmp/zache-$UID`), not in a subdirectory. See
[SECURITY.md](../SECURITY.md) for more.

zache writes records to a temporary file and renames them, so starting several shells at once,
or killing one, never leaves a partial record. There are no locks or background jobs.

---

## Messages

All messages start with `zache: ` and go to stderr, except for the output of commands like
`status` and `explain`. Usage errors (`zache: <command>: <rule>`, status 3) explain themselves.
All others are listed here, and most of them already include the fix.

### zache is off

`zache: off: …` is printed once, at startup. `zache was updated …` and `cannot read …` can also
appear later, when you run a command.

| after `off:` | what to do |
| --- | --- |
| `zsh … is older than 5.8 …` | use a newer zsh |
| `cannot load zstat … or sysread …` | use a zsh with its standard modules |
| `the dir style …`, `the host style …`, `the compdump style …` (`… style takes one value: …`, `… must be an absolute path: …`), `the host name has characters …` | correct the [setting](#settings) |
| `HOME is not an absolute path`, `the store's root must be absolute …`, `the store's root cannot be /`, `the store's root is a symlink to nothing …` | correct `HOME`, `XDG_CACHE_HOME` or `dir` |
| `… is missing, and zache cannot load zf_mkdir …` | use a zsh with its standard modules |
| `… is missing …`, `… is a symlink …`, `… not a directory …` | do what the line ends with: make the directory, remove what is in its place, or set `dir` |
| `the store's parent directory may let another user replace the store` | set `dir` to a directory of your own. In a root shell with your `HOME`, [see the FAQ](faq.md#zache-is-off-in-a-root-shell) |
| `the store's root must be yours …`, `the store's directory for this host and zsh must be yours …` | run the `chmod` the line gives, if the directory is yours |
| `zache was updated on disk since this shell loaded it …` | start a new shell. If new ones say it too, run `zache compile` |
| `the zsh version has characters …` | report it |
| `cannot read zache's own file: …` | start a new shell after an update that moved zache; otherwise reinstall it |

Open a new shell after fixing a directory.

### From a line in your config

| message | what to do |
| --- | --- |
| `run: KEY: failed (status N)` (also `completion`) | fix the tool; the next start tries again |
| `…: failed (status N); later calls return 2 silently …; retry: …` | the same, then run the command it names |
| `completion: _NAME: does not start with #compdef …` | the tool printed a script, not a completion: use `zache run` |
| `completion: _NAME: not written` | see the store line before it |
| `completion: updated PATH` | nothing: `--at` wrote a new file |
| `run: KEY: the output goes to REPLY, which $(...) and <(...) lose …` | write `zache run … && eval "$REPLY"` (`source` with `--source`); ignore it if the subshell prints `REPLY` itself |
| `run: KEY: zcompile cannot compile the output …` | leave out `--source`, or tell the tool's authors |
| `<command>: cannot write PATH: REASON` (for `call -o`, also `call: cannot write …`) | fix what the reason says: often the system's; `written short (a full disk or a file size limit)` is zache's own |
| `call: -v NAME is TYPE before the call, which a hit cannot replace; nothing is kept …` | unset the variable before the call |
| `call: -v NAME is tied to another variable …`, `… is special, which only the shell sets`, `… is a float whose precision cannot be read …`; then `nothing is kept …`, or `no file is written …` for `call -o` | the function left a variable zache cannot keep: change the function, or call it plainly |
| `call: -v NAME is a declaration with no value …` | `call -o` cannot write it: have the function give it a value |
| `call: -v NAME …: this script cannot replace a readonly, tied or special variable` | source the file `call -o` wrote where the variable is none of these |
| `call: off: …`, `call: -o: off: …` | zache is off, or was updated: as above |
| `cannot remove compinit's dump, …` | make the directory of your `compdump` writable, and delete the dump |
| `store write failed: PATH; …` | [below](#the-store-cannot-be-written) |
| `cannot load zf_chmod … which writing to the store needs …` | use a zsh with its standard modules |
| `off: no directory of yours for a file …` | make `~/.cache` a directory only you can write, or set `TMPDIR` to one |

### The store cannot be written

```text
zache: store write failed: <path>; check space and permissions, remove anything in its way, or set zstyle ':zache:' dir
```

Your lines still work, but nothing is cached. Completions return 2 and the existing file stays
in use. The system's own error is printed on the line before. Free some disk space, fix the
permissions, or move the store to a local disk with `dir`. If the error is `File name too
long`, use a shorter key: a key is a file's name, which most systems limit to 255 bytes, and
`--source` adds 13 to it. If the store was deleted while this shell was running, open a new one.

### From status, explain, clean, compile and bundles

| message | what to do |
| --- | --- |
| `<command>: off: …` | zache is off in this shell, for the reason given |
| `<command>: the store's … directory cannot be read: …`, `… is not a directory: …` | remove what is in its place, or `chmod 700` it |
| `bundle: NAME: each line judged again at the next start` | nothing: `bundle update` did its work |
| `bundle: no record of a manual bundle …` | the name is wrong, the bundle is not `--manual`, or it has not been loaded twice yet |
| `not a file …` (this and the next two in `status` and `explain`) | run `zache clean` on that name: a directory stands in the record's place |
| `unreadable`, `not valid`, `its kept file cannot be found or reached …` | nothing: the next start makes the record again |
| `failed (status N)`, `failed (output not #compdef)` | a failure `--keep-failure` remembers: fix the tool, then clean the record as the line says |
| `clean: cannot remove …` | look at the path: its permissions, or a file in use on NFS |
| `clean: cannot load …`, `compile: cannot load …` | use a zsh with its standard modules |
| `compile: cannot write …`, `compile: cannot remove …`, `compile: no .zwc is replaced` | run it as the owner of zache's directory; remove a directory that stands at the path named |
| `compile: cannot read zache's own file: …` | reinstall zache |
| `compile: cannot compile …` | report it; the compiled files are as they were |
| `bundle: no bundle NAME …`, `bundle: no bundle file …` | make the file, or correct the name |
| `bundle: another user owns or may write PATH …` | `chown` it or `chmod o-w` it |
| `bundle: PATH: cannot be read` | `chmod u+r` it |
| `bundle: PATH:LINE: a bundle runs no code …` | write the value itself, quoted, or keep the line in your config |
| `bundle: PATH:LINE: a bundle holds completion lines …`, `… not an option a bundle's line takes …`, `… takes [_name] -- COMMAND [ARGS...]` | write it as a [bundle's line](#bundle) |
| `bundle: PATH:LINE: line N makes _NAME too` | remove one of the two |
| `bundle: PATH:LINE:` and a rule | correct the value |

---

## Limits

zache is designed for zsh 5.8 or later with its standard modules, on macOS and Linux, with the
home directory on a local disk or NFS. If you get a wrong result there, that's a bug, so please
[report it](../CONTRIBUTING.md#reporting-a-bug).

**Changes zache can't detect**

- Anything you don't declare, like a config file, a variable or something on the network.
- Upgrades behind a shim or launcher that stays the same (pyenv, mise's shims, snap). [Use the
  path of the real tool](guide.md#version-managers-and-shims).
- A file that is overwritten in place with the same size within the time resolution of the file
  system. That's milliseconds on most file systems, and up to 2 seconds on FAT.
- On NFS, changes made on another host may take up to a minute to show up.
- Changes to the contents of a file inside a directory passed to `--file`.

**What happens on a hit**

- Output on stderr and other side effects of the tool aren't repeated.
- If the tool printed a notice on stdout, it's part of the cached output and appears every time
  until you use `--force`.

**Completions**

- zache only manages `$ZACHE_COMPDUMP`. Delete that file if you edit a completion by hand.
- If a directory earlier in `fpath` has a completion with the same name, zsh uses that one. This
  is the case for Oh My Zsh plugins.
- If one shell writes the dump while another adds a completion, the dump may not include it. If
  Tab doesn't offer it in the next shell, delete `$ZACHE_COMPDUMP`.

**Shell behaviour**

- A shell that starts while zache is being updated may fail. Open another one.
- zache doesn't support `allexport` (`set -a`). Its internal variables may be passed to the tools
  it runs, and `call` doesn't export its variables.
- If you change a variable's attributes after assigning it (`typeset -x X=a; typeset -u X`), the
  tool may see a different value than the one zache compares. Assign it again after the change.
- `REPLY` and `-v` variables can't be `private`. Use `local` instead.
- `call` doesn't preserve the order of keys in an associative array. It runs the function with
  `$?` set to 0, and an `ERR` trap fires twice if the function fails.

**Security**

- zache checks owners and permissions but not ACLs, and only once per shell. If a cleanup job
  deletes a store in `/tmp` while a shell is running, another user could create one there, and
  that shell would use it.
- Records are checked by length, not with a checksum, so corruption that keeps the length the same
  isn't detected.

**Platforms**

- zache usually turns itself off on file systems that emulate permissions, like Windows drives in
  WSL or Cygwin, or Android's shared storage. Keep the store in your home directory. On Cygwin,
  `setfacl -b` removes inherited permissions from the store.
- On a Mac, native and Rosetta shells have separate caches.
- After a crash or power failure, a temporary file named `.NAME.zache.*` may be left next to an
  `-o` or `--at` file. You can delete it.

## Compatibility

zache follows [Semantic Versioning](https://semver.org/). Before 1.0, minor
releases may change the interface, and the [changelog](../CHANGELOG.md) will say what to update.
Patch releases only contain fixes. After 1.0, only major releases change the interface.

**Stable:**

- commands, options, short names and exit statuses
- what each command returns
- what counts as an input, and that entries don't expire
- that a hit doesn't fork
- the settings, `ZACHE_DISABLE`, `ZACHE_COMPDUMP` and `ZACHE_COMPLETION_DIR`
- `zache.plugin.zsh` as the file to load

`call` and `bundle` are the newest commands and the most likely to change before 1.0.

**Not stable:**

- the wording of messages and output (check the status instead)
- names starting with `_zache`
- the layout of the store. If a release changes it, the cache starts empty, and `zache status`
  lists the old directory so that you can delete it.

Before an option is removed, it keeps working for at least one release. Support for a zsh version
is only dropped in a release that may change the interface.
