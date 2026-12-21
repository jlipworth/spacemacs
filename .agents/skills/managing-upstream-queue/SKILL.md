---
name: managing-upstream-queue
description: Use when tracking, queueing, prioritizing, reconciling, or deciding which held-back upstream PR to submit or resubmit next — for syl20bnr/spacemacs or any forked Emacs package — especially when holding PRs back due to per-maintainer WIP caps, checking if a merged PR freed a slot, or recording newly finished local work for later upstreaming.
---

# Managing the Upstream PR Queue

## Overview

This fork carries many local fixes and improvements across `working` (ahead of
`syl20bnr/develop`) and external Emacs package forks (`~/Projects/*`, tracked
in `.forks/forks.json`). To avoid swarming maintainers, each upstream repo has a
WIP cap in `.upstream/config.json` (e.g., max 2 open PRs on `syl20bnr/spacemacs`,
max 1 on `jrblevin/markdown-mode`).

Held-back and in-flight PRs live in **git-tracked JSON files on `working`**
under `.upstream/queue/<id>.json` (one file per logical PR to avoid merge
conflicts across parallel threads). Commits are matched by **exact subject**
(with SHAs kept only as refreshable hints), so entries survive rebases of
`working` and fork `spacemacs-pin` branches.

**Why `.upstream/queue/` is safe on `working`:** upstream PRs branch fresh from
`syl20bnr/develop` (never `working`), so `.upstream/` never leaks into PR diffs,
and storing repo + issue number as JSON fields avoids commit-message autolinks
that would spam upstream issue timelines on rebase.

## Layout & Schema

| Path | Purpose |
|---|---|
| `.upstream/config.json` | GitHub author, `defaultCap`, per-repo `caps`, `countDraftsTowardCap` |
| `.upstream/queue/<id>.json` | One queued, held, draft, open, or completed upstream PR or issue |
| `.upstream/queue.py` | CLI for capacity checks, GitHub PR/issue sync, rebase reconciliation, and CRUD |
| `.upstream/test-queue.py` | Isolated offline unit tests (`python3 .upstream/test-queue.py`) |

Allowed `kind` values:
- `pr` (default) — upstream Pull Request (`pr` number tracked via `gh search prs` / `gh pr view`)
- `issue` — upstream GitHub Issue submission for FSF / GNU ELPA packages where issues are filed instead of PRs, e.g. `casouri/valign` or `emacs-ess/ESS` (`issue` number tracked via `gh search issues` / `gh issue view`)

Allowed `status` values:
- `queued` — verified and ready to submit as soon as a WIP slot opens and `dependsOn` items are `merged`
- `needs-work` — held locally because known review findings or fixes remain before submitting
- `draft` / `open` — PR or issue is currently live upstream (`pr` or `issue` number required)
- `merged` — landed upstream (or issue closed as `COMPLETED`; automatically unblocks dependents)
- `closed` — closed without merge (eligible to re-queue/resubmit after reviewing maintainer feedback)
- `dropped` — superseded upstream or intentionally abandoned
- `fork-only` — intentionally kept only in the fork (e.g. unmaintained upstream; suppresses untracked warnings in `reconcile`)

Priority tiers: `P1` (verified fix for an open upstream issue) > `P2` (high-ROI perf/bugfix) > `P3` (feature series / lower-ROI / needs-work).

## Workflows

### 1. Check open slots & pick the next PR to submit

```sh
python3 .upstream/queue.py status
python3 .upstream/queue.py next
```

- `status` queries live open PRs (`gh search prs`) and live open upstream issues (`gh search issues`), flags any `open`/`draft` queue items that have since merged or closed, flags any unlisted live PRs/issues in tracked repos, and lists every repo's `open/cap`, available slots, ready candidates, closed-without-merge items, and blocked items.
- If `status` reports merged/closed PRs or issues, apply those transitions first:
  ```sh
  python3 .upstream/queue.py sync --apply
  ```
