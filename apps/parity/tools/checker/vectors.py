"""The shared test vectors: the files, the manifest that says which platform runs them, and the runners in the tests."""

from __future__ import annotations

import json
from collections.abc import Iterable, Mapping
from dataclasses import dataclass, field
from typing import Any

from .config import PLATFORMS, Config
from .problem import Problem
from .source import source
from .tree import MANIFEST, VECTORS, Tree

FIELDS = ("name", "rule", "input", "expect", "platforms", "reason", "swagger", "unused")
DONE = "done"


@dataclass(frozen=True)
class VectorFile:
    """An entry of the manifest."""
    name: str
    issues: Mapping[str, int | None]  # by platform: None when it runs the file, 0 when it waits without an issue
    line: int

    def done(self, platform: str) -> bool:
        return self.issues[platform] is None


@dataclass(frozen=True)
class Enum:
    """A list of values in a case that has to be the one at a place of swagger.json."""
    path: str
    line: int
    case: str
    place: str
    values: tuple[str, ...]
    unused: tuple[str, ...]  # the values of the server that the apps do not offer


@dataclass
class Vectors:
    entries: list[VectorFile] = field(default_factory=list)  # what the manifest lists
    cases: dict[str, int] = field(default_factory=dict)  # the files of the directory, with their number of cases
    enums: list[Enum] = field(default_factory=list)
    runners: dict[str, dict[str, str]] = field(default_factory=dict)  # by platform and file, the test source that names the file
    problems: list[Problem] = field(default_factory=list)

    def waiting(self, platform: str) -> list[VectorFile]:
        return [entry for entry in self.entries if not entry.done(platform)]


def read_vectors(tree: Tree, config: Config) -> Vectors:
    found = Vectors()
    for path in tree.under([VECTORS], ".json"):
        if path != MANIFEST:
            _file(tree, path, found)
    if MANIFEST in tree.files:
        _manifest(tree.files[MANIFEST], found)
    names = {entry.name for entry in found.entries} | found.cases.keys()
    for platform in (config.android, config.apple):
        found.runners[platform.name] = _runners(tree, platform.tests, names)
    return found


def _runners(tree: Tree, tests: Iterable[str], names: set[str]) -> dict[str, str]:
    """A runner says in a string which file it reads."""
    found: dict[str, str] = {}
    for path in tree.under(tests, ".kt") + tree.under(tests, ".swift"):
        for literal in source(path, tree.files[path]).literals.values():
            if literal.value in names:
                found.setdefault(literal.value, path)
    return found


def _line(text: str, part: str) -> int:
    before, found, _ = text.partition(part)
    return before.count("\n") + 1 if found else 0


# ---- the manifest


def layout(states: Mapping[str, Any]) -> str:
    """The manifest as it has to be written: sorted, and with every value on a line of its own.

    Branches that finish different files then merge without a conflict.
    """
    return json.dumps({name: {platform: states[name][platform] for platform in PLATFORMS} for name in sorted(states)}, indent=2) + "\n"


def _manifest(text: str, found: Vectors) -> None:
    def wrong(line: int, what: str, todo: str) -> None:
        found.problems.append(Problem("E-FORMAT", MANIFEST, line, what, todo))
    try:
        data = json.loads(text)
        if not isinstance(data, dict):
            raise ValueError("it is not an object")
    except ValueError as error:
        return wrong(0, f"This is not a manifest: {error}.", "Fix the line. The file is JSON, with one object for each vector file.")
    before = len(found.problems)
    for name, states in data.items():
        line = _line(text, f'"{name}"')
        if not isinstance(states, dict) or set(states) != set(PLATFORMS):
            wrong(line, f"{name} does not say what each platform does.", f"Give it {' and '.join(PLATFORMS)}, and nothing else.")
            continue
        issues: dict[str, int | None] = {}
        for platform, state in states.items():
            if state == DONE:
                issues[platform] = None
            elif isinstance(state, dict) and set(state) == {"pending"}:
                issue = state["pending"]
                issues[platform] = issue if type(issue) is int and issue > 0 else 0
            else:
                wrong(line, f"{name} on {platform} is {json.dumps(state)}.", f'Write "{DONE}", or {{"pending": 3451}} with the issue that adds the runner.')
        if len(issues) == len(PLATFORMS):
            found.entries.append(VectorFile(name, issues, line))
    if len(found.problems) == before and text != (expected := layout(data)):
        lines, wanted = text.split("\n"), expected.split("\n")
        number = next((n for n, (a, b) in enumerate(zip(lines, wanted, strict=False)) if a != b), len(wanted) - 1)
        same = text.rstrip("\n") == expected.rstrip("\n")
        shown = "End the file with one line break." if same else f"Line {number + 1} has to be: {wanted[number]}"
        wrong(number + 1, "The manifest is sorted by file, indented by two spaces, and has every value on a line of its own.",
              f"This keeps branches that finish different files from getting into conflict. {shown}")


