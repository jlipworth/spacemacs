# LaTeX layer checks and benchmarks

From the repository root, use Python 3 and a batch Emacs with the corresponding
installed ELPA packages. Tested with Emacs 30.2 and AUCTeX 14.1.2. The runner
copies the libraries named in `PACKAGES` in
[run.py](run.py). No installation or network access is needed. Set `EMACS` to a
specific Emacs executable and pass `--elpa elpa/30.2/develop` if auto-detection
is ambiguous. Older revisions that use the external latexmk adapter need its
ELPA package when `latexmk` is on PATH. All runs use independent copies of
the package libraries, a temporary home and private Emacs and TeX caches.
Do not load the files in `support/` into a running editor.

## Correctness

Run the following commands from the Spacemacs root.

```sh
python3 tests/layers/+lang/latex/run.py --unit-only
python3 tests/layers/+lang/latex/run.py --pdf
python3 tests/layers/+lang/latex/run.py --texlab
```

The first command byte-compiles the local modules with warnings treated as
errors and runs ERT. It needs AUCTeX, math-symbol-lists, Evil, evil-tex,
evil-surround, goto-chg and compat. The second command also checks PDF
restoration and runs the Company and LSP keymaps with the BibTeX layer
absent, initialized first and initialized last. Each case starts a fresh
Emacs. Omit `--pdf` if pdf-tools, pdf-view-restore or tablist is unavailable.

Pass `--cdlatex /path/to/cdlatex.el` to exercise optional math input and
`--magic /path/to/magic-latex-buffer.el` for the LSP, folding and Magic
profile. Tests for optional tools skip when their prerequisites are
missing. A complete run uses Git, a POSIX shell, latexmk, pdfLaTeX, BibTeX,
TeXcount, latexdiff, CDLaTeX and Emacs 29 or newer for image handlers.
The keymap tests use the actual minor-mode maps and intercept server
startup. They do not drive an editor session or access the clipboard.

Add `--texlab` to run the real server against a generated two-file paper.
This opt-in check needs Flycheck, TexLab (tested with 5.26.0), latexmk,
pdfLaTeX, BibTeX and a POSIX shell. It exercises the dependency graph,
build, cancel request on an idle server, forward search, cached reference
diagnostics and an environment rename. A temporary script captures the
viewer arguments without opening a PDF. The test intercepts the xref
display and the prompt for a new environment name. Run it together with
`--pdf`, `--magic` and `--cdlatex` for all integration checks.

## Measuring changes

```sh
python3 tests/layers/+lang/latex/run.py --trials 21 7b979fae2 WORKTREE
```

For the extra LSP profile with folding and Magic LaTeX, supply the pinned
library from a local checkout. This also saves the raw measurements.

```sh
out=$(mktemp -d)
git -C "$HOME/Projects/magic-latex-buffer" show \
  5f8474d9a8277f3bad14d709abb5df84819ac751:magic-latex-buffer.el \
  > "$out/magic-latex-buffer.el" &&
python3 tests/layers/+lang/latex/run.py --trials 21 \
  --magic "$out/magic-latex-buffer.el" --json "$out/results.json" \
  7b979fae2 WORKTREE
```

Use `--trials 1` for a smoke test. Use an idle machine for comparisons.
Git revisions and `WORKTREE` (including untracked Lisp files) are snapshotted
once. Revision order reverses each round. Each profile and revision gets a
fresh `emacs -Q --batch` process with a disposable home, init directory,
package paths, caches and generated file. Both revisions share the same
private copies of installed package libraries. OS file caches may be warm.
JIT and native trampoline compilation are disabled so each empty cache avoids
recompiling advice wrappers. The GC threshold is 128 MiB.

## What the numbers mean

Each row reports median and nearest-rank p95 in microseconds. Cold metrics
have one observation per process. Hot metrics pool the per-operation times of
warmed batches across processes. The runner verifies the editing hooks, line
wrapping and label results, and checks that the set of loaded features is stable.

- `setup` loads the layer sources and initializes the selected packages after
  loading common Spacemacs helpers, Evil, Company and package autoloads.
- `open` visits a 1,000-section file with 1,000 labels and equations using
  AUCTeX. `cold` adds setup and open in each trial. Feature counts cover both.
- `space` inserts and removes a space on a short line (20 edits per batch).
  `wrap` adds prose, applies auto-fill and restores the line near EOF.
  `nofill` checks an overfull equation (10 calls per batch).
- `prefix`, `first-labels` and `labels` exercise the Company RefTeX backend.
  They time a prefix check (100 per batch), the first request for 100 matching
  labels, then individual cached requests.
- `prose-prefix` and `command-prefix` exercise the five grouped Company
  backends near the end of the same document, after ordinary text and a
  partial macro respectively. Only the non-LSP profile uses this group.
- `cite-prefix`, `first-cites` and `cites` exercise the citation prefix,
  first query and cached queries for ten keys in a 5,000-entry bibliography.
- `hints` times the optional project header parser after the other measurements
  (20 calls per batch). It appears only on revisions providing the parser.

These are incremental layer costs. The harness supplies the package and layer
registry and local-variable dispatch. The LSP profiles include loading the
client with an invisible buffer. They exclude server startup, GUI redisplay,
fontification on screen, whole-editor startup and TeX compilation.
