# Python and IPython REPL proposal

This is a local review note for the fork. The [layer guide](README.org) covers everyday use.
The seven implementation commits start at `6451b5092`, after the Python startup changes.
The upstream checks below use the local `syl20bnr/develop` snapshot at `c2b804e0b` on
December 20, 2026.

## Suggested first fix

**Send the current line with SPC m s s in a new Python buffer**

Open a fresh Python buffer, start a REPL, return to the source and press
`SPC m s s` on `print(6 * 7)` before setting a mark. The interactive spec
requests region bounds before the function can choose the current line.
Emacs reports that the mark is unset. With a region selected, sending a
suite should still supply the blank line that ends it.

The [small port below](#standalone-patch) fixes this in the upstream implementation.
The new regression test reproduced the failure on the unmodified snapshot.
All four functional tests passed with the patch on Emacs 29.4, 30.2 and
31.1. A live CPython session also printed the expected results for an
unmarked line and a selected suite.

## Feature request draft

**Offer an explicit project IPython shell alongside the existing Python REPL**

I use a project's Python environment for most work and occasionally want IPython
for interactive exploration. I'd like to keep my normal interpreter selection
and return to a running IPython session without changing interpreter settings.

Could the Python layer add `SPC m s I` to start or select project IPython?
It would use an already installed interpreter in the selected environment and
explain when IPython is missing. It would leave package installation and
environment synchronization to the user. Sends and restarts from that file
would follow the selection. `SPC m s i` would return to the usual REPL,
leaving both sessions available.

I can provide tests covering two projects, a virtualenv without IPython,
a custom Python command and an immediate first evaluation. Support for cell
magics and the macOS terminal behavior can be reviewed separately.

## Local commits and review order

The fork already has deferred shell setup, consolidated send wrappers and
a Python unit-test harness. Upstream has different helpers and only the
functional test file. Port one behavior at a time against a fresh upstream
base. Keep this planning note on the fork. The tests belonging to each
change live in the same commit as the code.

| Local commit | Topic | Upstream scope |
| --- | --- | --- |
| `a95a15394` | Interpreter discovery | Preserve virtualenv precedence and user overrides. The advice placement depends on the fork's lazy initialization. |
| `fe9579e11` | Current line or region | Start with the standalone patch below. It works independently of the other six changes. |
| `0d2d849f3` | First prompt | Check that immediate sends wait for the selected process once. Include both automatic and dedicated shells. |
| `56a2d7d85` | Terminal echo | Keep macOS terminal and pipe handling separate from project selection. Test completion on Emacs 29 through 31. |
| `6073e4fd1` | Explicit project IPython | Propose the new command first. Include uv workspace membership, nested environments and returning to the usual REPL. |
| `7382e6389` | Multiline input | Verify Unicode, blank lines and cell magics using the live test after project selection and first-prompt handling. |
| `1bdfbe854` | Marked cells | Review the default evaluator and evaluate-and-step binding after multiline input. Preserve custom and Jupyter evaluators. |

The existing fork issues cover IPython completion, Python test coverage
and startup performance. Each commit refers to the relevant tracker without
closing it. The separate project-shell command is a feature proposal. The
historical upstream reports are closed and kept in the local issue map for
context. Verify the current issue state before sending a change upstream.

## What was verified locally

All seven intermediate trees passed their applicable suites in isolated
Emacs 30.2 with the Pyright/Ruff configuration. The final Python sources,
README and tests match the tested prototype byte for byte. This includes
the interpreter test that now checks the actual command after discovery.

- All 30 Python tests passed on macOS with Emacs 29.4, 30.2 and 31.1. Emacs
  30.2 passed both the Pyright/Ruff profile and the layer's default test
  profile with the Ruff test dependency available. Set
  `SPACEMACS_TEST_IPYTHON_VENV` to a disposable environment with IPython to
  include the live test. Otherwise that test skips.
- In isolated macOS Emacs 30.2 sessions, IPython 8 and 9 handled an immediate
  send, Unicode cell magics and completion. The interactive checks also
  covered interruption, history, restarting, two uv workspace members,
  a nested independent environment and fallback to the ordinary shell.
- Automatic activation was checked both on and off. Only an ambiguous nested
  project under a lockfile triggers the offline `uv workspace dir` query.
  Older uv versions keep the package root. Select the environment explicitly
  when automatic activation is disabled there. The explicit IPython command
  is local only. For remote shells use `run-python`.

### File visit cost

The benchmark alternated 14 fresh Emacs 30.2 processes per revision on macOS,
using the same copied packages, Pyright/Ruff configuration and uv project.
Each process timed its first Python `find-file-noselect` after startup and
100 subsequent visits in the same environment. The comparison uses the
fork base and the final executable changes on this branch.

| Revision | First visit median / p95 | Subsequent visit median / p95 |
| --- | --- | --- |
| `6451b5092` | 242.98 / 268.02 ms | 1.336 / 1.467 ms |
| `1bdfbe854` | 243.70 / 260.51 ms | 1.329 / 1.462 ms |

Both revisions made zero calls to the monitored shell setup and discovery
functions during the 1,400 subsequent visits. The medians were close enough
that these measurements support keeping the current deferral strategy.

## Standalone patch

This is the two-file port for `c2b804e0b`. The feature branch already has the
fix. Exclude this proposal file from any upstream changes. The patch can be
checked with `git apply --check` using this Markdown file as input on the
corresponding upstream snapshot.

```diff
--- a/layers/+lang/python/funcs.el
+++ b/layers/+lang/python/funcs.el
@@ -661,18 +661,17 @@
   (python-shell-switch-to-shell)
   (evil-insert-state))

-(defun spacemacs/python-shell-send-with-output(start end)
-  "Send region content to shell and show output in comint buffer.
-If region is not active then send line."
-  (interactive "r")
+(defun spacemacs/python-shell-send-with-output (start end)
+  "Send START to END directly to the REPL and show its output.
+Interactively, send the active region or the current line."
+  (interactive (if (use-region-p)
+                   (list (region-beginning) (region-end))
+                 (list (line-beginning-position) (line-end-position))))
   (let ((python-mode-hook nil)
-        (process-buffer (python-shell-get-process))
-        (line-start (point-at-bol))
-        (line-end (point-at-eol)))
-    (if (region-active-p)
-        (comint-send-region process-buffer start end)
-      (comint-send-region process-buffer line-start line-end))
-    (comint-simple-send process-buffer "\r")))
+        (input (string-trim-right (buffer-substring-no-properties start end) "\n+")))
+    ;; Comint adds one newline. Multi-line suites need a final blank line.
+    (comint-simple-send (python-shell-get-process-or-error t)
+                        (if (string-search "\n" input) (concat input "\n") input))))

 (defun spacemacs/python-start-or-switch-repl ()
   "Start and/or switch to the REPL."
--- a/tests/layers/+lang/python/layers-ftest.el
+++ b/tests/layers/+lang/python/layers-ftest.el
@@ -21,6 +21,24 @@
 ;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

 (require 'ert-x)
+
+(ert-deftest python-shell-send-with-output-uses-the-line-or-region ()
+  (require 'python)
+  (with-temp-buffer
+    (insert "%pwd\nif True:\n    print(42)")
+    (goto-char (point-min))
+    (let ((transient-mark-mode t) sent)
+      (cl-letf (((symbol-function 'python-shell-get-process) (lambda () 'shell))
+                ((symbol-function 'comint-send-string)
+                 (lambda (proc text) (should (eq proc 'shell)) (push text sent))))
+        (should-not (mark t))
+        (call-interactively #'spacemacs/python-shell-send-with-output)
+        (should (equal (pop sent) "%pwd\n"))
+        (forward-line 1)
+        (push-mark (point-max) nil t)
+        (call-interactively #'spacemacs/python-shell-send-with-output)
+        (should (equal (pop sent) "if True:\n    print(42)\n\n"))
+        (should-not sent)))))

 (defmacro pytest-in-temp-directory (pyname dir pypath &rest body)
   "Bind DIR to the name of a new temporary directory and bind PYPATH to
```
