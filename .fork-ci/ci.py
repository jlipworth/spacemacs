#!/usr/bin/env python3
"""CI for this Spacemacs fork. The same commands run in Woodpecker and locally.

Every check runs on a copy of the checkout with a disposable HOME, so it can
never touch the live ~/.emacs.d. See README.md.
"""
import argparse
import concurrent.futures as cf
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import archives  # noqa: E402
import static  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
HERE = pathlib.Path(__file__).resolve().parent
LISP = HERE / "lisp"
MARK = "@@CI "

# Layers which cannot be enabled together with the default distribution.
NOT_GROUPED = {
    "exwm": "is a window manager and takes over the X session",
    "spacemacs-docker": "configures the Docker image, not an Emacs session",
}
# Completion frameworks exclude each other; each has a session of its own.
ALONE = {"ivy", "compleseus"}
# Many layers do more when these are enabled: such layers are checked with them, too.
TOGETHER = ["lsp", "dap", "auto-completion", "syntax-checking"]
# These always enable lsp. With it, others do not install the packages of their
# default backend, so these are not installed before the others are checked.
BRING_LSP = {"lsp", "csharp", "dap", "dart", "harper", "scala"}
GROUPS = 8


def jobs():
    return int(os.environ.get("CI_JOBS") or min(8, os.cpu_count() or 2))


class Report:
    """Collects results; prints failures again at the end."""

    def __init__(self, name):
        self.name, self.failures, self.notes = name, [], []
        self.passed, self.start = 0, time.time()
        self.known = load_known()
        self.used = set()

    def ok(self, what, seconds=None):
        self.passed += 1
        print(f"  ok    {what}" + (f"  ({seconds:.0f}s)" if seconds else ""), flush=True)

    def fail(self, what, detail="", crash=False, where=""):
        """Report a finding. No entry of known.txt can accept a CRASH.
        WHERE is only printed: an entry holds for every way to start a layer."""
        text = f"{what}: {detail}" if detail else what
        for pattern in () if crash else self.known:
            if re.search(pattern, text):
                self.used.add(pattern)
                self.notes.append(f"known: {text[:300]}")
                return
        self.failures.append(text + where)
        print(f"  FAIL  {text}{where}", flush=True)

    def note(self, text):
        self.notes.append(text)

    def finish(self, rerun, checked=()):
        # A fixed finding must leave known.txt, or it could come back unseen.
        for pattern in self.known:
            layer = re.match(r"\^\\\[([\w+-]+)\\\]", pattern)
            if pattern not in self.used and layer and layer.group(1) in checked:
                self.note(f"no longer found, remove it from known.txt: {pattern}")
        print(f"\n==== {self.name}: {self.passed} passed, {len(self.failures)} failed, "
              f"{len(self.notes)} notes, {time.time() - self.start:.0f}s ====")
        for note in sorted(set(self.notes)):
            print(f"  note  {note}")
        for failure in self.failures:
            print(f"  FAIL  {failure}")
        if self.failures:
            print(f"\nReproduce with: {rerun}")
        return 1 if self.failures else 0


def load_known():
    """Patterns of known.txt, each a finding that is accepted for a reason."""
    known = []
    for line in (HERE / "known.txt").read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            pattern, sep, reason = line.partition("  # ")
            if not sep or not reason.strip():
                sys.exit(f"known.txt: entry without a reason: {line}")
            known.append(pattern.strip())
    return known


