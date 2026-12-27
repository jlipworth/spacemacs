"""Checks of the repository itself. They need no Emacs, packages or network."""
import collections
import json
import pathlib
import re
import shutil
import subprocess
import sys


def git_files(root, *patterns):
    out = subprocess.run(["git", "ls-files", "-z", "-co", "--exclude-standard", "--", *patterns], cwd=root,
                         capture_output=True, check=True).stdout.decode()
    # Not what a link outside of the checkout points to.
    return [root / f for f in sorted(filter(None, out.split("\0")))
            if (root / f).is_file() and root.resolve() in (root / f).resolve().parents]


def copy_files(root, target):
    """Copy the checkout ROOT, without ignored files, to TARGET."""
    for source in git_files(root):
        file = target / source.relative_to(root)
        file.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, file)


def check_json(root):
    for file in git_files(root, "*.json"):
        try:
            json.loads(file.read_text())
        except ValueError as error:
            yield f"{file.relative_to(root)}: {error}"


PIN = re.compile(r':repo\s+"(jlipworth/[^"]+)"(?:\s+:commit\s+"([0-9a-f]{40})")?')


def check_fork_pins(root):
    """forks.json and the recipes in the layers must agree."""
    manifest = json.loads((root / ".forks/forks.json").read_text())
    regex = json.loads((root / ".forks/renovate.json").read_text())["customManagers"][0]["matchStrings"][0]
    renovate = re.compile(regex.replace("(?<", "(?P<"))
    pins = collections.defaultdict(dict)
    for file in git_files(root, "layers/*packages.el"):
        text, rel = file.read_text(), str(file.relative_to(root))
        found = PIN.findall(text)
        for repo, commit in found:
            if not commit:
                yield f"{rel}: {repo} has no full :commit right after :repo"
            pins[repo][rel] = commit
        if len(found) != len(renovate.findall(text)):
            yield f"{rel}: Renovate does not recognize every fork pin"
    for repo, files in pins.items():
        if len(set(files.values())) > 1:
            yield f"{repo} is pinned to different commits: {files}"
    listed = {}
    for fork in manifest["forks"]:
        name = fork.get("fork") or fork.get("repo") or fork["name"]
        listed[name if "/" in name else f"jlipworth/{name}"] = set(fork["files"])
    for repo in sorted(set(pins) | set(listed)):
        if set(pins.get(repo, {})) != listed.get(repo, set()):
            yield (f"{repo}: forks.json lists {sorted(listed.get(repo, set()))}, "
                   f"but it is pinned in {sorted(pins.get(repo, {}))}")


def check_scripts(root):
    for file in git_files(root, "*.py"):
        try:
            compile(file.read_text(), str(file), "exec")
        except SyntaxError as error:
            yield f"{file.relative_to(root)}: {error}"
    for file in git_files(root):
        if file.stat().st_size > 200_000 or file.suffix in (".png", ".jpg", ".gif", ".el", ".org"):
            continue
        with file.open("rb") as stream:
            first = stream.readline(100)
        if match := re.match(rb"#!.*\b(ba|z)?sh\b", first):
            shell = "bash" if match.group(1) == b"ba" else "sh"
            if match.group(1) == b"z":
                continue
            result = subprocess.run([shell, "-n", str(file)], capture_output=True, text=True)
            if result.returncode:
                yield f"{file.relative_to(root)}: {result.stderr.strip()}"


def check_tools(root):
    """The own tests of the fork's tooling."""
    for command in (["python3", ".upstream/queue.py", "validate"], ["python3", ".upstream/test-queue.py"],
                    ["bash", ".forks/test-sync.sh"]):
        result = subprocess.run(command, cwd=root, capture_output=True, text=True, timeout=120)
        if result.returncode:
            yield f"{' '.join(command)}: " + " | ".join((result.stdout + result.stderr).splitlines()[-6:])


def check_elisp_files(root):
    for file in git_files(root, "layers/*.el", "core/*.el"):
        rel = str(file.relative_to(root))
        if "/libs/" in rel or "/local/" in rel or "/templates/" in rel:
            continue
        with file.open(errors="replace") as stream:
            if "lexical-binding:" not in stream.readline():
                yield f"{rel}: no lexical-binding cookie in the first line"


def check_conflict_markers(root):
    result = subprocess.run(["git", "grep", "-nE", "^(<<<<<<< |>>>>>>> )"], cwd=root, capture_output=True, text=True)
    yield from result.stdout.splitlines()


LINK = re.compile(r"\[\[(?:file:)?((?:\./|\.\./|/)?[^\]\[:#*]+\.(?:org|el|md|png|gif|jpg))(?:::[^\]]*)?\]")


def check_docs(root):
    """Links lead to files, and every layer is documented and listed."""
    for file in git_files(root, "*.org"):
        in_block = False
        for number, line in enumerate(file.read_text(errors="replace").splitlines(), 1):
            if re.match(r"\s*#\+begin_", line, re.I):
                in_block = True
            elif re.match(r"\s*#\+end_", line, re.I):
                in_block = False
            elif not in_block:
                for target in LINK.findall(line):
                    if not (file.parent / target).exists() and "~" not in target:
                        yield f"{file.relative_to(root)}:{number}: broken link to {target}"
    listing = (root / "layers/LAYERS.org").read_text()
    readmes = set(git_files(root, "layers/*README.org"))
    for packages in sorted((root / "layers").glob("+*/*/packages.el")):
        folder = packages.parent
        rel = folder.relative_to(root / "layers")
        readme = folder / "README.org"
        if readme not in readmes:
            yield f"layers/{rel}: no README.org"
        else:
            text = readme.read_text(errors="replace")
            for word in ("#+TITLE:", "#+TAGS:"):
                if word not in text:
                    yield f"layers/{rel}/README.org: no {word}"
            if f"{rel}/README.org" not in listing:
                yield f"layers/{rel} is not in LAYERS.org"


def check_layer_code(root):
    """Mistakes which only show when a feature is used."""
    owners = collections.defaultdict(set)
    for file in git_files(root, "layers/*.el"):
        rel, text = str(file.relative_to(root)), file.read_text(errors="replace")
        if "/local/" in rel:
            continue
        if file.name == "packages.el":
            for layer, package in re.findall(r"^\(defun ([\w+-]+)/init-([^ ()]+)", text, re.M):
                if layer != file.parent.name:
                    yield f"{rel}: {layer}/init-{package} is named after another layer and never runs"
                # The package must be in the list of the layer.
                listed = text.split(f"(defun {layer}/", 1)[0]
                if not re.search(rf"[(\s']{re.escape(package)}[\s)]", listed):
                    yield f"{rel}: {layer}/init-{package} never runs, the layer does not list {package}"


CHECKS = [check_json, check_fork_pins, check_scripts, check_tools, check_elisp_files,
          check_conflict_markers, check_docs, check_layer_code]


def run(report, root):
    for check in CHECKS:
        name = check.__name__.removeprefix("check_").replace("_", " ")
        found = list(check(pathlib.Path(root)))
        for text in found:
            report.fail(name, text)
        if not found:
            report.ok(name)


if __name__ == "__main__":
    sys.exit("use .fork-ci/run static")
