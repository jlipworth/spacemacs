# Agent instructions

Read `CLAUDE.md` for repository structure, conventions, and test commands.

## Emacs testing (batch and interactive)

- Batch mode is not filesystem isolation. Before any test loads Spacemacs,
  set `user-emacs-directory` explicitly to a unique disposable directory;
  isolate package, cache, and native-compilation paths too. `SPACEMACSDIR`
  selects the test dotfile only. A minimal test config can delete live
  packages as orphans, including during unit-test startup.
- For core tests use
  `sh .claude/skills/syncing-with-upstream/scripts/isolated-core-tests.sh`.
  Never symlink or hardlink live runtime state into a test directory.
- `.fork-ci/run` (all checks of the CI, see `.fork-ci/README.md`) isolates itself
  and is safe to run in any checkout.
- Never restart, kill, or automate the user's primary Emacs instance.
- Use batch/ERT tests when they are sufficient. Use an isolated GUI instance
  when a change needs full startup, restart, frame, font, image, color, or
  other interactive verification.
- If the current checkout is already a task-specific worktree separate from
  `~/.emacs.d`, launch the playground from that checkout:

  ```sh
  open -na Emacs --args --init-directory="$PWD"
  ```

- If the current checkout is the live `~/.emacs.d`, first create a uniquely
  named detached worktree at the commit to test, then use that worktree as the
  init directory. Do not use a shared fixed playground path when concurrent
  agents may be working.
- Treat `~/.spacemacs` and the `GNU_files` repository as read-only unless the
  task explicitly includes changing them. If they must change, test with a
  separate GNU-files worktree rather than the live checkout.
- Identify the playground process by its `--init-directory` argument. Stop
  only that process, and remove disposable worktrees after testing.

Runtime state such as `elpa/`, `.cache/`, and `eln-cache/` is intentionally
created beneath the playground's init directory, keeping it separate from the
user's active Emacs state.
