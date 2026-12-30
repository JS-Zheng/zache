# Guide

This guide covers how to add zache to an existing config:

1. [Install zache](#install)
2. [Find the lines to convert](#which-lines-to-convert)
3. [Convert them](#converting-a-line)
4. Optionally, [compare your shell before and after](#comparing-before-and-after)

To measure the difference, run `time zsh -ilc exit` a few times before and after.

**Other topics**: [why a tool ran again](#why-did-it-run-again) · [completions and compinit](#completions-and-compinit) · [version managers and nvm](#version-managers-and-shims) · [your own functions](#caching-your-own-functions) · [bundles](#bundles) · [sharing dotfiles between machines](#sharing-dotfiles-between-machines) · [install scripts](#filling-the-cache-from-an-install-script) · [updating](#updating)

## Install

The order of the lines in your `.zshrc` matters, however you load zache:

1. zache itself, anywhere before the first `zache` line
2. anything that sets `PATH`, including Homebrew
3. `zache comp` lines
4. compinit, or the framework that runs it
5. `zache run` lines, in place of the lines they replace

compinit only finds completions that exist when it runs, so zache and the
`zache comp` lines have to load before it and can't be deferred.

The examples below use rg and fzf. Replace them with your own tools; the
[recipes](recipes.md) list the common ones.

### Plain `source`

```sh
git clone https://github.com/JS-Zheng/zache ~/.local/share/zache
```

```zsh
source ~/.local/share/zache/zache.plugin.zsh
# your PATH is set by now
zache comp -- rg --generate complete-zsh
autoload -Uz compinit && compinit -d "$ZACHE_COMPDUMP"
zache run --source -- fzf --zsh && source "$REPLY"
```

### Oh My Zsh

Clone zache as shown above, then:

```zsh
source ~/.local/share/zache/zache.plugin.zsh
# your PATH is set by now
zache comp -- rg --generate complete-zsh
ZSH_COMPDUMP=$ZACHE_COMPDUMP            # lets zache refresh Oh My Zsh's completion dump
source $ZSH/oh-my-zsh.sh                # your existing line
zache run --source -- fzf --zsh && source "$REPLY"
```

> [!IMPORTANT]
> Don't add zache to `plugins=()`. Oh My Zsh runs compinit before it loads plugins.
> Keep `zache run` lines after `oh-my-zsh.sh`, or Oh My Zsh's key bindings will
> override them (fzf's Ctrl-R, for example).

### Antidote

Add this to `.zsh_plugins.txt`, before anything that runs compinit and without
`kind:defer`:

```text
JS-Zheng/zache
```

Then in `.zshrc`:

```zsh
# your PATH is set by now
source ~/.antidote/antidote.zsh         # your existing lines
antidote load
zache comp -- rg --generate complete-zsh
autoload -Uz compinit && compinit -d "$ZACHE_COMPDUMP"
zache run --source -- fzf --zsh && source "$REPLY"
```

If you use ez-compinit, replace the compinit line with `ZSH_COMPDUMP=$ZACHE_COMPDUMP`.

If one of your bundles runs compinit as it loads, load zache with a
[plain `source`](#plain-source) before `antidote load` instead, followed by the
`zache comp` lines.

### zinit

```zsh
# your PATH is set by now
source ~/.local/share/zinit/zinit.git/zinit.zsh    # your existing line
zinit light JS-Zheng/zache              # no `wait`, no `blockf`
ZINIT[ZCOMPDUMP_PATH]=$ZACHE_COMPDUMP   # the dump zicompinit reads
zache comp -- rg --generate complete-zsh
zache run --source -- fzf --zsh && source "$REPLY"

# your existing plugins; zicompinit is what runs compinit
zinit wait lucid light-mode for \
    atinit"zicompinit; zicdreplay" zsh-users/zsh-syntax-highlighting
```

### Powerlevel10k

Follow the section above that matches how you load Powerlevel10k. zache can load
after instant prompt. It prints nothing when it uses the cache. When it runs a tool
again, it only prints failures, the tool's own messages, or the path of a file
written with `--at`.

### Homebrew in `.zprofile`

You can also load zache in `~/.zprofile` and use it for Homebrew:

```zsh
source ~/.local/share/zache/zache.plugin.zsh
zache brew shellenv && eval "$REPLY"
```

Only login shells read `.zprofile`, so if you also have `zache` lines in `.zshrc`,
keep the `source` line there too.

### Other managers

Any plugin manager works as long as it sources `zache.plugin.zsh` before compinit. If
it runs compinit itself, [point it to zache's dump](#frameworks-that-run-compinit).

## Which lines to convert

Look for lines that run a tool. They contain `$(…)`, `<(…)` or backticks:

```sh
grep -nE '\$\(|<\(|`' ~/.zshrc ~/.zprofile    # and the files they source
```

Ignore the ones inside functions, since they only run when you call the function. For
each of the others, use the first case that applies:

**1. The completion is already installed: remove the line.** Homebrew, for example,
installs completions for many tools. To check, start a shell without the line and run:

```zsh
print -rl -- $^fpath/_kubectl(N)
```

A file in Homebrew's directory or a system directory is updated along with the tool.
A file you generated yourself (in `~/.zfunc`, say) is not, so convert that one. Oh My
Zsh's `kubectl`, `gh` and `docker` plugins also generate completions. If you have both,
the plugin's version is used.

**2. It loads a completion: use `zache comp`.** This saves it as a file, which zsh
doesn't read until you press Tab.

```zsh
# was: source <(tool completion zsh)
zache comp -- tool completion zsh

# was: tool completion zsh > ~/.zfunc/_tool
zache comp --at ~/.zfunc/_tool -- tool completion zsh
```

**3. It prints the same script in every shell: use `zache run`.**

**4. It produces a value: use [`zache call`](#caching-your-own-functions)**, for example
for a version number or `$(tput …)`. You don't need it for `$(brew --prefix)`: after
`brew shellenv`, that's already in `$HOMEBREW_PREFIX`.

**5. It prints something different each time, or starts a process: leave it as it is.**
Examples are `fnm env`, `mise activate` and `ssh-agent`.

**6. It's a framework, a plugin, `conda`, compinit or [`nvm.sh`](#nvm): zache can't
help.** The same goes for tools that a plugin runs itself, like Oh My Zsh's `aws` and
`kubectl` plugins.

## Converting a line

If your tool is in the [recipes](recipes.md), copy the line from there. Otherwise:

```zsh
# was: eval "$(mytool init zsh)"
zache run -- mytool init zsh && eval "$REPLY"
```

Keep the tool's arguments as they were. zache also uses them to name the cache entry, so
`zache explain run mytool:init:zsh` shows this one.

That's enough for most tools. Add options if you need them:

| if | use |
| --- | --- |
| an environment **variable** changes the output | `zache run --var MYTOOL_OPTS -- …` |
| a config **file** changes the output | `zache run --file ~/.config/mytool.toml -- …` |
| the script is **long** (about 10 KB or more, like fzf's) | `zache run --source -- fzf --zsh && source "$REPLY"` |
| you want to **name** the entry yourself | `zache run mytool:init -- …` |

**What else does the output depend on?** zache detects a new version of the tool and
changed arguments on its own. You have to declare anything else:

```zsh
zache run --var MYTOOL_OPTS --file ~/.config/mytool.toml -- mytool init zsh && eval "$REPLY"
```

See [how to find out](recipes.md#writing-your-own). If you're not sure, add
`--file ${ZDOTDIR:-$HOME}/.zshrc`, and the tool runs again whenever you edit your config.

**Long scripts.** `--source` stores the script compiled, so zsh doesn't have to parse it
each time. That saves about 1 ms for fzf. It makes no difference for short scripts.

**Naming an entry.** By default the name (the *key*) comes from the command, which is fine
for most lines. Put your own before the `--` if:

- the arguments change over time, like a path that contains a version. With a fixed name,
  the new output replaces the old one.
- two lines run the same command with different options
- a variable switches between a few values. `mytool:init:$TERM` keeps a copy for each.

If you run the tool through `sh -c` or `env`, declare the tool with `--cmd`.

## Comparing before and after

If you lose a key binding along the way, there's no error to tell you. To be sure, you can
compare your shell before and after the change. Save this as `~/shell-state.zsh`:

<!-- block: state -->
```zsh
print -rl -- function\ ${(ok)^functions} completion\ ${(ok)^_comps} \
    variable\ ${(ok)^parameters} path\ $^path fpath\ $^fpath \
    hook\ $^precmd_functions hook\ $^preexec_functions hook\ $^chpwd_functions \
    prompt\ ${(q+)PROMPT} prompt\ ${(q+)RPROMPT}
setopt; alias -L; zstyle -L; zle -lL
for _map in $keymaps; do bindkey -M $_map -L | sed "s/^/$_map: /"; done
```

Before you edit your config, open a terminal and close it, so that any other caches are
filled. Then open another one and run:

```zsh
source ~/shell-state.zsh > ~/before
```

After you edit it, do the same again and run this in the second terminal:

```zsh
source ~/shell-state.zsh > ~/after
diff ~/before ~/after | grep '^[<>]' | grep -vi zache
```

Lines with `<` are missing and lines with `>` are new. Some differences are expected:
`REPLY`, `ZSH_COMPDUMP` and `_comp_assocs` may be new, and helper functions of completions
that are now files are gone (`__kubectl_debug`, `_uv__…`, and `is-at-least`, which uv and
ruff load). Anything else means a line got lost or moved.

Try your key bindings as well, since the list only shows which command a key runs.
Finally, open one more terminal and check `zache status`.

## Why did it run again?

`zache explain` shows what changed since a tool last ran. In this example, the tool is
upgraded between two shells:

```console
$ zache run -- tool init && eval "$REPLY"; echo $TOOL_VERSION
1.0
# ... the tool is upgraded
$ zache explain run tool:init
run tool:init: stale for the recorded call; a start making it runs the producer again
  call: zache run -- tool init
  command tool: /home/me/bin/tool changed (inode, size or time)
$ zache run -- tool init && eval "$REPLY"; echo $TOOL_VERSION
2.0
```

`tool:init` is the key, which you can find with `zache status`. The
[reference](reference.md#explain) explains each result.

## Completions and compinit

compinit saves the list of completions in a *dump* file (`~/.zcompdump` by default) and
doesn't always notice when one changes. zache provides its own dump file,
`$ZACHE_COMPDUMP`, and deletes it whenever one of its completions changes. You just need to
tell compinit to use it:

- **If you run compinit yourself**: `compinit -d "$ZACHE_COMPDUMP"`. If you also have a
  `compinit -C` somewhere, add the `-d` there too. You can delete the old `~/.zcompdump`.
- **With Oh My Zsh or [ez-compinit](https://github.com/mattmc3/ez-compinit)**: `ZSH_COMPDUMP=$ZACHE_COMPDUMP`,
  after zache and before the framework. zache never sets `ZSH_COMPDUMP` itself.
- **With another framework**: see [below](#frameworks-that-run-compinit).

If you remove a `zache comp` line or uninstall the tool, run `zache clean comp _name` to
delete the completion file.

If you'd rather not change your compinit line, zache leaves your dump alone. Plain
`compinit` will still pick up new completions. `compinit -C` won't until you delete the
dump, and neither will notice when a completion starts covering more commands.

### Using your own dump file

To keep the dump where it is, set its path before zache loads. The directory must exist:

```zsh
zstyle ':zache:' compdump ~/.cache/zsh/zcompdump-$HOST-$ZSH_VERSION
```

zache then deletes that file when a completion changes, and `$ZACHE_COMPDUMP` points to it.
It won't delete a file that isn't a compinit dump.

- Use the same setting in every shell that runs `zache comp`, including install scripts.
- Use a separate dump for each host and zsh version, as in the example. The default
  already does this.

### Frameworks that run compinit

Set the framework's dump path after zache loads and before the framework runs compinit. For
zinit, see [above](#zinit). The following come from each project's documentation and are
untested:

- **zcomet**: `zstyle ':zcomet:compinit' dump-file $ZACHE_COMPDUMP`
- **znap**: `_comp_dumpfile=$ZACHE_COMPDUMP`
- **prezto**: leave its completion module out of `zstyle ':prezto:load'
  pmodule`, and run `compinit -d "$ZACHE_COMPDUMP"` yourself

## Version managers and shims

**Can the setup line be cached?**

| line | |
| --- | --- |
| `pyenv init -`, `rbenv init -` | yes, see the [recipes](recipes.md#pyenv) |
| `fnm env`, `mise activate zsh` | no, the output is different in each shell |
| `source nvm.sh` | no, but [you can compile it](#nvm) |

**Will zache notice when a tool is upgraded?** It does if the file on your `PATH` changes.
With some version managers it doesn't, because `PATH` points to a shim:

| manager | what to do |
| --- | --- |
| nvm, `mise activate` | nothing, but keep the tools' lines after the manager's |
| asdf | run `asdf reshim` after installing; add `--file ~/.tool-versions` to detect version switches |
| pyenv, mise's shims | use the path of the real program, as in the [pyenv recipe](recipes.md#pyenv) |
| fnm | use the default version's directory, as in the [fnm recipe](recipes.md#fnm) |
| snap | add `--file ${${:-/snap/NAME/current}:A}` |

These lines should use the global version. zache can't cache output that depends on the
directory the shell starts in.

### nvm

`nvm.sh` is a script that zsh reads, not the output of a tool, so zache can't cache it. But
you can compile it, which took startup from 244 ms to 71 ms in our test:

```sh
zsh -fc 'zcompile ~/.nvm/nvm.sh'
```

Run this again after updating nvm. If you forget, zsh falls back to the uncompiled file, so
it's slower but still works.

Another option is to load nvm the first time you use it. Replace the lines that source it
with:

```zsh
export NVM_DIR=~/.nvm
autoload -Uz compinit && compinit -d "$ZACHE_COMPDUMP"    # unless you have it already
nvm node npm npx() {
  unfunction nvm node npm npx
  source $NVM_DIR/nvm.sh
  source $NVM_DIR/bash_completion
  "$0" "$@"
}
```

The compinit line matters because nvm's `bash_completion` runs compinit if nothing else has.
Without it, you'd have no completions at all until nvm loads.

Until nvm loads, only these four commands exist. Add any global packages you use (`yarn`,
`tsc`) to both lists. Editors and scripts that look for `node` on `PATH` won't find it.

| startup | ms |
| --- | ---: |
| without nvm | 19 |
| `source nvm.sh` | 244 |
| compiled `nvm.sh` | 71 |
| loaded on first use | 19 |

<sub>nvm 0.42.0 on Linux, including compinit, median of 15 runs.</sub>

## Caching your own functions

If your config runs a tool to get a value, such as its version, put that in a function.
`zache call` runs the function once and caches the variables it sets:

<!-- block: call -->
```zsh
fzf_info() { FZF_VERSION=$(fzf --version) }
zache call -v FZF_VERSION --cmd fzf -- fzf_info
```

The function runs again when fzf changes or when you edit it. Here is a longer example that
handles a missing fzf and checks which features the version supports:

<!-- block: fzf -->
```zsh
_fzf_probe() {
    local p out
    zache which -v p fzf || return    # fzf not installed: skip, as the plain code would
    out=$(ARGV0=fzf "$p" --version) || return
    typeset -g _fzf_version=${${out%%$'\n'*}%% *}    # the first line's first word
    [[ -n $_fzf_version ]] || return
    local -a v=(${(s:.:)_fzf_version})
    # `fzf --zsh` came in 0.48.
    typeset -gA _fzf_can=(zsh-flag $(( v[1] > 0 || v[2] >= 48 )))
}
zache call -v _fzf_version -v _fzf_can --cmd fzf -- _fzf_probe
unfunction _fzf_probe
```

List every tool the function checks for with `--cmd`, even if it isn't installed. See the
[reference](reference.md#call) for details.

## Bundles

If you have a lot of completions, you can list them in a file and load them with one line:

```zsh
# ~/.config/zache/bundles/comp.zache
completion _rg -- rg --generate complete-zsh
completion _gh -- gh completion -s zsh
completion _uv -- uv generate-shell-completion zsh
```

```zsh
# .zshrc, after PATH and before compinit
zache bundle comp
```

zache still checks every tool on each start, but it's faster than separate lines. If you
have hundreds, `zache bundle --manual comp` skips the checks, and you run
`zache bundle update` after upgrading tools. See the [reference](reference.md#bundle).

## Sharing dotfiles between machines

If zache isn't installed on a machine, every `zache` line prints an error and the part after
`&&` doesn't run. That includes setting up Homebrew's `PATH`. zache is plain zsh with
nothing to build, so you can include it in your dotfiles, for example as a git submodule.

Missing tools are fine, their lines are skipped. Each host has its own cache, even if they
[share a home directory](faq.md#can-several-hosts-share-one-home), unless you
[tell them to share it](faq.md#can-identical-cluster-nodes-share-one-cache).

## Filling the cache from an install script

You can fill the cache before opening the first shell:

```zsh
zsh -c 'source ~/.local/share/zache/zache.plugin.zsh
    zache run --source --force -- fzf --zsh
    zache comp --force -- gh completion -s zsh'
```

Run it on the same host, with the same zsh, `PATH` and zache settings as your login shell.
If a completion only appears here and not in your `.zshrc`, zache doesn't check it at
startup, so run the script again after upgrades.

To write to a file of your own instead, use [`-o`](reference.md#files-of-your-own).

## Updating

Run `git -C ~/.local/share/zache pull`, or update it with your plugin manager (`antidote
update`, `zinit update JS-Zheng/zache`). Shells that are already open keep using the old
version. If one of them asks you to start a new shell, do that.

**After upgrading zsh** or renaming the host, the first shell fills the cache again. Run
`zache compile` afterwards so that zache itself loads quickly, and your install script if
you have one. `zache clean --others` removes the old cache. If several hosts share your
home directory, it removes theirs too.
