# Changelog

Notable changes, in the form of [Keep a
Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow [Semantic
Versioning](https://semver.org/); [what a release may
change](docs/reference.md#compatibility).

## [Unreleased]

## [0.1.0] - 2026-12-31

The first public version.

### Added

- `zache run` caches the output of a command. `--source` stores large scripts compiled.
- `zache completion` (or `comp`) saves generated completions where compinit finds them.
- `zache call` runs a function once and caches the variables it sets.
- `zache brew shellenv` caches Homebrew's environment, with the same line on every system.
- `zache bundle` loads a list of completions from one file.
- `zache which` finds a tool without starting a process.
- `zache status`, `explain` and `clean` show what is cached, show why something ran again,
  and delete cache entries.
- `zstyle ':zache:' compdump PATH` uses your own compinit dump instead of zache's.
- Entries are updated when the tool, its arguments, or a file, variable or program you
  declare changes. They don't expire.
- Home directories shared between hosts work without configuration. Each host, CPU
  architecture and zsh version has its own cache.
- `ZACHE_DISABLE=1` opens a shell without the cache.
- Tested recipes for fzf, zoxide, starship, direnv, atuin, pyenv, rbenv, fnm,
  dircolors, thefuck, kubectl, uv, ruff, gh, rg and just.

[Unreleased]: https://github.com/JS-Zheng/zache/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/JS-Zheng/zache/releases/tag/v0.1.0
