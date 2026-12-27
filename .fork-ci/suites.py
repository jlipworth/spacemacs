"""Find and run the ERT suites under tests/, without a list of files.

- A folder whose Makefile includes spacemacs.mk runs through that Makefile:
  its init.el decides the configuration.
- Any other *-utest.el and *-ftest.el file runs in an Emacs of its own with all
  packages on `load-path'. The line ";; CI: full configuration" in its header
  runs it inside a started Spacemacs with the layer of its folder instead.
- HARNESS lists the few folders with a runner of their own.

Every file with tests must belong to a suite, and every `ert-deftest' in it must
appear in the results, so that a test cannot be left out by accident.
"""
import concurrent.futures as cf
import os
import pathlib
import re
import shutil

import ci

# folder: [(label, command, programs it needs)]
HARNESS = {
    "layers/+lang/latex": [
        ("unit", ["python3", "run.py", "--unit-only", "--pdf", "--elpa", "{elpa}"], []),
    ],
    "layers/+lang/ocaml": [
        ("unit_tests", ["make", "unit_tests"], []),
        ("func_tests", ["make", "func_tests", "OCAML_ELPA={elpa}"], ["dune", "utop"]),
        ("merlin_tests", ["make", "merlin_tests", "OCAML_ELPA={elpa}"], ["dune", "ocamlmerlin"]),
        ("lsp_tests", ["make", "lsp_tests", "OCAML_ELPA={elpa}"], ["dune", "ocamllsp"]),
        ("eglot_tests", ["make", "eglot_tests", "OCAML_ELPA={elpa}"], ["dune", "ocamllsp"]),
    ],
}
HARNESS_FILES = {"func_tests": "*-ftest.el", "merlin_tests": "*-merlin-itest.el",
                 "lsp_tests": "*-client-itest.el", "eglot_tests": "*-client-itest.el"}
# With --tools a missing program is a failure, except these.
NOT_IN_IMAGE = {"ocamllsp": "Debian has no package of it"}
DEFTEST = re.compile(r"^[ \t]*\(ert-deftest\s+([^\s()]+)", re.M)


def discover(tests):
    """Yield (label, folder, files, kind, command, programs)."""
    for folder in sorted({f.parent for f in tests.rglob("*test.el")}):
        rel = str(folder.relative_to(tests))
        files = sorted(folder.glob("*-[uf]test.el"))
        if rel in HARNESS:
            for label, command, needs in HARNESS[rel]:
                pattern = HARNESS_FILES.get(label, "*-utest.el")
                yield f"{rel} {label}", folder, sorted(folder.glob(pattern)), "harness", command, needs
            continue
        makefile = folder / "Makefile"
        if makefile.exists() and "spacemacs.mk" in makefile.read_text():
            for target, pattern in (("unit_tests", "*-utest.el"), ("func_tests", "*-ftest.el")):
                if found := sorted(folder.glob(pattern)):
                    yield f"{rel} {target}", folder, found, "make", ["make", target], []
            continue
        for file in files:
            head = file.read_text()[:3000]
            kind = "config" if re.search(r"^;; CI: full configuration", head, re.M) else "file"
            yield f"{rel}/{file.name}", folder, [file], kind, None, []


def layers_needed(tests, layers):
    """The layers which have tests, plus those named by a test's own dotfile."""
    names = {p.name for p in tests.glob("layers/+*/*") if p.is_dir()}
    for init in tests.rglob("init.el"):
        names |= set(re.findall(r"[a-z][\w+-]+", init.read_text()))
    return sorted(names & set(layers))


