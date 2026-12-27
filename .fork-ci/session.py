"""Drive a real, interactive Emacs with key presses, in a terminal or with --gui.

Each profile in profiles/*.eld is a configuration of its own. A step sends keys
and waits until the state that Emacs reports satisfies all conditions.
"""
import concurrent.futures as cf
import json
import os
import pathlib
import pty
import re
import select
import shutil
import struct
import subprocess
import sys
import threading
import time

import ci

ESC, RET, CG, TAB = "\x1b", "\r", "\x07", "\t"
XKEYS = {" ": "space", ESC: "Escape", RET: "Return", CG: "ctrl+g", TAB: "Tab", "/": "slash", ".": "period",
         "-": "minus", ":": "colon", ";": "semicolon", ",": "comma", "*": "asterisk", "!": "exclam", "#": "numbersign", "'": "apostrophe", "=": "equal"}


def ran(name):
    return lambda s: any(re.search(name, c) for c in s["new_commands"]), f"command {name}"


def buffer(name):
    return lambda s: re.search(name, s["buffer"]), f"buffer {name}"


def mode(name):
    return lambda s: s["mode"] == name, f"mode {name}"


def evil(name):
    return lambda s: s["evil"] == name, f"{name} state"


def text(pattern):
    return lambda s: re.search(pattern, s["text"]), f"text {pattern!r}"


def formatted_on_save(patterns):
    """All PATTERNS are there in this order, and none was when the save began."""
    return lambda s: re.search("".join(patterns), s["text"]) and not any(re.search(p, s["unsaved"]) for p in patterns), \
        f"text {''.join(patterns)!r} through the save only"


def windows(count):
    return lambda s: s["windows"] == count, f"{count} windows"


def minor(name):
    return lambda s: name in s["modes"], name


def unloaded(feature):
    return lambda s: feature not in s["features"], f"{feature} not loaded"


def flycheck(checker, program):
    """Flycheck shows what the stub of PROGRAM reports to CHECKER."""
    return lambda s: f"{checker}: from {program}" in s["errors"], f"a problem in Flycheck, {checker}: from {program}"


def changed(what):
    return lambda s: s[what] != s["before"][what], f"another value of {what}"


SAVED = (lambda s: s["saved"], "the file saved")
MENU = (lambda s: s["menu"], "a menu")
NO_MENU = (lambda s: not s["menu"], "no menu")
PROMPT = (lambda s: s["minibuffer"] is not False, "a prompt")
NO_PROMPT = (lambda s: s["minibuffer"] is False, "no prompt")
GRAPHIC = (lambda s: s["graphic"], "a graphical frame")
FILE = "{home}/work/sample.py"

