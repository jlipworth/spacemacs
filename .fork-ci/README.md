# CI of this fork

`.woodpecker/ci.yml` only chooses images and splits the work into parallel steps;
everything is done by `.fork-ci/run`, which works the same on a laptop:

```sh
.fork-ci/run static                # repository checks, seconds
.fork-ci/run tests [helm ...]      # ERT suites whose name contains a word
.fork-ci/run layers [python ...]   # install, start and check layers
.fork-ci/run session [default ...] # press keys in a real terminal Emacs
.fork-ci/run selftest              # break a copy; every check must notice
.fork-ci/run all                   # the five above
```

Woodpecker runs more than `all`: each group of layers installed on its own, three
versions of Emacs, `tests ocaml latex --tools`, `session default full --gui` and
`session lsp`. `image-setup` lists the programs these need.

It copies the checkout into a disposable HOME and refuses to start when the
package directory is anywhere else, so it cannot touch the live `~/.emacs.d`.
Graphical sessions use an X server of their own.
`--keep` keeps that directory, and `--reuse DIR` skips the installation next time.
`tests --each` runs every test in an Emacs of its own, which finds tests that only
pass after another one. It takes about ten minutes for all of them, so Woodpecker
does not do it: run it for the suites you change. The unit tests of LaTeX, which
have a runner of their own, and tests defined by macros still run together.
`.fork-ci/run mirror DIR` downloads all packages of all layers; with
`CI_MIRROR=DIR` every command installs from there instead of from the network.

## What is checked

| Command | Finds |
|---|---|
| `static` | invalid JSON, scripts and fork pins; broken links; undocumented layers; init functions that never run; layer files that do not load; the tests of `.forks` and `.upstream` |
| `tests` | failing tests, and tests that exist but did not run; skipped ones are listed as notes |
| `layers` | for all layers together and for each alone: packages that do not install or load, errors at startup and on `SPC f e R`, major modes that do not start, keys bound twice or to missing commands, compiler warnings that are always mistakes. Layers which change with `lsp`, `dap`, `auto-completion` or `syntax-checking`, or have options in `profiles/together.eld`, are checked again with all of these |
| `session` | keys that do nothing or raise an error in a real session, for each completion framework and editing style, in a terminal and in a graphical frame |
| `session full` | with the layers and options in daily use together: heavy packages loaded at startup, and files whose mode, language server, Flycheck checker or format on save is not the expected one |

`session full` needs no language servers or formatters: `stub.py` stands in for them.
It notes how long the startup took, but never fails because of it. Change
`profiles/full.eld` when the options in use change.

## Adding tests

Put `*-utest.el` or `*-ftest.el` under `tests/`; nothing else is needed.
- By default a file runs in an Emacs of its own with all packages on `load-path`.
- With the line `;; CI: full configuration` near its top it runs inside a started
  Spacemacs with the layer of its folder.
- With a Makefile including `spacemacs.mk`, the folder's own `init.el` is used.
- Optional packages it needs belong in `profiles/tests.eld`.
- Sessions are lists of keys and expectations in `session.py`.

New layers need nothing: they are found and put into one of the parallel groups.
Add options which are off by default to `profiles/together.eld`.

## Failures that are not the fault of a change

Packages come from MELPA as it is today, so a new version there can break a
check. Run the same command on `working`: if it fails there too, the package is
the cause. Downloads are retried for about two minutes.

## Known findings

`known.txt` lists accepted findings, each with a reason. They are printed as notes.
A crash or timeout cannot be accepted. Name the exact command or package.
Delete the line when the problem is fixed.
