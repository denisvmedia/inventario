"""Changes the real tree in memory, one change at a time, and requires the problem each change has to cause.

The unit tests show that the rules work on small trees. This shows that they work on the code as it is today.
"""

from __future__ import annotations

import json
import re
from collections.abc import Callable, Iterable, Mapping
from datetime import timedelta
from typing import NamedTuple, TypeVar

from .config import Platform
from .facts import Facts, gather
from .rules import check
from .scenario_rules import MARKER
from .server import server
from .text_rules import new_entry
from .texts import SINGLE
from .tree import MANIFEST, STRINGS, SWAGGER, Tree
from .vectors import DONE, layout

T = TypeVar("T")
ID = "self-test"


class Change(NamedTuple):
    """What to edit, and what the message has to contain. `before` is the tree to compare with, when it is not the real one."""
    files: Mapping[str, str]
    shown: str
    before: Tree | None = None


class Nothing(Exception):
    """The tree has nothing that this change could be made to."""


def _first(values: Iterable[T], what: str) -> T:
    for value in values:
        return value
    raise Nothing(what)


# ---- changes to either platform


def renamed_evidence(facts: Facts, platform: Platform) -> Change:
    for c in facts.with_status(platform.name, "done"):
        for entry in c.sides[platform.name].evidence:
            file, symbol = entry.split("#", 1)
            named = [n for n in facts.tree.under(platform.sources, "") if f"/{n}".endswith(f"/{file}")]
            return Change({n: re.sub(rf"\b{symbol}\b", f"{symbol}Renamed", facts.tree.files[n]) for n in named}, symbol)
    raise Nothing(f"no capability is done on {platform.name}")


def _unlisted(facts: Facts) -> tuple[str, list[str]]:
    listed = {o for c in facts.catalog.capabilities for o in c.operations}
    operation = _first(sorted(server(facts.tree.files[SWAGGER]).operations - listed), "every operation of the server is listed")
    method, path = operation.split(" ")
    return method, path.strip("/").split("/")


def _kotlin_with(facts: Facts, code: str, shown: str) -> Change:
    """Puts code at the end of a file that calls the server."""
    path = facts.calls["android"].sites[0].path
    return Change({path: f"{facts.tree.files[path]}\n{code}\n"}, shown)


def android_operation(facts: Facts, _: Platform) -> Change:
    method, segments = _unlisted(facts)
    path = ", ".join("id" if s.startswith("{") else f'"{s}"' for s in segments)
    return _kotlin_with(facts, f'internal suspend fun InventoryApi.selfTest(id: String) = call({path}, method = "{method}")', f"{method} /{'/'.join(segments)}")


def apple_operation(facts: Facts, apple: Platform) -> Change:
    method, segments = _unlisted(facts)
    path = "/".join(segments)
    return Change({
        f"{apple.operations}/SelfTest.swift": f'enum SelfTest {{\n    static let run = APIOperation(.{method.lower()}, "/{path}")\n}}\n',
        f"{apple.sources[0]}/SelfTest/Screen.swift": "func selfTest(client: APIClient) async throws { try await client.send(SelfTest.run) }\n",
    }, f"{method} /{path}")


def android_route(facts: Facts, _: Platform) -> Change:
    path = _first(facts.routes["android"].routes, "no route").path
    return Change({path: f'{facts.tree.files[path]}\nprivate fun NavGraphBuilder.selfTest() {{ composable("{ID}") {{ }} }}\n'}, ID)


def apple_route(facts: Facts, apple: Platform) -> Change:
    return Change({f"{apple.sources[0]}/SelfTest/Route.swift": "enum Route: Hashable {\n    case selfTest\n}\n"}, "selfTest")


def missing_call(facts: Facts, platform: Platform) -> Change:
    """Takes the only call of an operation away by giving what is called on that line another name."""
    listed = {o for c in facts.with_status(platform.name, "done") for o in c.operations}
    functions = "|".join(sorted({entry.split("#")[1].split("(")[0] for entry in platform.pass_through}))
    called = re.compile(rf"\b(?:{functions})(?=\()" if functions else r"\b[A-Z]\w*\.\w+\b")
    for operation, sites in facts.calls[platform.name].operations.items():
        if operation in listed and len(sites) == 1 and len(sites[0].operations) == 1:
            lines = facts.tree.files[sites[0].path].split("\n")
            number = sites[0].line - 1
            if not lines[number - 1].lstrip().startswith("//") and called.search(lines[number]):
                lines[number] = called.sub("selfTest", lines[number])
                return Change({sites[0].path: "\n".join(lines)}, operation)
    raise Nothing(f"no operation with one call on {platform.name}")


# ---- changes to Android


