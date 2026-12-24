"""Swift files: declared symbols, enum cases, and the operations the Apple apps call."""

from __future__ import annotations

import re
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from functools import cached_property, lru_cache

from .android_calls import MARK, Calls, Site
from .config import Config
from .problem import Problem
from .server import METHODS, server
from .source import Source
from .tree import CONFIG, SWAGGER, Tree, inside

_DECLARATION = re.compile(r"\b(?:struct|class|enum|actor|protocol|func|typealias|extension|static\s+let|static\s+var)\s+(?:[\w.]+\.)?(\w+|`\w+`)")
_TYPE = re.compile(r"\b(?:struct|class|enum|actor|extension)\s+([\w.]+)[^{}\n]*(?:\n[^{}\n]*)?\{")
_GENERIC = r"(?:\s*<[^(){}=]*>)?"  # APIOperation can have the type of its answer
_OPERATION = re.compile(rf"\bAPIOperation{_GENERIC}\s*(?=\()")
_HIDDEN_OPERATION = re.compile(
    rf"\bAPIOperation{_GENERIC}\s*\.\s*init\b|\bAPIOperation{_GENERIC}\s*\]?\s*=\s*\[?\s*\.init\b"
    r"|\btypealias\s+\w+[^=\n]*=\s*(?:\w+\s*\.\s*)*APIOperation\b")
_CONSTANT = re.compile(rf"\bstatic\s+let\s+(\w+)(?:\s*:\s*APIOperation{_GENERIC})?\s*=\s*$")
_RAW_CLIENT = re.compile(r"\b(?:URLRequest|URLSession|NWConnection)\b")
# These load a file as well as an address, so a comment can say that no request is sent.
_LOADER = re.compile(r"\b[A-Z]\w*\s*\(\s*contentsOf\s*:|\bAsyncImage\b|\bWKWebView\b")


@dataclass(frozen=True)
class Declared:
    """An operation constant."""
    operation: str
    type: str
    name: str
    path: str
    line: int


class SwiftFile(Source):
    @cached_property
    def symbols(self) -> frozenset[str]:
        return frozenset(name.strip("`") for name in _DECLARATION.findall(self.code))

    @cached_property
    def types(self) -> list[tuple[str, int, int]]:
        """The name of each type with the range of its body."""
        return [(m.group(1).split(".")[-1], m.end() - 1, self._closed(m.end() - 1)) for m in _TYPE.finditer(self.code)]

    def _closed(self, opening: int) -> int:
        depth = 0
        for m in re.compile(r"[{}]").finditer(self.code, opening):
            depth += 1 if m.group() == "{" else -1
            if not depth:
                return m.end()
        return len(self.code)

    def cases(self, enum: str) -> list[tuple[str, int]]:
        """The cases of an enum with their lines. A `case` of a switch is deeper in the body and does not count."""
        found = []
        for m in re.finditer(rf"\benum\s+{enum}\b[^{{}}]*\{{", self.code):
            depth, start, end = 0, m.end(), self._closed(m.end() - 1)
            for token in re.compile(r"[{}]|\bcase\s+").finditer(self.code, start, end - 1):
                if token.group() in "{}":
                    depth += 1 if token.group() == "{" else -1
                elif not depth:
                    found += self._names(token.end())
        return found

    def _names(self, i: int) -> list[tuple[str, int]]:
        """The names after `case`: `a, b(Int), c = "x"`."""
        found, one = [], re.compile(r"\s*(\w+|`\w+`)\s*")
        while m := one.match(self.code, i):
            found.append((m.group(1).strip("`"), self.line(m.start(1))))
            i = m.end()
            if self.code[i:i + 1] == "(":
                i = self.arguments(i)[1]
            if value := re.compile(r'\s*=\s*(?:"\0*"|[\w.-]+)').match(self.code, i):
                i = value.end()
            comma = re.compile(r"\s*,").match(self.code, i)
            if not comma:
                break
            i = comma.end()
        return found


@lru_cache(maxsize=1024)
def swift(path: str, text: str) -> SwiftFile:
    return SwiftFile(path, text)


