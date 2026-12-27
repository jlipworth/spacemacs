# CLAUDE.md

Quick guidance for AI/code assistants working in this Spacemacs fork.

## Scope

This repo is primarily Emacs Lisp and organized around Spacemacs layers.

## Important paths

- `core/` – core startup/config infrastructure
- `layers/` – feature/language layers
- `doc/` – user/dev docs
- `tests/` – ERT unit and functional tests
- `.fork-ci/` – CI checks, the same locally: `.fork-ci/run --help`; `.woodpecker/` runs them

## Layer conventions

- Typical files: `packages.el`, `config.el`, `funcs.el`
- Naming:
  - `spacemacs/xxx` public
  - `spacemacs//xxx` private
  - `spacemacs|xxx` macro

## Making changes (fork discipline)

This is a fork that tracks upstream. Prefer the smallest change that matches how
upstream already solves the problem; avoid gratuitous divergence. Before changing
a layer's behavior, check how **sibling layers** handle the same situation and
follow that idiom rather than inventing a new approach — a one-off pattern is
harder to maintain and to upstream. When unsure whether a change is justified, it
usually isn't. Keep each fix to one atomic commit with an `Upstream: …#NNNNN` ref.

## Performance & optimization workflow

When auditing or optimizing a layer or subsystem:

1. **Spacemacs first, dependencies second** — exhaust Spacemacs-side fixes (Track A: deferral, hook hygiene, redundant backends/subprocesses, dead code) before moving up to external ELPA packages (Track B: upstream PRs + temporary `.forks/forks.json` pins only for significant savings).
2. **Isolated before/after benchmarks required** — record reproducible baseline and post-fix timings (median/p95 across multi-trial hot-path and fresh-process cold-load runs in an isolated runtime per `AGENTS.md`).
3. **Atomic, upstream-shaped commits** — one topic per commit with focused isolated ERT tests, structured so each commit can be cherry-picked cleanly onto `syl20bnr/develop` (see `submitting-an-upstream-pr` skill; strip AI attribution upstream).
4. **Tracking issues required** — open a tracking issue on `jlipworth/spacemacs` with baseline benchmarks, Track A/Track B checklists, and upstreaming notes, and reference it (`Refs #NN`) in each commit.

Worked example — lsp keybindings: the lsp layer reserves these major-mode
(`SPC m`) prefixes (see `layers/+tools/lsp/README.org`): `a` actions, `=` format,
`g`/`G` goto/peek, `F` folder, `h` help, `b` backend, `r` refactor, `T` toggle,
`x` text. When a language layer's `<lang>-backend` is `'lsp`, cede those keys to
lsp and relocate the layer's own commands to *free* keys (e.g. haskell moves
`F`→`S`, `hh`→`hg`, `gi`→`gl`). Only exact collisions are shadowed: a key lsp
itself binds (`aa`, `hh`, `gi`), or a bare prefix key bound to a command (`F`).
Prefix keymaps merge across the major- and minor-mode leader maps, so a free key
*under* a reserved prefix (e.g. latex's `au` under lsp's `a`) stays reachable —
verify with `key-binding` while lsp-mode is on before calling a key unreachable.

## Useful docs

- `doc/CODEBASE_MAP.org`
- `doc/FORK_WORKFLOW.org`
- `layers/+lang/ocaml/ROADMAP.md`

## Quick Commands

```sh
sh .claude/skills/syncing-with-upstream/scripts/isolated-core-tests.sh
.fork-ci/run tests helm     # test suites whose name contains a word, isolated
.fork-ci/run layers python  # install, start and check a layer, isolated
```
