"""The rules for texts: complete translations, and the same texts on both platforms."""

from __future__ import annotations

from collections.abc import Iterator, Mapping

from .config import StringEntry
from .exceptions import exception_fields, latest
from .facts import Facts
from .problem import Problem
from .texts import SINGLE, Table, Text, android_sha
from .tree import STRINGS

# A plural form for exactly one number can say the number in words: "every day". The Russian "one" is also 21 and 31.
ONE_NUMBER = frozenset({("en", "one"), ("cs", "one")})

Translations = Mapping[str, Text]  # by language


def text_rules(facts: Facts) -> Iterator[Problem]:
    for platform in facts.platforms:
        for table in facts.texts[platform.name].tables:
            for key, texts in table.texts.items():
                yield from _complete(facts, platform.name, table, key, texts)
    seen = set()
    for entry in facts.catalog.strings:
        name = f"[[{entry.table}]] {entry.key}"
        if (entry.table, entry.key) in seen:
            yield Problem("E-ID", STRINGS, entry.line, f"{name} is there twice.", "Remove one of them.")
        seen.add((entry.table, entry.key))
        yield from exception_fields(facts.today, STRINGS, entry.line, name, "", entry.reason, entry.issue, entry.expires)
    yield from _same(facts)
    yield from _dead(facts)


def _place(facts: Facts, texts: Translations) -> tuple[str, int] | None:
    """Where to look at a text: in the source language, or in the first language that has it."""
    text = next((texts[language] for language in facts.config.languages if language in texts), None)
    return (text.path, text.line) if text else None


# ---- one platform


def _complete(facts: Facts, platform: str, table: Table, key: str, texts: Translations) -> Iterator[Problem]:
    languages = facts.config.languages
    source = next(iter(languages))
    path, line = _place(facts, texts) or (table.path, 0)
    keep = ' If it is the same in every language, mark it translatable="false".' if platform == "android" else ""
    for language in [source] if key in table.untranslated else languages:
        if language not in texts:
            yield Problem("E-TRANSLATION", path, line, f'{platform}: the text "{key}" has no "{language}" version.',
                          f"Add it. Every text has {', '.join(languages)}.{keep}")
    if source not in texts:
        return
    original = texts[source]
    wanted = original.placeholders().get("other" if original.plural else SINGLE, ())
    for language, text in texts.items():
        if text.plural != original.plural:
            yield Problem("E-PLURAL", text.path, text.line,
                          f'{platform}: "{key}" is a plural in one language and a plain text in another ({source}, {language}).',
                          "Use the same kind in every language.")
            continue
        if text.plural and set(text.forms) != set(languages[language]):
            missing = [c for c in languages[language] if c not in text.forms]
            extra = sorted(set(text.forms) - set(languages[language]))
            found = "; ".join(f"{what} {', '.join(forms)}" for what, forms in (("it lacks", missing), ("it has the unused", extra)) if forms)
            yield Problem("E-PLURAL", text.path, text.line, f'{platform}: the plural "{key}" in "{language}": {found}.',
                          f'"{language}" has the forms {", ".join(languages[language])}.')
        for form, placeholders in text.placeholders().items():
            fewer = (language, form) in ONE_NUMBER and set(placeholders) <= set(wanted)
            if placeholders != wanted and not fewer:
                of_form = f" ({form})" if form else ""
                yield Problem(
                    "E-PLACEHOLDER", text.path, text.line,
                    f'{platform}: "{key}" in "{language}"{of_form} has the placeholders {_shown(placeholders)}, '
                    f'and "{source}" has {_shown(wanted)}.',
                    "Use the same ones in every language. The number is the position, as in %1$s and %2$d.")


def _shown(placeholders: tuple[str, ...]) -> str:
    return ", ".join(placeholders) or "none"


# ---- both platforms


def _views(facts: Facts) -> Iterator[tuple[str, dict[str, Translations], dict[str, Translations]]]:
    """For each app its name and its texts on Android and on Apple. The admin app lays its own texts over the shared ones."""
    def table(platform: str, admin: bool) -> dict[str, Translations]:
        merged: dict[str, Translations] = {}
        for t in facts.texts[platform].tables:
            if t.admin == admin:
                merged |= t.texts
        return merged
    android, android_admin = table("android", False), table("android", True)
    apple, apple_admin = table("apple", False), table("apple", True)
    yield "inventory", android, apple
    if apple_admin:
        yield "admin", android | android_admin, apple | apple_admin


