"""Break a copy of the repository on purpose; every check must notice.

This proves that a green result means something. All breaks of one command are
made together, so this costs one run of each command.
"""
import concurrent.futures as cf
import contextlib
import io
import json
import pathlib
import subprocess
import tempfile
import types

import ci
import static


def append(path, text):
    with open(path, "a") as stream:
        stream.write(text)


def replace(path, old, new):
    text = path.read_text()
    assert old in text, f"selftest: {old!r} is no longer in {path}"
    path.write_text(text.replace(old, new, 1))


def break_static(root):
    (root / "broken.json").write_text("{,}")
    (root / "broken.py").write_text("def f(:\n")
    (root / "broken.sh").write_text("#!/bin/sh\nif true; then\n")
    pin = root / "layers/+readers/pdf/packages.el"
    text = pin.read_text()
    start = text.index(':commit "') + 9
    pin.write_text(text[:start] + "abc" + text[start + 3:].replace('"', 'x"', 1))
    append(root / "layers/+lang/toml/README.org", "\n[[file:does-not-exist.org][link]]\n")
    toml = root / "layers/+lang/toml"
    replace(toml / "config.el" if (toml / "config.el").exists() else toml / "packages.el", "lexical-binding", "lexical-bonding")
    append(root / "layers/+lang/toml/packages.el", "\n(defun toml/init-unlisted-package ())\n")
    append(root / "layers/+lang/csv/funcs.el", "\n(error \"broken layer\")\n") if (
        root / "layers/+lang/csv/funcs.el").exists() else (root / "layers/+lang/csv/funcs.el").write_text(
        ";;; -*- lexical-binding: t; -*-\n(error \"broken layer\")\n")
    (root / "layers/+lang/csv/layers.el").write_text(
        ";;; -*- lexical-binding: t; -*-\n(configuration-layer/declare-layer-dependencies '(no-such-layer))\n")
    return ["broken.json", "broken.py", "broken.sh", "fork pins:", "broken link to does-not-exist.org",
            "no lexical-binding", "toml/init-unlisted-package never runs", "broken layer", "no-such-layer"]


def break_layer(root):
    layer = root / "layers/+lang/toml"
    append(layer / "funcs.el", ";;; funcs.el -*- lexical-binding: t; -*-\n"
           "(defun ci-self-arity () (car 1 2))\n"
           "(defun ci-self-hook () (error \"hook is broken\"))\n"
           "(eval-when-compile (when (bound-and-true-p byte-compile-current-file) (error \"compiling is broken\")))\n")
    append(layer / "packages.el", "\n(setq toml-packages (append toml-packages '((ci-self-gone :location local)\n"
           f"(ci-self-warns :location (recipe :fetcher file :path \"{layer}/ci-self-warns.el\")))))\n"
           "(defun toml/init-ci-self-gone ())\n(defun toml/init-ci-self-warns ())\n")
    (layer / "ci-self-warns.el").write_text(
        ";;; ci-self-warns.el --- Test -*- lexical-binding: t; -*-\n;; Version: 1.0\n"
        "(eval-when-compile (let ((inhibit-message t)) (display-warning 'ci \"compiling a package is broken\" :error)))\n"
        "(provide 'ci-self-warns)\n;;; ci-self-warns.el ends here\n")
    append(root / "layers/+spacemacs/spacemacs-defaults/packages.el", "\n(setq spacemacs-defaults-packages (append "
           "spacemacs-defaults-packages '((ci-self-late :toggle (bound-and-true-p ci-self-reloading)))))\n"
           "(defun spacemacs-defaults/init-ci-self-late ())\n")
    append(root / "layers/+spacemacs/spacemacs-defaults/funcs.el", "\n(setq ci-self-reloading (bound-and-true-p ci-self-started))\n"
           "(setq ci-self-started t)\n"
           "(when (getenv \"CI_INSTALL\") (display-warning 'ci \"first start is broken\" :error))\n")
    (layer / "local/ci-self-gone").mkdir(parents=True)
    (layer / "local/ci-self-gone/other.el").write_text(";;; other.el -*- lexical-binding: t; -*-\n")
    (layer / "keybindings.el").write_text(
        ";;; keybindings.el -*- lexical-binding: t; -*-\n"
        "(spacemacs/set-leader-keys-for-major-mode 'toml-mode \"zz\" 'ci-self-missing \"zy\" 'forward-char)\n"
        "(spacemacs/set-leader-keys-for-major-mode 'toml-mode \"zy\" 'backward-char)\n"
        # An error in the first hook would keep Emacs from running the second one.
        "(if (configuration-layer/layer-used-p 'lsp)\n"
        "    (add-hook 'toml-mode-local-vars-hook (lambda () (error \"backend is broken\")))\n"
        "  (add-hook 'toml-mode-hook #'ci-self-hook)\n"
        "  (add-hook 'toml-ts-mode-hook #'ci-self-hook))\n"
        "(when (configuration-layer/layer-used-p 'lsp) (spacemacs-buffer/error \"with lsp is broken\"))\n"
        "(when (bound-and-true-p terraform-auto-format-on-save) (spacemacs-buffer/error \"an option is broken\"))\n"
        "(spacemacs-buffer/error \"startup is broken\")\n")
    return ["key bound to a missing command: SPC m [toml-mode] zz", "key bound twice: SPC m [toml-mode] zy",
            "called with 2 arguments", "hook is broken", "startup is broken",
            "backend is broken", "with lsp is broken", "an option is broken",
            "file does not compile: layers/+lang/toml/funcs.el", "package does not load: ci-self-gone",
            "[distribution] package used after a reload, but not installed: ci-self-late", "first start is broken",
            "compile error: Error (ci): compiling a package is broken"]


