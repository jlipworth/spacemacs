#!/usr/bin/env python3
"""Run isolated LaTeX tests, or benchmark Git revisions and WORKTREE."""

import argparse
import io
import json
import math
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import sys
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
SOURCES = ["core", "layers/+completion/auto-completion", "layers/+lang/latex"]
TEST_SOURCES = ["layers/+lang/bibtex", "layers/+tools/lsp",
                "layers/+checkers/syntax-checking", "layers/+checkers/spell-checking",
                "tests/layers/+lang/latex", "layers/+readers/pdf", "tests/layers/+readers/pdf"]
PACKAGES = """auctex auctex-latexmk bind-map company company-auctex company-math
company-reftex compat consult dash evil evil-surround evil-tex f goto-chg ht
lsp-latex lsp-mode lv markdown-mode math-symbol-lists s spinner which-key yasnippet""".split()


def snapshot(revision, dest, tests=False):
    """Freeze the sources before the first measurement, including new local modules."""
    if revision == "WORKTREE":
        for folder in SOURCES + (TEST_SOURCES if tests else []):
            for src in (ROOT / folder).rglob("*.el"):
                target = dest / src.relative_to(ROOT)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, target)
    else:
        archive = subprocess.check_output(
            ["git", "archive", "--format=tar", revision, "--", *SOURCES], cwd=ROOT)
        with tarfile.open(fileobj=io.BytesIO(archive)) as files:
            for entry in files:
                if entry.isfile() and entry.name.endswith(".el"):
                    target = dest / entry.name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(files.extractfile(entry).read())


def copy_packages(elpa, dest, args):
    """Keep only independent copies of Lisp libraries in a disposable seed."""
    dest.mkdir()
    packages = (["auctex", "math-symbol-lists", "evil", "evil-tex", "evil-surround",
                 "goto-chg", "compat"] if args.unit_only else PACKAGES)
    if args.pdf:
        packages = packages + ["pdf-tools", "pdf-view-restore", "tablist"]
    if args.texlab:
        packages = packages + ["flycheck"]
    for name in packages:
        candidates = sorted(p for p in elpa.glob(name + "-[0-9]*") if p.is_dir())
        if name in ("auctex-latexmk", "which-key") and not candidates:
            continue  # Legacy build adapter, or which-key provided by Emacs.
        if not candidates:
            raise SystemExit(f"Missing {name} in {elpa}, specify --elpa")
        src = candidates[-1]
        shutil.copytree(src, dest / src.name, ignore=lambda d, files: [
            f for f in files if not f.endswith((".el", ".elc")) and
            not (Path(d) / f).is_dir()])
    for name, path in [("magic-latex-buffer", args.magic), ("cdlatex", args.cdlatex)]:
        if path:
            (dest / name).mkdir()
            shutil.copyfile(path, dest / name / (name + ".el"))


def run(emacs, source, packages, profile, task="trial", bib_order=None):
    with tempfile.TemporaryDirectory(prefix="latex-trial-") as tmp:
        home = Path(tmp).resolve()
        env = os.environ.copy()
        for name in ("EMACSLOADPATH", "EMACSNATIVELOADPATH", "EMACSPATH",
                     "BIB_ORDER", "TEXMFOUTPUT", "TEXINPUTS", "BIBINPUTS"):
            env.pop(name, None)
        if bib_order:
            env["BIB_ORDER"] = bib_order
        env.update(HOME=str(home), TMPDIR=str(home), SPACEMACSDIR=str(home / "dot"),
                   XDG_CACHE_HOME=str(home / "cache"), XDG_CONFIG_HOME=str(home / "config"),
                   XDG_DATA_HOME=str(home / "data"), XDG_STATE_HOME=str(home / "state"),
                   TEXMFHOME=str(home / "texmf"), TEXMFVAR=str(home / "texmf-var"),
                   TEXMFCONFIG=str(home / "texmf-config"), TEXMFCACHE=str(home / "texmf-var"),
                   BENCH_SOURCE=str(source),
                   BENCH_PACKAGES=str(packages), BENCH_PROFILE=profile)
        command = [emacs, "-Q", "--batch"]
        scripts = ["isolated"] + (["setup"] if task in ("trial", "keys", "texlab") else []) + [task]
        for script in scripts:
            command.extend(["-l", str(HERE / "support" / (script + ".el"))])
        proc = subprocess.run(command,
                              env=env, cwd=home, capture_output=True, text=True, timeout=90)
        if proc.returncode or "Error (use-package)" in proc.stderr:
            raise SystemExit(proc.stderr + proc.stdout)
        if task == "trial":
            return json.loads(proc.stdout)
        for line in proc.stderr.splitlines():
            if line.startswith("Ran ") or line.startswith("  SKIPPED "):
                print(line)
        print(proc.stdout.strip(), flush=True)