def helper(facts: Facts, _: Platform) -> Change:
    return _kotlin_with(facts, "internal suspend fun InventoryApi.selfTest(vararg path: String) = call(*path)", "call(*path)")


def variable_word(facts: Facts, _: Platform) -> Change:
    return _kotlin_with(facts, 'internal suspend fun InventoryApi.selfTest(slug: String, kind: String) = call("g", slug, kind)', 'call("g", slug, kind)')


def unknown_path(facts: Facts, _: Platform) -> Change:
    return _kotlin_with(facts, f'internal suspend fun InventoryApi.selfTest() = call("{ID}")', ID)


def lost_operation(facts: Facts, _: Platform) -> Change:
    operation = _first(facts.calls["android"].operations, "no call")
    method, path = operation.split(" ")
    document = json.loads(facts.tree.files[SWAGGER])
    del document["paths"][path][method.lower()]
    return Change({SWAGGER: json.dumps(document)}, operation)


def renamed_navigation(facts: Facts, _: Platform) -> Change:
    files = {r.path for r in facts.routes["android"].routes}
    return Change({f: re.sub(r"\bcomposable\b", "screen", facts.tree.files[f]) for f in files}, "routes in the android sources")


# ---- changes to texts and the catalog


def missing_translation(facts: Facts, android: Platform) -> Change:
    path = _first((n for n in facts.tree.under(android.texts, ".xml") if "/values-cs/" in n), "no Czech texts")
    text = facts.tree.files[path]
    m = re.search(r'[ \t]*<string name="(\w+)">[^<]*</string>\n', text)
    if not m:
        raise Nothing("no Czech text")
    return Change({path: text[:m.start()] + text[m.end():]}, m.group(1))


def _with_apple_text(facts: Facts) -> tuple[Tree, str, str]:
    """A tree in which both platforms have a text, with its key and its English Android file."""
    languages = facts.config.languages
    source = next(iter(languages))
    table, explained = facts.texts["android"].tables[0], {entry.key for entry in facts.catalog.strings}
    plain = {key: texts for key, texts in table.texts.items() if key not in explained and set(texts) == set(languages)
             and not any(text.plural or re.search(r"[⟨%]", text.forms[SINGLE]) for text in texts.values())}
    on_apple = [key for key in plain if key in facts.texts["apple"].keys(admin=False)]
    key = _first([*on_apple, *plain], "no plain text")
    if on_apple:
        return facts.tree, key, plain[key][source].path
    localizations = {language: {"stringUnit": {"state": "translated", "value": plain[key][language].forms[SINGLE]}} for language in languages}
    content = json.dumps({"sourceLanguage": source, "strings": {key: {"localizations": localizations}}, "version": "1.0"}, indent=2)
    return facts.tree.edited({f"{facts.config.apple.sources[0]}/SelfTest/SelfTest.xcstrings": content}), key, plain[key][source].path


def _reworded(tree: Tree, path: str, key: str) -> dict[str, str]:
    return {path: re.sub(rf'(<string name="{key}"[^>]*>)', r"\1New ", tree.files[path])}


def changed_text(facts: Facts, _: Platform) -> Change:
    tree, key, path = _with_apple_text(facts)
    return Change(_reworded(tree, path, key), key, tree)


def changed_accepted_text(facts: Facts, _: Platform) -> Change:
    tree, key, path = _with_apple_text(facts)
    entry = new_entry(facts, "wording", key).replace('reason = ""', f'reason = "{ID}"').replace("issue = 0", "issue = 1")
    tree = tree.edited({STRINGS: f"{tree.files.get(STRINGS, '')}\n{entry}\n"})
    return Change(_reworded(tree, path, key), key, tree)


def ended_exception(facts: Facts, _: Platform) -> Change:
    yesterday = facts.today - timedelta(days=1)
    for c in facts.catalog.capabilities:
        for platform, side in c.sides.items():
            if side.expires:
                lines = facts.tree.files[c.path].split("\n")
                for n in range(c.line, len(lines)):
                    if re.match(rf"\s*{platform}\.expires\s*=", lines[n]):
                        lines[n] = f"{platform}.expires = {yesterday}"
                        return Change({c.path: "\n".join(lines)}, c.id)
    raise Nothing("no exception")


def doubled_id(facts: Facts, _: Platform) -> Change:
    c = _first(facts.catalog.capabilities, "no capability")
    text = facts.tree.files[c.path]
    return Change({c.path: f"{text}\n{text}"}, c.id)


# ---- changes to the shared vectors