COMMON = [
    ("home buffer", "", [buffer(r"\*spacemacs\*"), NO_PROMPT]),
    ("scratch buffer", " bs", [buffer(r"\*scratch\*")]),
    ("find a file", " ff", [PROMPT]),
    ("leave the prompt", CG, [NO_PROMPT]),
    ("switch buffer", " bb", [PROMPT]),
    ("leave the prompt again", CG + CG, [NO_PROMPT]),
    ("M-x", "  ", [PROMPT]),
    ("leave M-x", CG + CG, [NO_PROMPT]),
]
EDIT = [
    ("open a file", ("visit", FILE), [buffer("sample.py"), mode("python-mode"), evil("normal")]),
    ("insert state", "i", [evil("insert")]),
    ("type and return", "# typed" + ESC, [evil("normal"), text("# typed")]),
    ("undo", "u", [(lambda s: "# typed" not in s["text"], "the typed text gone")]),
    ("delete and paste a line", "ddp", [text(r"\Aprint\(sys.path\)\nimport sys\n")]),
    ("save", " fs", [ran("save-buffer"), SAVED]),
    ("split the window", " w/", [windows(2)]),
    ("close the window", " wd", [windows(1)]),
    ("new layout", " l", [ran("persp|layout"), MENU]),
    ("leave the layout menu", ESC, [NO_MENU]),
    ("toggle line numbers", " tnn", [ran("line-numbers"), changed("numbers")]),
    ("search the buffer", " ss", [PROMPT]),
    ("leave the search", CG + CG, [NO_PROMPT]),
    ("describe a key", " hdk", []),
    ("answer it", "j", [windows(2)]),
    ("close the help", " wm", [windows(1)]),
    ("next theme", " Tn", [ran("theme"), changed("theme")]),
]
GIT = [
    ("back to the file", ("visit", FILE), [buffer("sample.py")]),
    ("git status", " gs", [mode("magit-status-mode"), text("Unstaged|Untracked|Head")]),
    ("leave git status", "q", [buffer("sample.py")]),
]
TREE = [
    ("file tree", " ft", [PROMPT]),
    ("accept the project root", RET, [NO_PROMPT, mode("treemacs-mode")]),
    ("close the tree", " ft", [buffer("sample.py")]),
]
RELOAD = [
    ("reload the dotfile", " feR", [ran("sync-configuration"),
                                    (lambda s: "test-results" not in s["buffer"], "a valid dotfile")]),
    ("keys still work", " bs", [buffer(r"\*scratch\*")]),
]
EMACS_STYLE = [
    ("home buffer", "", [buffer(r"\*spacemacs\*"), NO_PROMPT]),
    ("open a file", ("visit", FILE), [buffer("sample.py"), mode("python-mode"), evil("emacs")]),
    ("typing inserts", "# typed", [text("# typed")]),
    ("leader menu", "\x1bm" + "bs", [buffer(r"\*scratch\*")]),
]
LSP = [
    ("home buffer", "", [buffer(r"\*spacemacs\*"), NO_PROMPT]),
    ("open a file", ("visit", FILE), [buffer("sample.py"), mode("python-mode")]),
    ("connect to the server", "", [(lambda s: s["lsp"], "a language server")]),
    ("go to the definition", "9Gff" + "gd", [(lambda s: s["line"] == 5, "line 5")]),
    ("complete a name", "osys.version_", [(lambda s: any("version_info" in c for c in s["candidates"]),
                                           "version_info in the popup")]),
    ("leave insert state", ESC, [evil("normal")]),
    ("show an undefined name", "ounknown" + ESC, [(lambda s: any("unknown" in e for e in s["errors"]), "a diagnostic about it")]),
    ("undo both and save", "uu fs", [ran("save-buffer"), SAVED]),
    ("rename a function", " mrr", [PROMPT]),
    ("answer with a new name", "gh" + RET, [NO_PROMPT, text(r"def fgh\(x\)"), text(r"print\(fgh\(1\)\)")]),
]
# What takes long to load, or a sign that much else was loaded.
HEAVY = ["org", "org-agenda", "ox", "ob-core", "helm", "magit", "transient", "flycheck", "lsp-mode", "dap-mode", "treemacs",
         "markdown-mode", "python", "tuareg", "merlin", "latex", "ess", "rustic", "web-mode", "js2-mode", "typescript-mode",
         "swift-mode", "sql", "vterm", "eshell", "pdf-tools", "kubernetes", "docker", "claude-code-ide", "flyspell", "gnus"]
GLOBAL = ["global-auto-revert-mode", "savehist-mode", "save-place-mode", "recentf-mode", "winner-mode", "editorconfig-mode",
          "which-key-mode", "persp-mode"]
