"""Compares the ids of the catalog with an earlier commit, so that an entry cannot go away unnoticed.

Nothing else sees a deleted entry whose operations and screens another capability has too.
"""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

from .facts import Facts
from .problem import Problem, ToolError
from .tree import CAPABILITIES, CONFIG


def ids_at(root: Path, commit: str) -> dict[str, str]:
    """The ids of the catalog in a commit, each with its file."""
    command = ["git", "-C", str(root), "grep", "--no-color", "--no-line-number", "--no-column", "--full-name",
               "-E", r"^[[:space:]]*id[[:space:]]*=", commit, "--", f":/{CAPABILITIES}"]
    found = subprocess.run(command, capture_output=True, text=True, encoding="utf-8")
    if found.returncode > 1 or found.stderr:  # 1 means that the commit has no catalog
        raise ToolError(f"The catalog of the commit {commit} cannot be read, so nobody knows whether an entry is gone: {found.stderr.strip()}\n"
                        "Name a commit that git has here. In CI the checkout needs enough history.")
    entries = re.findall(rf"""^{re.escape(commit)}:([^:]+):\s*id\s*=\s*["']([^"']*)["']""", found.stdout, re.M)
    if len(entries) != len(found.stdout.splitlines()):
        raise ToolError(f"The ids in the catalog of the commit {commit} cannot be read.")
    return {identifier: path for path, identifier in entries}


def gone(facts: Facts, before: dict[str, str]) -> list[Problem]:
    here = {c.id for c in facts.catalog.capabilities} | facts.config.removed.keys()
    return [Problem("E-ID-GONE", path, 0, f"The capability {identifier} was here before this change, and it is gone.",
                    "If an app still does this, put the entry back. If no app does it any more, or it has another id now, "
                    f'write that under [removed] in {CONFIG}:\n  "{identifier}" = "the reason, or the new id"')
            for identifier, path in sorted(before.items()) if identifier not in here]
