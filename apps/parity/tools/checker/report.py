"""The state of both platforms as Markdown, for the summary of the CI run."""

from __future__ import annotations

from collections import Counter

from .config import PLATFORMS, STATUSES
from .facts import Facts
from .problem import Problem
from .rules import WARN_DAYS, ending
from .tree import CONFIG

LABELS = {"android": "Android", "apple": "Apple"}
FOUND = {"call_sites": "Places that call the server", "operations": "Server operations", "texts": "Texts", "routes": "Screens"}


def markdown(facts: Facts, problems: list[Problem]) -> str:
    parts = ["# Mobile parity", _result(problems), _areas(facts), *_vectors(facts), *_scenarios(facts), _found(facts), *_building(facts), *_ending(facts)]
    return "\n\n".join(parts) + "\n"


def _result(problems: list[Problem]) -> str:
    if not problems:
        return "The check passes."
    listed = "\n\n".join(map(str, problems))
    return f"**The check fails with {len(problems)} {'problem' if len(problems) == 1 else 'problems'}.**\n\n```text\n{listed}\n```"


def _table(head: list[str], rows: list[list[object]]) -> str:
    lines: list[list[object]] = [[*head], ["---", *["---:"] * (len(head) - 1)], *rows]
    return "\n".join("| " + " | ".join(map(str, line)) + " |" for line in lines)


def _areas(facts: Facts) -> str:
    counts: dict[str, Counter[tuple[str, str]]] = {}
    for c in facts.catalog.capabilities:
        area = counts.setdefault(c.area, Counter())
        area["all", ""] += 1
        area.update((platform, side.status) for platform, side in c.sides.items())
    columns = [("all", ""), *((platform, status) for platform in PLATFORMS for status in STATUSES)]
    rows: list[list[object]] = [[name, *(area[column] for column in columns)] for name, area in sorted(counts.items())]
    total = sum(counts.values(), Counter())
    rows.append(["**Total**", *(f"**{total[column]}**" for column in columns)])
    return "## Capabilities\n\n" + _table(["Area", "All", *(f"{LABELS[p]} {s}" for p in PLATFORMS for s in STATUSES)], rows)


def _vectors(facts: Facts) -> list[str]:
    vectors = facts.vectors
    if not vectors.entries:
        return []
    rows: list[list[object]] = [[entry.name, vectors.cases.get(entry.name, 0),
                                 *("done" if entry.done(p) else f"#{entry.issues[p]}" for p in PLATFORMS)] for entry in vectors.entries]
    return ["## Shared vectors\n\n" + _table(["File", "Cases", *(LABELS[p] for p in PLATFORMS)], rows)]


def _scenarios(facts: Facts) -> list[str]:
    if not facts.catalog.scenarios:
        return []
    rows: list[list[object]] = [[f"{s.id} {s.title}", *(f"#{side.issue}" if side.status == "pending" else side.status for side in s.sides.values())]
                                for s in facts.catalog.scenarios]
    return ["## Scenarios\n\n" + _table(["Scenario", *(LABELS[p] for p in PLATFORMS)], rows)]


def _found(facts: Facts) -> str:
    android, apple = (facts.counts(platform) for platform in PLATFORMS)
    floors = facts.config.floors
    rows: list[list[object]] = [[label, android[what], floors.get(f"android_{what}", "none"), apple[what], floors.get(f"apple_{what}", "none")]
                                for what, label in FOUND.items()]
    return f"## Found in the code\n\nThe check fails below the floors, which are in `{CONFIG}`.\n\n" + _table(
        ["", "Android", "Floor", "Apple", "Floor"], rows)


def _building(facts: Facts) -> list[str]:
    """What the check accepts only because a platform is still being built."""
    parts = []
    for platform in facts.platforms:
        if platform.complete:
            continue
        name = LABELS[platform.name]
        lines = []
        if platform.name == "apple":
            explained = {entry.key for entry in facts.catalog.strings}
            missing = facts.texts["android"].keys() - facts.texts["apple"].keys() - explained
            lines.append(f"- {len(missing)} Android texts have no {name} text yet.")
        called = facts.calls[platform.name].operations
        ready = [c.id for c in facts.with_status(platform.name, "pending") if c.operations and all(o in called for o in c.operations)]
        if ready:
            lines.append(f"- The code already calls every operation of these pending capabilities. Are they done? {', '.join(ready)}")
        if lines:
            parts.append(f"## Not required while {name} is being built\n\n" + "\n".join(lines))
    return parts


def _ending(facts: Facts) -> list[str]:
    soon = ending(facts)
    if not soon:
        return []
    return [f"## Exceptions that end within {WARN_DAYS} days\n\n" + "\n".join(f"- {day}: {name}, `{place}`" for day, name, place in soon)]