class Runtime:
    """A disposable HOME holding a copy of the checkout."""

    def __init__(self, args):
        self.server = getattr(args, "server", None)
        self.reuse = pathlib.Path(os.path.realpath(args.reuse)) if args.reuse else None
        base = pathlib.Path(os.path.realpath(tempfile.gettempdir()))
        if self.reuse:  # its sources are deleted below: be sure what it is
            parts = [self.reuse / p for p in ("home", "home/.emacs.d", "home/.emacs.d/elpa")]
            if not (self.reuse.name.startswith("spacemacs-ci.") and (self.reuse / "installed").is_file()
                    and all(p.is_dir() and not p.is_symlink() for p in parts)):
                sys.exit(f"{self.reuse} is not a kept runtime")
        self.dir = self.reuse or pathlib.Path(tempfile.mkdtemp(prefix="spacemacs-ci.", dir=base))
        self.keep = args.keep or bool(self.reuse)
        self.home = self.dir / "home"
        self.emacsd = self.home / ".emacs.d"
        # The copy of this folder: Spacemacs may write next to its dotfile.
        self.dotdir = self.emacsd / ".fork-ci"
        if self.reuse:  # keep only the packages
            for folder, keep in ((self.dir, ("home", "installed")), (self.home, (".emacs.d",)), (self.emacsd, ("elpa",))):
                for path in folder.iterdir():
                    if path.name not in keep:
                        shutil.rmtree(path) if path.is_dir() and not path.is_symlink() else path.unlink()
        self.emacsd.mkdir(parents=True, exist_ok=True)
        self.emacs = shutil.which(os.environ.get("EMACS", "emacs"))
        if not self.emacs:
            sys.exit("emacs is not installed")
        static.copy_files(ROOT, self.emacsd)
        git = ["git", "-c", "user.name=ci", "-c", "user.email=ci@localhost",
               "-c", "commit.gpgsign=false"]
        for args in (["init", "-q", "-b", "working"], ["add", "-A"], ["commit", "-q", "-m", "ci"]):
            subprocess.run(git + args, cwd=self.emacsd, check=True, env=self.env())
        # A remote like the real one, for tests which fetch.
        origin = self.dir / "origin.git"
        shutil.rmtree(origin, ignore_errors=True)
        for args_ in (["clone", "-q", "--bare", "--no-hardlinks", str(self.emacsd), str(origin)],
                      ["--git-dir", str(origin), "branch", "develop"],
                      ["-C", str(self.emacsd), "remote", "add", "origin", str(origin)]):
            subprocess.run(["git", *args_], check=True, env=self.env())
        (self.dir / "tmp").mkdir(exist_ok=True)
        (self.dir / "trampolines").mkdir(exist_ok=True)
        # A wrapper, so that Makefiles calling plain `emacs' are isolated too.
        (self.dir / "bin").mkdir(exist_ok=True)
        wrapper = self.dir / "bin" / "emacs"
        wrapper.write_text('#!/bin/sh\nexec "$CI_EMACS" -Q -l "$CI_LISP/isolate.el" "$@"\n')
        wrapper.chmod(0o755)
        # The package helm-fasd refuses to load without it.
        fasd = self.dir / "bin" / "fasd"
        fasd.write_text("#!/bin/sh\n")
        fasd.chmod(0o755)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        if self.keep:
            print(f"kept {self.dir}")
        else:
            shutil.rmtree(self.dir, ignore_errors=True)

    def new_home(self, share_packages=True):
        """Another HOME with its own cache, sharing the installed packages."""
        home = pathlib.Path(tempfile.mkdtemp(prefix="home.", dir=self.dir))
        (home / ".emacs.d").mkdir()
        if share_packages and (self.emacsd / "elpa").exists():
            (home / ".emacs.d" / "elpa").symlink_to(self.emacsd / "elpa")
        return home

    def env(self, home=None, **extra):
        keep = ("PATH", "LANG", "LC_ALL", "TERM",
                "CI_MIRROR", "CI_ARCHIVES", "http_proxy", "https_proxy", "no_proxy")
        env = {k: os.environ[k] for k in keep if k in os.environ}
        home = home or self.home
        env.update(HOME=str(home), CI_RUNTIME=str(self.dir), TMPDIR=str(self.dir / "tmp"), CI_EMACS=str(self.emacs or ""),
                   CI_LISP=str(LISP), CI_EMACSD=str(home / ".emacs.d"),
                   GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_COUNT="2", GIT_CONFIG_KEY_0="gc.auto",
                   GIT_CONFIG_VALUE_0="0", GIT_CONFIG_KEY_1="maintenance.auto", GIT_CONFIG_VALUE_1="false", GIT_TERMINAL_PROMPT="0")
        env.setdefault("LANG", "C.UTF-8")
        env["PATH"] = f"{self.dir / 'bin'}:{env.get('PATH', '')}"
        env.update({k: str(v) for k, v in extra.items()})
        return env

    def run(self, args, *, timeout, home=None, cwd=None, **extra):
        """Run ARGS; return (exit code, output, seconds)."""
        start = time.time()
        handle, results = tempfile.mkstemp(prefix="results.", dir=self.dir)
        os.close(handle)
        extra["CI_RESULTS"] = results
        proc = subprocess.Popen([str(a) for a in args], cwd=cwd or self.emacsd,
                                env=self.env(home, **extra), stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                start_new_session=True)
        try:
            out, _ = proc.communicate(timeout=timeout)
            code = proc.returncode
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, 9)
            out, _ = proc.communicate()
            code = f"timeout after {timeout}s"
        found = pathlib.Path(results).read_text(errors="replace").splitlines()
        os.unlink(results)
        return code, "\n".join([out.decode(errors="replace"), *(MARK + f for f in found)]), time.time() - start

    @staticmethod
    def report_first_start(report, results):
        for r in results:
            if r["check"].startswith(("first start", "compile error")):
                report.fail(f"[all] {r['check']}", r["detail"])

    def install(self, layers, report, profile=""):
        """Install the packages of LAYERS from scratch."""
        if self.reuse:
            report.note("packages of a kept runtime were reused")
            return True
        # Packages of an earlier installation stay. All are reusable if every one was complete.
        installed = self.dir / "installed"
        earlier = (self.emacsd / "elpa").exists()
        complete = installed.exists() or not earlier
        installed.unlink(missing_ok=True)
        for attempt in (1, 2):
            failed_before = self.server.failed if self.server else 0
            code, out, secs = self.run(
                ["emacs", "--batch", "-l", LISP / "start.el", "-l", LISP / "install.el"],
                timeout=600, SPACEMACSDIR=self.dotdir, CI_LAYERS=" ".join(layers),
                CI_INSTALL="1", CI_PROFILE=profile, CI_JOBS=jobs())
            results = parse(out)
            missing = [r for r in results if r["check"] == "not installed"]
            if code == 0 and any(r["check"] == "done" for r in results) and not missing:
                self.report_first_start(report, results)
                report.ok(f"install {len(layers)} layers", secs)
                if complete:
                    installed.touch()
                return True
            why = [line for line in out.splitlines() if re.search(
                r"error|fail|unable|could not|timed? ?out|unavailable", line, re.I) and "Cannot load" not in line]
            print("\n".join(["  installation incomplete:", *("    " + w[:300] for w in why[:15]),
                             *([f"  {code}, after:", *("    " + w[:300] for w in out.splitlines()[-8:])] if code else [])]), flush=True)
            # Only for the network: a second start could hide what is wrong with the first.
            # After a timeout, packages may be unpacked but not compiled.
            if (not self.server or self.server.failed == failed_before or isinstance(code, str)
                    or any(r["check"] == "compile error" for r in results)):
                break
            if attempt == 1:
                print("  downloads failed, trying once more", flush=True)
                self.server.refresh()
                for name in () if earlier else ("elpa", ".cache"):
                    shutil.rmtree(self.emacsd / name, ignore_errors=True)
        self.report_first_start(report, results)
        for result in missing:
            report.fail(f"[{result.get('layer') or 'install'}] package not installed", result["detail"])
        if code != 0 or not any(r["check"] == "done" for r in results):
            print("\n".join(out.splitlines()[-60:]))
            report.fail("install", f"Emacs stopped ({code})", crash=True)
            return False
        return True


