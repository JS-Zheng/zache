# FAQ and troubleshooting

If something isn't working, go to [Troubleshooting](#troubleshooting).

## Questions

- [Where does it work?](#where-does-it-work)
- [Does zache change my shell options or variables?](#does-zache-change-my-shell-options-or-variables)
- [Why not use an expiry time?](#why-not-use-an-expiry-time)
- [What if I forget to declare a variable or file?](#what-if-i-forget-to-declare-a-variable-or-file)
- [Is it safe with secrets?](#is-it-safe-with-secrets)
- [Can I keep my own compinit dump?](#can-i-keep-my-own-compinit-dump)
- [Can I use it outside `.zshrc`?](#can-i-use-it-outside-zshrc)
- [Can several hosts share one home?](#can-several-hosts-share-one-home)
- [Can identical cluster nodes share one cache?](#can-identical-cluster-nodes-share-one-cache)
- [Does it work in containers?](#does-it-work-in-containers)
- [Can I keep the cache in `/tmp`?](#can-i-keep-the-cache-in-tmp)
- [How do I uninstall?](#how-do-i-uninstall)

### Where does it work?

| | |
| --- | --- |
| **Tested** | macOS; Linux (Debian, Ubuntu, Rocky); Termux on Android |
| **Should work, not tested** | WSL, in its Linux file system; the BSDs; Solaris, illumos, AIX; Cygwin and MSYS2 on NTFS |

zsh 5.8 or later.

### Does zache change my shell options or variables?

It doesn't change your options, or any variable that belongs to zsh or your framework. It
sets `ZACHE_COMPDUMP`, `ZACHE_COMPLETION_DIR` and `REPLY` (or the variable you choose with
`-v`), and adds a directory to each end of `fpath`: your cached completions at the front
and zache's own completion at the end. All other names start with `zache` or `_zache`. It
doesn't run anything at the prompt.

### Why not use an expiry time?

If the cache expired once a day, it could take a day for an upgrade to show up, and you'd run
every tool daily for nothing. zache checks the tool itself, so the next shell after an
upgrade is up to date.

### What if I forget to declare a variable or file?

You keep getting the old output until something zache does check changes. `zache explain`
lists what it checks. Add the missing `--var` or `--file` and it's fixed.

### Is it safe with secrets?

Don't use `--var` with a secret. The value is stored in the cache, and `zache status` and
`zache explain` print it. Init scripts rarely depend on one anyway.

### Can I keep my own compinit dump?

Yes. zache won't touch your dump unless you tell it to. If you want zache to refresh it when
a completion changes, [set `compdump`](guide.md#using-your-own-dump-file).

### Can I use it outside `.zshrc`?

Yes, in [`.zprofile`](guide.md#homebrew-in-zprofile), in zsh scripts and in
[install scripts](guide.md#filling-the-cache-from-an-install-script).

### Can several hosts share one home?

Yes, and you don't have to configure anything. Each host gets its own cache. Keep in mind
that `zache clean --others` deletes the other hosts' caches too, and use a different path
for each host if you use `--at`.

### Can identical cluster nodes share one cache?

Yes. Set the same host name on every node before zache loads:

```zsh
zstyle ':zache:' host mycluster
```

### Does it work in containers?

Yes, but a container with a random host name starts with an empty cache each time. To reuse
the cache, give all containers of an image the same name, either with
`docker run --hostname NAME` or with the `host` setting above. Use a different name for
each image.

### Can I keep the cache in `/tmp`?

Yes, as long as it's directly inside `/tmp`: `zstyle ':zache:' dir /tmp/zache-$UID`. If your
system cleans up `/tmp` periodically, exclude that path.

### How do I uninstall?

First, change each line back:

| with zache | without |
| --- | --- |
| `zache run -- tool init zsh && eval "$REPLY"` | `eval "$(tool init zsh)"` |
| `zache run --source -- tool init zsh && source "$REPLY"` | `source <(tool init zsh)` |
| `zache comp -- tool completion zsh` | run `tool completion zsh > ~/.zfunc/_tool` once, and again after each upgrade |
| `zache brew shellenv && eval "$REPLY"` | `eval "$(/path/to/brew shellenv)"` |
| `zache call -v … -- _probe` | `_probe` |
| `zache which -v p tool \|\| return` | `p=${commands[tool]-}; [[ -n $p ]] \|\| return` |
| `zache bundle NAME` | each line in `NAME.zache`, converted as above |

For the completion files, create the directory with `mkdir -p ~/.zfunc` and add
`fpath=(~/.zfunc $fpath)` before compinit.

You can leave `compinit -d "$ZACHE_COMPDUMP"` as it is. With the variable unset, compinit
uses its default.

Then delete the following, if you have them:

- any `zstyle ':zache:' …` lines
- the line that loads zache (`source …/zache.plugin.zsh`, or the one in your plugin
  manager), and then its clone
- `~/.cache/zache` and `~/.cache/zache-off`
- `~/.config/zache` and `~/.zache`, which contain your bundles
- files you created with `-o` or `--at`

## Troubleshooting

First, check whether zache is the cause by opening a shell without it:

```zsh
ZACHE_DISABLE=1 zsh
```

If the problem is still there, it isn't zache. If it's gone, look for it below.

- [I still get the old version after an upgrade or a settings change](#i-still-get-the-old-version-after-an-upgrade-or-a-settings-change)
- [A tool's setup is missing](#a-tools-setup-is-missing)
- [A completion does not show up](#a-completion-does-not-show-up)
- [A tool runs at every start](#a-tool-runs-at-every-start)
- [My shell is still slow](#my-shell-is-still-slow)
- [zache says it is off](#zache-says-it-is-off)
- [zache is off in a root shell](#zache-is-off-in-a-root-shell)
- [An old message appears at every start](#an-old-message-appears-at-every-start)
- [The cache keeps growing](#the-cache-keeps-growing)
- [Start over](#start-over)

### I still get the old version after an upgrade or a settings change

```zsh
zache explain run KEY          # KEY is listed by zache status, e.g. zoxide:init:zsh
```

If it says `stale`, the tool will run again in the next shell. If it says `current`, or it's
still `stale` after opening several shells, the cause is usually one of these:

| what changed | fix |
| --- | --- |
| a variable or a config file | add `--var NAME` or `--file PATH` to the line |
| a tool installed with pyenv, mise or snap | [use the path of the real program](guide.md#version-managers-and-shims) |
| a tool run through `sh -c` or `env` | add `--cmd TOOL` |
| something in a `--manual` bundle | run `zache bundle update` |
| a completion you removed from your config | `zache clean comp _NAME` |

To force an update, run `zache clean run KEY` and open a new shell.

### A tool's setup is missing

Run `zache status` in the affected shell and look for:

- **`not on PATH at its line: TOOL`**: `PATH` is set after this line. Move the line
  below it.
- **`failures remembered:`** or a `failed` message at startup: fix the tool, then run
  the `zache clean …` command from the message, if there is one.
- **`off:`**: see [below](#zache-says-it-is-off).

If you don't see any of these:

- Check that the line isn't `eval "$(zache run …)"` or `source <(zache run …)`. zache
  doesn't print the output, so it has to be `zache run … && eval "$REPLY"`. The same goes
  for `zache brew shellenv`.
- Something later in your config may be overriding it. Frameworks set their own key
  bindings, so `zache run` lines should come after them.
- If it's a `zache call` line, the function may have failed. zache doesn't print an error
  for that, just like calling the function directly.

### A completion does not show up

Check the following, in this order:

1. compinit uses zache's dump: `compinit -d "$ZACHE_COMPDUMP"`, or with Oh My Zsh
   and ez-compinit [`ZSH_COMPDUMP=$ZACHE_COMPDUMP`](guide.md#completions-and-compinit).
2. The `zache comp` line comes before compinit.
3. There isn't another copy that takes priority. `print -rl -- $^fpath/_tool(N)` lists all
   copies, and zsh uses the first one.
4. If it still doesn't work, delete `$ZACHE_COMPDUMP` and open a new shell.

### A tool runs at every start

Open a second shell, then go back to the first one and run this. (In the newest shell it
would always say `current`, because that shell has just updated the cache.)

```zsh
zache explain run KEY
```

- It lists what's different. If that changes in every shell, like a `PATH` with a new
  directory each time, move the line before whatever changes it.
- If it says `current` but the tool still runs, either two lines use the same key or the
  line has `--force`.

`stale in this shell` isn't necessarily a problem. It can mean that your config changes
something after the line, the way Homebrew changes `PATH`. If `zache status` shows the same
time for the entry after you open another shell, the tool isn't running.

### My shell is still slow

zache only removes the time spent *running* tools. Loading a framework, plugins or `nvm.sh`
takes as long as before. To see where the time goes, add this to the top of your `.zshrc`
and run `zprof` in a new shell:

```zsh
zmodload zsh/zprof
```

`zprof` only shows functions. To find programs, [look for the lines that run
them](guide.md#which-lines-to-convert). If it's `nvm.sh`, [compile it](guide.md#nvm).

To time a whole shell, run `time zsh -ilc exit` a few times. For the time to the first
prompt, use [zsh-bench](https://github.com/romkatv/zsh-bench).

### zache says it is off

The message says why and how to fix it, and `zache status` shows it again. Your config still
works in the meantime, just without the cache. See the
[list of reasons](reference.md#zache-is-off).

### zache is off in a root shell

`sudo -s` and `sudo -E zsh` keep your `HOME`, so root finds your cache and refuses to use it.
The message is `the store's parent directory may let another user replace the store` or
`the store's root must be yours`. Deleting the cache doesn't help, because `~/.cache` still
belongs to you and not to root. Use `sudo -i`, which switches to root's own `HOME`, or give
root a separate cache:

```zsh
(( EUID )) || zstyle ':zache:' dir ~root/.cache/zache    # ~root/.cache must exist
```

### An old message appears at every start

The tool probably printed a notice together with its script, and zache cached both. Run
`zache clean run KEY`.

### The cache keeps growing

With `--source` and `--path`, zache keeps the old files after an update, because shells that
are still open may be using them. `zache clean run --all` removes them.

### Start over

```zsh
zache clean --all
```

You can also just delete `~/.cache/zache`. Open new shells afterwards.