def report(rows):
    print("revision profile metric median_us p95_us n")
    for rev, profiles in rows.items():
        first = profiles["company"][0]
        print(f"# {rev} Emacs {first['emacs']}, {first['bytes']} bytes, {first['build']}")
        for profile, runs in profiles.items():
            for metric in runs[0]["times"]:
                values = sorted(x for run in runs for x in run["times"][metric])
                n = len(values)
                print(rev, profile, metric, f"{statistics.median(values):.3f}",
                      f"{values[math.ceil(0.95 * n) - 1]:.3f}", n)
            loads = {tuple(run["loaded"]) for run in runs}
            if len(loads) != 1:
                raise SystemExit(f"Inconsistent loading in {rev} {profile}: {loads}")
            print(f"# {rev} {profile} on open: {len(runs[0]['loaded'])} new features,"
                  f" monitored: {', '.join(runs[0]['monitored']) or 'none'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revisions", nargs="*", help="e.g. 7b979fae2 WORKTREE. Omit to test.")
    parser.add_argument("--unit-only", action="store_true", help="skip the keymap matrix")
    parser.add_argument("--pdf", action="store_true", help="also test PDF position restoration")
    parser.add_argument("--texlab", action="store_true", help="exercise the installed TexLab server and TeX tools")
    parser.add_argument("--cdlatex", type=Path, help="optional path to cdlatex.el for tests")
    parser.add_argument("--trials", type=int, default=21)
    parser.add_argument("--elpa", type=Path, help="installed package directory to copy")
    parser.add_argument("--magic", type=Path, help="magic-latex-buffer.el to test an extra profile")
    parser.add_argument("--json", type=Path, help="save unaggregated measurements")
    args = parser.parse_args()
    if args.trials < 1 or len(set(args.revisions)) != len(args.revisions):
        parser.error("Use positive --trials and distinct revisions")
    if args.revisions and (args.unit_only or args.pdf or args.cdlatex or args.texlab):
        parser.error("--unit-only, --pdf, --cdlatex and --texlab apply only to tests")
    if args.texlab:
        if args.unit_only:
            parser.error("--texlab requires integration tests")
        for program in ("texlab", "latexmk", "pdflatex", "bibtex", "sh"):
            if not shutil.which(program):
                parser.error(f"--texlab requires {program}")
    if not args.elpa:
        choices = list((ROOT / "elpa").glob("*/*/auctex-[0-9]*/auctex.el"))
        if len(choices) != 1:
            parser.error("Specify the installed package directory with --elpa")
        args.elpa = choices[0].parents[1]
    emacs = os.environ.get("EMACS", "emacs")
    profiles = ["company", "lsp"] + (["magic"] if args.magic else [])
    rows = {rev: {p: [] for p in profiles} for rev in args.revisions}
    with tempfile.TemporaryDirectory(prefix="latex-bench-") as tmp:
        packages = Path(tmp).resolve() / "packages"
        copy_packages(args.elpa, packages, args)
        if not args.revisions:
            source = packages.parent / "src"
            snapshot("WORKTREE", source, tests=True)
            run(emacs, source, packages, "unit", "check")
            if args.pdf:
                run(emacs, source, packages, "pdf", "check")
            if not args.unit_only:
                for profile in profiles:
                    for order in (None, "before", "after"):
                        run(emacs, source, packages, profile, "keys", order)
                if args.texlab:
                    run(emacs, source, packages, "texlab", "texlab")
            return
        sources = {rev: packages.parent / str(i) for i, rev in enumerate(args.revisions)}
        for rev, path in sources.items():
            snapshot(rev, path)
        versions = sorted(p.name for p in packages.iterdir())
        print("# Copied libraries:", *versions, flush=True)
        for i in range(args.trials):
            for profile in profiles:
                for rev in args.revisions[::(-1 if i % 2 else 1)]:
                    rows[rev][profile].append(run(emacs, sources[rev], packages, profile))
            print(f"Round {i + 1}/{args.trials}", file=sys.stderr, flush=True)
    if args.json:
        args.json.write_text(json.dumps(dict(packages=versions, runs=rows)) + "\n")
    report(rows)


if __name__ == "__main__":
    main()
