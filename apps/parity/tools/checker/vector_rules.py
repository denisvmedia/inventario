"""The rules for the shared test vectors. The reader is in vectors.py."""

from __future__ import annotations

import json
from collections.abc import Iterator
from difflib import get_close_matches
from typing import TYPE_CHECKING

from .problem import Problem
from .tree import CONFIG, MANIFEST, SWAGGER, VECTORS

if TYPE_CHECKING:
    from .facts import Facts

TESTS = {"android": "ParityVectorsTest.kt", "apple": "a file of its own next to ParityVectorTests.swift"}


def vector_rules(facts: Facts) -> list[Problem]:
    return [*facts.vectors.problems, *listed(facts), *runners(facts), *pending(facts), *named(facts), *enums(facts)]


def listed(facts: Facts) -> Iterator[Problem]:
    entries, files = {entry.name: entry for entry in facts.vectors.entries}, facts.vectors.cases
    if any(p.path == MANIFEST for p in facts.vectors.problems):
        return  # An entry with a mistake is not missing.
    for name in sorted(files.keys() - entries.keys()):
        yield Problem("E-VECTOR", f"{VECTORS}/{name}", 0, f"{name} is not in {MANIFEST}.",
                      f'Add it in the order of the names, for each platform with "done" or with {{"pending": <issue>}}.')
    for name in sorted(entries.keys() - files.keys()):
        yield Problem("E-VECTOR", MANIFEST, entries[name].line, f"{name} is in the manifest, and there is no such file in {VECTORS}/.",
                      "Remove the entry, or write the new name of the file.")


def runners(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name, found = platform.name, facts.vectors.runners[platform.name]
        for entry in facts.vectors.entries:
            if entry.done(name) and entry.name not in found:
                yield Problem("E-VECTOR", MANIFEST, entry.line, f"{entry.name} is done on {name}, and no test in {', '.join(platform.tests)} names it.",
                              f"Add a runner in {TESTS[name]}, or name the issue that adds it: {{\"pending\": <issue>}}.")
            elif not entry.done(name) and entry.name in found:
                yield Problem("E-VECTOR", MANIFEST, entry.line, f"{entry.name} is pending on {name}, and {found[entry.name]} names it.",
                              f'If this is its runner, write "{name}": "done".')


def pending(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        name = platform.name
        for entry in facts.vectors.waiting(name):
            if not entry.issues[name]:
                yield Problem("E-PENDING", MANIFEST, entry.line, f"{entry.name} is pending on {name} without an issue.",
                              'Write the number of the GitHub issue that adds the runner, as in {"pending": 3451}.')
            if platform.complete:
                yield Problem("E-PENDING", MANIFEST, entry.line, f"{entry.name} is pending on {name}, and {name} is complete in {CONFIG}.",
                              f"Add the runner in {TESTS[name]}.")


def named(facts: Facts) -> Iterator[Problem]:
    for c in facts.catalog.capabilities:
        for name in c.vectors:
            if name not in facts.vectors.cases:
                close = get_close_matches(name, sorted(facts.vectors.cases), 1)
                yield Problem("E-VECTOR", c.path, c.line, f"{c.id} lists the vectors {name}, and there is no such file in {VECTORS}/.",
                              "Write the new name of the file, or remove it." + (f" Did you mean {close[0]}?" if close else ""))


def enums(facts: Facts) -> Iterator[Problem]:
    if not facts.vectors.enums:
        return
    definitions = json.loads(facts.tree.files[SWAGGER]).get("definitions", {})
    for enum in facts.vectors.enums:
        values = definitions.get(enum.definition, {}).get("enum")
        if values is None:
            close = get_close_matches(enum.definition, sorted(name for name, d in definitions.items() if "enum" in d), 1)
            yield Problem("E-ENUM", enum.path, enum.line, f'"{enum.case}": {SWAGGER} has no list of values {enum.definition}.',
                          "Write the new name of the definition, or remove the field." + (f" Did you mean {close[0]}?" if close else ""))
        elif set(values) != set(enum.values) or len(enum.values) != len(set(enum.values)):
            differences = [f"{SWAGGER} also has {', '.join(sorted(set(values) - set(enum.values)))}"] if set(values) - set(enum.values) else []
            differences += [f"the vectors also have {', '.join(sorted(set(enum.values) - set(values)))}"] if set(enum.values) - set(values) else []
            yield Problem("E-ENUM", enum.path, enum.line,
                          f'"{enum.case}" is not {enum.definition}: {" and ".join(differences) or "the vectors have a value twice"}.',
                          "The apps have to know every value that the server has. Change the list here, and then both apps.")
