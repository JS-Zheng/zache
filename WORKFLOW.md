# Workflow

This page describes how changes are made and released. It applies to everyone, including
maintainers. For how to build, test and release the project, see
[CONTRIBUTING.md](CONTRIBUTING.md).

We use trunk-based development with pull requests. `main` is the only long-lived branch, and
changes are small and merged quickly.

```text
issue → branch → pull request → checks and review → main → tag → release
```

## Rules

1. **`main` is always releasable.** Don't merge unfinished or broken work.
2. **Don't push to `main` directly.** Every change goes through a pull request. The only
   exception is [security fixes](#security-fixes), which are prepared in private.
3. **Merge only after all checks have passed and the review is done.**
4. **Each pull request does one thing**, so it can be understood and reverted on its own.
5. **Never rewrite published history.** This includes `main` and released tags.

## 1. Start with an issue

| Change | What to do first |
| --- | --- |
| Typo or small documentation fix | Nothing, just open a pull request |
| Bug | Open an issue with the steps to reproduce it, what you expected, what happened, and the version |
| New feature or change in behaviour | Open an issue that describes the problem and how to tell when it's solved |
| Large change, or one that is hard to undo | Open an issue with a short design: the options, their trade-offs, and which one you suggest. Wait for agreement before you start |

Describe the problem before the solution. Don't open an issue for security problems. Follow
[SECURITY.md](SECURITY.md) instead.

## 2. Create a branch

Start from the latest `main`. If you don't have write access, use a fork.

```sh
git fetch origin
git switch --create fix/12-keep-permissions origin/main
```

- Name it `TYPE/ISSUE-DESCRIPTION`, using one of the types [below](#titles). Leave out the
  number if there is no issue.
- Try to merge within a day or two. If it takes longer, split it into smaller parts that work
  on their own.
- Avoid building on a branch that hasn't been merged. If you have to, mention it in the pull
  request.

## 3. Make the change

- Add a test that fails without your fix. For a new feature, add tests for its behaviour.
- Update the documentation and changelog in the same pull request.
- Keep cleanups and behaviour changes in separate pull requests.
- Never commit passwords, keys or tokens. If it happens, revoke them immediately. Deleting the
  commit isn't enough.
- Run the checks locally before you ask for a review.

To update your branch with changes from `main`, either rebase or merge. All commits are
squashed in the end.

## 4. Open a pull request

Open it as a draft if it isn't finished. The description becomes part of the history of
`main`, so write it for someone reading it years from now. It should cover:

- **Why** the change is needed. Link the issue with `Closes #12`.
- **What** changes, especially for users.
- **How** you tested it, and what you couldn't test.
- **Risks**, like breaking changes, and how to revert it if that isn't obvious.

Small pull requests are easier to review. Try to stay under 400 changed lines, not counting
generated files.

### Titles

The title becomes the commit message on `main`, so use the
[Conventional Commits](https://www.conventionalcommits.org/) format:

```text
fix: keep the permissions of a copied file
feat(cli): add --json
feat!: remove the old configuration format
```

| Type | For | Version |
| --- | --- | --- |
| `feat` | a new feature | minor |
| `fix` | a bug fix | patch |
| `perf` | a performance improvement | patch |
| `docs`, `test`, `refactor`, `build`, `ci`, `chore` | changes that don't affect users | none |

Add `!` after the type for a breaking change, and explain in the description what users have to
do. Write the title in lower case, in the imperative mood, without a period at the end.

## 5. Checks and review

All required checks have to pass. If a check fails intermittently, treat it as a bug and fix it
instead of rerunning it until it passes.

**Authors**: read through the whole diff before you ask for a review. Reply to every comment, and
add new commits instead of rewriting ones that have been reviewed.

**Reviewers**: check the following, in this order:

1. Does it solve the right problem in the right place?
2. Is it correct? Consider edge cases, errors, concurrency and data loss.
3. Does it affect security, compatibility or performance?
4. Would the tests fail if it broke?
5. Is it easy to understand?

Make it clear which comments are required changes and which are suggestions. Leave formatting to
tools. Try to respond within one working day.

**If there is only one maintainer**, nobody else can approve. Everything else still applies: open a
pull request, wait for the checks, and review the whole diff yourself. For risky changes, do that at
least a day after writing them. Once there is a second maintainer, someone else has to approve.

## 6. Merge

- Squash and merge, so that each pull request becomes one commit on `main`.
- Check the title and description again before merging. They become the commit message and can't be
  changed later.
- Delete the branch afterwards.

If a change breaks `main`, revert it first with a pull request. Then find the cause and submit the
change again with a test.

### Security fixes

A public issue or pull request would reveal the problem before a fix is available. Instead, a
maintainer:

1. opens a draft security advisory on GitHub and creates a temporary private fork from it
2. opens a pull request there with the fix and a test, and gets it reviewed. Checks and branch
   protection don't work in these forks, so run all checks locally first
3. merges it from the advisory and makes a release immediately
4. publishes the advisory with the affected versions and credits the reporter

## 7. Release

Merged changes are listed under *Unreleased* in the changelog until a maintainer decides to make a
release.

1. Choose the version number according to [Semantic Versioning](https://semver.org/). Before 1.0.0,
   breaking changes increase the minor version.
2. If something couldn't be tested automatically, publish a release candidate first, for example
   `1.4.0-rc.1`. Follow steps 3 and 4 for it, but leave the changes under *Unreleased*. Ask
   people to try it. Fix any problems with pull requests as usual.
3. Open a pull request that updates the version and the date in the changelog, with a title like
   `chore: release 1.4.0`.
4. After merging, tag that commit on `main`. See [CONTRIBUTING.md](CONTRIBUTING.md) for what happens
   after that.

   ```sh
   git fetch origin
   git tag --annotate v1.4.0 --message "Release 1.4.0" COMMIT
   git push origin v1.4.0
   ```

Never change a released version. If there's a mistake, make a new release.

### Older versions

Release branches are only created when needed. To fix an older version, fix `main` first. Then create
`release/1.4` from the tag, open a pull request that applies the fix there, and tag `v1.4.1`.

## Repository settings

These settings enforce the rules above. For `main`, and for `release/*` before the first such branch
is created:

- require pull requests, including for administrators
- require status checks, with the branch up to date
- require all conversations to be resolved
- require one approval, once there are two maintainers
- block force pushes and deletion

For the repository:

- allow only squash merges, using the pull request title and description as the commit message
- delete branches after merging
- protect release tags
- enable private vulnerability reporting
- enable alerts for vulnerable dependencies and leaked secrets
- give workflows read-only permissions, unless a job needs more

## Using this workflow in another project

This page isn't specific to this project, so you can copy it as is. You also need:

- a `CONTRIBUTING.md` that explains how to build, test and release the project
- a `SECURITY.md` that explains how to report a vulnerability
- a changelog with an *Unreleased* section
- checks that run on every pull request
- the settings listed above
