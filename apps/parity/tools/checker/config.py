"""parity.toml, the catalog of capabilities and strings.toml, read into typed values.

A mistake in one of these files is a problem with a place, not a traceback.
"""

from __future__ import annotations

import re
import tomllib
from collections.abc import Mapping
from dataclasses import dataclass, field, fields
from datetime import date
from typing import Any

from .problem import Problem, ToolError
from .tree import CAPABILITIES, CONFIG, SCENARIOS, STRINGS, Tree

PLATFORMS = ("android", "apple")
APPS = ("inventory", "admin")
STATUSES = ("done", "pending", "exception")
KINDS = ("platform", "deferred")
SCENARIO_STATUSES = ("done", "unit", "pending")
STRING_TABLES = ("android_only", "apple_only", "wording")
FLOORS = ("call_sites", "operations", "texts", "routes")


@dataclass(frozen=True)
class Platform:
    name: str
    complete: bool
    root: str  # everything of the platform; code in it that no other directory covers is a problem
    sources: tuple[str, ...]
    admin_sources: tuple[str, ...]
    tests: tuple[str, ...]
    network: tuple[str, ...]
    texts: tuple[str, ...] = ()
    admin_texts: tuple[str, ...] = ()
    url: str = ""
    pass_through: tuple[str, ...] = ()
    operations: str = ""


@dataclass(frozen=True)
class Config:
    android: Platform
    apple: Platform
    floors: Mapping[str, int]
    languages: Mapping[str, tuple[str, ...]]  # the plural categories of each language, the source language first
    removed: Mapping[str, str]  # by id, why a capability is no longer in the catalog

    def platform(self, name: str) -> Platform:
        return self.android if name == "android" else self.apple

    @property
    def directories(self) -> tuple[str, ...]:
        """Every directory the checker reads."""
        return self.android.root, self.apple.root


@dataclass(frozen=True)
class Side:
    """What one platform does about a capability."""
    status: str
    evidence: tuple[str, ...] = ()
    shared: tuple[str, ...] = ()
    routes: tuple[str, ...] = ()
    tests: tuple[str, ...] = ()
    kind: str = ""
    reason: str = ""
    issue: int = 0
    expires: date | None = None
    line: int = 0


@dataclass(frozen=True)
class Capability:
    id: str
    title: str
    apps: tuple[str, ...]
    operations: tuple[str, ...]
    vectors: tuple[str, ...]
    scenarios: tuple[str, ...]
    sides: Mapping[str, Side]
    path: str
    line: int

    @property
    def area(self) -> str:
        return self.path.removeprefix(f"{CAPABILITIES}/").removesuffix(".toml")


@dataclass(frozen=True)
class Scenario:
    id: str
    title: str
    sides: Mapping[str, Side]
    line: int


@dataclass(frozen=True)
class StringEntry:
    table: str
    key: str
    reason: str
    issue: int
    expires: date | None
    android_sha: str
    line: int


@dataclass
class Catalog:
    capabilities: list[Capability] = field(default_factory=list)
    strings: list[StringEntry] = field(default_factory=list)
    scenarios: list[Scenario] = field(default_factory=list)
    problems: list[Problem] = field(default_factory=list)


def read_config(text: str) -> Config:
    """parity.toml has no useful default: without it there is nothing to check, so a mistake stops the tool."""
    try:
        data = tomllib.loads(text)
        android, apple = (_platform(name, data[name]) for name in PLATFORMS)
        languages = {name: tuple(categories) for name, categories in data["languages"].items()}
        if unknown := set(data["floors"]) - {f"{platform}_{what}" for platform in PLATFORMS for what in FLOORS}:
            raise ValueError(f"[floors] has {', '.join(sorted(unknown))}")
        for floor in (f"{platform.name}_{what}" for platform in (android, apple) if platform.complete for what in FLOORS):
            if not data["floors"].get(floor, 0) > 0:
                raise ValueError(f"[floors] needs {floor}, because the platform is complete and an empty result would pass without it. "
                                 "Take the number that the report shows, less a tenth")
        removed = data.get("removed", {})
        if empty := [name for name, reason in removed.items() if not isinstance(reason, str) or not reason.strip()]:
            raise ValueError(f'[removed] has no reason for {", ".join(empty)}. Write "area.name" = "the reason"')
        return Config(android, apple, data["floors"], languages, removed)
    except (KeyError, TypeError, ValueError) as error:
        raise ToolError(f"{CONFIG} cannot be read: {error if isinstance(error, ValueError) else repr(error)}.") from error