# ---- a file


def _file(tree: Tree, path: str, found: Vectors) -> None:
    text, name = tree.files[path], path.removeprefix(f"{VECTORS}/")
    found.cases[name] = 0

    def wrong(what: str, todo: str, near: str = "") -> None:
        found.problems.append(Problem("E-FORMAT", path, _line(text, near) if near else 0, what, todo))
    try:
        data = json.loads(text, object_pairs_hook=_object)
    except _Twice as error:
        return wrong(f'An object has the name "{error}" twice, and only the last one counts.', "Remove or rename one of them.")
    except ValueError as error:
        return wrong(f"This is not valid JSON: {error}.", "Fix the line.")
    if not isinstance(data, dict) or set(data) != {"description", "cases"} or not _text(data["description"]) \
            or not isinstance(data["cases"], list) or not data["cases"]:
        return wrong("A vector file has a description and at least one case.", 'Write {"description": "...", "cases": [...]}.')
    found.cases[name] = len(data["cases"])
    seen: set[str] = set()
    for number, case in enumerate(data["cases"], 1):
        if not isinstance(case, dict) or not _text(case.get("name")):
            wrong(f"Case {number} has no name.", "Say in the name what the case shows.")
            continue
        title = case["name"]
        near = f'"name": {json.dumps(title, ensure_ascii=False)}'
        if title in seen:
            wrong(f'There are two cases "{title}".', "Give each case a name of its own.", near)
        seen.add(title)
        for mistake, todo in _mistakes(case):
            wrong(f'"{title}": {mistake}', todo, near)
        if _text(place := case.get("swagger")):
            values = case.get("expect")
            if _texts(values):
                unused = case.get("unused", [])
                found.enums.append(Enum(path, _line(text, near), title, place, tuple(values), tuple(unused) if _texts(unused) else ()))
            else:
                wrong(f'"{title}": "swagger" needs a list of texts in "expect".', "Remove the field, or list the values.", near)


class _Twice(ValueError):
    """A name that an object has twice."""


def _object(pairs: list[tuple[str, Any]]) -> dict[str, Any]:
    found: dict[str, Any] = {}
    for name, value in pairs:
        if name in found:
            raise _Twice(name)
        found[name] = value
    return found


def _text(value: Any) -> bool:
    return isinstance(value, str) and bool(value.strip())


def _texts(value: Any) -> bool:
    return isinstance(value, list) and all(isinstance(entry, str) for entry in value)


def _mistakes(case: Mapping[str, Any]) -> Iterable[tuple[str, str]]:
    for name in sorted(set(case) - set(FIELDS)):
        yield f'there is no field "{name}".', f"Fix its name or remove it. The fields are: {', '.join(FIELDS)}."
    if not isinstance(case.get("input"), dict):
        yield '"input" has to be an object.', 'Name each value: "input": {"text": "..."}. Write {} when the rule needs none.'
    if "expect" not in case:
        yield 'there is no "expect".', 'Write what the rule gives, or null when it gives nothing.'
    for name in ("rule", "swagger"):
        if name in case and not _text(case[name]):
            yield f'"{name}" has to be a text and not empty.', "Write it, or remove the field."
    if "unused" in case and ("swagger" not in case or not _texts(case["unused"]) or not case["unused"]):
        yield '"unused" has to be a list of texts, next to "swagger".', "List the values of the server that the apps do not offer, or remove the field."
    if "platforms" in case:
        if not isinstance(case["platforms"], list) or len(case["platforms"]) != 1 or case["platforms"][0] not in PLATFORMS:
            yield '"platforms" names the one platform that has the case.', f'Write ["{PLATFORMS[0]}"] or ["{PLATFORMS[1]}"], or remove the field.'
        if not _text(case.get("reason")):
            yield "a case for one platform has no reason.", 'Say in "reason" why the other platform cannot have it.'
    elif "reason" in case:
        yield 'there is a "reason" and no "platforms".', "Remove it, or name the platform that has the case."