- Use `--offline` when testing without network access, or `--repo syl20bnr/spacemacs` to filter to one upstream repo.

### 2. Submit or resubmit a queued PR

1. Pick an unblocked candidate from `python3 .upstream/queue.py next`.
2. For **`syl20bnr/spacemacs`**, follow the `submitting-an-upstream-pr` skill (branch fresh from `syl20bnr/develop` in a separate worktree, cherry-pick/squash to 1 topic per commit, add `CHANGELOG.develop`, strip AI attribution, verify, open PR).
   - If a queue item bundles a multi-PR layer workstream or ordered series (e.g. `spacemacs-python-repl-series` or `spacemacs-markdown-perf-and-fixes`), split out the specific single-topic slice into its own queue item when submitting and keep the remaining commits queued.
3. For **external forks** (`jrblevin/markdown-mode`, etc.), create a clean feature branch from `upstream/<default>` in `localPath`, cherry-pick the listed subjects, add any upstream changelog entry, run tests + byte-compile, push to `origin`, and open the PR. Also record the PR ref in `.forks/forks.json` (`upstreamRefs`) if the fork is pinned.
4. Record the opened PR immediately:
   ```sh
   python3 .upstream/queue.py set <id> --status open --pr <NUMBER>
   # or --status draft --pr <NUMBER>
   ```
5. To **resubmit a closed PR** (e.g. after addressing maintainer feedback or waiting for a prerequisite), update its notes, set `--status queued --pr 0`, and submit when a slot opens.

### 3. Record newly finished work that you are holding back

Whenever a task lands commits on `working` or a fork that should be upstreamed later (but is held back due to WIP caps or dependencies), add a queue file instead of leaving it only in conversation history or `.git/info/`:

```sh
python3 .upstream/queue.py add <slug-id> \
  --target-repo syl20bnr/spacemacs \
  --target-base develop \
  --title "[layer] Imperative summary" \
  --priority P2 \
  --sha <sha1> --sha <sha2> \
  --tracking jlipworth/spacemacs#<N> \
  --notes "Benchmarks, test command, or maintainer caveats."
```

For external forks, also pass `--source-repo jlipworth/<pkg> --source-branch <branch> --local-path ~/Projects/<pkg> --subject "<exact subject>" --sha <sha>`.

### 4. Reconcile after rebasing `working` or syncing forks

Run after every `syncing-with-upstream` rebase (or periodically):

```sh
python3 .upstream/queue.py sync-prs --apply
python3 .upstream/queue.py reconcile --apply
python3 .upstream/queue.py validate
```

- Refreshes rebased SHAs by matching exact commit subjects.
- Flags queue items whose commits disappeared from `develop..working` (likely merged/superseded upstream — mark `merged` or `dropped`).
- Surfaces untracked non-housekeeping commits on `develop..working` (`--verbose` lists every commit) so nothing slips through the cracks.

## Common mistakes

- **Ignoring WIP caps** — always check `queue.py status` (live GitHub) before opening a new PR; live PRs opened outside the queue still count against the repo cap.
- **Putting upstream `#NNNN` autolinks in `working` commit messages** — keep upstream issue numbers in `.upstream/queue/<id>.json`'s `upstreamIssues` array (integers only) and mention `Fixes #NNNN` only in the final upstream PR body.
- **Forgetting to update queue state after opening or merging a PR** — stale `open` entries hide freed slots; run `sync-prs --apply` after merges and `set <id> --status open --pr N` right after `gh pr create`.
- **Posting walls of generated text upstream** — keep upstream PR and issue descriptions short, focused on one clear change, and concisely written (e.g. `unhammer/org-rich-yank#26` was closed specifically for an overly long generated description).
- **Editing JSON by hand without validating** — run `python3 .upstream/queue.py validate` to catch typos, missing `pr`/`issue` numbers, broken `dependsOn` IDs, or dependency cycles.