def _platform(name: str, table: Mapping[str, Any]) -> Platform:
    lists = {field.name for field in fields(Platform) if field.type == "tuple[str, ...]"}
    for key, value in table.items():
        if isinstance(value, list) != (key in lists):
            raise ValueError(f"{name}.{key} has to be {'a list' if key in lists else 'a text'}")
    values: dict[str, Any] = {key: tuple(value) if key in lists else value for key, value in table.items() if key != "phase"}
    if table["phase"] not in ("building", "complete"):
        raise ValueError(f'{name}.phase is "{table["phase"]}"; it is "building" or "complete"')
    platform = Platform(name=name, complete=table["phase"] == "complete", **values)
    for directory in platform.sources + platform.admin_sources + platform.tests:
        if not directory.startswith(f"{platform.root}/"):
            raise ValueError(f"{directory} is not in {name}.root")
    return platform


class _Entry:
    """One table of a TOML file, with the line it starts on."""

    def __init__(self, reader: _Reader, path: str, line: int, name: str, table: Mapping[str, Any]):
        self.reader, self.path, self.line, self.name, self.table = reader, path, line, name, table

    def wrong(self, found: str, todo: str, code: str = "E-FORMAT") -> None:
        self.reader.problems.append(Problem(code, self.path, self.line, f"{self.name}: {found}", todo))

    def known(self, *names: str) -> None:
        for name in sorted(set(self.table) - set(names)):
            self.wrong(f'there is no field "{name}".', f"Fix its name or remove it. The fields are: {', '.join(names)}.")

    def text(self, name: str, required: bool = True) -> str:
        value = self.table.get(name, "")
        if not isinstance(value, str) or (required and not value.strip()):
            self.wrong(f'"{name}" has to be a text and not empty.', f"Write {name} = \"...\".")
            return ""
        return value

    def texts(self, name: str) -> tuple[str, ...]:
        value = self.table.get(name, [])
        if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
            self.wrong(f'"{name}" has to be a list of texts.', f'Write {name} = ["...", "..."].')
            return ()
        for twice in sorted({v for v in value if value.count(v) > 1}):
            self.wrong(f'"{name}" has {twice} twice.', "Remove one of them.")
        return tuple(value)

    def number(self, name: str) -> int:
        value = self.table.get(name, 0)
        return value if isinstance(value, int) and not isinstance(value, bool) and value > 0 else 0

    def day(self, name: str) -> date | None:
        value = self.table.get(name)
        return value if type(value) is date else None


class _Reader:
    def __init__(self) -> None:
        self.problems: list[Problem] = []

    def tables(self, tree: Tree, path: str, *names: str) -> dict[str, list[tuple[int, Mapping[str, Any]]]]:
        try:
            data = tomllib.loads(tree.files[path])
        except tomllib.TOMLDecodeError as error:
            self.problems.append(Problem("E-FORMAT", path, 0, f"This is not valid TOML: {error}.",
                                         "Fix the line. A text is in quotes, a date and a number are not."))
            return {}
        for name in sorted(set(data) - set(names)):
            self.problems.append(Problem("E-FORMAT", path, 0, f'There is no table "{name}" here.',
                                         f"The tables of this file are: {', '.join(f'[[{n}]]' for n in names)}."))
        return {name: self._placed(path, tree.files[path], name, data.get(name, [])) for name in names}

    def _placed(self, path: str, text: str, name: str, rows: Any) -> list[tuple[int, Mapping[str, Any]]]:
        """The tables with the line each one starts on. The headers come in the order of the parsed list."""
        lines = [n for n, line in enumerate(text.split("\n"), 1) if re.match(rf"\s*\[\[\s*{name}\s*\]\]", line)]
        if isinstance(rows, list) and len(lines) == len(rows):
            return list(zip(lines, rows, strict=True))
        self.problems.append(Problem("E-FORMAT", path, 0, f'"{name}" is not written as a list of tables.',
                                     f"Start each entry with a line [[{name}]]."))
        return []


