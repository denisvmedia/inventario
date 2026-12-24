"""The texts of both platforms in one form.

Android escapes are removed, and a placeholder becomes its position and kind, so `%1$s`, `%s` and `%@` are the
same, and so are `%d` and `%lld`.
"""

from __future__ import annotations

import hashlib
import json
import re
from collections.abc import Mapping
from dataclasses import dataclass, field
from typing import Any
from xml.etree import ElementTree

from .config import Config
from .problem import Problem
from .tree import CONFIG, Tree, inside

SINGLE = ""  # the form of a text that is no plural
_PLACEHOLDER = re.compile(r"%%|%(?:(\d+)\$)?[-+0,#]*(\d*(?:\.\d+)?)(l{0,2}[diuxX]|@|[sScCbB]|l?[feEgG])")
_ESCAPE = re.compile(r"\\u([0-9a-fA-F]{4})|\\(.)|\"|\s+", re.S)
_KINDS = {**dict.fromkeys("sScCbB@", "text"), **dict.fromkeys("diuxX", "number"), **dict.fromkeys("feEgG", "decimal")}


@dataclass(frozen=True)
class Text:
    forms: Mapping[str, str]  # by plural category, or SINGLE
    path: str
    line: int

    @property
    def plural(self) -> bool:
        return SINGLE not in self.forms

    def placeholders(self) -> dict[str, tuple[str, ...]]:
        return {form: tuple(sorted(set(re.findall(r"⟨(.*?)⟩", text)))) for form, text in self.forms.items()}


@dataclass
class Table:
    """The texts of one place: the resources of an Android source set, or one string catalog."""
    path: str
    admin: bool
    texts: dict[str, dict[str, Text]] = field(default_factory=dict)  # by key, then by language
    untranslated: set[str] = field(default_factory=set)


@dataclass
class Texts:
    tables: list[Table] = field(default_factory=list)
    problems: list[Problem] = field(default_factory=list)

    def keys(self, admin: bool | None = None) -> set[str]:
        return {key for table in self.tables if admin is None or table.admin == admin for key in table.texts}

    def count(self) -> int:
        return sum(len(table.texts) for table in self.tables)


def normal(text: str) -> str:
    """Replaces every placeholder by its position and kind."""
    count = 0

    def replace(m: re.Match[str]) -> str:
        nonlocal count
        if m.group() == "%%":
            return "%"
        count += not m.group(1)
        precision = m.group(2) if m.group(2).startswith(".") else ""
        return f"⟨{m.group(1) or count}:{_KINDS[m.group(3)[-1]]}{precision}⟩"
    return _PLACEHOLDER.sub(replace, text)


def unescape(text: str) -> str:
    """What Android shows for the text of a resource. White space outside double quotes is one space."""
    quoted = False

    def replace(m: re.Match[str]) -> str:
        nonlocal quoted
        if m.group(1):
            return chr(int(m.group(1), 16))
        if m.group(2):
            return {"n": "\n", "t": "\t"}.get(m.group(2), m.group(2))
        if m.group() == '"':
            quoted = not quoted
            return ""
        return m.group() if quoted else " "
    return _ESCAPE.sub(replace, text).strip()


def android_texts(tree: Tree, config: Config) -> Texts:
    found = Texts()
    source = next(iter(config.languages))
    for admin, roots in ((False, config.android.texts), (True, config.android.admin_texts)):
        table = Table(", ".join(roots), admin)
        for path in tree.under(roots, ".xml"):
            m = re.search(r"/values(?:-([\w+-]+))?/[^/]+$", path)
            if m:
                _read_resources(found, table, tree, path, m.group(1) or source, config)
        found.tables.append(table)
    for path in tree.under([config.android.root], ".xml"):
        if "/res/values" in path and not inside(path, [*config.android.texts, *config.android.admin_texts]) and "<string" in tree.files[path]:
            found.problems.append(Problem("E-TEXT-UNREADABLE", path, 0, "These texts are outside the directories that the checker reads.",
                                          f"Move them, or add the directory to android.texts in {CONFIG}."))
    return found


def _read_resources(found: Texts, table: Table, tree: Tree, path: str, language: str, config: Config) -> None:
    text = tree.files[path]
    try:
        root = ElementTree.fromstring(text)
    except ElementTree.ParseError as error:
        found.problems.append(Problem("E-TEXT-UNREADABLE", path, error.position[0], f"This is not valid XML: {error}.", "Fix the file."))
        return
    lines = {(m.group(1), m.group(2)): text.count("\n", 0, m.start()) + 1
             for m in re.finditer(r'<(string|plurals)\b[^>]*?\bname="([^"]+)"', text)}
    for element in root:
        key = element.get("name", "")
        if element.tag == "string":
            forms = {SINGLE: normal(unescape("".join(element.itertext())))}
        elif element.tag == "plurals":
            forms = {item.get("quantity", ""): normal(unescape("".join(item.itertext()))) for item in element}
        elif element.tag in ("string-array", "array"):
            found.problems.append(Problem("E-TEXT-UNREADABLE", path, 0, f"The checker does not read <{element.tag}> ({key}).",
                                          "Give each text a <string> of its own."))
            continue
        else:
            continue
        if language not in config.languages:
            found.problems.append(Problem("E-TEXT-UNREADABLE", path, 0, f'These are texts in "{language}", a language the checker does not know.',
                                          f"Add the language with its plural categories to [languages] in {CONFIG}."))
            return
        read = Text(forms, path, lines.get((element.tag, key), 0))
        if other := table.texts.setdefault(key, {}).get(language):
            found.problems.append(Problem("E-TEXT-UNREADABLE", path, read.line,
                                          f'The name "{key}" is there twice in "{language}", also in {other.path}:{other.line}.',
                                          "Give one of them another name. A <string> and a <plurals> cannot share one either, because Apple has one list."))
        table.texts[key][language] = read
        if element.get("translatable") == "false":
            table.untranslated.add(key)