def read_apple_calls(tree: Tree, config: Config) -> Calls:
    """An operation counts as called when its constant is used, as in `Sellers.list`, outside its declaration."""
    calls, apple = Calls(), config.apple
    files = [swift(name, tree.files[name]) for name in tree.under(apple.sources, ".swift")]
    declared: list[Declared] = []

    def wrong(code: str, file: SwiftFile, offset: int, found: str, todo: str) -> None:
        calls.problems.append(Problem(code, file.path, file.line(offset), found, todo))

    for file in files:
        if inside(file.path, [apple.operations]):
            declared += _declared(file, wrong)
        else:
            for m in [*_OPERATION.finditer(file.code), *_HIDDEN_OPERATION.finditer(file.code)]:
                wrong("E-OP-UNREADABLE", file, m.start(), "An operation is declared outside the directory of the operations.",
                      f"Declare it as a constant in {apple.operations}/ and use the constant here.")
        if not any(f"/{file.path}".endswith(f"/{name}") for name in apple.network):
            for m in _RAW_CLIENT.finditer(file.code):
                wrong("E-OP-UNREADABLE", file, m.start(), f"`{m.group()}` sends a request that the checker cannot follow.",
                      f"Send it with an operation constant through {', '.join(apple.network)}.")
            _loaders(file, wrong, apple.network)

    for name in tree.under([apple.root], ".swift"):
        if not inside(name, [*apple.sources, *apple.tests]):
            file = swift(name, tree.files[name])
            for m in [*_OPERATION.finditer(file.code), *_RAW_CLIENT.finditer(file.code), *_LOADER.finditer(file.code)]:
                wrong("E-OP-UNREADABLE", file, m.start(), f"`{m.group().strip()}` is outside the directories that the checker reads.",
                      f"Move the code, or add its directory to apple.sources in {CONFIG}.")

    known = server(tree.files[SWAGGER]).operations
    seen: dict[str, Declared] = {}
    for constant in declared:
        name = f"{constant.type}.{constant.name}"
        if constant.operation not in known:
            calls.problems.append(Problem(
                "E-OP-UNKNOWN", constant.path, constant.line, f"{name} is {constant.operation}, and {SWAGGER} has no such operation.",
                f"Fix the path or the method. If the server gained the operation, run `make swagger-backend` to update {SWAGGER}."))
            continue
        if name in seen:
            other = seen[name]
            calls.problems.append(Problem(
                "E-OP-UNREADABLE", constant.path, constant.line, f"{other.path}:{other.line} declares {name} too, so a use of it can mean both.",
                "Give one of them another name."))
        seen.setdefault(name, constant)
        use = re.compile(rf"\b{constant.type}\s*\.\s*{constant.name}\b")
        sites = [Site(file.path, file.line(m.start()), frozenset({constant.operation}), "") for file in files for m in use.finditer(file.code)]
        if sites:
            calls.sites += sites
        else:
            calls.problems.append(Problem(
                "E-OP-UNUSED", constant.path, constant.line, f"{name} ({constant.operation}) is declared and never used.",
                f"Use it as {name}, or remove it until a screen calls it."))
    return calls


def _loaders(file: SwiftFile, wrong: Callable[[str, SwiftFile, int, str, str], None], network: Iterable[str]) -> None:
    """Every loader needs the comment `// parity-ops: none, <reason>` right above it, and every such comment a loader."""
    used = set()
    for m in _LOADER.finditer(file.code):
        line = file.line(m.start())
        used.add(line - 1)
        comment = file.comments.get(line - 1, "")
        if not re.fullmatch(rf"{MARK}\s*none\b[\s,:.]*[^\s,:.].*", comment):
            wrong("E-OP-UNREADABLE", file, m.start(), f"`{' '.join(m.group().split())}` can load an address of the server, which the checker cannot follow.",
                  f"Load it with an operation constant through {', '.join(network)}.\n"
                  f"If it only opens a local file, write on the line above: // {MARK} none, and the reason")
    for line, text in file.comments.items():
        if MARK in text and line not in used:
            wrong("E-OP-UNREADABLE", file, file.offset(line), f"This {MARK} comment stands above nothing that loads a file.",
                  "Remove it. The operations of a Swift file are the constants it uses.")


def _declared(file: SwiftFile, wrong: Callable[[str, SwiftFile, int, str, str], None]) -> list[Declared]:
    found = []
    for m in _HIDDEN_OPERATION.finditer(file.code):
        wrong("E-OP-UNREADABLE", file, m.start(), "The checker reads an operation only as APIOperation(...).",
              'Write static let name = APIOperation(.get, "/path").')
    for m in _OPERATION.finditer(file.code):
        arguments, _ = file.arguments(m.end())
        method = file.code[arguments[0].start:arguments[0].end] if arguments else ""
        path = file.literal(arguments[1].start, arguments[1].end) if len(arguments) > 1 else None
        constant = _CONSTANT.search(file.code, max(0, m.start() - 200), m.start())
        if method.lstrip(".").upper() not in METHODS or not path or path.value is None or not constant:
            wrong("E-OP-UNREADABLE", file, m.start(), f"The checker cannot read this operation: {' '.join(file.text[m.start():m.end() + 60].split())}…",
                  'Write static let name = APIOperation(.get, "/path"), with the path as in the OpenAPI file and no interpolation.')
            continue
        around = [name for name, start, end in file.types if start <= m.start() < end]
        if not around or around[-1] == "APIOperation":
            wrong("E-OP-UNREADABLE", file, m.start(), f"{constant.group(1)} is not in a type of its own, so the checker cannot tell where it is used.",
                  "Put it in an enum of its area, as in enum Sellers { static let list = ... }, and use it as Sellers.list.")
            continue
        found.append(Declared(f"{method.lstrip('.').upper()} {path.value}", around[-1], constant.group(1), file.path, file.line(m.start())))
    return found
