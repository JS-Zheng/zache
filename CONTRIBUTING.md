# Contributing

Thanks for your interest in zache! Bug reports, recipes, documentation fixes and pull
requests are all welcome.

## Reporting a bug

Please include:

- the output of `zache --version`, and your OS
- how you load zache (plain `source` or a plugin manager)
- the line that causes the problem, and the output of `zache explain` and `zache status`
- any messages zache printed at startup

For a security issue, see [SECURITY.md](SECURITY.md) instead.

## Adding a recipe

Test the tool with each variable listed in its documentation, as described in [Writing your
own](docs/recipes.md#writing-your-own). In the pull request, mention which variables change
the output and which version you tested.

## Running the tests

```sh
make test-deps    # downloads Bats, only needed once
make test-fast    # argument parsing and code style, takes seconds
make test         # everything
```

| to run | use |
| --- | --- |
| some files | `tests/run tests/unit/run.bats` |
| with another zsh | `ZSH_TEST_BIN=/path/to/zsh make test` |
| with several versions | `make test-matrix ZSHS="/bin/zsh /opt/zsh-5.8.1/bin/zsh"` |
| fewer files in parallel | `ZACHE_TEST_JOBS=2 make test` |

If you can, test with a current zsh and with the oldest one you have. zache supports 5.8 and
later. `tests/privileged` edits `/etc/passwd`, so only run it as root in a disposable
container.

## Code overview

[How it works](docs/how-it-works.md) explains the concept. This is the path through the code for
`zache run -- zoxide init zsh && eval "$REPLY"`:

```text
zache                    lib/zache-command.zsh: the order of the steps
  | part: request        the words: options, the key, the list of inputs
  _zache_observe         finds zoxide on PATH, looks at each input, writes one line of them
  _zache_rec_read        lib/zache-store.zsh: reads the record; zache compares its line
  |
  |- same: a hit         REPLY is the record's text
  '- not: _zache_miss    lib/zache-command.zsh: runs zoxide, once
       _zache_rec_write  lib/zache-store.zsh: writes a temporary file, renames it into place
```

`completion` works the same way but handles a miss differently. `call` is the same up to the
miss. Then it runs your function with your own shell options, and `_zache_call_keep` saves
the variables. If a tool fails, `functions/zache-failure` prints the error and returns 2.

`zache` is intentionally one long function. Every function call adds 2 to 6 µs to a hit, and
there are many hits per start, so the steps are marked with `# part:` comments instead of
being split up. Code that doesn't run on a hit is split into functions as usual.

| file | holds |
| --- | --- |
| `zache.plugin.zsh` | the loader |
| `lib/zache-command.zsh` | the `zache` command: parsing, finding the tool, handling a hit. The coding rules are in its header |
| `lib/zache-store.zsh` | the store: inputs, reading and writing records, permission checks |
| `functions/zache-*` | code that most starts don't need, loaded on first use: failures, `call`'s variables, bundles, `status`, `explain`, … |
| `_zache` | Tab completion |
| `tests/unit` | the behaviour of each command, one file per topic |
| `tests/contract` | the documented guarantees, tested as a black box |
| `tests/e2e` | full interactive shells |

### Adding an option

These are the places to change, in order. `--file` is a good example to follow:

1. `zache`, from `# part: request`, reads it: the list of options a command takes, the
   option's own line, and the check of its value in the loop after them. What `-o` and
   `--at` refuse is in `functions/zache-usage`.
2. If it is an input, it has a letter (`f` for `--file`). `_zache_observe` writes its
   state: a letter it does not know is never seen to change, with no error.
   `_zache_kind_nouns`, in `functions/zache-records`, names it for `status` and
   `explain`. A bundle's lines take it with no change.
3. `functions/zache-help` and `_zache` name it; `docs/reference.md` says what it does.
4. Tests: `request.bats` and `rules.bats` for the words, the command's own file for
   what it does. `help.bats` checks that the help, the reference's Synopsis and Tab
   have the option.

Every message, except for usage errors, must be listed under
[Messages](docs/reference.md#messages) in the reference. A test checks this.

## Making a change

- Correctness comes before speed. Don't add a faster check if it can miss a change.
- A hit must not fork or run a program. Code that is only needed on a miss or an error goes
  in `functions/`.
- Don't affect the user's shell. Each entry point starts with zache's `emulate -LR zsh …`
  line, and all local variables are named `_zache_*`.
- Comments should explain why, not what the next line does.
- Don't change the build number (`_zache_build`). All files share it so that a running shell
  can tell when zache was updated. The maintainer runs `tests/stamp` to set it before a
  change is merged.
- If you change the record format of an existing line, increase `_zache_format`. New options
  don't need this. `store.bats` checks the most common records and fails if you forget.

### Adding a test

1. Add it to the matching file in `tests/unit`, and name it after the behaviour a user would
   see.
2. Start zsh through the helpers in `tests/lib/test_helper.bash` (`zsh_run`,
   `zsh_start`, `bin_tool`), which are documented there.
3. Break the code and check that the test fails.
4. Only one test should contain the full text of a message, marked with
   `# Owns the whole text of …`. In other tests, match the part you need.

```bash
@test "a changed variable runs the producer again" {
    run r_run 'zache run --var X k -- tool; runs
        export X=1
        zache run --var X k -- tool; runs'
    assert_output "runs 1
runs 2"
}
```

### Editing the documentation

The tests run some of the code in the docs: blocks after a `<!-- block: … -->` or
`<!-- recipe: tools -->` marker, the `console` example in the guide, and the synopsis in the
reference. Keep the markers in place and run `make test`.

## Workflow and releases

[WORKFLOW.md](WORKFLOW.md) describes the process for issues, branches, pull requests, reviews
and releases.

To release a version, a maintainer sets `_zache_version` in `functions/zache-help`,
updates the date and links in CHANGELOG.md, and runs `tests/stamp`, all in one pull request.
After merging and tagging, they create the GitHub release by hand, using that section of the
changelog as the release notes.

By contributing, you agree that your work is licensed under the [MIT
License](LICENSE).