# File, its text, its mode and the language server; with "lsp" as the checker.
SERVED = [
    ("a.py", "import sys", "python-mode", "pyright-langserver"),
    ("a.ts", "const a = 1;", "typescript-mode", "typescript-language-server"),
    ("a.tsx", "const A = () => <a/>;", "typescript-tsx-mode", "typescript-language-server"),
    ("a.js", "const a = 1;", "js2-mode", "typescript-language-server"),
    ("a.jsx", "const A = () => <a/>;", "rjsx-mode", "typescript-language-server"),
    ("a.rs", "fn main() {}", "rustic-mode", "rust-analyzer"),
    ("a.c", "int a;", "c-mode", "clangd"),
    ("a.cpp", "int a;", "c++-mode", "clangd"),
    ("a.sh", "echo a", "sh-mode", "bash-language-server"),
    ("a.vim", "let a = 1", "vimrc-mode", "vim-language-server"),
    ("a.R", "a <- 1", "ess-r-mode", "R"),
    ("a.sql", "SELECT 1;", "sql-mode", "sqls"),
    ("a.tex", "\\documentclass{article}", "LaTeX-mode", "texlab"),
    ("a.yaml", "a: 1", "yaml-mode", "yaml-language-server"),
    ("a.json", "{}", "json-mode", "vscode-json-language-server"),
    ("a.html", "<p>a</p>", "web-mode", "vscode-html-language-server"),
    ("a.css", "a { color: red; }", "css-mode", "vscode-css-language-server"),
    ("a.scss", "a { color: red; }", "scss-mode", "vscode-css-language-server"),
    ("a.less", "a { color: red; }", "less-css-mode", "vscode-css-language-server"),
    ("Dockerfile", "FROM debian", "dockerfile-mode", "docker-langserver"),
    ("a.swift", "let a = 1", "swift-mode", "sourcekit-lsp"),
    ("a.tf", 'variable "a" {}', "terraform-mode", "terraform-ls"),
]
OTHERS = [
    ("a.md", "# A", "markdown-mode"),
    ("a.toml", "a = 1", "toml-mode"),
    ("a.csv", "a,b", "csv-mode"),
    ("nginx.conf", "server { }", "nginx-mode"),
    ("a.ps1", "Write-Output 1", "powershell-mode"),
]
# What saving a changed file adds or changes, in this order.
PRETTIER = [r"// prettier\n"]
FORMATTED = {"a.py": [r"# ruff check --select I --fix\n", r"# ruff format\n"], "a.js": PRETTIER, "a.jsx": PRETTIER,
             "a.ts": PRETTIER, "a.tsx": PRETTIER, "a.rs": [r"// rustfmt\n"], "a.el": [r"\n  \(message"]}
FULL_FILES = {"a.el": "(defun a ()\n(message \"a\"))", "a.ml": "let a = 1", "a.zsh": "echo a", "dune-project": "(lang dune 3.0)", "a.org": "* A",
              **{file: text for file, text, *_ in SERVED + OTHERS}}


def visit(file, *conditions):
    steps = [(f"open {file}", ("visit", "{home}/work/" + file), [buffer(re.escape(file)), *conditions])]
    if file in FORMATTED:
        steps.append((f"change and save {file}", "Ox" + ESC + "x fs",
                      [ran("save-buffer"), SAVED, formatted_on_save(FORMATTED[file])]))
    return steps


FULL = [
    ("home buffer", "", [buffer(r"\*spacemacs\*"), NO_PROMPT, *map(minor, GLOBAL)]),
    ("nothing heavy was loaded", "", [(lambda s: s["startup"], "the end of the startup"), *map(unloaded, HEAVY)]),
    *[step for file, _, major, server in SERVED for step in visit(file, mode(major), flycheck("lsp", server))],
    *visit("a.zsh", mode("sh-mode"), flycheck("sh-zsh", "zsh")),  # without a server only `global-flycheck-mode' enables it
    *visit("a.ml", mode("tuareg-mode"), flycheck("ocaml-merlin", "ocamlmerlin")),
    *visit("a.el", mode("emacs-lisp-mode"), minor("company-mode"), minor("smartparens-mode"), minor("yas-minor-mode")),
    *visit("a.org", mode("org-mode"), minor("org-indent-mode"), minor("valign-mode"), minor("org-sticky-header-mode")),
    *[step for file, _, major in OTHERS for step in visit(file, mode(major))],
]
# Sessions which only run when named, with the programs they need.
TOOLS = {"lsp": ["pylsp"], "full": []}
# Programs replaced by stub.py.
STUBS = {"full": ["ruff", "prettier", "rustfmt", "cargo", "zsh", "ocamlmerlin", "tsserver", *{server for *_, server in SERVED}]}
STEPS = {
    "lsp": LSP,
    "default": COMMON + EDIT + GIT + TREE + RELOAD,
    "ivy": COMMON + EDIT + RELOAD,
    "compleseus": COMMON + EDIT + RELOAD,
    "hybrid": COMMON + [(what, keys, [evil("hybrid")] if what == "insert state" else conditions)
                        for what, keys, conditions in EDIT],
    "emacs": EMACS_STYLE,
    "base": COMMON[:2],
    "full": FULL,
}


