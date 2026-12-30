# Security

## Reporting a vulnerability

Please don't open a public issue. Go to the **Security** tab of this repository and click
**Report a vulnerability**. Include your zsh version, OS and file system, and steps to
reproduce the problem. Please give us time to release a fix before you disclose it.

Security fixes are released for the latest version only.

## What zache protects

Your shell runs the code in zache's cache (the *store*), so anyone who can write to it can
run code as you. zache checks the following once per shell, before it uses the store:

| | must be |
| --- | --- |
| the store (`~/.cache/zache`) | owned by you and not world-writable |
| its parent directory | owned by you or root and not writable by other users, unless it's sticky like `/tmp` |
| the subdirectory for this host and zsh version | owned by you and not accessible to anyone else (0700) |

If a check fails, zache prints the reason and turns itself off for that shell. Your config
still works, and nothing is read from the store.

zache also never runs a tool from the current directory or from a relative or empty `PATH`
entry, even though a plain `$(tool)` would.

## What zache trusts

- **Your account.** Any process running as you can change the store, just as it can change
  your `.zshrc`.
- **Your group**, if you give it write access to the store or its parent directory.
- **Your tools.** zache returns whatever a tool prints. If you wouldn't run
  `eval "$(tool)"`, don't cache it either.
- **Paths you pass to `-o` and `--at`.** These files are created with your umask, like with
  `>`. If other users can write to the directory, they can replace the file or redirect it
  with a symlink.
- **File permissions as reported by the file system.** zache doesn't read ACLs.
- **The store, once a shell has checked it.** The check isn't repeated. If a store in `/tmp`
  is removed by a cleanup job, another user could create one in its place, and shells that
  are already open would use it. This can't happen in a directory that only you can write to.

## Secrets

Don't use `--var` with a variable that contains a secret, and don't cache a secret with
`zache call`. The values are stored in the cache, and `zache status` and `zache explain`
print those of `--var`.
