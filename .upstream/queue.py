#!/usr/bin/env python3
"""Manage held-back and in-flight upstream PRs across Spacemacs and forks.

Queue items live as one JSON file per logical PR in .upstream/queue/<id>.json,
paired with per-repo WIP caps in .upstream/config.json. Commits are tracked by
exact subject (with SHAs as refreshable hints) so entries survive rebases of
`working` and fork `spacemacs-pin` branches.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any

VALID_STATUSES = (
    "queued",
    "needs-work",
    "draft",
    "open",
    "merged",
    "closed",
    "dropped",
    "fork-only",
)
VALID_PRIORITIES = ("P1", "P2", "P3")
PRIORITY_RANK = {p: i for i, p in enumerate(VALID_PRIORITIES)}
ACTIVE_PR_STATUSES = ("open", "draft")
TERMINAL_UNBLOCKING_STATUSES = ("merged",)

# Subjects on working that are fork-infrastructure housekeeping rather than
# upstream PR candidates.
HOUSEKEEPING_RE = re.compile(
    r"^(?:"
    r"chore(?:\([^)]*\))?:|"
    r"docs?:|"
    r"ci:|"
    r"gitignore:|"
    r"Update fork pins\b|"
    r"\[[^\]]+\]\s+(?:Pin|Retire)\b.*\bfork\b|"
    r"\[[^\]]+\]\s+Pin\b|"
    r"\[[^\]]+\]\s+Retire fork pin\b|"
    r"\[[^\]]+\]\s+Record the local\b|"
    r"\[[^\]]+\]\s+Map the fork\b|"
    r"\[docs?\]\s+"
    r")",
    re.IGNORECASE,
)


def repo_root() -> Path:
    return Path(__file__).resolve().parent.parent


def upstream_dir(root: Path | None = None) -> Path:
    return (root or repo_root()) / ".upstream"


def load_config(root: Path | None = None) -> dict[str, Any]:
    cfg_path = upstream_dir(root) / "config.json"
    with cfg_path.open("r", encoding="utf-8") as fh:
        return json.load(fh)


def queue_dir(root: Path | None = None) -> Path:
    return upstream_dir(root) / "queue"


def load_items(root: Path | None = None) -> list[tuple[Path, dict[str, Any]]]:
    qdir = queue_dir(root)
    if not qdir.exists():
        return []
    items: list[tuple[Path, dict[str, Any]]] = []
    for path in sorted(qdir.glob("*.json")):
        with path.open("r", encoding="utf-8") as fh:
            items.append((path, json.load(fh)))
    return items


def save_item(path: Path, item: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as fh:
        json.dump(item, fh, indent=2, ensure_ascii=False)
        fh.write("\n")


def run_cmd(cmd: list[str], cwd: Path | None = None) -> tuple[int, str, str]:
    proc = subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )
    return proc.returncode, proc.stdout, proc.stderr


def git_commits(
    repo_path: Path, rev_range: str
) -> list[tuple[str, str]]:
    """Return [(short_sha, subject), ...] oldest-first for rev_range."""
    rc, out, err = run_cmd(
        ["git", "log", "--reverse", "--format=%h%x09%s", rev_range],
        cwd=repo_path,
    )
    if rc != 0:
        raise RuntimeError(f"git log {rev_range} in {repo_path} failed: {err.strip()}")
    result: list[tuple[str, str]] = []
    for line in out.splitlines():
        if not line.strip():
            continue
        sha, _, subj = line.partition("\t")
        result.append((sha, subj))
    return result


def cap_for(config: dict[str, Any], target_repo: str) -> int:
    caps = config.get("caps", {})
    if target_repo in caps:
        return int(caps[target_repo])
    return int(config.get("defaultCap", 1))


def fetch_live_open_prs(author: str) -> dict[str, list[dict[str, Any]]]:
    """Query GitHub for all open PRs by author, grouped by owner/repo."""
    rc, out, err = run_cmd(
        [
            "gh",
            "search",
            "prs",
            "--author",
            author,
            "--state",
            "open",
            "--limit",
            "100",
            "--json",
            "repository,number,title,isDraft,url",
        ]
    )
    if rc != 0:
        raise RuntimeError(f"gh search prs failed: {err.strip()}")
    raw = json.loads(out or "[]")
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for pr in raw:
        repo_name = pr["repository"]["nameWithOwner"]
        grouped[repo_name].append(
            {
                "number": int(pr["number"]),
                "title": pr["title"],
                "isDraft": bool(pr.get("isDraft", False)),
                "url": pr["url"],
            }
        )
    for repo_name in grouped:
        grouped[repo_name].sort(key=lambda p: p["number"])
    return grouped


def fetch_pr_state(target_repo: str, number: int) -> dict[str, Any]:
    rc, out, err = run_cmd(
        [
            "gh",
            "pr",
            "view",
            str(number),
            "-R",
            target_repo,
            "--json",
            "state,isDraft,mergedAt,url,title",
        ]
    )
    if rc != 0:
        raise RuntimeError(
            f"gh pr view {number} -R {target_repo} failed: {err.strip()}"
        )
    return json.loads(out)


def validate_items(items: list[tuple[Path, dict[str, Any]]]) -> list[str]:
    errors: list[str] = []
    by_id: dict[str, dict[str, Any]] = {}
    required = ("id", "targetRepo", "title", "status", "priority", "source")

    for path, item in items:
        for field in required:
            if field not in item or item[field] in (None, ""):
                errors.append(f"{path.name}: missing required field '{field}'")
        item_id = item.get("id")
        if item_id:
            if path.stem != item_id:
                errors.append(
                    f"{path.name}: filename stem '{path.stem}' != id '{item_id}'"
                )
            if item_id in by_id:
                errors.append(f"{path.name}: duplicate id '{item_id}'")
            by_id[item_id] = item
        status = item.get("status")
        if status not in VALID_STATUSES:
            errors.append(
                f"{path.name}: invalid status '{status}' (valid: {', '.join(VALID_STATUSES)})"
            )
        priority = item.get("priority")
        if priority not in VALID_PRIORITIES:
            errors.append(
                f"{path.name}: invalid priority '{priority}' (valid: {', '.join(VALID_PRIORITIES)})"
            )
        if status in ACTIVE_PR_STATUSES and not item.get("pr"):
            errors.append(f"{path.name}: status '{status}' requires a 'pr' number")
        src = item.get("source")
        if isinstance(src, dict):
            if "repo" not in src:
                errors.append(f"{path.name}: source missing 'repo'")
            subjects = src.get("subjects")
            if subjects is not None and not isinstance(subjects, list):
                errors.append(f"{path.name}: source.subjects must be a list")
        else:
            errors.append(f"{path.name}: 'source' must be an object")

    # Check dependsOn targets and cycles
    for path, item in items:
        for dep in item.get("dependsOn") or []:
            if dep not in by_id:
                errors.append(f"{path.name}: dependsOn unknown id '{dep}'")

    visiting: set[str] = set()
    visited: set[str] = set()

    def dfs(node_id: str) -> None:
        if node_id in visited:
            return
        if node_id in visiting:
            errors.append(f"dependency cycle involving '{node_id}'")
            return
        visiting.add(node_id)
        for dep in by_id.get(node_id, {}).get("dependsOn") or []:
            if dep in by_id:
                dfs(dep)
        visiting.remove(node_id)
        visited.add(node_id)

    for node_id in sorted(by_id):
        dfs(node_id)

    return errors


def count_live_toward_cap(
    prs: list[dict[str, Any]], count_drafts: bool
) -> int:
    if count_drafts:
        return len(prs)
    return sum(1 for pr in prs if not pr.get("isDraft"))


def build_offline_open_prs(
    items: list[tuple[Path, dict[str, Any]]]
) -> dict[str, list[dict[str, Any]]]:
    grouped: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for _, item in items:
        if item["status"] in ACTIVE_PR_STATUSES and item.get("pr"):
            grouped[item["targetRepo"]].append(
                {
                    "number": int(item["pr"]),
                    "title": item["title"],
                    "isDraft": item["status"] == "draft",
                    "url": f"https://github.com/{item['targetRepo']}/pull/{item['pr']}",
                }
            )
    return grouped


def compute_readiness(
    config: dict[str, Any],
    items: list[tuple[Path, dict[str, Any]]],
    open_prs_by_repo: dict[str, list[dict[str, Any]]],
    repo_filter: str | None = None,
) -> dict[str, Any]:
    by_id = {item["id"]: item for _, item in items}
    count_drafts = bool(config.get("countDraftsTowardCap", True))

    repos: set[str] = set(config.get("caps", {}).keys())
    for _, item in items:
        repos.add(item["targetRepo"])
    if repo_filter:
        repos = {r for r in repos if r == repo_filter}

    capacity: dict[str, dict[str, Any]] = {}
    for repo in sorted(repos):
        prs = open_prs_by_repo.get(repo, [])
        cap = cap_for(config, repo)
        used = count_live_toward_cap(prs, count_drafts)
        capacity[repo] = {
            "cap": cap,
            "open": used,
            "slots": max(0, cap - used),
            "prs": prs,
        }

    ready: list[dict[str, Any]] = []
    waiting: list[tuple[dict[str, Any], list[str]]] = []
    needs_work: list[dict[str, Any]] = []
    active: list[dict[str, Any]] = []

    for _, item in items:
        repo = item["targetRepo"]
        if repo_filter and repo != repo_filter:
            continue
        status = item["status"]
        if status in ACTIVE_PR_STATUSES:
            active.append(item)
            continue
        if status == "needs-work":
            needs_work.append(item)
            continue
        if status != "queued":
            continue

        blockers: list[str] = []
        for dep_id in item.get("dependsOn") or []:
            dep = by_id.get(dep_id)
            if not dep:
                blockers.append(f"missing dep: {dep_id}")
            elif dep["status"] not in TERMINAL_UNBLOCKING_STATUSES:
                pr_hint = f" (#{dep['pr']})" if dep.get("pr") else ""
                blockers.append(f"depends on {dep_id} [{dep['status']}{pr_hint}]")
        cap_info = capacity[repo]
        if cap_info["slots"] <= 0:
            blockers.append(f"at cap ({cap_info['open']}/{cap_info['cap']})")

        if blockers:
            waiting.append((item, blockers))
        else:
            ready.append(item)

    sort_key = lambda it: (PRIORITY_RANK.get(it["priority"], 99), it["targetRepo"], it["id"])
    ready.sort(key=sort_key)
    waiting.sort(key=lambda pair: sort_key(pair[0]))
    needs_work.sort(key=sort_key)
    active.sort(key=sort_key)

    return {
        "capacity": capacity,
        "ready": ready,
        "waiting": waiting,
        "needs_work": needs_work,
        "active": active,
    }


def detect_pr_transitions(
    items: list[tuple[Path, dict[str, Any]]],
    live_open_prs: dict[str, list[dict[str, Any]]],
) -> list[tuple[Path, dict[str, Any], str, str]]:
    """Return [(path, item, new_status, detail), ...] for active items that changed on GitHub."""
    live_lookup: dict[tuple[str, int], dict[str, Any]] = {}
    for repo, prs in live_open_prs.items():
        for pr in prs:
            live_lookup[(repo, int(pr["number"]))] = pr

    transitions: list[tuple[Path, dict[str, Any], str, str]] = []
    for path, item in items:
        if item["status"] not in ACTIVE_PR_STATUSES or not item.get("pr"):
            continue
        repo = item["targetRepo"]
        num = int(item["pr"])
        live = live_lookup.get((repo, num))
        if live is not None:
            new_status = "draft" if live["isDraft"] else "open"
            if new_status != item["status"]:
                transitions.append(
                    (path, item, new_status, f"{repo}#{num}: {item['status']} -> {new_status}")
                )
            continue

        # Not in open list: check whether merged or closed
        info = fetch_pr_state(repo, num)
        gh_state = info.get("state", "").upper()
        if gh_state == "MERGED":
            transitions.append(
                (path, item, "merged", f"{repo}#{num}: {item['status']} -> merged")
            )
        elif gh_state == "CLOSED":
            transitions.append(
                (path, item, "closed", f"{repo}#{num}: {item['status']} -> closed")
            )
        elif gh_state == "OPEN":
            new_status = "draft" if info.get("isDraft") else "open"
            if new_status != item["status"]:
                transitions.append(
                    (path, item, new_status, f"{repo}#{num}: {item['status']} -> {new_status}")
                )
    return transitions


def cmd_status(args: argparse.Namespace, root: Path) -> int:
    config = load_config(root)
    items = load_items(root)
    errors = validate_items(items)
    if errors:
        print("Validation errors:", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1

    transitions: list[tuple[Path, dict[str, Any], str, str]] = []
    if args.offline:
        open_prs = build_offline_open_prs(items)
    else:
        open_prs = fetch_live_open_prs(config["author"])
        transitions = detect_pr_transitions(items, open_prs)

    state = compute_readiness(config, items, open_prs, args.repo)

    if args.json:
        payload = {
            "offline": args.offline,
            "capacity": state["capacity"],
            "ready": state["ready"],
            "waiting": [
                {"item": it, "blockers": bl} for it, bl in state["waiting"]
            ],
            "needsWork": state["needs_work"],
            "active": state["active"],
            "prTransitions": [
                {"id": it["id"], "newStatus": ns, "detail": det}
                for _, it, ns, det in transitions
            ],
        }
        print(json.dumps(payload, indent=2))
        return 0

    mode = "offline (queue metadata)" if args.offline else f"live GitHub ({config['author']})"
    print(f"Upstream PR Queue Status [{mode}]")
    print()

    print("## Capacity by target repo")
    print(f"{'Repo':<32} {'Open/Cap':<9} {'Slots':<6} Open PRs")
    print("-" * 80)
    for repo, info in state["capacity"].items():
        pr_str = ", ".join(
            f"#{p['number']}{'(draft)' if p['isDraft'] else ''}" for p in info["prs"]
        ) or "-"
        print(f"{repo:<32} {info['open']}/{info['cap']:<7} {info['slots']:<6} {pr_str}")

    if transitions:
        print()
        print("## PR state changes detected (run `sync-prs --apply` to update)")
        for _, it, _, detail in transitions:
            print(f"  - {it['id']}: {detail}")

    print()
    print(f"## Ready to submit now ({len(state['ready'])})")
    if not state["ready"]:
        print("  (none — all queued items are blocked by WIP caps or dependencies)")
    else:
        for it in state["ready"]:
            issues = (
                f" [issues: {', '.join('#' + str(i) for i in it['upstreamIssues'])}]"
                if it.get("upstreamIssues")
                else ""
            )
            print(f"  - [{it['priority']}] {it['id']} ({it['targetRepo']}): {it['title']}{issues}")

    print()
    print(f"## Queued / waiting ({len(state['waiting'])})")
    if not state["waiting"]:
        print("  (none)")
    else:
        for it, blockers in state["waiting"]:
            print(
                f"  - [{it['priority']}] {it['id']} ({it['targetRepo']}): {it['title']}"
                f"  -- {'; '.join(blockers)}"
            )

    if state["needs_work"]:
        print()
        print(f"## Held / needs work ({len(state['needs_work'])})")
        for it in state["needs_work"]:
            print(f"  - [{it['priority']}] {it['id']} ({it['targetRepo']}): {it['title']}")

    return 0


def cmd_next(args: argparse.Namespace, root: Path) -> int:
    config = load_config(root)
    items = load_items(root)
    open_prs = (
        build_offline_open_prs(items)
        if args.offline
        else fetch_live_open_prs(config["author"])
    )
    state = compute_readiness(config, items, open_prs, args.repo)
    candidates = state["ready"][: args.limit]
    if args.json:
        print(json.dumps(candidates, indent=2))
        return 0
    if not candidates:
        print("No unblocked PRs with an open slot.")
        return 0
    for it in candidates:
        print(f"[{it['priority']}] {it['id']} -> {it['targetRepo']} ({it.get('targetBase', 'master')})")
        print(f"  Title:   {it['title']}")
        src = it["source"]
        print(f"  Source:  {src.get('repo')} ({src.get('branch', '-')})")
        if src.get("subjects"):
            print(f"  Commits: {len(src['subjects'])}")
            for subj in src["subjects"][:5]:
                print(f"    - {subj}")
            if len(src["subjects"]) > 5:
                print(f"    ... (+{len(src['subjects']) - 5} more)")
        if it.get("upstreamIssues"):
            print(f"  Issues:  {', '.join('#' + str(i) for i in it['upstreamIssues'])}")
        if it.get("notes"):
            print(f"  Notes:   {it['notes']}")
    return 0


def cmd_sync_prs(args: argparse.Namespace, root: Path) -> int:
    config = load_config(root)
    items = load_items(root)
    live_open = fetch_live_open_prs(config["author"])
    transitions = detect_pr_transitions(items, live_open)
    if not transitions:
        print("All active queue items match GitHub PR state.")
        return 0
    for path, item, new_status, detail in transitions:
        print(f"{'APPLY' if args.apply else 'DRY-RUN'}: {item['id']} ({detail})")
        if args.apply:
            item["status"] = new_status
            save_item(path, item)
    if not args.apply:
        print("Re-run with --apply to write changes.")
    return 0


def resolve_local_fork(src: dict[str, Any]) -> tuple[Path | None, str | None]:
    local_path = src.get("localPath")
    if not local_path:
        return None, None
    p = Path(os.path.expanduser(local_path))
    if not (p / ".git").exists():
        return None, None
    branch = src.get("branch") or "HEAD"
    base = src.get("baseRef") or "upstream/master"
    return p, f"{base}..{branch}"


def cmd_reconcile(args: argparse.Namespace, root: Path) -> int:
    items = load_items(root)
    errors = validate_items(items)
    if errors:
        print("Validation errors:", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1

    base_ref = args.base
    head_ref = args.head
    spacemacs_commits = git_commits(root, f"{base_ref}..{head_ref}")
    subj_to_shas: dict[str, list[str]] = defaultdict(list)
    for sha, subj in spacemacs_commits:
        subj_to_shas[subj].append(sha)

    tracked_spacemacs_subjects: set[str] = set()
    updated_items = 0
    missing_items: list[tuple[str, list[str]]] = []

    for path, item in items:
        src = item["source"]
        subjects: list[str] = list(src.get("subjects") or [])
        if not subjects:
            continue

        if src.get("repo") == "spacemacs":
            tracked_spacemacs_subjects.update(subjects)
            if item["status"] in ("merged", "dropped", "closed"):
                continue
            new_shas: list[str] = []
            missing: list[str] = []
            for subj in subjects:
                matches = subj_to_shas.get(subj)
                if matches:
                    new_shas.append(matches[-1])
                else:
                    missing.append(subj)
            if missing:
                missing_items.append((item["id"], missing))
            elif new_shas != (src.get("shas") or []):
                print(
                    f"{'UPDATE' if args.apply else 'STALE-SHA'}: {item['id']} "
                    f"{src.get('shas')} -> {new_shas}"
                )
                updated_items += 1
                if args.apply:
                    src["shas"] = new_shas
                    save_item(path, item)
        else:
            fork_path, rev_range = resolve_local_fork(src)
            if not fork_path or not rev_range:
                continue
            if item["status"] in ("merged", "dropped", "closed"):
                continue
            try:
                fork_commits = git_commits(fork_path, rev_range)
            except RuntimeError as exc:
                print(f"WARN: {item['id']}: {exc}")
                continue
            fmap: dict[str, list[str]] = defaultdict(list)
            for sha, subj in fork_commits:
                fmap[subj].append(sha)
            new_shas = []
            missing = []
            for subj in subjects:
                matches = fmap.get(subj)
                if matches:
                    new_shas.append(matches[-1])
                else:
                    missing.append(subj)
            if missing:
                missing_items.append((item["id"], missing))
            elif new_shas != (src.get("shas") or []):
                print(
                    f"{'UPDATE' if args.apply else 'STALE-SHA'}: {item['id']} "
                    f"{src.get('shas')} -> {new_shas}"
                )
                updated_items += 1
                if args.apply:
                    src["shas"] = new_shas
                    save_item(path, item)

    # Identify untracked candidate commits on develop..working
    untracked_by_tag: dict[str, list[tuple[str, str]]] = defaultdict(list)
    untracked_count = 0
    for sha, subj in spacemacs_commits:
        if subj in tracked_spacemacs_subjects:
            continue
        if HOUSEKEEPING_RE.match(subj):
            continue
        m = re.match(r"^\[([^\]]+)\]", subj)
        tag = m.group(1) if m else "other"
        untracked_by_tag[tag].append((sha, subj))
        untracked_count += 1

    print(
        f"Reconciled {len(items)} queue items against {base_ref}..{head_ref} "
        f"({len(spacemacs_commits)} commits)."
    )
    if updated_items and not args.apply:
        print(f"  {updated_items} item(s) have rebased SHAs (run with --apply to refresh).")
    if missing_items:
        print()
        print("## Queue items with commits missing from branch (landed upstream or reworded?)")
        for item_id, miss in missing_items:
            print(f"  - {item_id}:")
            for subj in miss:
                print(f"      * {subj}")

    if untracked_count:
        print()
        print(f"## Untracked non-housekeeping commits on {base_ref}..{head_ref} ({untracked_count})")
        for tag in sorted(untracked_by_tag):
            commits = untracked_by_tag[tag]
            if args.verbose:
                print(f"  [{tag}] ({len(commits)}):")
                for sha, subj in commits:
                    print(f"    {sha} {subj}")
            else:
                print(f"  [{tag}]: {len(commits)} commit(s) (pass --verbose to list)")
    else:
        print("  All non-housekeeping commits are accounted for.")
    return 0


def cmd_add(args: argparse.Namespace, root: Path) -> int:
    path = queue_dir(root) / f"{args.id}.json"
    if path.exists() and not args.overwrite:
        print(f"Error: {path} already exists (use --overwrite to replace)", file=sys.stderr)
        return 1

    subjects = list(args.subject or [])
    shas = list(args.sha or [])

    if args.source_repo == "spacemacs" and shas and not subjects:
        for sha in shas:
            rc, out, err = run_cmd(["git", "log", "-1", "--format=%s", sha], cwd=root)
            if rc != 0:
                print(f"Error resolving {sha}: {err.strip()}", file=sys.stderr)
                return 1
            subjects.append(out.strip())

    src: dict[str, Any] = {
        "repo": args.source_repo,
        "branch": args.source_branch,
        "subjects": subjects,
        "shas": shas,
    }
    if args.local_path:
        src["localPath"] = args.local_path
    if args.base_ref:
        src["baseRef"] = args.base_ref

    item: dict[str, Any] = {
        "id": args.id,
        "targetRepo": args.target_repo,
        "targetBase": args.target_base,
        "title": args.title,
        "status": args.status,
        "priority": args.priority,
        "dependsOn": list(args.depends_on or []),
        "source": src,
        "upstreamIssues": [int(i) for i in (args.issue or [])],
        "pr": args.pr,
        "tracking": args.tracking,
        "notes": args.notes or "",
    }
    save_item(path, item)
    errors = validate_items(load_items(root))
    if errors:
        path.unlink(missing_ok=True)
        for e in errors:
            print(f"Validation error: {e}", file=sys.stderr)
        return 1
    print(f"Wrote {path.relative_to(root)}")
    return 0


def cmd_set(args: argparse.Namespace, root: Path) -> int:
    path = queue_dir(root) / f"{args.id}.json"
    if not path.exists():
        print(f"Error: queue item '{args.id}' not found", file=sys.stderr)
        return 1
    with path.open("r", encoding="utf-8") as fh:
        item = json.load(fh)
    if args.status is not None:
        item["status"] = args.status
    if args.priority is not None:
        item["priority"] = args.priority
    if args.pr is not None:
        item["pr"] = None if args.pr == 0 else args.pr
    if args.notes is not None:
        item["notes"] = args.notes
    if args.append_note is not None:
        item["notes"] = (item.get("notes") + " " + args.append_note).strip()
    save_item(path, item)
    errors = validate_items(load_items(root))
    if errors:
        for e in errors:
            print(f"Validation error: {e}", file=sys.stderr)
        return 1
    print(f"Updated {path.relative_to(root)} (status={item['status']}, pr={item.get('pr')})")
    return 0


def cmd_validate(_args: argparse.Namespace, root: Path) -> int:
    config = load_config(root)
    if not config.get("author"):
        print("Validation error: config.json missing 'author'", file=sys.stderr)
        return 1
    items = load_items(root)
    errors = validate_items(items)
    if errors:
        for e in errors:
            print(f"Validation error: {e}", file=sys.stderr)
        return 1
    print(f"OK: {len(items)} queue item(s) valid.")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Track and manage held-back upstream PRs with per-repo WIP caps."
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=None,
        help="Override repository root (defaults to parent of .upstream/)",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_status = sub.add_parser("status", help="Show per-repo WIP caps, open slots, and queue.")
    p_status.add_argument("--offline", action="store_true", help="Do not call gh; use queue metadata.")
    p_status.add_argument("--repo", help="Filter to a single targetRepo (owner/repo).")
    p_status.add_argument("--json", action="store_true", help="Emit JSON output.")

    p_next = sub.add_parser("next", help="Show the highest-priority unblocked ready PR(s).")
    p_next.add_argument("--offline", action="store_true", help="Do not call gh; use queue metadata.")
    p_next.add_argument("--repo", help="Filter to a single targetRepo (owner/repo).")
    p_next.add_argument("--limit", type=int, default=5, help="Max candidates to display.")
    p_next.add_argument("--json", action="store_true", help="Emit JSON output.")

    p_sync = sub.add_parser("sync-prs", help="Sync open/draft queue items against GitHub PR state.")
    p_sync.add_argument("--apply", action="store_true", help="Write status updates to queue files.")

    p_rec = sub.add_parser("reconcile", help="Reconcile queue subjects/SHAs against git branches.")
    p_rec.add_argument("--base", default="develop", help="Spacemacs base ref (default: develop).")
    p_rec.add_argument("--head", default="HEAD", help="Spacemacs head ref (default: HEAD).")
    p_rec.add_argument("--apply", action="store_true", help="Write refreshed SHAs to queue files.")
    p_rec.add_argument("--verbose", "-v", action="store_true", help="List every untracked commit.")

    p_add = sub.add_parser("add", help="Add a new item to .upstream/queue/<id>.json.")
    p_add.add_argument("id", help="Unique slug ID (used as filename).")
    p_add.add_argument("--target-repo", required=True, help="Upstream repo (owner/repo).")
    p_add.add_argument("--target-base", default="develop", help="Upstream base branch.")
    p_add.add_argument("--title", required=True, help="Proposed PR title.")
    p_add.add_argument("--status", default="queued", choices=VALID_STATUSES)
    p_add.add_argument("--priority", default="P2", choices=VALID_PRIORITIES)
    p_add.add_argument("--depends-on", action="append", help="Dependent queue item id (repeatable).")
    p_add.add_argument("--source-repo", default="spacemacs", help="'spacemacs' or fork owner/repo.")
    p_add.add_argument("--source-branch", default="working", help="Source branch name.")
    p_add.add_argument("--local-path", help="Local checkout path for external forks.")
    p_add.add_argument("--base-ref", help="Upstream base ref in external fork (default upstream/master).")
    p_add.add_argument("--subject", action="append", help="Exact commit subject (repeatable).")
    p_add.add_argument("--sha", action="append", help="Commit SHA hint (repeatable).")
    p_add.add_argument("--issue", action="append", help="Upstream issue number (repeatable).")
    p_add.add_argument("--pr", type=int, default=None, help="Upstream PR number if already open/draft.")
    p_add.add_argument("--tracking", default=None, help="Tracking issue ref (e.g. jlipworth/spacemacs#62).")
    p_add.add_argument("--notes", default="", help="Free-form notes, benchmarks, or cautions.")
    p_add.add_argument("--overwrite", action="store_true", help="Overwrite existing item.")

    p_set = sub.add_parser("set", help="Update status/PR/priority/notes on a queue item.")
    p_set.add_argument("id", help="Queue item id.")
    p_set.add_argument("--status", choices=VALID_STATUSES)
    p_set.add_argument("--priority", choices=VALID_PRIORITIES)
    p_set.add_argument("--pr", type=int, help="PR number (pass 0 to clear).")
    p_set.add_argument("--notes", help="Replace notes.")
    p_set.add_argument("--append-note", help="Append to notes.")

    sub.add_parser("validate", help="Validate config.json and all queue files.")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    root = args.root.resolve() if args.root else repo_root()

    handlers = {
        "status": cmd_status,
        "next": cmd_next,
        "sync-prs": cmd_sync_prs,
        "reconcile": cmd_reconcile,
        "add": cmd_add,
        "set": cmd_set,
        "validate": cmd_validate,
    }
    return handlers[args.command](args, root)


if __name__ == "__main__":
    raise SystemExit(main())