class Terminal:
    def __init__(self, rt, env):
        self.output = b""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(rt.home)
            os.execvpe("emacs", ["emacs", "-nw", "-l", str(ci.LISP / "boot.el")], env)
        import fcntl
        import termios
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 50, 160, 0, 0))
        threading.Thread(target=self.drain, daemon=True).start()

    def drain(self):
        while True:
            try:
                data = os.read(self.fd, 65536)
            except OSError:
                return
            if not data:
                return
            self.output = (self.output + data)[-200_000:]

    def key(self, char):
        os.write(self.fd, char.encode())

    def alive(self):
        return os.waitpid(self.pid, os.WNOHANG) == (0, 0)

    def stop(self):
        try:
            os.kill(self.pid, 9)
            os.waitpid(self.pid, 0)
        except OSError:
            pass


class Graphical:
    """Has an X server of its own: keys must not reach the user's programs."""

    def __init__(self, rt, env):
        read, write = os.pipe()
        self.server = subprocess.Popen(["Xvfb", "-displayfd", str(write), "-screen", "0", "1600x1000x24", "-nolisten", "tcp"],
                                       pass_fds=[write], stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        os.close(write)
        with os.fdopen(read) as stream:
            number = stream.readline().strip()
        if not number:
            sys.exit("Xvfb did not start")
        self.env = env = {**env, "DISPLAY": f":{number}"}
        self.log = open(rt.dir / "gui.log", "wb+")
        self.proc = subprocess.Popen(["emacs", "-l", str(ci.LISP / "boot.el")], env=env, cwd=rt.home,
                                     stdin=subprocess.DEVNULL, stdout=self.log, stderr=self.log)

    def key(self, char):
        name = XKEYS.get(char) or (f"shift+{char.lower()}" if char.isupper() else char)
        subprocess.run(["xdotool", "key", "--clearmodifiers", name], env=self.env, check=True)

    def alive(self):
        return self.proc.poll() is None

    @property
    def output(self):
        self.log.flush()
        return pathlib.Path(self.log.name).read_bytes()

    def stop(self):
        for process in (self.proc, self.server):
            process.kill()
            process.wait()


def wait_for(emacs, state_file, before, conditions, timeout, repeat=None):
    """Wait for all CONDITIONS; return (state, descriptions of unmet ones).
    Only a state written from now on counts. BEFORE is the previous one.
    Press REPEAT again every two seconds: a busy Emacs may drop a C-g."""
    start = pressed = time.time()
    deadline, state, unmet = time.time() + timeout, None, ["Emacs to start"]
    while time.time() < deadline:
        time.sleep(0.05)
        if repeat and time.time() - pressed > 2:
            pressed = time.time()
            emacs.key(repeat)
        if not emacs.alive():
            return state, ["Emacs exited"]
        try:
            if state_file.stat().st_mtime < start:
                continue
            state = json.loads(state_file.read_text())
        except (OSError, ValueError):
            continue
        state["new_commands"] = state["commands"][len(before.get("commands", ())):]
        state["before"] = before
        unmet = [what for test, what in conditions if not test(state)]
        if not unmet:
            break
    return state, unmet


def run_profile(args, report, rt, name):
    profile = f"[{name}{' gui' if args.gui else ''}]"
    work = rt.home / "work"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir()
    (work / "sample.py").write_text("import sys\nprint(sys.path)\n\n\ndef f(x):\n    return x\n\n\nprint(f(1))\n")
    if name == "full":
        for file, content in FULL_FILES.items():
            (work / file).write_text(content + "\n")
    for program in STUBS.get(name, ()):
        stub = rt.dir / "bin" / program
        stub.unlink(missing_ok=True)
        stub.symlink_to(ci.HERE / "stub.py")
    for command in (["init", "-q"], ["add", "."], ["-c", "user.name=ci", "-c", "user.email=ci@localhost",
                                                    "commit", "-qm", "one"]):
        subprocess.run(["git", *command], cwd=work, env=rt.env(), check=True)
    state_file, visit_file = rt.dir / "state.json", rt.dir / "visit"
    state_file.unlink(missing_ok=True)
    env = rt.env(SPACEMACSDIR=rt.dotdir, CI_LAYERS="", CI_PROFILE=name, CI_STATE=state_file, CI_VISIT=visit_file,
                 CI_INTERACTIVE="1", TERM="xterm-256color")
    emacs = (Graphical if args.gui else Terminal)(rt, env)
    before, problems = {}, 0
    try:
        steps = STEPS[name] + ([("graphical frame", "", [GRAPHIC])] if args.gui else [])
        for index, (what, keys, conditions) in enumerate(steps):
            start = time.time()
            if before and keys and conditions and isinstance(keys, str) and all(
                    test({**before, "new_commands": [], "before": before}) for test, _ in conditions):
                report.fail(f"{profile} {what}", "this step proves nothing: all it expects was true before the keys")
            if isinstance(keys, tuple):
                visit_file.write_text(keys[1].format(home=rt.home))
            else:
                for char in keys:
                    emacs.key(char)
                    time.sleep(0.04)
            state, unmet = wait_for(emacs, state_file, before, conditions, 90 if index == 0 else 25,
                                    repeat=CG if keys and set(keys) == {CG} else None)
            if unmet:
                last = {k: v for k, v in (state or {}).items() if k not in ("text", "commands", "messages", "before", "modes", "features", "unsaved")}
                report.fail(f"{profile} {what}", f"expected {', '.join(unmet)}; state {json.dumps(last)[:700]}", crash=True)
                if state:
                    print("  --- last messages\n" + state["messages"])
                else:
                    print(re.sub(rb"\x1b\[[0-9;?]*[a-zA-Z]", b"", emacs.output)[-3000:].decode(errors="replace"))
                return
            if index == 1:
                report.note(f"{profile} startup took {state['startup']:.1f}s")
            report.ok(f"{profile} {what}", time.time() - start if time.time() - start > 2 else None)
            before = {k: v for k, v in state.items() if k != "before"}
            for problem in state["problems"][problems:]:
                report.fail(f"{profile} error during: {what}", problem)
            problems = len(state["problems"])
    finally:
        emacs.stop()


def run(args, report, Runtime):
    names = args.names or [n for n in STEPS if n not in TOOLS]
    if unknown := set(names) - set(STEPS):
        sys.exit(f"unknown sessions: {' '.join(unknown)}")
    if absent := [p for n in names for p in TOOLS.get(n, []) if not shutil.which(p)]:
        sys.exit(f"not installed: {' '.join(absent)}")
    if args.gui and not (shutil.which("xdotool") and shutil.which("Xvfb")):
        sys.exit("--gui needs xdotool and Xvfb")

    def session(name):
        with Runtime(args) as rt:
            if rt.install([], report, profile=name):
                run_profile(args, report, rt, name)
    with cf.ThreadPoolExecutor(1 if args.reuse else min(4, ci.jobs())) as pool:
        for future in [pool.submit(session, name) for name in names]:
            future.result()
    return report.finish(f".fork-ci/run session {' '.join(names)}{' --gui' if args.gui else ''}")
