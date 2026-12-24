"""The screens an app registers in its navigation."""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from .config import Config
from .kotlin import KotlinFile, kotlin
from .problem import Problem
from .source import Argument
from .swift import swift
from .tree import Tree, inside

# `composable` always registers a screen. `dialog` and `navigation` are names for other things too, unless they are imported.
_IMPORTED = re.compile(r"\bimport\s+androidx\.navigation\.(?:compose\.)?(composable|dialog|navigation|\*)(?:[ \t]+as[ \t]+(\w+))?")
_APPLE_ENUMS = {"inventory": "Route", "admin": "AdminRoute"}


@dataclass(frozen=True)
class Route:
    app: str
    name: str
    path: str
    line: int


@dataclass
class Routes:
    routes: list[Route] = field(default_factory=list)
    problems: list[Problem] = field(default_factory=list)


def android_routes(tree: Tree, config: Config) -> Routes:
    """The arguments of `composable(...)`: a text, a constant, or a property of an enum entry such as Tab.Items.route."""
    found = Routes()
    files = [kotlin(name, tree.files[name]) for name in tree.under(config.android.sources, ".kt")]
    for file in files:
        app = "admin" if inside(file.path, config.android.admin_sources) else "inventory"
        registrars = {"composable": "composable"}
        for name, alias in _IMPORTED.findall(file.code):
            registrars |= {n: n for n in ("dialog", "navigation")} if name == "*" else {alias or name: name}
        for m in re.finditer(rf"(?<!\w)({'|'.join(sorted(registrars))})\s*(<[^()]*?>)?\s*(?=[({{])", file.code):
            arguments = file.arguments(m.end())[0] if file.code[m.end()] == "(" else []
            position = 1 if registrars[m.group(1)] == "navigation" else 0
            plain = [a for a in arguments if a.name is None]
            given = next((a for a in arguments if a.name == "route"), plain[position] if len(plain) > position else None)
            name = _text(files, file, given) if given and not m.group(2) else None
            if name:
                found.routes.append(Route(app, name, file.path, file.line(m.start())))
            else:
                shown = file.text[given.start:given.end] if given else m.group()
                found.problems.append(Problem(
                    "E-ROUTE-UNREADABLE", file.path, file.line(m.start()), f"The checker cannot read the route of this screen: `{' '.join(shown.split())}`.",
                    'Write it as a text, a `const val`, or a property of an enum entry such as Tab.Items.route.'))
    return found


def _text(files: list[KotlinFile], file: KotlinFile, given: Argument) -> str | None:
    if literal := file.literal(given.start, given.end):
        return literal.value
    expression = file.code[given.start:given.end]
    if m := re.fullmatch(r"(?:\w+\.)?([A-Z]\w*)\.(\w+)\.(\w+)", expression):
        values = {v for f in [file, *files] if (v := f.enum_value(*m.groups()))}
        return values.pop() if len(values) == 1 else None
    if re.fullmatch(r"\w+", expression):
        everywhere = {f.constants[expression] for f in files if expression in f.constants}
        return file.constants.get(expression) or (everywhere.pop() if len(everywhere) == 1 else None)
    return None


def apple_routes(tree: Tree, config: Config) -> Routes:
    """The cases of the enums Route and AdminRoute."""
    found = Routes()
    for path in tree.under(config.apple.sources, ".swift"):
        file = swift(path, tree.files[path])
        for app, enum in _APPLE_ENUMS.items():
            found.routes += [Route(app, name, path, line) for name, line in file.cases(enum)]
    return found