def parse(out):
    """Findings of the Lisp side, which `Runtime.run' appended to the output."""
    return [json.loads(line[len(MARK):]) for line in out.splitlines() if line.startswith(MARK)]


def all_layers():
    layers = {}
    for file in sorted((ROOT / "layers").glob("+*/*/packages.el")):
        layers[file.parent.name] = file.parent
    return layers


def optional_layers():
    """Layers a user can add to the default distribution."""
    return {n: d for n, d in all_layers().items()
            if d.parent.name not in ("+distributions", "+spacemacs")
            and n not in NOT_GROUPED and n not in ALONE}


def changed_by_others(layers):
    """Those of LAYERS which TOGETHER or the options in profiles/together.eld change."""
    options = re.findall(r"^\s*(\S+) t\b", (HERE / "profiles/together.eld").read_text(), re.M)
    pattern = re.compile("|".join([r"\b(?:lsp|dap|company|flycheck)\b", *map(re.escape, options)]))
    return [n for n in layers if any(pattern.search(re.sub(r"(?m)^\s*;.*", "", f.read_text()))
                                     for f in all_layers()[n].glob("*.el"))]


def group_of(layer):
    # A stable hash: adding a layer does not move the others.
    return zlib.crc32(layer.encode()) % GROUPS


# ---------------------------------------------------------------- commands

