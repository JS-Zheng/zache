# Benchmarks

A cached line takes about 0.2 ms plus the time to run the script, compared with about
2 to 50 ms for running the tool. zache itself takes 0.8 ms to load.

<sub>All results are medians from an idle Linux VM (2.1 GHz Intel Xeon, 4 cores) with zsh 5.9,
in a Debian 13 container unless noted otherwise, December 2026.</sub>

## Opening 20 terminals

This is the demo in the README. It uses eight tools (kubectl, uv, ruff, fzf, zoxide,
starship, direnv and atuin), set up as described in each tool's documentation and then with
zache. Both configs open 20 terminals, taking turns. We ran this five times and show the run
with the median ratio:

| | all 20 | one, median |
| --- | ---: | ---: |
| plain | 4.28 s | 211 ms |
| **with zache** | **0.82 s** | **41 ms** |

<sub>Run outside the container with the cache already filled. Each terminal is timed until zsh
is ready for input. The starship and atuin scripts run their program once per start, with or
without zache. The script for this demo isn't included in the repository, but
[`tests/bench/compare shells`](#compared-with-a-handwritten-cache) measures the same tools,
one shell at a time.</sub>

## Compared with a handwritten cache

This is the chart and table in the README. It compares zache with the kind of cache many
people write themselves:

```zsh
[[ $cache -nt $tool ]] || { tool init > $cache; zcompile $cache }
source $cache
```

**Time to the first prompt**, in ms. Median of 20 shells each, taking turns, and of three
runs:

| | five init scripts | plus three completions |
| --- | ---: | ---: |
| plain | 55 | 234 |
| **zache** | **41** | **42** |
| by hand | 38 | 39 |

<sub>The init scripts are for fzf, zoxide, starship, direnv and atuin, and the completions for
kubectl, uv and ruff. All caches are filled. This is a separate measurement from the demo,
with a different script, so the ratio is slightly different.</sub>

Without `zcompile`, the handwritten cache takes 97 ms, because zsh has to parse the
completions for uv and ruff on every start, and each is over half a megabyte. With zache,
zsh only loads them when you press Tab.

**Correctness.** We used a small test tool and opened five shells after each event. *Correct*
means the same result as the plain `eval`:

| | by hand | zache |
| --- | --- | --- |
| the tool was upgraded | correct | correct |
| the tool was upgraded to a file older than the cache | wrong | correct |
| a variable that affects the output changed | wrong | correct, if declared with `--var` |
| the tool failed once, then worked again | wrong | correct |
| the first shell was killed while the tool was printing | wrong | correct |

**A single line** including its `eval`, with the same test tool:

| | µs | checks |
| --- | ---: | --- |
| plain `eval "$(tool init)"` | 1285 | runs the tool |
| by hand | 21 | one date |
| **zache** | **182** | the tool and its inputs |

The extra checks cost about 0.15 ms per line.

```sh
tests/bench/compare            # or choose: events, calls, shells
```

## A whole shell

Time to the first prompt for two configs, measured with
[zsh-bench](https://github.com/romkatv/zsh-bench):

| config | without zache | with zache |
| --- | ---: | ---: |
| only compinit | 15 ms | |
| Homebrew, fzf, zoxide, two completions | 34 ms | **19 ms** |
| the same, with pyenv and `source <(kubectl completion zsh)` | 130 ms | **59 ms** |

<sub>Median of three runs, each the minimum of 32 as reported by zsh-bench. Without zache, the
two completions are pregenerated files, which cost nothing at startup but don't get
updated.</sub>

With pyenv, more than half of the remaining 59 ms is `pyenv rehash`, which pyenv's script
runs on every start. The [pyenv recipe](recipes.md#pyenv) shows how to skip it.

```sh
tests/bench/whole ZSH_BENCH_DIR /usr/bin
```

The last argument is the directory that contains your tools (default: `/opt/homebrew/bin`).

## Line by line

Each line runs once in a new shell, including the script it loads:

| line | without zache | with zache |
| --- | ---: | ---: |
| `gh completion -s zsh` | 52 ms | 0.2 ms |
| `kubectl completion zsh` | 41 ms | 0.3 ms |
| `uv generate-shell-completion zsh` | 38 ms | 0.2 ms |
| `pyenv init - --no-rehash` | 19 ms | 1.8 ms |
| `brew shellenv` | 11 ms | 0.5 ms |
| `fzf --zsh` | 4.3 ms | 1.8 ms |
| `rg --generate complete-zsh` | 2.4 ms | 0.2 ms |
| `zoxide init zsh` | 1.6 ms | 0.4 ms |

<sub>For completions, the first column is the time to generate them. With zache, compinit finds
them as files.</sub>

```sh
tests/bench/lines /usr/bin
```

## One cached call

Time spent in zache itself, without running the script, measured over 3000 calls:

| line | µs |
| --- | ---: |
| `zache which` | 62 |
| `zache run` | 141 |
| `zache completion` | 146 |
| `zache run --source` | 207 |
| `zache call`, two variables | 275 |

```sh
tests/bench/hit
```

## Loading zache

| | ms |
| --- | ---: |
| compiled (from the second shell on) | 0.8 |
| not compiled | 3.3 |

```sh
tests/bench/start
```

## When the tool runs again

After an upgrade, the first shell runs the tool and saves its output. This adds 1 to 4.5 ms
to the time of the tool itself, depending on the size of the output. With `run --source`,
which also compiles the script, it adds 3 to 8 ms.

```sh
tests/bench/miss
```

## Measure your own

Run zsh-bench on your config. Then add `export ZACHE_DISABLE=1` to the top of `~/.zshenv`
and run it again to see the time without zache.

zsh-bench uses a random host name for each run, so zache creates a new cache each time. To
avoid that, set `zstyle ':zache:' host bench` first, or run `zache clean --others`
afterwards.

Each script in `tests/bench/` documents its options at the top. Use an idle machine and
compare medians. To compare two versions of zache, run them alternately on the same machine
with `tests/bench/hit -p OLD -p NEW`.
