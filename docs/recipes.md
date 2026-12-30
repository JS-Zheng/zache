# Recipes

Replace the line in your config with the one listed here. Each one declares the variables
that affect the tool's output, and has been tested with the real tool.

**Completions** · [kubectl, uv, ruff, gh, rg, just](#completions)<br>
**Prompt and shell tools** · [fzf](#fzf) · [zoxide](#zoxide) · [starship](#starship) · [direnv](#direnv) · [atuin](#atuin) · [thefuck](#thefuck) · [dircolors](#dircolors)<br>
**Package and version managers** · [Homebrew](#homebrew) · [pyenv](#pyenv) · [rbenv](#rbenv) · [fnm](#fnm)<br>
**Other tools** · [write your own](#writing-your-own)

Put `zache comp` lines before compinit and `zache run` lines after it, since some scripts
register completions of their own.

If you pass flags to a tool, keep them (for example `atuin init zsh --disable-up-arrow`).
zache runs the tool again if you change them.

## Completions

You don't need these if your package manager [already installed the
completion](guide.md#which-lines-to-convert).

<!-- recipe: tools -->
```zsh
zache comp -- kubectl completion zsh
zache comp -- uv generate-shell-completion zsh
zache comp -- ruff generate-shell-completion zsh
zache comp -- gh completion -s zsh
zache comp -- rg --generate complete-zsh
zache comp -- just --completions zsh
```

## fzf

Key bindings and completion. `fzf --zsh` requires fzf 0.48 or later.

<!-- recipe: tools -->
```zsh
zache run --source -- fzf --zsh && source "$REPLY"
```

fzf's script is long, so [`--source`](reference.md#run) stores it compiled, which saves
about 1 ms per start. It makes no difference for the shorter scripts below.

Variables like `FZF_DEFAULT_OPTS` are read when you press the key, so they don't need
`--var` and you can set them anywhere in your config.

## zoxide

<!-- recipe: tools -->
```zsh
zache run --var _ZO_ECHO --var _ZO_RESOLVE_SYMLINKS -- zoxide init zsh && eval "$REPLY"
```

## starship

<!-- recipe: tools -->
```zsh
zache run -- starship init zsh --print-full-init && eval "$REPLY"
```

Keep `--print-full-init`. Without it, some versions print a line that just runs starship
again. The script itself still runs starship once per start, with or without zache.
`starship.toml` is read at every prompt, so changes to it show up immediately.

## direnv

<!-- recipe: tools -->
```zsh
zache run -- direnv hook zsh && eval "$REPLY"
```

## atuin

<!-- recipe: tools -->
```zsh
zache run --var ATUIN_NOBIND -- atuin init zsh && eval "$REPLY"
```

The script still runs `atuin uuid` on every start, with or without zache.

If you use atuin's `[dotfiles]` feature, keep your original line. The script then contains
your aliases, and zache can't tell when those change.

## thefuck

<!-- recipe: tools -->
```zsh
zache run --var THEFUCK_ALTER_HISTORY --file ${XDG_CONFIG_HOME:-$HOME/.config}/thefuck/settings.py -- thefuck --alias fuck && eval "$REPLY"
```

Always include the alias name (`fuck` or your own), otherwise thefuck reads it from a
variable. Add another line for a second alias.

## dircolors

Sets `LS_COLORS` for GNU `ls`.

<!-- recipe: tools -->
```zsh
zache run --var TERM --var COLORTERM -- dircolors -b && eval "$REPLY"
```

If you have your own colors file, add it in both places:
`zache run --var TERM --var COLORTERM --file ~/.dircolors -- dircolors -b ~/.dircolors && eval "$REPLY"`.

## Homebrew

zache has a built-in command for this. It works on every system and does nothing if
Homebrew isn't installed:

```zsh
zache brew shellenv && eval "$REPLY"
```

It replaces `eval "$(brew shellenv)"` in `.zshrc` or
[`.zprofile`](guide.md#homebrew-in-zprofile). See the
[reference](reference.md#brew-shellenv) for details.

After this line, you can use `$HOMEBREW_PREFIX` instead of `$(brew --prefix)`.

## pyenv

<!-- recipe: tools -->
```zsh
zache run --var PYENV_ROOT --file ${PYENV_ROOT:-$HOME/.pyenv}/libexec/pyenv-init -- pyenv init - && eval "$REPLY"
```

`--file` is there to detect updates if you installed pyenv with git. If you installed it
another way, the file may not exist, which is fine.

The script still runs `pyenv rehash` on every start, with or without zache. To skip that,
use `pyenv init - --no-rehash` and run `pyenv rehash` yourself when needed.

**Completions for tools installed with pyenv.** pyenv's shims don't change when the tool
does, so use the path of the real program. For example, for `ruff`:

<!-- recipe: version managers -->
```zsh
# PYENV_VERSION's version first, or the first one in pyenv's version file
if [[ -n $PYENV_VERSION || -r ${PYENV_ROOT:-$HOME/.pyenv}/version ]]; then
    _pyv=${${PYENV_VERSION%%:*}:-${"$(<${PYENV_ROOT:-$HOME/.pyenv}/version)"%%[[:space:]]*}}
    zache comp -- ${PYENV_ROOT:-$HOME/.pyenv}/versions/$_pyv/bin/ruff generate-shell-completion zsh
    unset _pyv
fi
```

## rbenv

`rbenv` must already be on your `PATH`:

```zsh
zache run --var RBENV_ROOT --file ${RBENV_ROOT:-$HOME/.rbenv}/libexec/rbenv-init -- rbenv init - zsh && eval "$REPLY"
```

## fnm

Keep the `fnm env` line, since it creates a new directory for each shell. You can cache
the tools it provides if you use the default version's directory. For example, for `pnpm`:

<!-- recipe: version managers -->
```zsh
eval "$(fnm env --shell zsh)"
zache comp -- $FNM_DIR/aliases/default/bin/pnpm completion zsh
```

## Writing your own

Start with this:

```zsh
zache run -- mytool init zsh && eval "$REPLY"
```

If the script is longer than about 10 KB, use `--source` and `source "$REPLY"`, as for
[fzf](#fzf).

Then find out what else affects the output. For each variable in the tool's documentation,
compare:

```zsh
env -i HOME=$HOME PATH=$PATH mytool init zsh | cksum
env -i HOME=$HOME PATH=$PATH MYTOOL_OPTION=x mytool init zsh | cksum
```

| result | what to do |
| --- | --- |
| a variable changes the output | add `--var NAME` |
| a config file changes the output | add `--file PATH` |
| the output stays the same | nothing; most `*_OPTS` variables are read later, by the script |
| the output differs between two identical runs | don't cache it |

If you don't want to check, `--file ${ZDOTDIR:-$HOME}/.zshrc` runs the tool again whenever
you edit your config.

If your line could be useful to others, please [contribute it](../CONTRIBUTING.md).

---

<sub>Tested with fzf 0.60.3, zoxide 0.9.7, starship 1.22.1, direnv 2.32.1, atuin
18.6.1, thefuck 3.32, pyenv 2.5.4 and 2.9.0, rbenv 1.3.2, dircolors 9.7, gh 2.46.0, kubectl 1.32.3, uv 0.11.32, ruff 0.16.9, ripgrep 14.1.1, just
1.40.0 and fnm 1.39.0. Newer versions may read more variables, which you can check as described above.</sub>
