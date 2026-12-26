#!/usr/bin/env python3
"""Checks that the Android and the Apple apps can do the same things. apps/parity/README.md explains it."""

from __future__ import annotations

import argparse
import os
import re
import sys
from datetime import UTC, date, datetime
from pathlib import Path

sys.dont_write_bytecode = True

from checker.config import PLATFORMS, read_config  # noqa: E402
from checker.facts import Facts, gather  # noqa: E402
from checker.github import issue_states  # noqa: E402
from checker.history import gone, ids_at  # noqa: E402
from checker.problem import ToolError, ordered  # noqa: E402
from checker.report import markdown  # noqa: E402
from checker.rules import check, closed_issues, ending, release  # noqa: E402
from checker.selftest import selftest  # noqa: E402
from checker.text_rules import new_entry  # noqa: E402
from checker.texts import android_sha  # noqa: E402
from checker.tree import CONFIG, STRINGS, Tree  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]


def today() -> date:
    """The same day for everybody, whatever the time zone of the machine is."""
    return datetime.now(UTC).date()


def load(root: Path) -> Tree:
    try:
        return Tree.load(root, read_config((root / CONFIG).read_text("utf-8")).directories)
    except OSError as error:
        raise ToolError(f"Cannot read {error.filename}: {error.strerror}.") from error


def run_check(facts: Facts, args: argparse.Namespace) -> int:
    problems = check(facts)
    if args.release:
        problems += release(facts, args.release)
    if args.base:
        problems += gone(facts, ids_at(args.root, args.base))
    if args.online:
        problems += closed_issues(facts, issue_states)
    for problem in ordered(problems):
        print(problem, end="\n\n")
    for day, name, place in ending(facts):
        if os.environ.get("GITHUB_ACTIONS") == "true":
            file, line = place.rsplit(":", 1)
            print(f"::warning file={file},line={line},title=Parity exception::{name} ends on {day}. After that day the check fails.")
        else:
            print(f"warning: the exception {name} ends on {day} ({place}).")
    print(f"{len(facts.catalog.capabilities)} capabilities")
    for platform in facts.platforms:
        counts = facts.counts(platform.name)
        states = ", ".join(f"{len(facts.with_status(platform.name, status))} {status}" for status in ("done", "pending", "exception"))
        print(f"  {platform.name}: {states}; {counts['call_sites']} calls of {counts['operations']} operations, "
              f"{counts['texts']} texts, {counts['routes']} screens")
    vectors = facts.vectors
    states = ", ".join(f"{len(vectors.entries) - len(vectors.waiting(name))} done on {name}" for name in PLATFORMS)
    print(f"{len(vectors.cases)} vector files with {sum(vectors.cases.values())} cases: {states}")
    states = ", ".join(f"{sum(s.sides[name].status == 'done' for s in facts.catalog.scenarios if name in s.sides)} done on {name}" for name in PLATFORMS)
    print(f"{len(facts.catalog.scenarios)} scenarios: {states}")
    if problems:
        print(f"parity: {len(problems)} {'problem' if len(problems) == 1 else 'problems'}. apps/parity/README.md explains each code.")
        return 1
    print("parity: ok")
    return 0


def run_operations(facts: Facts, args: argparse.Namespace) -> int:
    calls = facts.calls[args.platform]
    if calls.problems:
        for problem in ordered(calls.problems):
            print(problem, file=sys.stderr, end="\n\n")
        return 1
    print("\n".join(calls.operations))
    return 0


def run_strings(facts: Facts, args: argparse.Namespace, root: Path) -> int:
    """Writes the current Android texts into a wording entry, which says that somebody read them."""
    key = args.accept
    if key not in facts.texts["android"].keys():
        raise ToolError(f'Android has no text "{key}".')
    entry = next((e for e in facts.catalog.strings if (e.table, e.key) == ("wording", key)), None)
    if not entry:
        print(f"{STRINGS} has no [[wording]] entry for {key}. Add this one and write the reason and the issue:\n\n{new_entry(facts, 'wording', key)}")
        return 1
    sha = android_sha(facts.texts["android"], key, facts.config.languages)
    lines = facts.tree.files[STRINGS].split("\n")
    end = next((n for n in range(entry.line, len(lines)) if lines[n].lstrip().startswith("[")), len(lines))
    for n in range(entry.line, end):
        if re.match(r"\s*android_sha\s*=", lines[n]):
            lines[n] = f'android_sha = "{sha}"'
            break
    else:
        lines.insert(entry.line, f'android_sha = "{sha}"')
    (root / STRINGS).write_text("\n".join(lines), "utf-8")
    print(f'{STRINGS}: {key} is accepted with android_sha = "{sha}".')
    return 0


def arguments(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="the repository (default: the one of this file)")
    parser.add_argument("--today", type=date.fromisoformat, default=today(), help="the date for the exceptions (default: today, in UTC)")
    commands = parser.add_subparsers(dest="command", required=True)
    command = commands.add_parser("check", help="compare both platforms with the catalog")
    command.add_argument("--release", choices=PLATFORMS, help="also fail on every pending entry of this platform")
    command.add_argument("--base", metavar="COMMIT", help="also fail when a capability of this commit is gone, as in --base origin/master")
    command.add_argument("--online", action="store_true", help="also fail when the issue of a pending or deferred entry is closed (uses gh)")
    command = commands.add_parser("report", help="print the state of both platforms")
    command.add_argument("--markdown", action="store_true", help="print Markdown, which is the only format")
    command = commands.add_parser("operations", help="print the server operations a platform calls")
    command.add_argument("--platform", choices=PLATFORMS, required=True)
    command = commands.add_parser("strings", help="accept the current Android text of a [[wording]] entry")
    command.add_argument("--accept", metavar="KEY", required=True)
    commands.add_parser("selftest", help="change the tree in memory and check that every change is noticed")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = arguments(argv)
    try:
        facts = gather(load(args.root), args.today)
        match args.command:
            case "check":
                return run_check(facts, args)
            case "report":
                print(markdown(facts, check(facts)), end="")
                return 0
            case "operations":
                return run_operations(facts, args)
            case "strings":
                return run_strings(facts, args, args.root)
            case _:
                return selftest(facts)
    except ToolError as error:
        print(f"parity: the check could not run. {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