def read_catalog(tree: Tree) -> Catalog:
    reader, catalog = _Reader(), Catalog()
    for path in tree.under([CAPABILITIES], ".toml"):
        for line, row in reader.tables(tree, path, "capability").get("capability", []):
            catalog.capabilities.append(_capability(reader, tree, path, line, row))
    if STRINGS in tree.files:
        for table, rows in reader.tables(tree, STRINGS, *STRING_TABLES).items():
            for line, row in rows:
                entry = _Entry(reader, STRINGS, line, f"[[{table}]] {row.get('key', '')}".strip(), row)
                entry.known("key", "reason", "issue", "expires", *(["android_sha"] if table == "wording" else []))
                catalog.strings.append(StringEntry(
                    table, entry.text("key"), entry.text("reason", required=False), entry.number("issue"), entry.day("expires"),
                    entry.text("android_sha", required=False), line))
    if SCENARIOS in tree.files:
        for line, row in reader.tables(tree, SCENARIOS, "scenario").get("scenario", []):
            catalog.scenarios.append(_scenario(reader, tree.files[SCENARIOS], line, row))
    catalog.problems = reader.problems
    return catalog


def _capability(reader: _Reader, tree: Tree, path: str, line: int, row: Mapping[str, Any]) -> Capability:
    entry = _Entry(reader, path, line, str(row.get("id", "capability without an id")), row)
    entry.known("id", "title", "apps", "operations", "vectors", "scenarios", *PLATFORMS)
    entry.text("title")
    apps = entry.texts("apps")
    if not apps or set(apps) - set(APPS):
        entry.wrong('"apps" names the apps that have the capability.', 'Write apps = ["inventory"], ["admin"] or ["inventory", "admin"].')
    sides = {}
    for name in PLATFORMS:
        table = row.get(name)
        if not isinstance(table, dict):
            entry.wrong(f"it does not say what {name} does.", f'Write {name}.status = "done", "pending" or "exception".')
            continue
        sides[name] = _side(reader, path, _side_line(tree.files[path], line, name), f"{entry.name} on {name}", table)
    return Capability(entry.text("id"), str(row.get("title", "")), apps, entry.texts("operations"), entry.texts("vectors"),
                      entry.texts("scenarios"), sides, path, line)


def _scenario(reader: _Reader, text: str, line: int, row: Mapping[str, Any]) -> Scenario:
    entry = _Entry(reader, SCENARIOS, line, str(row.get("id", "scenario without an id")), row)
    entry.known("id", "title", "app", "steps", "leaves", *PLATFORMS)
    entry.text("title")
    entry.text("leaves")
    if row.get("app") not in APPS:
        entry.wrong('"app" names the app that has the scenario.', f"Write one of: {', '.join(APPS)}.")
    if not entry.texts("steps"):
        entry.wrong("it has no steps.", 'Write steps = ["...", "..."].')
    sides = {}
    for name in PLATFORMS:
        table = row.get(name)
        if not isinstance(table, dict):
            entry.wrong(f"it does not say what {name} does.", f'Write {name}.status = "done", "unit" or "pending".')
            continue
        side = _Entry(reader, SCENARIOS, _side_line(text, line, name), f"{entry.name} on {name}", table)
        status = side.text("status")
        if status in SCENARIO_STATUSES:
            side.known("status", "issue" if status == "pending" else "tests")
        elif status:
            side.wrong(f'the status is "{status}".', f"The status is one of: {', '.join(SCENARIO_STATUSES)}.")
        sides[name] = Side(status, tests=side.texts("tests"), issue=side.number("issue"), line=side.line)
    return Scenario(entry.text("id"), str(row.get("title", "")), sides, line)


def _side_line(text: str, start: int, platform: str) -> int:
    lines = text.split("\n")
    for n in range(start + 1, len(lines) + 1):
        if re.match(r"\s*\[\[", lines[n - 1]):
            break
        if re.match(rf"\s*(?:{platform}\b|\[\s*capability\s*\.\s*{platform}\s*\])", lines[n - 1]):
            return n
    return start


def _side(reader: _Reader, path: str, line: int, name: str, table: Mapping[str, Any]) -> Side:
    entry = _Entry(reader, path, line, name, table)
    status = entry.text("status")
    fields = {"done": ("evidence", "shared", "routes", "tests"), "pending": ("issue", "routes"),
              "exception": ("kind", "reason", "issue", "expires")}
    if status in fields:
        entry.known("status", *fields[status])
    elif status:
        entry.wrong(f'the status is "{status}".', f"The status is one of: {', '.join(STATUSES)}.")
    return Side(status, entry.texts("evidence"), entry.texts("shared"), entry.texts("routes"), entry.texts("tests"),
                entry.text("kind", required=False), entry.text("reason", required=False), entry.number("issue"), entry.day("expires"), line)
