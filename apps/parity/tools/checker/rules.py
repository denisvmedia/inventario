"""The rules for operations, routes and the catalog. The rules for texts, vectors and scenarios are in files of their own."""

from __future__ import annotations

import re
from collections.abc import Callable, Generator, Iterable, Iterator
from datetime import date, timedelta
from difflib import get_close_matches

from .android_calls import Site
from .config import KINDS, Capability, Platform, Side
from .exceptions import NO_ISSUE, exception_fields
from .facts import Facts
from .kotlin import kotlin
from .problem import Problem, ordered
from .scenario_rules import scenario_rules, waiting
from .server import OPERATION, server
from .swift import swift
from .text_rules import text_rules
from .tree import CAPABILITIES, CONFIG, MANIFEST, PARITY, SCENARIOS, STRINGS, SWAGGER, inside
from .vector_rules import vector_rules

ID = re.compile(r"[a-z0-9]+(?:\.[a-z0-9]+(?:-[a-z0-9]+)*)+")
SYMBOL = re.compile(r"((?:\w+/)*[\w+]+\.(?:kt|swift))#(\S.*)")
WARN_DAYS = 30


def check(facts: Facts) -> list[Problem]:
    found = [*facts.catalog.problems]
    for platform in facts.platforms:
        found += facts.calls[platform.name].problems + facts.routes[platform.name].problems + facts.texts[platform.name].problems
    for rule in (floors, unknown_operations, orphan_operations, missing_operations, ids, evidence, routes, pending, exceptions, text_rules, vector_rules, scenario_rules):
        found += rule(facts)
    return ordered(found)


# ---- what the readers found


def floors(facts: Facts) -> Iterator[Problem]:
    names = {"call_sites": "places that call the server", "operations": "server operations", "texts": "texts", "routes": "routes"}
    for platform in facts.platforms:
        for what, count in facts.counts(platform.name).items():
            floor = facts.config.floors.get(f"{platform.name}_{what}", 0)
            if count < floor:
                yield Problem(
                    "E-FLOOR", CONFIG, 0,
                    f"The checker found {count} {names[what]} in the {platform.name} sources, and [floors] expects at least {floor}.",
                    f"The reading is probably broken: a directory in {CONFIG} moved, or the code has a form the checker does not know.\n"
                    f"Lower {platform.name}_{what} only when the app really has so few.")


# ---- operations


def unknown_operations(facts: Facts) -> Iterator[Problem]:
    known = server(facts.tree.files[SWAGGER]).operations
    for capability in facts.catalog.capabilities:
        for operation in capability.operations:
            if operation not in known:
                shape = "" if OPERATION.fullmatch(operation) else " An operation is METHOD /path."
                method, _, path = operation.partition(" ")
                same_path = sorted(o for o in known if o.partition(" ")[2] == path)
                close = same_path or get_close_matches(operation, sorted(o for o in known if o.startswith(f"{method} ")), 1, 0.85)
                yield Problem(
                    "E-OP-UNKNOWN", capability.path, capability.line,
                    f"{capability.id} lists {operation}, and {SWAGGER} has no such operation.{shape}",
                    "Fix it, or remove it when the server lost the operation." + (f" Did you mean {close[0]}?" if close else ""))