def _same(facts: Facts) -> Iterator[Problem]:
    entries = {(e.table, e.key): e for e in facts.catalog.strings}
    admin_only = facts.texts["android"].keys(admin=True) - facts.texts["android"].keys(admin=False)
    reported: set[str] = set()  # The admin app shares most texts, and one message for a key is enough.
    for app, android, apple in _views(facts):
        for key in sorted(apple.keys() - reported):
            texts = apple[key]
            path, line = _place(facts, texts) or (STRINGS, 0)
            if app == "inventory" and key in admin_only:
                yield Problem("E-ADMIN-LEAK", path, line,
                              f'"{key}" is a text of the Android admin app, and it is in a table that the Apple inventory app has.',
                              "Move it to the table of the admin module.")
            elif key not in android:
                if ("apple_only", key) not in entries:
                    reported.add(key)
                    yield Problem("E-KEY-APPLE-ONLY", path, line, f'The text "{key}" exists on Apple only.',
                                  "Use the key that Android has for this text. "
                                  f"If Android has no such text, add to {STRINGS}:\n{new_entry(facts, 'apple_only', key)}")
            elif differs := _differs(facts, android[key], texts):
                reported.add(key)
                yield from _wording(facts, entries.get(("wording", key)), key, path, line, differs)
    if facts.config.apple.complete:
        yield from _android_only(facts, entries)


def _android_only(facts: Facts, entries: Mapping[tuple[str, str], StringEntry]) -> Iterator[Problem]:
    shared, everywhere = facts.texts["apple"].keys(admin=False), facts.texts["apple"].keys()
    for table in facts.texts["android"].tables:
        for key, texts in table.texts.items():
            if key not in (everywhere if table.admin else shared) and ("android_only", key) not in entries:
                path, line = _place(facts, texts) or (table.path, 0)
                yield Problem("E-KEY-ANDROID-ONLY", path, line, f'The text "{key}" exists on Android only.',
                              "Add it to the Apple app under the same key. "
                              f"If Apple does not need it, add to {STRINGS}:\n{new_entry(facts, 'android_only', key)}")


def _differs(facts: Facts, android: Translations, apple: Translations) -> str:
    """The first language in which the texts differ, with both texts. Empty when they are the same."""
    for language in facts.config.languages:
        if language in android and language in apple and dict(android[language].forms) != dict(apple[language].forms):
            forms = sorted({**android[language].forms, **apple[language].forms})
            form = next(f for f in forms if android[language].forms.get(f) != apple[language].forms.get(f))
            name = f"{language}, {form}" if form else language
            return f'{name}\n  Android: {_text(android[language], form)}\n  Apple:   {_text(apple[language], form)}'
    return ""


def _text(text: Text, form: str) -> str:
    return repr(text.forms[form]) if form in text.forms else "none"


def _wording(facts: Facts, entry: StringEntry | None, key: str, path: str, line: int, differs: str) -> Iterator[Problem]:
    sha = android_sha(facts.texts["android"], key, facts.config.languages)
    accept = f"python3 apps/parity/tools/parity.py strings --accept {key}"
    if not entry:
        yield Problem("E-TEXT", path, line, f'The text "{key}" is not the same on both platforms: {differs}',
                      "Copy the text of the platform that is right to the other one, in every language.\n"
                      f"If they have to differ, add to {STRINGS}:\n{new_entry(facts, 'wording', key)}")
    elif entry.android_sha != sha:
        yield Problem("E-TEXT-STALE", STRINGS, entry.line, f"The Android text of {key} changed after this difference was accepted. Now: {differs}",
                      f"Read the new Android text and change the Apple one if it has to follow. Then run\n  {accept}")


def new_entry(facts: Facts, table: str, key: str) -> str:
    """An entry of strings.toml to paste. The check fails until the reason and the issue are filled in."""
    lines = [f"[[{table}]]", f'key = "{key}"', 'reason = ""', "issue = 0", f"expires = {latest(facts.today).isoformat()}"]
    if table == "wording":
        lines.append(f'android_sha = "{android_sha(facts.texts["android"], key, facts.config.languages)}"')
    return "\n".join(f"  {line}" for line in lines)


def _dead(facts: Facts) -> Iterator[Problem]:
    """Entries of strings.toml that no longer describe a difference."""
    android, apple = facts.texts["android"].keys(), facts.texts["apple"].keys()
    different = {key for _, a, b in _views(facts) for key in a.keys() & b.keys() if _differs(facts, a[key], b[key])}
    for entry in facts.catalog.strings:
        on = [name for name, keys in (("Android", android), ("Apple", apple)) if entry.key in keys]
        where = f"it is on {' and '.join(on)}" if on else "no platform has it"
        alive = {"android_only": on == ["Android"], "apple_only": on == ["Apple"], "wording": entry.key in different}[entry.table]
        if not alive:
            why = "the texts are the same" if entry.table == "wording" and len(on) == 2 else where
            yield Problem("E-STRINGS-DEAD", STRINGS, entry.line, f"[[{entry.table}]] {entry.key} explains nothing: {why}.", "Remove the entry.")
