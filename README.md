<div align="center">

<h1>
<img src="docs/images/logo.svg" width="300" alt="zache">
</h1>

**Open new terminals 5× faster by caching what your tools print at startup.**

[![test](https://github.com/JS-Zheng/zache/actions/workflows/test.yml/badge.svg)](https://github.com/JS-Zheng/zache/actions/workflows/test.yml)
[![release](https://img.shields.io/github/v/release/JS-Zheng/zache)](https://github.com/JS-Zheng/zache/releases)
[![zsh 5.8+](https://img.shields.io/badge/zsh-5.8%2B-blue)](#compatibility)
[![platforms](https://img.shields.io/badge/macOS%20%7C%20Linux%20%7C%20Termux-lightgrey)](#compatibility)
[![license: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

zache is a zsh plugin. Lines like `eval "$(zoxide init zsh)"` run a program every time you
open a shell, and almost always get the same output back. zache saves that output and
reuses it until the tool is updated.<br>
With eight common tools, shell startup drops from 234 ms to 42 ms.

[Installation](#installation) • [Recipes](docs/recipes.md) • [Guide](docs/guide.md) • [How it works](docs/how-it-works.md) • [Reference](docs/reference.md) • [FAQ](docs/faq.md)

<img src="docs/images/demo.svg" width="860" alt="Without zache, every new terminal runs every tool in the config. zache runs each tool once and caches the output. Opening 20 terminals with eight tools takes 4.28 seconds without zache and 0.82 seconds with it, which is 5.2 times faster. After ruff is upgraded, the next shell has the new completions.">

<sub>Measured with kubectl, uv, ruff, fzf, zoxide, starship, direnv and atuin. The completions for
kubectl, uv and ruff account for most of the difference. With just the other five, startup
goes from 55 ms to 41 ms. See the [benchmarks](docs/benchmarks.md).</sub>

</div>

## What changes in your `.zshrc`

```zsh
# before: runs direnv in every new shell
eval "$(direnv hook zsh)"

# after: runs it once
zache run -- direnv hook zsh && eval "$REPLY"
```

Your shell ends up with the same setup. `zache run` puts direnv's output in `$REPLY`, and
as long as direnv hasn't changed, that takes about 0.2 ms and doesn't start a process. When
you upgrade direnv, the next shell runs it again and updates the cache.

## Why not write the cache yourself?

You can. It takes [two lines](docs/benchmarks.md#compared-with-a-handwritten-cache) and is
about as fast. The hard part is knowing when the cache is out of date. Comparing file dates
misses an upgrade if the new file is older than your cache, and if the tool fails once, you
keep loading an empty file without any error. zache compares the tool's file with the one
it last ran, not just the date, and doesn't save the output of a command that failed.

<p><img src="docs/images/compare.svg" width="728" alt="Time to the first prompt. plain eval: 234 ms, zache: 42 ms, by hand: 39 ms"></p>

| Is the next shell set up correctly when… | plain `eval` | by hand | **zache** |
| --- | :---: | :---: | :---: |
| the tool was upgraded ¹ | ✅ | ✅ | ✅ |
| the upgraded file is older than the cache ² | ✅ | ❌ | ✅ |
| a setting changed (declared with `--var` or `--file`) | ✅ | ❌ | ✅ |
| the tool failed once | ✅ | ❌ | ✅ |
| the shell was killed while filling the cache | ✅ | ❌ | ✅ |
| **Starts without running the tool** | ❌ | ✅ | ✅ |

<sub>¹ Tools installed with pyenv, asdf, snap or mise's shims need
[an extra step](docs/guide.md#version-managers-and-shims), because the shim stays the same when
the tool changes. ² Many packages ship files with the date they were built. You can
[run these tests yourself](docs/benchmarks.md#compared-with-a-handwritten-cache).</sub>

## Features

| | |
| --- | --- |
| [`zache run`](docs/guide.md#converting-a-line) | cache a tool's init script |
| [`zache comp`](docs/recipes.md#completions) | cache completions, load them on the first Tab and refresh them after an upgrade |
| [`zache brew shellenv`](docs/recipes.md#homebrew) | cache Homebrew's environment, with the same line on every machine |
| [`zache call`](docs/guide.md#caching-your-own-functions) | cache the variables set by your own function |
| [`zache bundle`](docs/guide.md#bundles) | load a list of completions from one file |
| [`zache explain`](docs/guide.md#why-did-it-run-again) | see why a tool ran again |

If the output also depends on an environment variable or a config file, add `--var NAME` or
`--file PATH` and zache checks that too.

## Installation

If you use Oh My Zsh, Antidote, zinit or Powerlevel10k, follow the
[instructions for your setup](docs/guide.md#install) instead.

**1. Clone the repository**

```sh
git clone https://github.com/JS-Zheng/zache ~/.local/share/zache
```

**2. Add it to your `~/.zshrc`**, after the lines that set `PATH`. This example uses kubectl
and direnv:

<!-- block: quick start -->
```zsh
source ~/.local/share/zache/zache.plugin.zsh

# completions go before compinit
# replaces: source <(kubectl completion zsh)
zache comp -- kubectl completion zsh

# replaces your existing compinit line
# -d lets zache refresh completions after an upgrade
autoload -Uz compinit && compinit -d "$ZACHE_COMPDUMP"

# replaces: eval "$(direnv hook zsh)"
zache run -- direnv hook zsh && eval "$REPLY"
```

The next shell you open fills the cache, and the ones after that use it.

See the [recipes](docs/recipes.md) for fzf, zoxide, starship, atuin, pyenv, rbenv, uv, ruff,
gh and others.

## Compatibility

- Requires zsh 5.8 or later and nothing else. Tested on macOS, Linux and Termux.
- Works with [Oh My Zsh, Antidote, zinit and Powerlevel10k](docs/guide.md#install).
- Works in `.zprofile` too, for example [to load Homebrew](docs/guide.md#homebrew-in-zprofile).
- Works alongside `zsh-defer` and zinit's turbo mode, as long as zache and its completions
  load [before compinit](docs/guide.md#install).
- Skips tools that aren't installed, so you can use the same config on every machine.
- Only you can read the cache. If another user could modify it, zache turns itself off and
  your tools run normally. See [Security](SECURITY.md).
- Doesn't change your shell options, and only writes to its own directory and its cache,
  unless you give it a path. See [what it sets](docs/faq.md#does-zache-change-my-shell-options-or-variables)
  and [how to uninstall it](docs/faq.md#how-do-i-uninstall).

## Good to know

- zache only helps with tools that your config runs. It doesn't speed up plugins,
  frameworks, `conda` or `nvm`, although there is [a separate fix for nvm](docs/guide.md#nvm)
  that takes startup from 244 ms to 71 ms. If you only use one or two fast tools, you
  probably won't notice a difference.
- To compare startup times, run `time zsh -ilc exit` and `time ZACHE_DISABLE=1 zsh -ilc exit`.
- If something looks wrong, open a shell without the cache with `ZACHE_DISABLE=1 zsh`.
  `zache status` shows what is cached and `zache clean --all` deletes it. See
  [Troubleshooting](docs/faq.md#troubleshooting).
- zache is new, and minor releases may change commands until 1.0. The
  [changelog](CHANGELOG.md) will say what to update.

## Contributing

Bug reports, recipes and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md),
or [SECURITY.md](SECURITY.md) to report a security issue.

## License

[MIT](LICENSE)