def vectors_without_runner(facts: Facts, platform: Platform) -> Change:
    """Marks a file that waits as done, or takes the runner of one that is done away."""
    waiting = facts.vectors.waiting(platform.name)
    if waiting:
        states = json.loads(facts.tree.files[MANIFEST])
        states[waiting[0].name][platform.name] = DONE
        return Change({MANIFEST: layout(states)}, waiting[0].name)
    name = _first(facts.vectors.runners[platform.name], "no vector file")
    return Change({path: facts.tree.files[path].replace(f'"{name}"', f'"{ID}.json"') for path in facts.tree.under(platform.tests, "")}, name)


def changed_enum(facts: Facts, _: Platform) -> Change:
    document = json.loads(facts.tree.files[SWAGGER])
    enum = _first((enum for enum in facts.vectors.enums if enum.place in document["definitions"]), "no list of values that names a definition")
    document["definitions"][enum.place]["enum"].append(ID)
    return Change({SWAGGER: json.dumps(document)}, enum.place)


# ---- changes to the tests


def scenario_without_marker(facts: Facts, platform: Platform) -> Change:
    scenario = _first((s for s in facts.catalog.scenarios if s.sides[platform.name].status == "done"), "no scenario that is done")

    def unmarked(text: str) -> str:
        return MARKER.sub(lambda m: "//" if m.group(1) == scenario.id else m.group(0), text)
    return Change({path: unmarked(facts.tree.files[path]) for path in facts.tree.under(platform.tests, "")}, scenario.id)


CHANGES: tuple[tuple[str, str, str, Callable[[Facts, Platform], Change]], ...] = (
    ("a renamed symbol that is evidence", "android", "E-EVIDENCE", renamed_evidence),
    ("a call of an operation that no capability lists", "android", "E-OP-ORPHAN", android_operation),
    ("a call that is gone", "android", "E-OP-MISSING", missing_call),
    ("a new function that sends the path of its caller", "android", "E-OP-UNREADABLE", helper),
    ("a variable where the server has a fixed word", "android", "E-OP-UNREADABLE", variable_word),
    ("a call of an operation the server does not have", "android", "E-OP-UNKNOWN", unknown_path),
    ("an operation that is gone from the OpenAPI file", "android", "E-OP-UNKNOWN", lost_operation),
    ("a new screen", "android", "E-ROUTE-ORPHAN", android_route),
    ("a navigation the checker cannot read", "android", "E-FLOOR", renamed_navigation),
    ("a text without its Czech version", "android", "E-TRANSLATION", missing_translation),
    ("a changed text", "android", "E-TEXT", changed_text),
    ("a changed text with an accepted difference", "android", "E-TEXT-STALE", changed_accepted_text),
    ("an exception that ended yesterday", "android", "E-EXPIRED", ended_exception),
    ("two capabilities with one id", "android", "E-ID", doubled_id),
    ("a vector file marked done without a runner", "android", "E-VECTOR", vectors_without_runner),
    ("a new value in an enum of the server", "android", "E-ENUM", changed_enum),
    ("a scenario without its marker in the tests", "android", "E-SCENARIO", scenario_without_marker),
    ("a call of an operation that no capability lists", "apple", "E-OP-ORPHAN", apple_operation),
    ("a new screen", "apple", "E-ROUTE-ORPHAN", apple_route),
    ("a renamed symbol that is evidence", "apple", "E-EVIDENCE", renamed_evidence),
    ("a call that is gone", "apple", "E-OP-MISSING", missing_call),
    ("a vector file marked done without a runner", "apple", "E-VECTOR", vectors_without_runner),
    ("a scenario without its marker in the tests", "apple", "E-SCENARIO", scenario_without_marker),
)


def selftest(facts: Facts) -> int:
    before = {facts.tree: set(check(facts))}
    ran = skipped = failed = 0
    for name, platform, code, make in CHANGES:
        label = f"{platform}: {name}"
        try:
            change = make(facts, facts.config.platform(platform))
        except Nothing as reason:
            if platform == "apple":
                skipped += 1
                print(f"skipped  {label} ({reason})")
            else:
                failed += 1
                print(f"FAILED   {label}: the change could not be made, because the tree has {reason}. Adjust checker/selftest.py.")
            continue
        ran += 1
        start = change.before or facts.tree
        if start not in before:
            before[start] = set(check(gather(start, facts.today)))
        new = set(check(gather(start.edited(change.files), facts.today))) - before[start]
        if any(p.code == code and change.shown in p.found for p in new):
            print(f"noticed  {label} -> {code}")
        else:
            failed += 1
            others = ", ".join(sorted({p.code for p in new})) or "nothing"
            print(f"FAILED   {label}: expected {code} with \"{change.shown}\", and the check reported {others}.\n"
                  "         The checker no longer sees this change. Fix the checker before you trust its result.")
    print(f"selftest: {ran} changes made, {skipped} skipped because there is no Apple code for them yet, {failed} failed.")
    return 1 if failed else 0
