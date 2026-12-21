# OCaml layer review and upstreaming plan

The [layer guide](README.org) covers installation and all the bindings.
This note and the [playground launcher](../../../tests/layers/+lang/ocaml/playground.sh)
belong to the fork. The local series starts after `97a9f8b69` on `working`.
The original 76 commits remain on `t3/ocaml-utop-dune-workflow` at
`c6eb20f3c`. The implementation, guide, tests, launcher and CI match that
prototype. The commit IDs in the performance tables refer to its history.

[The fork audit](https://github.com/jlipworth/spacemacs/issues/8) tracks
the work. Leave it open for the remaining choices about debugging and
tree-sitter. The layer uses Tuareg with optional grammar support and
supports bytecode debugging. Merlin is still the default. The Company
and Projectile hooks use the existing layers when enabled. Only a selected
LSP client brings in its client layer. External tools for optional commands
are listed in the guide.

## Try the layer

From the root of the separate OCaml worktree, with Emacs, Dune, UTop
and Merlin installed, run the following command.

```sh
sh tests/layers/+lang/ocaml/playground.sh
```

This starts a separate editor with copies of the installed packages, a
temporary home and a small Dune project. Set `OCAML_ELPA` if the installed
packages live outside `~/.emacs.d/elpa/VERSION/develop`. On macOS, set
`OCAML_EMACS_APP` if you use an app outside `/Applications/Emacs.app`.
**Quitting that editor deletes the sample project and its edits.**

1. Press `SPC m s p` on `double`. The cursor should move to `answer`.
   Press `SPC m s P` and look for `val answer : int = 42` in UTop.
   Press `Esc` and `SPC m '` to return.
2. Press `SPC m h i` to preview inferred declarations and `q` to close
   the preview. Use `SPC m g a` twice to visit the interface and return.
3. Run `SPC m c b` and `SPC m t a`. Change `21` to `20`, save and press
   `SPC m t l`. The assertion should fail. Undo the edit, save and repeat.
4. Use `SPC m s d` to replace the plain REPL with Dune UTop. Evaluate
   `Demo.answer;;` to check that the built library is available.

The playground enables `ocaml-utop-per-project` and suppresses the command
prompt. Normal defaults are Merlin, Tuareg, a shared UTop session with a
project and switch check, and the inherited toolchain. Per-project sessions,
switch selection, tree-sitter, formatting on save and either LSP client are
opt-in.

## How the keys compare

All keys below follow `SPC m`. The comparisons use the sibling layers in
this checkout.

| Reference | Shared convention | OCaml behavior |
| --- | --- | --- |
| [F#](../fsharp/README.org) | `s p`, `s r`, `s b` and their uppercase variants | Send a phrase, region or buffer. Uppercase selects the REPL. |
| [Python](../python/README.org) | `s n`, `s N`, `t a`, `t l` | Restart with or without focus, run all tests or repeat a test in the current workspace and switch. |
| [Haskell](../haskell/README.org) | `c b`, `d d` | Build with Dune or start a bytecode debugger. `d D` builds a Dune target first. |
| [Rust](../rust/README.org) and [Go](../go/README.org) | Run an executable or focus a test | `c x` takes arguments, `c X` discovers binaries. `t t` targets a test file, `t s` a test executable and `t T` individual Alcotest cases. |
| [C/C++](../c-c++/README.org) | `g a`, `g A` | Open the matching `.ml` or `.mli` in the current or another window. |

## Suggested first request

**Run Dune builds and tests from OCaml source buffers**

When editing a file under `lib/` or `test/`, I often switch to the terminal
for a build or test and then have to find the failing line in Emacs.
Would you be open to three commands in Tuareg and Dune buffers?

- `SPC m c b` would build from the Dune workspace root.
- `SPC m t a` would run all workspace tests.
- `SPC m t d` would run tests recursively under the current directory.

These commands would respect `dune-command`, display compilation output
and make errors navigable. The existing compile and promotion keys would
stay available. I have a test that visits a compiler error in a temporary
project and another that catches a passing test executable masking a
failing directory with the same name.

### Standalone patch

The local handoff is in `info/ocaml-series-40da1a6ae/` under the common
Git directory (`git rev-parse --git-common-dir`). Its
`standalone/dune-build-and-test.patch` is the first commit below with
a changelog entry and an upstream commit message. It includes two offline
tests and four Dune project tests. It uses the recursive alias explicitly
so a passing test binary cannot mask a failing directory of the same name.
Keep switch selection, execution, watch mode and target pickers separate.

## Suggested second request

**Send the first OCaml phrase directly to UTop and return to the source**

Could the first phrase, region or buffer send start UTop automatically?
Lowercase sends should keep the source selected, uppercase sends should
focus the prompt, and `SPC m '` should return to the last source buffer.
Pending input and sessions from a different project or switch should be
protected. This can be reviewed with plain UTop and no Dune dependency.

Follow this with an explicit `SPC m s d` to load Dune libraries and `s t`
to choose a directory. A failed build should expose the diagnostic and a
restart should discard the failed send. Offer concurrent sessions separately.

The same handoff contains `standalone/utop-first-send.patch`. This
alternative to applying the whole series ports the shared session and
switch checks to the original layer. It needs neither the Dune patch nor
a configured LSP client. Its seven unit tests and three live tests cover
the initial send, focus, restarts, input protection and tool selection.
Both standalone patches target `syl20bnr/develop` at `c2b804e0b`. They
are independent starting points. They share test infrastructure and
should be reconciled if both are accepted.

## Commit order

The [contribution guide](https://github.com/syl20bnr/spacemacs/blob/develop/CONTRIBUTING.org)
and [layer documentation](https://github.com/syl20bnr/spacemacs/blob/develop/doc/LAYERS.org)
apply to changes to this existing layer. Send one topic per request.
These commits form an ordered series. Later patches can rely on earlier
helpers, bindings and test fixtures. Recheck the current upstream branch,
open issues, changelog and dependencies before proposing each change.
Leave the final fork commit containing this note and the playground out.

| Order | Fork commit | Scope |
| --- | --- | --- |
| 01 | `eeda95691` | Build and test Dune workspaces from source and Dune buffers |
| 02 | `9fbc9ec42` | Limit formatting on save to OCaml source buffers |
| 03 | `3f15bff6a` | Recognize Dune projects outside version control |
| 04 | `c7a8a0cc3` | Keep navigation, completion and diagnostics local to Merlin |
| 05 | `08619d8ff` | Preview the inferred interface of the current implementation |
| 06 | `3511d0f33` | Select and extract OCaml expressions with Merlin |
| 07 | `e161a47bc` | Toggle buffer-local type hints with Merlin |
| 08 | `0666d76e5` | Offer ocamllsp through lsp-mode or Eglot |
| 09 | `c59a94b6c` | Defer the initial opam library lookup until first use |
| 10 | `ee7a9ccab` | Select opam switches per buffer on request |
| 11 | `481cf0c9e` | Start UTop on first send and return to the source |
| 12 | `655710ac5` | Reuse implicit opam switch lookups between sends |
| 13 | `0ae890afc` | Allow independent UTop sessions per project and switch |
| 14 | `1183ffc67` | Load Dune libraries into UTop on demand |
| 15 | `a7175d7d3` | Complete identifiers at the active UTop prompt |
| 16 | `7c6c2104f` | Navigate and send whole phrases with optional tree-sitter |
| 17 | `51de71097` | Visit opam manifests and preview project dependencies |
| 18 | `e0a230fa6` | Discover Dune executables and repeat runs per switch |
| 19 | `78bd512e6` | Select, repeat and watch Dune tests |
| 20 | `a8460cb47` | List and run individual Alcotest cases |
| 21 | `42a818fd2` | Review Dune corrections before promoting a file |
| 22 | `eb07ea570` | Initialize Dune projects in fresh directories |
| 23 | `8a559ecb9` | Open project documentation after a successful Dune build |
| 24 | `7c523a886` | Control the Tuareg bytecode debugger from source buffers |
| 25 | `8f4a163f0` | Build and debug Dune bytecode targets |
| 26 | `a0d648722` | Run project benchmarks through the Dune bench alias |
| 27 | `152aec377` | Generate private Bisect test coverage reports |
| 28 | `40da1a6ae` | Run the offline OCaml tests in the Emacs matrix |

The local `patches/` directory contains the ordered upstream versions.
They omit the fork issue trailers, include changelog entries for changes
to the layer and keep the CI job separate. Use `git am --keep-non-patch`
when importing a mail patch to retain the `[ocaml]` subject prefix.
The earlier `info/ocaml-review-651b88d45/` directory holds the prototype
reviews, keyboard scenarios, measurements and a smaller Dune experiment.

## Reproduce the checks

Run from the checkout root. The first command is offline and needs only
Emacs. The other profiles copy installed packages into fresh homes and
reject symlinked package trees. Adjust the version and branch as needed.

```sh
make -C tests/layers/+lang/ocaml unit_tests
export OCAML_ELPA="$HOME/.emacs.d/elpa/30.2/develop"
make -C tests/layers/+lang/ocaml func_tests
make -C tests/layers/+lang/ocaml merlin_tests
make -C tests/layers/+lang/ocaml client_tests
```

- `func_tests` needs Dune and UTop. Additional cases use optional tools.
  Set `OCAML_GRAMMAR_DIR` to a directory containing both compiled OCaml
  grammars to exercise the parser path.
- `merlin_tests` adds Merlin, auto-completion and syntax-checking.
  `client_tests` starts real `ocamllsp` sessions in separate lsp-mode and
  Eglot profiles. Use `lsp_tests` or `eglot_tests` to run one.
- The workflow change adds only the offline unit tests to CI. Local
  verification was on macOS. Hosted Linux and Windows jobs have not run.
  The launcher passed ShellCheck and the workflow passed actionlint's
  syntax checks. The optional ShellCheck pass in actionlint still reports
  the existing unquoted mirror URL in the package download step.

### Results

The review used OCaml 5.5.0 and 5.3.0 with Dune 3.25.0 and UTop 2.18.0.
The first switch supplied Alcotest, OCamlFormat and recent Merlin features.
The second supplied Bisect. Across the two switches, each of Emacs 29.4,
30.2 and 31.1 passed 49 unit tests, 45 functional tests, two Merlin and
Projectile checks, and one integration test per LSP client. Earlier
Emacs 30.2 runs also covered OCaml 5.4.1, Dune 3.20.2 and 3.24.2, and
UTop 2.17.0.

The 28 portable commits applied in order to `syl20bnr/develop` at
`c2b804e0b`. Reimporting the exported patches in a disposable repository
reproduced every expected Git tree and commit message. The two standalone
candidates also applied individually to that base and passed on all
three Emacs versions. The earlier graphical and performance checks below
used the original prototype.

Graphical Emacs 30.2 checks used keyboard macros to run all 113 documented
shortcuts. That covered 95 bindings in Tuareg, 50 in Dune, 14 in the
debugger, 10 in UTop and five in opam files. The harness supplied prompt
answers and verified HTML files without opening a browser. The dependency
install command ran with dependencies already satisfied. Separate tests
connected to both LSP clients and checked their formatting keys.

With LSP enabled for other languages, Merlin remained active for OCaml.
The first Company menu included a snippet and an identifier
with the same prefix. Flycheck reported a type error and cleared it on
correction. The playground walkthrough failed on the intended assertion,
passed on rerun after undoing the edit, and returned `42` from the rebuilt
library. A separate check ran two compiler switches in the same directory.
The two rapid UTop launch scenarios passed 28 repetitions each on all
three Emacs versions after fixing the directory timestamp race.

### Costs of repeated commands

The review removed a synchronous `opam switch show` on every lookup of
an existing UTop session. With no explicit switch, successful lookups
are reused until the directory or opam configuration changes. Changing
the active switch outside Emacs or linking a local switch still blocked
sends to the old process. Repeated tests check tool availability afresh.

| Operation in ms | `3e0f43636` median / p95 | `651b88d45` median / p95 |
| --- | --- | --- |
| First OCaml file | 73.79 / 84.09 | 73.16 / 79.08 |
| UTop launch to prompt | 91.69 / 97.67 | 91.89 / 106.08 |
| Existing session lookup | 13.91 / 15.70 | 0.08 / 0.09 |
| Prepare last test | 41.67 / 46.65 | 14.68 / 15.72 |
| Parse 1,000 Dune diagnostic lines | 3.26 / 3.36 | 0.56 / 0.61 |

These are local measurements with an implicit switch. The revisions
alternated over ten fresh Emacs 30.2 processes each. Each process timed
one file visit, one real launch, 20 lookups, ten test preparations and
three diagnostic passes. The table uses per-process averages and nearest
rank p95. Test preparation excludes saving and starting the compilation.
Parsing excludes display. The gain is in repeated work. Cold launches
varied, and the explicit-switch lookup was already about 0.02 ms.

### Startup trade-off

The initial opam library lookup now runs once, at the first OCaml, Dune
or opam file. This moves work out of startup for users who never open
those files. The first OCaml file pays roughly 15 ms for the lookup.
Whole-editor timing varied too much to claim a general speedup.

| Measurement in ms | Before `f80833dc5` median / p95 | After `6a4f7a5bb` median / p95 |
| --- | --- | --- |
| Spacemacs initialization | 1870.52 / 2122.66 | 1864.95 / 1896.37 |
| `ocaml/init-tuareg` at startup | 16.54 / 19.40 | 0.43 / 0.47 |
| First `.ml` visit | 57.30 / 64.00 | 71.97 / 77.38 |
| Subsequent `.ml` visits | 1.21 / 1.38 | 1.20 / 1.35 |

The comparison alternated 11 fresh Emacs 30.2 processes per revision,
using isolated package copies, the same switch and a two-definition
`demo.ml`. Each process timed startup, one `find-file-noselect`, then
25 more visits with the buffer killed between visits. That gives 275
subsequent visits per revision. The p95 uses the nearest rank, so it is
the maximum for the 11 cold samples.

## Current boundaries

- Dune file and executable test selection needs Dune 3.22 or newer.
  Directory and workspace runs work with older Dune. Case filters target
  Alcotest. For custom Dune test actions use the executable picker.
- Debugging uses `ocamldebug` bytecode. Native debugging and DAP remain
  separate work. Tree-sitter assists phrase operations within Tuareg.
- With `ocamllsp` 1.27, the Eglot bundled with Emacs 29.4 and 30.2 can
  time out during shutdown. The test harness uses empty parameters during
  cleanup on these releases. The layer leaves Eglot unchanged. Emacs 31.1
  completed the normal shutdown.