def break_tests(root):
    folder = root / "tests/layers/+lang/toml"
    folder.mkdir(parents=True, exist_ok=True)
    head = ";;; -*- lexical-binding: t; -*-\n(require 'ert)\n"
    (folder / "fails-utest.el").write_text(head + "(ert-deftest ci-self-fails () (should nil))\n")
    (folder / "lost-utest.el").write_text(head + "(ert-deftest ci-self-runs () (should t))\n(with-eval-after-load "
                                          "'never\n(ert-deftest ci-self-lost () (should t)))\n"
                                          "(eval '(ert-deftest ci-self-extra () (should t)))\n")
    (folder / "indented-itest.el").write_text(head + "(when t\n  (ert-deftest ci-self-indented () (should t)))\n")
    (folder / "crash-utest.el").write_text(head + "(ci-self-undefined)\n")
    (root / "tests/layers/+lang/latex/latex-new-ftest.el").write_text(head + "(ert-deftest ci-self-new () (should t))\n")
    return ["latex-new-ftest.el: has tests, but is not part of any suite", "ci-self-fails", "1 tests did not run: ci-self-lost",
            "indented-itest.el: has tests, but is not part of any suite", "crash-utest.el: exit"]


def break_session(root):
    append(root / "layers/+spacemacs/spacemacs-defaults/funcs.el",
           "\n(add-hook 'find-file-hook (lambda () (run-with-timer 0 nil (lambda () (error \"session is broken\")))))\n"
           "(with-eval-after-load 'magit (define-key evil-normal-state-map \"i\" #'ignore))\n"
           "(add-hook 'python-mode-hook (lambda () (define-key evil-normal-state-map \"i\" #'ignore)))\n")
    return ["insert state: expected hybrid state"]


CASES = [("static", [], break_static), ("layers", ["distribution", "toml"], break_layer),
         ("tests", ["+lang/toml"], break_tests), ("session", ["hybrid"], break_session)]


def check(report, command, names, breaks):
    with tempfile.TemporaryDirectory(prefix="spacemacs-ci-selftest.") as tmp:
        copy = pathlib.Path(tmp) / "repo"
        static.copy_files(ci.ROOT, copy)
        subprocess.run(["git", "init", "-q"], cwd=copy, check=True)
        expected = breaks(copy)
        result = subprocess.run([copy / ".fork-ci/run", command, *names], cwd=copy, capture_output=True, text=True)
        for text in expected:
            if any("FAIL" in line and text in line for line in result.stdout.splitlines()):
                report.ok(f"{command} notices: {text}")
            else:
                report.fail(f"{command} does not notice", text)
        if result.returncode != 1:
            report.fail(command, f"exit code {result.returncode} for a broken repository: "
                        + (result.stderr or result.stdout)[-600:])


def check_install(report):
    """Only a failed download may be tried again: a second start hides errors of the first."""
    done = ci.MARK + json.dumps({"check": "done", "detail": ""})
    error = ci.MARK + json.dumps({"check": "first start error", "detail": "broken"})
    crash = ci.MARK + json.dumps({"check": "compile error", "detail": "broken"})
    gone = ci.MARK + json.dumps({"check": "not installed", "detail": "package"})
    for what, results, downloads, starts, failures in (
            ("a crash of the first start", [(-11, "", 1), (0, done, 1)], [0, 0], 1, 1),
            ("an error during the first start", [(0, f"{error}\n{done}", 1)], [0], 1, 1),
            ("a crash while compiling and a failed download", [(1, crash, 1), (0, done, 1)], [1, 0], 1, 2),
            ("an error while compiling and a failed download", [(0, f"{crash}\n{gone}\n{done}", 1), (0, done, 1)], [1, 0], 1, 2),
            ("a timeout and a failed download", [("timeout", "", 1), (0, done, 1)], [1, 0], 1, 1),
            ("a failed download", [(1, "", 1), (0, done, 1)], [1, 0], 2, 0)):
        with tempfile.TemporaryDirectory() as tmp, contextlib.redirect_stdout(io.StringIO()):
            runtime, probe, started = ci.Runtime.__new__(ci.Runtime), ci.Report("probe"), []
            runtime.reuse, runtime.dir = None, pathlib.Path(tmp)
            runtime.emacsd = runtime.dotdir = runtime.dir
            runtime.server = types.SimpleNamespace(failed=0, refresh=lambda: None)

            def start(*_, results=results, downloads=downloads, started=started, server=runtime.server, **__):
                started.append(1)
                server.failed += downloads[len(started) - 1]
                return results[len(started) - 1]
            runtime.run = start
            runtime.install(["layer"], probe)
        if (len(started), len(probe.failures)) == (starts, failures):
            report.ok(f"install handles {what}")
        else:
            report.fail(f"install does not handle {what}", f"{len(started)} starts, {probe.failures}")


def run(report):
    check_install(report)
    probe = ci.Report("probe")
    probe.known = ["broken"]
    with contextlib.redirect_stdout(io.StringIO()):
        probe.fail("start", "exit 1: broken", crash=True)
    if probe.failures:
        report.ok("known.txt cannot accept a crash")
    else:
        report.fail("known.txt accepts a crash")
    with cf.ThreadPoolExecutor(len(CASES)) as pool:
        for future in [pool.submit(check, report, *case) for case in CASES]:
            future.result()
    return report.finish(".fork-ci/run selftest")
