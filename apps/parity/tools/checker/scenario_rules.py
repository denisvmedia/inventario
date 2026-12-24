"""The rules for the scenarios that the UI tests of both apps go through. The reader is in config.py."""

from __future__ import annotations

import re
from collections.abc import Iterator
from difflib import get_close_matches
from typing import TYPE_CHECKING

from .config import Platform, Scenario
from .problem import Problem
from .tree import CONFIG, ORACLE, SCENARIOS

if TYPE_CHECKING:
    from .facts import Facts

ID = re.compile(r"[A-Z]\d\d")
MARKER = re.compile(r"//\s*parity:(\w+)")


def scenario_rules(facts: Facts) -> list[Problem]:
    return [*ids(facts), *oracle(facts), *markers(facts), *pending(facts), *named(facts)]


def waiting(facts: Facts, platform: str) -> list[Scenario]:
    return [s for s in facts.catalog.scenarios if platform in s.sides and s.sides[platform].status == "pending"]


def ids(facts: Facts) -> Iterator[Problem]:
    seen: dict[str, int] = {}
    for s in facts.catalog.scenarios:
        if s.id in seen:
            yield Problem("E-SCENARIO", SCENARIOS, s.line, f"The id {s.id} is taken by line {seen[s.id]}.", "Choose another id.")
        elif not ID.fullmatch(s.id):
            yield Problem("E-SCENARIO", SCENARIOS, s.line, f'"{s.id}" is not the id of a scenario.', "Write a capital letter and two digits, as in S07.")
        seen.setdefault(s.id, s.line)


def oracle(facts: Facts) -> Iterator[Problem]:
    """A scenario of which nobody checks the result on the server could do nothing and pass."""
    checked = set(re.findall(r"^(?:def )?check_(\w+)(?:\(| =)", facts.tree.files.get(ORACLE, ""), re.MULTILINE))
    for s in facts.catalog.scenarios:
        if s.id not in checked:
            yield Problem("E-SCENARIO", SCENARIOS, s.line, f"{ORACLE} does not check {s.id}.",
                          f"Add a function check_{s.id}, which raises Wrong when the server is not in the state that the scenario leaves.")


def markers(facts: Facts) -> Iterator[Problem]:
    scenarios = {s.id: s for s in facts.catalog.scenarios}
    for platform in facts.platforms:
        name, places = platform.name, _marked(facts, platform)
        for s in facts.catalog.scenarios:
            side = s.sides.get(name)
            if not side or side.status not in ("done", "unit"):
                continue
            if not side.tests:
                yield Problem("E-SCENARIO", SCENARIOS, side.line, f"{s.id} is {side.status} on {name} without a test.",
                              f'Name the file that has the test: {name}.tests = ["..."].')
            for test in side.tests:
                if not any(f"/{path}".endswith(f"/{test}") for path, _ in places.get(s.id, [])):
                    yield Problem("E-SCENARIO", SCENARIOS, side.line,
                                  f"{s.id} is {side.status} on {name}, and no {test} in the tests of {name} has the comment // parity:{s.id}.",
                                  f"Put the comment above the step that does it. If the test is gone, set {name}.status = \"pending\" with an issue.")
        for scenario, found in places.items():
            for path, line in found:
                file = path.rsplit("/", 1)[-1]
                if scenario not in scenarios:
                    yield Problem("E-SCENARIO", path, line, f"{SCENARIOS} has no scenario {scenario}.", "Write the id of a scenario that it has.")
                elif (side := scenarios[scenario].sides.get(name)) and not any(f"/{path}".endswith(f"/{test}") for test in side.tests):
                    yield Problem("E-SCENARIO", path, line, f"{scenario} is {side.status} on {name} and does not name this file.",
                                  f'If this is its test, write {name}.status = "done" and {name}.tests = ["{file}"] in {SCENARIOS}.')


def _marked(facts: Facts, platform: Platform) -> dict[str, list[tuple[str, int]]]:
    """The files and lines of the markers in the tests of a platform, by the id of the scenario."""
    found: dict[str, list[tuple[str, int]]] = {}
    for path in facts.tree.under(platform.tests, ".kt") + facts.tree.under(platform.tests, ".swift"):
        for number, line in enumerate(facts.tree.files[path].split("\n"), 1):
            for m in MARKER.finditer(line):
                found.setdefault(m.group(1), []).append((path, number))
    return found


def pending(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name = platform.name
        for s in waiting(facts, name):
            side = s.sides[name]
            if not side.issue:
                yield Problem("E-PENDING", SCENARIOS, side.line, f"{s.id} is pending on {name} without an issue.",
                              f"Write the number of the GitHub issue that adds the test: {name}.issue = 3451.")
            if platform.complete:
                yield Problem("E-PENDING", SCENARIOS, side.line, f"{s.id} is pending on {name}, and {name} is complete in {CONFIG}.", "Add its test.")


def named(facts: Facts) -> Iterator[Problem]:
    known = sorted(s.id for s in facts.catalog.scenarios)
    for c in facts.catalog.capabilities:
        for scenario in c.scenarios:
            if scenario not in known:
                close = get_close_matches(scenario, known, 1)
                yield Problem("E-SCENARIO", c.path, c.line, f"{c.id} lists the scenario {scenario}, and {SCENARIOS} does not have it.",
                              "Write the new id, or remove it." + (f" Did you mean {close[0]}?" if close else ""))