def orphan_operations(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        listed = {o for c in facts.claiming(platform) for o in c.operations}
        orphans: dict[tuple[str, str], list[str]] = {}
        first: dict[tuple[str, str], Site] = {}
        for operation, sites in facts.calls[platform.name].operations.items():
            if operation not in listed:
                site = sites[0]
                orphans.setdefault((site.path, site.symbol), []).append(operation)
                first.setdefault((site.path, site.symbol), site)
        for key, operations in orphans.items():
            site = first[key]
            elsewhere = [f"{c.id} ({c.sides[platform.name].status} on {platform.name})" for c in facts.catalog.capabilities
                         if platform.name in c.sides and set(operations) & set(c.operations)]
            has = f"Only {', '.join(elsewhere)} lists it." if elsewhere else "No capability lists it."
            close = "".join(f"\n  {c.id}  {c.path}:{c.line}" for c in facts.closest(operations))
            yield Problem(
                "E-OP-ORPHAN", site.path, site.line,
                f"{platform.name} calls {', '.join(operations)}, and no capability that is done on {platform.name} accounts for it. {has}",
                f"Add it to the operations of the capability it belongs to in {CAPABILITIES}/." + (f" The closest ones are:{close}" if close else "")
                + "\nIf it is something new, add a capability:\n"
                + new_capability(platform, inside(site.path, platform.admin_sources), site.symbol, operations=operations))


def new_capability(platform: Platform, admin: bool, symbol: str, operations: Iterable[str] = (), routes: Iterable[str] = ()) -> str:
    """An entry to paste. What the reader cannot know is empty, and the check fails until it is filled in."""
    other = "apple" if platform.name == "android" else "android"

    app = "admin" if admin else "inventory"

    def texts(values: Iterable[str]) -> str:
        return ", ".join(f'"{v}"' for v in values)
    lines = [
        "[[capability]]", 'id = "area.name"', 'title = ""', f'apps = ["{app}"]',
        f"operations = [{texts(operations)}]", f'{platform.name}.status = "done"', f'{platform.name}.evidence = ["{symbol}"]',
        *([f"{platform.name}.routes = [{texts(routes)}]"] if routes else []),
        f'{other}.status = "pending"', f"{other}.issue = 0",
    ]
    return "\n".join(f"  {line}" for line in lines)


def missing_operations(facts: Facts) -> Iterator[Problem]:
    known = server(facts.tree.files[SWAGGER]).operations
    for platform in facts.platforms:
        calls = facts.calls[platform.name]
        if any(p.code == "E-OP-UNREADABLE" for p in calls.problems):
            continue  # The unreadable call can be the missing one. The check fails anyway, and runs again after the fix.
        for capability in facts.with_status(platform.name, "done"):
            for operation in capability.operations:
                if operation in known and operation not in calls.operations:
                    yield Problem(
                        "E-OP-MISSING", capability.path, capability.line,
                        f"{capability.id} is done on {platform.name} and lists {operation}, and the {platform.name} sources do not call it.",
                        f"If the app no longer does this, remove the operation here, and the capability when nothing is left of it. "
                        f"The other platform has to follow.\n"
                        f"If the capability is not finished on {platform.name}, set {platform.name}.status = \"pending\" with an issue.")


# ---- the catalog


def ids(facts: Facts) -> Iterator[Problem]:
    seen: dict[str, Capability] = {}
    for c in facts.catalog.capabilities:
        if c.id in seen:
            yield Problem("E-ID", c.path, c.line, f"The id {c.id} is taken by {seen[c.id].path}:{seen[c.id].line}.", "Choose another id.")
        seen.setdefault(c.id, c)
        if not ID.fullmatch(c.id):
            yield Problem("E-ID", c.path, c.line, f'"{c.id}" is not an id.', "Write area.name in lower case, with - between words, as in item.photo-upload.")
        elif c.id in facts.config.removed:
            yield Problem("E-ID", c.path, c.line, f"{c.id} is under [removed] in {CONFIG}, and it is in the catalog.", "Remove one of them.")
        elif (area := c.id.removeprefix("apple.").split(".")[0]) != c.area:
            yield Problem("E-ID", c.path, c.line, f"{c.id} is in the file of another area.", f"Move it to {CAPABILITIES}/{area}.toml.")


def evidence(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name = platform.name
        code = facts.tree.under(platform.sources, "")
        tests = facts.tree.under(platform.tests, "")
        for c in facts.with_status(name, "done"):
            side, only_admin = c.sides[name], c.apps == ("admin",)
            if not side.evidence:
                example = "File.kt#Symbol" if name == "android" else "File.swift#Symbol"
                yield Problem("E-EVIDENCE", c.path, side.line, f"{c.id} is done on {name} without evidence.",
                              f'Name the code that does it: {name}.evidence = ["{example}"].')
            for entry in side.evidence + side.shared:
                places = yield from _declared(facts, "E-EVIDENCE", c, side, entry, code, platform.sources)
                admin = [p for p in places if inside(p, platform.admin_sources)]
                if not places:
                    continue
                if only_admin and not admin and entry in side.evidence:
                    yield Problem(
                        "E-ADMIN-LEAK", c.path, side.line, f"{c.id} is a capability of the admin app only, and its evidence {entry} is in {places[0]}.",
                        f"Name code from {', '.join(platform.admin_sources)}. If the capability uses shared code, name that in {name}.shared.")
                elif not only_admin and len(admin) == len(places):
                    yield Problem(
                        "E-ADMIN-LEAK", c.path, side.line, f"{c.id} is a capability of the inventory app, and its evidence {entry} is admin code.",
                        "Name code that the inventory app has, or correct the apps of the capability.")
            for entry in side.tests:
                yield from _declared(facts, "E-TEST", c, side, entry, tests, platform.tests)


def _declared(facts: Facts, code: str, c: Capability, side: Side, entry: str, files: list[str], roots: Iterable[str]) -> Generator[Problem, None, list[str]]:
    """Returns the files that declare the symbol of `File.kt#Symbol`, and yields a problem when there are none."""
    m = SYMBOL.fullmatch(entry)
    if not m:
        yield Problem(code, c.path, side.line, f'{c.id}: "{entry}" does not name a symbol.', "Write File.kt#Symbol or Dir/File.swift#Symbol.")
        return []
    named = [f for f in files if f"/{f}".endswith(f"/{m.group(1)}")]
    if not named:
        close = get_close_matches(m.group(1), sorted({f.rsplit("/", 1)[-1] for f in files}), 1)
        yield Problem(code, c.path, side.line, f"{c.id}: there is no file {m.group(1)} in {', '.join(roots)}.",
                      "Write the new name of the file." + (f" Did you mean {close[0]}?" if close else ""))
        return []
    symbols = {f: (kotlin if f.endswith(".kt") else swift)(f, facts.tree.files[f]).symbols for f in named}
    places = [f for f in named if m.group(2) in symbols[f]]
    if not places:
        close = get_close_matches(m.group(2), sorted(set().union(*symbols.values())), 3)
        perhaps = f" Perhaps it is {' or '.join(close)}." if close else ""
        yield Problem(code, c.path, side.line, f"{c.id}: {', '.join(named)} declares no {m.group(2)}.",
                      f"If it was renamed, write the new name here.{perhaps}\n"
                      "If the code is gone, the app lost this capability: correct its status.")
    return places


def routes(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name = platform.name
        registered = {(r.app, r.name) for r in facts.routes[name].routes}
        for c in facts.with_status(name, "done"):
            side = c.sides[name]
            for claimed in side.routes:
                if not any((app, claimed) in registered for app in c.apps):
                    close = get_close_matches(claimed, sorted({n for app, n in registered if app in c.apps}), 1)
                    yield Problem("E-ROUTE", c.path, side.line, f'{c.id}: the {" and the ".join(c.apps)} app on {name} registers no route "{claimed}".',
                                  "Write the new name of the route, or remove it." + (f' Did you mean "{close[0]}"?' if close else ""))
        for route in facts.unclaimed_routes(platform):
            yield Problem(
                "E-ROUTE-ORPHAN", route.path, route.line, f'The {route.app} app on {name} has the screen "{route.name}", and no capability claims it.',
                f'Add {name}.routes = ["{route.name}"] to the capability the screen belongs to in {CAPABILITIES}/.\n'
                "If it is something new, add a capability:\n" + new_capability(platform, route.app == "admin", "File.kt#Symbol", routes=[route.name]))


def pending(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name = platform.name
        for c in facts.with_status(name, "pending"):
            side = c.sides[name]
            if not side.issue:
                yield Problem("E-PENDING", c.path, side.line, f"{c.id} is pending on {name} without an issue.", NO_ISSUE.format(field=f"{name}.issue"))
            if platform.complete:
                yield Problem(
                    "E-PENDING", c.path, side.line, f"{c.id} is pending on {name}, and {name} is complete in {CONFIG}.",
                    f'Build it, or record why it waits: {name}.status = "exception" with kind = "deferred", reason, issue and expires.')


def exceptions(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name = platform.name
        for c in facts.with_status(name, "exception"):
            side = c.sides[name]
            if side.kind not in KINDS:
                yield Problem("E-EXCEPTION", c.path, side.line, f"{c.id} on {name}: the kind of the exception is missing or unknown.",
                              f'Write {name}.kind = "platform" if {name} cannot have it, or "deferred" if it comes later.')
            yield from exception_fields(facts.today, c.path, side.line, f"{c.id} on {name}", f"{name}.", side.reason, side.issue, side.expires)
    for c in facts.catalog.capabilities:
        if c.sides and all(side.status == "exception" for side in c.sides.values()):
            yield Problem("E-EXCEPTION", c.path, c.line, f"{c.id} is an exception on every platform, so no app has it.", "Remove the capability.")


def ending(facts: Facts) -> list[tuple[date, str, str]]:
    """The exceptions that end within WARN_DAYS, as date, name and place."""
    dated = [(side.expires, f"{c.id} on {platform}", f"{c.path}:{side.line}")
             for c in facts.catalog.capabilities for platform, side in c.sides.items() if side.status == "exception" and side.expires]
    dated += [(s.expires, f"[[{s.table}]] {s.key}", f"{STRINGS}:{s.line}") for s in facts.catalog.strings if s.expires]
    return sorted(d for d in dated if facts.today <= d[0] <= facts.today + timedelta(days=WARN_DAYS))


# ---- options of the check


def release(facts: Facts, platform: str) -> list[Problem]:
    left = [f"{c.id} (#{c.sides[platform].issue})  {c.path}:{c.line}" for c in facts.with_status(platform, "pending")]
    left += [f"{entry.name} (#{entry.issues[platform]})  {MANIFEST}:{entry.line}" for entry in facts.vectors.waiting(platform)]
    left += [f"{s.id} (#{s.sides[platform].issue})  {SCENARIOS}:{s.line}" for s in waiting(facts, platform)]
    if not left:
        return []
    entries = "1 pending entry" if len(left) == 1 else f"{len(left)} pending entries"
    return [Problem("E-RELEASE", PARITY, 0, f"{platform} has {entries}:\n" + "\n".join(f"  {entry}" for entry in left),
                    "Finish them before the release, or record a deferred exception for each capability. "
                    "A vector file and a scenario cannot have one.")]


def closed_issues(facts: Facts, states: Callable[[list[int]], dict[int, str]]) -> list[Problem]:
    """`states` asks GitHub for the state of the issues."""
    capabilities = [(c, platform, side) for c in facts.catalog.capabilities for platform, side in c.sides.items()
               if side.issue and (side.status == "pending" or (side.status == "exception" and side.kind == "deferred"))]
    files = [(entry, platform.name, issue) for platform in facts.platforms for entry in facts.vectors.waiting(platform.name)
             if (issue := entry.issues[platform.name])]
    scenarios = [(s, platform.name, side) for platform in facts.platforms for s in waiting(facts, platform.name)
                 if (side := s.sides[platform.name]).issue]
    state = states(sorted({side.issue for _, _, side in (*capabilities, *scenarios)} | {issue for _, _, issue in files}))
    return ordered([
        *(Problem("E-ISSUE-CLOSED", c.path, side.line, f"{c.id} on {platform} waits for issue #{side.issue}, which is {state[side.issue]}.",
                  f"If {platform} has the capability now, set {platform}.status = \"done\" with its evidence. If not, name an open issue.")
          for c, platform, side in capabilities if state[side.issue] != "open"),
        *(Problem("E-ISSUE-CLOSED", SCENARIOS, side.line, f"{s.id} on {platform} waits for issue #{side.issue}, which is {state[side.issue]}.",
                  f'If {platform} has the test now, write {platform}.status = "done" and {platform}.tests. If not, name an open issue.')
          for s, platform, side in scenarios if state[side.issue] != "open"),
        *(Problem("E-ISSUE-CLOSED", MANIFEST, entry.line, f"{entry.name} on {platform} waits for issue #{issue}, which is {state[issue]}.",
                  f'If {platform} runs the file now, write "{platform}": "done". If not, name an open issue.')
          for entry, platform, issue in files if state[issue] != "open"),
    ])