def run(args, report, Runtime, layers):
    with Runtime(args) as rt:
        tests = rt.emacsd / "tests"
        suites = list(discover(tests))
        covered = {f for s in suites for f in s[2]}
        for file in sorted(tests.rglob("*.el")):
            if file not in covered and DEFTEST.search(file.read_text(errors="replace")):
                report.fail(str(file.relative_to(tests)), "has tests, but is not part of any suite")
        found = [s for s in suites if not args.names or any(n in s[0] for n in args.names)]
        if not found:
            raise SystemExit(f"no suite matches {args.names}")
        extra = (ci.HERE / "profiles/tests.eld").read_text()
        needed = [n for n in layers_needed(tests, layers) if not re.search(rf"[(\s]{re.escape(n)}[\s)]", extra)]
        if not rt.install(needed, report, profile="tests"):
            return report.finish(".fork-ci/run tests")
        elpa = next(iter((rt.emacsd / "elpa").glob("[0-9]*/develop")))
        packages = [a for d in sorted(elpa.iterdir()) if d.is_dir() for a in ("-L", d)]
        with cf.ThreadPoolExecutor(ci.jobs()) as pool:
            futures = {}
            for suite in found:
                missing = [p for p in suite[5] if not shutil.which(p)]
                if args.tools and set(missing) - set(NOT_IN_IMAGE):
                    report.fail(f"{suite[0]} not run", f"{' and '.join(missing)} not installed")
                elif missing or (suite[5] and not args.tools):
                    report.note(f"{suite[0]} not run: needs --tools and {' and '.join(suite[5])}")
                else:
                    for part in (each(suite) if args.each else [suite]):
                        futures[pool.submit(run_suite, rt, part, elpa, packages)] = part
            for future in cf.as_completed(futures):
                judge(report, futures[future], *future.result())
    return report.finish(".fork-ci/run tests" + " --each" * args.each + "".join(f" '{n}'" for n in args.names))


def run_suite(rt, suite, elpa, packages):
    label, folder, files, kind, command, _, *test = suite
    home = rt.new_home()
    if kind in ("make", "harness"):
        command = [c.format(elpa=elpa) for c in command]
        extra = {"SPACEMACSDIR": folder} if kind == "make" else {}
        extra |= only(test)
        return rt.run(command, timeout=600, home=home, cwd=folder, **extra)
    if kind == "config":
        return rt.run(["emacs", "--batch", "-l", "ert", "-l", ci.LISP / "start.el", "-l", files[0],
                       "-f", "ert-run-tests-batch-and-exit"],
                      timeout=300, home=home, SPACEMACSDIR=rt.dotdir, CI_LAYERS=layer_of(folder), **only(test))
    return rt.run(["emacs", "--batch", "-L", rt.emacsd / "core", "-L", rt.emacsd / "core/libs", *packages,
                   "-l", "ert", "-l", files[0], "-f", "ert-run-tests-batch-and-exit"],
                  timeout=300, home=home, **only(test))


def each(suite):
    """Split SUITE into one suite for each test, for --each."""
    if suite[0] == "layers/+lang/latex unit":  # its runner starts Emacs itself
        return [suite]
    names = [DEFTEST.findall(f.read_text()) for f in suite[2]]
    # In a file without names, a macro defines the tests.
    return [(*suite, name) for found in names for name in found] + ([] if all(names) else [suite])


def only(test):
    return {"CI_TEST": test[0]} if test else {}


def layer_of(folder):
    return folder.name if folder.name in ci.optional_layers() else ""


def judge(report, suite, code, out, secs):
    label, _, files, kind, _, _, *test = suite
    expected = set(test) or {n for f in files for n in DEFTEST.findall(f.read_text())}
    # isolate.el makes ERT report these.
    results = {r["detail"]: r["check"] for r in ci.parse(out)}
    failed = sorted(n for n, s in results.items() if s == "failed")
    for name in failed:
        report.fail(f"{label}: {name}", reason(out, name))
    for name in sorted(n for n, s in results.items() if s == "skipped"):
        report.note(f"skipped: {label}: {name}")
    if code != 0 and not failed:
        report.fail(label, f"exit {code}: {ci.tail(out)}", crash=True)
    elif absent := sorted(set(re.findall(r"CI: package (\S+) is not installed", out))):
        report.fail(label, f"packages {' '.join(absent)} are missing: add their layer to profiles/tests.eld")
    elif not failed:
        lost = sorted(expected - set(results) | {n for n, s in results.items() if s == "did not run"})
        passed = sum(s == "passed" for s in results.values())
        if lost:
            report.fail(label, f"{len(lost)} tests did not run: {' '.join(lost[:5])}")
        elif not results:
            report.fail(label, "no test ran")
        elif not passed:
            if not test:
                report.note(f"{label}: all tests were skipped")
        else:
            report.ok(f"{label}: {test[0] if test else f'{passed} tests'}", secs)


def reason(out, name):
    match = re.search(rf"^Test {re.escape(name)} condition:\n(.*?)\n\s*(?:FAILED|failed)", out, re.S | re.M)
    return re.sub(r"\s+", " ", match.group(1))[:400] if match else ""