def cmd_static(args):
    report = Report("static")
    static.run(report, ROOT)
    with Runtime(args) as rt:
        code, out, secs = rt.run(["emacs", "--batch", "-l", LISP / "start.el", "-l",
                                  LISP / "load-all.el"],
                                 timeout=120, SPACEMACSDIR=rt.dotdir, CI_LAYERS="", CI_NO_START="1")
        results = parse(out)
        for r in results:
            if r["check"] != "done":
                report.fail(r["check"], r["detail"])
        if code or not any(r["check"] == "done" for r in results):
            report.fail("load all layers", f"exit {code}: " + " | ".join(out.splitlines()[-5:]), crash=True)
        else:
            report.ok(f"files of all {len(all_layers())} layers load", secs)
    return report.finish(".fork-ci/run static")


def cmd_layers(args):
    layers = optional_layers()
    if args.names:
        unknown = [n for n in args.names if n not in layers and n != "distribution"]
        if unknown:
            sys.exit(f"unknown layers: {' '.join(unknown)}")
        names = args.names
    elif args.group is not None:
        names = [n for n in layers if group_of(n) == args.group]
        if args.group == 0:
            names.insert(0, "distribution")
    else:
        names = ["distribution", *layers]
    title = "layers" + (f" group {args.group}" if args.group is not None else "")
    report = Report(title)
    with Runtime(args) as rt:
        first = [n for n in names if n not in BRING_LSP]
        real = [n for n in first if n != "distribution"]
        if first:
            if not rt.install(real, report):
                return report.finish(f".fork-ci/run layers {' '.join(names)}")
            # Together first (as installed), then every layer alone.
            work = [("all", real)] if len(real) > 1 else []
            work += [(n, [] if n == "distribution" else [n]) for n in first]
            check_layers(rt, report, work)
        again = changed_by_others([n for n in names if n != "distribution"])
        if again and rt.install(list(dict.fromkeys(again + TOGETHER)), report, "together"):
            work = [(n, [n]) for n in names if n in BRING_LSP]
            if work and len(names) > 1:
                work.insert(0, ("all", [n for n in names if n != "distribution"]))
            check_layers(rt, report, work)
            check_layers(rt, report, [(n, [n, *(x for x in TOGETHER if x != n)]) for n in again], "together")
    failed = sorted({m.group(1) for f in report.failures if (m := re.match(r"\[([^\]]+)\]", f))} - {"all"})
    again = failed or args.names or ([] if args.group is None else [f"--group {args.group}"])
    return report.finish(" ".join([".fork-ci/run layers", *again]), names)


def check_layers(rt, report, work, profile=""):
    """Start and check every (name, layers) of WORK."""
    where = " (with lsp, dap, completion, checkers and options)" if profile else ""
    with cf.ThreadPoolExecutor(jobs()) as pool:
        futures = {pool.submit(check_layer, rt, n, ls, profile): n for n, ls in work}
        for future in cf.as_completed(futures):
            name, (code, out, secs) = futures[future], future.result()
            results = parse(out)
            before = len(report.failures)
            for r in results:
                if r["check"] == "note":
                    report.note(f"[{name}] {r['detail']}")
                elif r["check"] != "done":
                    report.fail(f"[{name}] {r['check']}", r["detail"], crash=r["check"].startswith("timeout"), where=where)
            if code or not any(r["check"] == "done" for r in results):
                report.fail(f"[{name}] start", f"exit {code}: " + tail(out), crash=True, where=where)
            elif len(report.failures) == before:
                report.ok(f"[{name}]{where}", secs)


