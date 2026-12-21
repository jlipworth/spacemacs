#!/usr/bin/env python3
"""Unit tests for .upstream/queue.py (isolated temp repos, no network)."""

from __future__ import annotations

import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).resolve().parent / "queue.py"
SPEC = importlib.util.spec_from_file_location("upstream_queue", MODULE_PATH)
assert SPEC and SPEC.loader
uq = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(uq)


def git(cwd: Path, *args: str) -> str:
    proc = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=True,
    )
    return proc.stdout.strip()


class QueueTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        (self.root / ".upstream" / "queue").mkdir(parents=True)
        (self.root / ".upstream" / "config.json").write_text(
            json.dumps(
                {
                    "author": "tester",
                    "defaultCap": 1,
                    "countDraftsTowardCap": True,
                    "caps": {"upstream/repo": 2, "ext/pkg": 1, "fsf/elpa-pkg": 2},
                }
            ),
            encoding="utf-8",
        )

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def write_item(self, item: dict) -> Path:
        p = self.root / ".upstream" / "queue" / f"{item['id']}.json"
        uq.save_item(p, item)
        return p

    def test_capacity_dependency_and_issue_kind(self) -> None:
        self.write_item(
            {
                "id": "pr-open-1",
                "targetRepo": "upstream/repo",
                "targetBase": "develop",
                "title": "Open 1",
                "status": "open",
                "priority": "P1",
                "dependsOn": [],
                "source": {"repo": "spacemacs", "branch": "working", "subjects": ["s1"]},
                "pr": 10,
            }
        )
        self.write_item(
            {
                "id": "pr-ready",
                "targetRepo": "upstream/repo",
                "targetBase": "develop",
                "title": "Ready bugfix",
                "status": "queued",
                "priority": "P1",
                "dependsOn": [],
                "source": {"repo": "spacemacs", "branch": "working", "subjects": ["s2"]},
                "pr": None,
            }
        )
        self.write_item(
            {
                "id": "pr-blocked-dep",
                "targetRepo": "upstream/repo",
                "targetBase": "develop",
                "title": "Follow-up",
                "status": "queued",
                "priority": "P2",
                "dependsOn": ["pr-open-1"],
                "source": {"repo": "spacemacs", "branch": "working", "subjects": ["s3"]},
                "pr": None,
            }
        )
        self.write_item(
            {
                "id": "ext-draft",
                "targetRepo": "ext/pkg",
                "targetBase": "master",
                "title": "Draft 1",
                "status": "draft",
                "priority": "P2",
                "dependsOn": [],
                "source": {"repo": "me/pkg", "branch": "feat", "subjects": ["e1"]},
                "pr": 99,
            }
        )
        self.write_item(
            {
                "id": "ext-queued",
                "targetRepo": "ext/pkg",
                "targetBase": "master",
                "title": "Queued 2",
                "status": "queued",
                "priority": "P2",
                "dependsOn": ["ext-draft"],
                "source": {"repo": "me/pkg", "branch": "feat", "subjects": ["e2"]},
                "pr": None,
            }
        )
        self.write_item(
            {
                "id": "fsf-issue-1",
                "kind": "issue",
                "targetRepo": "fsf/elpa-pkg",
                "targetBase": "master",
                "title": "FSF bug report",
                "status": "open",
                "priority": "P1",
                "dependsOn": [],
                "source": {"repo": "me/elpa-pkg", "branch": "spacemacs-pin", "subjects": []},
                "issue": 42,
            }
        )
        self.write_item(
            {
                "id": "closed-pr",
                "targetRepo": "upstream/repo",
                "targetBase": "develop",
                "title": "Needs shorter PR",
                "status": "closed",
                "priority": "P2",
                "dependsOn": [],
                "source": {"repo": "me/other", "branch": "fix", "subjects": []},
                "pr": 26,
            }
        )

        cfg = uq.load_config(self.root)
        items = uq.load_items(self.root)
        self.assertEqual(uq.validate_items(items), [])
        open_entries = uq.build_offline_open(items)
        state = uq.compute_readiness(cfg, items, open_entries)

        self.assertEqual(state["capacity"]["upstream/repo"]["slots"], 1)
        self.assertEqual(state["capacity"]["ext/pkg"]["slots"], 0)
        self.assertEqual(state["capacity"]["fsf/elpa-pkg"]["open"], 1)
        self.assertEqual(state["capacity"]["fsf/elpa-pkg"]["slots"], 1)
        self.assertEqual([it["id"] for it in state["ready"]], ["pr-ready"])
        self.assertEqual([it["id"] for it in state["closed_resubmit"]], ["closed-pr"])

        # Once ext-draft merges, ext-queued becomes ready
        self.assertEqual(
            uq.main(["--root", str(self.root), "set", "ext-draft", "--status", "merged"]), 0
        )
        items2 = uq.load_items(self.root)
        state2 = uq.compute_readiness(cfg, items2, uq.build_offline_open(items2))
        self.assertEqual([it["id"] for it in state2["ready"]], ["pr-ready", "ext-queued"])

    def test_validation_catches_cycles_and_missing_numbers(self) -> None:
        self.write_item(
            {
                "id": "a",
                "targetRepo": "upstream/repo",
                "title": "A",
                "status": "queued",
                "priority": "P1",
                "dependsOn": ["b"],
                "source": {"repo": "spacemacs", "subjects": []},
            }
        )
        self.write_item(
            {
                "id": "b",
                "targetRepo": "upstream/repo",
                "title": "B",
                "status": "open",
                "priority": "P1",
                "dependsOn": ["a"],
                "source": {"repo": "spacemacs", "subjects": []},
            }
        )
        self.write_item(
            {
                "id": "c",
                "kind": "issue",
                "targetRepo": "fsf/elpa-pkg",
                "title": "C",
                "status": "open",
                "priority": "P1",
                "dependsOn": [],
                "source": {"repo": "me/elpa-pkg", "subjects": []},
            }
        )
        errors = uq.validate_items(uq.load_items(self.root))
        self.assertTrue(any("cycle" in e for e in errors))
        self.assertTrue(any("requires a 'pr' number" in e for e in errors))
        self.assertTrue(any("requires an 'issue' number" in e for e in errors))

    def test_reconcile_refreshes_rebased_sha_and_detects_missing(self) -> None:
        git(self.root, "init", "-b", "develop")
        git(self.root, "config", "user.name", "Test")
        git(self.root, "config", "user.email", "test@example.com")
        (self.root / "base.txt").write_text("base\n", encoding="utf-8")
        git(self.root, "add", "base.txt")
        git(self.root, "commit", "-m", "base commit")

        git(self.root, "checkout", "-b", "working")
        (self.root / "a.txt").write_text("a\n", encoding="utf-8")
        git(self.root, "add", "a.txt")
        git(self.root, "commit", "-m", "[layer] Fix foo")
        sha_a = git(self.root, "rev-parse", "--short", "HEAD")

        (self.root / "b.txt").write_text("b\n", encoding="utf-8")
        git(self.root, "add", "b.txt")
        git(self.root, "commit", "-m", "[layer] Untracked improvement")

        self.write_item(
            {
                "id": "fix-foo",
                "targetRepo": "upstream/repo",
                "targetBase": "develop",
                "title": "[layer] Fix foo",
                "status": "queued",
                "priority": "P1",
                "dependsOn": [],
                "source": {
                    "repo": "spacemacs",
                    "branch": "working",
                    "subjects": ["[layer] Fix foo"],
                    "shas": ["deadbeef"],
                },
                "pr": None,
            }
        )
        self.assertEqual(
            uq.main(
                ["--root", str(self.root), "reconcile", "--base", "develop", "--head", "working", "--apply"]
            ),
            0,
        )
        updated = json.loads((self.root / ".upstream/queue/fix-foo.json").read_text(encoding="utf-8"))
        self.assertEqual(updated["source"]["shas"], [sha_a])


if __name__ == "__main__":
    unittest.main()