def apple_texts(tree: Tree, config: Config) -> Texts:
    """The string catalogs under the sources."""
    found = Texts()
    for path in tree.under(config.apple.sources, ".xcstrings"):
        text = tree.files[path]
        table = Table(path, inside(path, config.apple.admin_sources))
        try:
            strings = json.loads(text)["strings"]
        except (ValueError, KeyError, TypeError) as error:
            found.problems.append(Problem("E-TEXT-UNREADABLE", path, 0, f"This is not a string catalog: {error!r}.",
                                          "Fix the file, or save it again in Xcode."))
            continue
        for key, entry in strings.items():
            place = re.search(rf'^\s*{re.escape(json.dumps(key, ensure_ascii=False))}\s*:', text, re.M)
            line = text.count("\n", 0, place.start()) + 1 if place else 0
            table.texts[key] = {}
            if entry.get("shouldTranslate") is False:
                table.untranslated.add(key)
            for language, content in entry.get("localizations", {}).items():
                if language not in config.languages:
                    found.problems.append(Problem("E-TEXT-UNREADABLE", path, line, f'{key} has a text in "{language}", a language the checker does not know.',
                                                  f"Add the language with its plural categories to [languages] in {CONFIG}."))
                    continue
                forms = _catalog_forms(content)
                if forms is None:
                    found.problems.append(Problem(
                        "E-TEXT-UNREADABLE", path, line, f"The checker cannot read {key} in {language}.",
                        "It reads a plain text, a plural, and a text with one plural substitution. Write the text in one of these forms."))
                elif forms:
                    table.texts[key][language] = Text(forms, path, line)
        found.tables.append(table)
    for path in tree.under([config.apple.root], ""):
        # iOS itself reads InfoPlist, which has the name of the app and the permission texts. Android has no such texts.
        if path.endswith((".strings", ".stringsdict")) or (path.endswith(".xcstrings") and not inside(path, config.apple.sources)):
            if path.rsplit("/", 1)[-1].split(".")[0] != "InfoPlist":
                found.problems.append(Problem("E-TEXT-UNREADABLE", path, 0, "The checker does not read this file with texts.",
                                              f"Put the texts into a string catalog (.xcstrings) in {', '.join(config.apple.sources)}."))
    return found


def _catalog_forms(content: Mapping[str, Any]) -> dict[str, str] | None:
    """The forms of one language in a string catalog. Empty when it is not translated yet, None when it cannot be read."""
    try:
        if set(content) == {"stringUnit"}:
            unit = content["stringUnit"]
            return {SINGLE: normal(unit["value"])} if unit.get("state") != "new" and unit["value"] else {}
        if set(content) == {"variations"} and set(content["variations"]) == {"plural"}:
            return _plural_forms(content["variations"]["plural"], "{}", "")
        if set(content) == {"stringUnit", "substitutions"} and len(content["substitutions"]) == 1:
            (name, substitution), = content["substitutions"].items()
            value = content["stringUnit"]["value"]
            if value.count(f"%#@{name}@") == 1 and set(substitution["variations"]) == {"plural"}:
                argument = f"%{substitution.get('argNum', 1)}${substitution['formatSpecifier']}"
                whole = value.replace("{", "{{").replace("}", "}}").replace(f"%#@{name}@", "{}")
                return _plural_forms(substitution["variations"]["plural"], whole, argument)
    except (KeyError, TypeError, AttributeError, ValueError):
        pass
    return None


def _plural_forms(plural: Mapping[str, Mapping[str, Mapping[str, str]]], whole: str, argument: str) -> dict[str, str]:
    forms = {}
    for category, form in plural.items():
        unit = form["stringUnit"]
        if unit.get("state") != "new" and unit["value"]:
            forms[category] = normal(whole.format(unit["value"].replace("%arg", argument)))
    return forms


def android_sha(texts: Texts, key: str, languages: Mapping[str, object]) -> str:
    """Eight hex digits that change with any Android text of the key, in any language and in either app."""
    parts = []
    for table in texts.tables:
        for language in languages:
            if text := table.texts.get(key, {}).get(language):
                parts += [text.forms[form] for form in sorted(text.forms)]
    return hashlib.sha256("\n".join(parts).encode()).hexdigest()[:8]