def tail(out, n=12):
    lines = [l for l in out.splitlines() if l.strip() and MARK not in l]
    errors = [l for l in lines if re.search(r"^Error:|rror \(|void|Cannot open", l)]
    return " | ".join(l.strip()[:200] for l in (errors[-3:] or lines[-n:]))


def check_layer(rt, name, layers, profile=""):
    return rt.run(["emacs", "--batch", "-l", LISP / "start.el", "-l", LISP / "check-layer.el"],
                  timeout=300, home=rt.new_home(), SPACEMACSDIR=rt.dotdir,
                  CI_LAYERS=" ".join(layers), CI_LAYER=name, CI_PROFILE=profile)


def cmd_mirror(args):
    """Download every package of every layer into the directory NAMES[0]."""
    if len(args.names) != 1:
        sys.exit("usage: .fork-ci/run mirror DIRECTORY")
    out = pathlib.Path(args.names[0]).resolve()
    report = Report("mirror")
    for name, url in archives.ARCHIVES.items():
        (out / name).mkdir(parents=True, exist_ok=True)
        (out / name / "archive-contents.full").write_bytes(archives.download(url + "archive-contents"))
    with Runtime(args) as rt:
        code, text, secs = rt.run(["emacs", "--batch", "-l", LISP / "start.el", "-l", LISP / "mirror.el"],
                                  timeout=120, SPACEMACSDIR=rt.dotdir, CI_NO_START="1", CI_MIRROR_OUT=out)
    if code or not any(r["check"] == "done" for r in parse(text)):
        report.fail("select packages", f"exit {code}: {tail(text)}")
        return report.finish(".fork-ci/run mirror DIRECTORY")
    files = [f for f in (out / "files").read_text().split() if not (out / f).exists()]
    with cf.ThreadPoolExecutor(6) as pool:
        list(pool.map(lambda f: (out / f).write_bytes(
            archives.download(archives.ARCHIVES[f.split("/")[0]] + f.split("/")[1])), files))
    for name in archives.ARCHIVES:
        (out / name / "archive-contents.full").unlink()
    (out / "files").unlink()
    report.ok(f"{len(files)} packages downloaded")
    return report.finish(".fork-ci/run mirror DIRECTORY")


def cmd_tests(args):
    import suites
    return suites.run(args, Report("tests"), Runtime, optional_layers())


def cmd_session(args):
    import session
    return session.run(args, Report("session"), Runtime)


def cmd_selftest(args):
    import selftest
    return selftest.run(Report("selftest"))


def cmd_all(args):
    codes = []
    for name in ("static", "selftest", "tests", "layers", "session"):
        print(f"\n######## {name}")
        codes.append(COMMANDS[name](args))
    return max(codes)


COMMANDS = {"static": cmd_static, "tests": cmd_tests, "layers": cmd_layers,
            "session": cmd_session, "mirror": cmd_mirror, "selftest": cmd_selftest, "all": cmd_all}


def main():
    parser = argparse.ArgumentParser(prog=".fork-ci/run", description=__doc__)
    parser.add_argument("command", choices=COMMANDS)
    parser.add_argument("names", nargs="*", help="layers, suites or sessions; all by default")
    parser.add_argument("--group", type=int, choices=range(GROUPS))
    parser.add_argument("--tools", action="store_true",
                        help="tests: also run the suites which need external programs")
    parser.add_argument("--each", action="store_true",
                        help="tests: run every test in an Emacs of its own, so that none relies on another")
    parser.add_argument("--gui", action="store_true", help="session: use a graphical frame")
    parser.add_argument("--keep", action="store_true", help="keep the disposable directory")
    parser.add_argument("--reuse", metavar="DIR", help="reuse the packages of a kept directory")
    args = parser.parse_args()
    if args.command in ("tests", "layers", "session", "all") and not os.environ.get("CI_MIRROR"):
        with archives.Server() as server:
            args.server = server
            return COMMANDS[args.command](args)
    if os.environ.get("CI_MIRROR"):
        os.environ["CI_MIRROR"] = os.path.abspath(os.environ["CI_MIRROR"])
    args.server = None
    return COMMANDS[args.command](args)


if __name__ == "__main__":
    sys.exit(main())
