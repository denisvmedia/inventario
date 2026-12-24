"""Declarations in Kotlin files: functions with their parameters and bodies, classes, constants."""

from __future__ import annotations

import re
from dataclasses import dataclass
from functools import cached_property, lru_cache

from .source import Argument, Source

_FUNCTION = re.compile(
    r"(?P<modifiers>(?:\b\w+\s+)*)\bfun\s+(?:<[^()={}]*?>\s*)?(?:(?P<receiver>[^()\n={}]*?)\.)?(?P<name>\w+|`[^`\n]+`)\s*(?=\()")
_CLASS = re.compile(r"\b(?P<kind>enum\s+class|class|object|interface)\s+(?P<name>\w+)")
_VALUE = re.compile(r"\b(?:val|var|typealias)\s+(?:<[^()={}]*?>\s*)?(?:[^()\n={}:]*?\.)?(?P<name>\w+)")
_CONSTANT = re.compile(r'\bconst\s+val\s+(\w+)(?:\s*:\s*String)?\s*=\s*(?=")')
_PARAMETER = re.compile(
    r"(?:@[\w:.]+(?:\([^)]*\))?\s*)*(?P<modifiers>(?:\w+\s+)*)(?P<name>\w+)\s*:\s*(?P<type>[^=]+?)\s*(?:=\s*(?P<default>.*))?", re.S)
_CONTINUES = re.compile(r"\s*(?:\?\.|\.|\?:|&&|\|\||[+*/%-] |else\b|as\b|in\b|[:{])")
_UNFINISHED = re.compile(r"(?:[=+*/%(,&|:-]|->|\belse|\btry|\breturn|\bin|\bas)\s*$")


@dataclass(frozen=True)
class Parameter:
    name: str
    type: str
    vararg: bool
    default: Argument | None


@dataclass(frozen=True)
class Function:
    name: str
    receiver: str
    offset: int  # of the name
    private: bool
    parameters: tuple[Parameter, ...]
    body: tuple[int, int]

    def parameter(self, name: str) -> Parameter | None:
        return next((p for p in self.parameters if p.name == name), None)


@dataclass(frozen=True)
class Class:
    name: str
    enum: bool
    offset: int
    header: int  # offset after the name
    body: tuple[int, int]


class KotlinFile(Source):
    @cached_property
    def functions(self) -> list[Function]:
        found = []
        for m in _FUNCTION.finditer(self.code):
            arguments, end = self.arguments(m.end(), types=True)
            receiver = re.sub(r"<.*>|\?", "", m.group("receiver") or "").strip()
            found.append(Function(
                m.group("name").strip("`"), receiver, m.start("name"), "private" in m.group("modifiers").split(),
                tuple(p for a in arguments if (p := self._parameter(a))), self._body(end, function=True)))
        return found

    def _parameter(self, argument: Argument) -> Parameter | None:
        m = _PARAMETER.fullmatch(self.code, argument.start, argument.end)
        if not m:
            return None
        default = Argument(None, m.start("default"), m.end("default")) if m.group("default") else None
        return Parameter(m.group("name"), m.group("type").strip(), "vararg" in m.group("modifiers").split(), default)

    @cached_property
    def classes(self) -> list[Class]:
        return [Class(m.group("name"), m.group("kind").startswith("enum"), m.start("name"), m.end(), self._body(m.end(), function=False))
                for m in _CLASS.finditer(self.code)]

    def _body(self, i: int, function: bool) -> tuple[int, int]:
        """The body that follows a header: a block, or the expression after '='. An empty range when there is none."""
        depth = 0
        for m in re.compile(r"[(\[)\]{}=\n]").finditer(self.code, i):
            token = m.group()
            if token == "{" and not depth:
                return m.start(), self._closed(m.start())
            if token == "=" and not depth and function:
                return m.end(), self._expression(m.end())
            if token in "([{":
                depth += 1
            elif token in ")]}":
                if not depth:
                    break
                depth -= 1
            elif token == "\n" and not depth:
                before = self.code[i:m.start()].rstrip()[-1:]
                if before not in (":", ",") and not re.compile(r"\s*(?:[:{(=]|private\b|internal\b|where\b)").match(self.code, m.end()):
                    break
        return i, i

    def _closed(self, opening: int) -> int:
        depth = 0
        for m in re.compile(r"[{}]").finditer(self.code, opening):
            depth += 1 if m.group() == "{" else -1
            if not depth:
                return m.end()
        return len(self.code)

    def _expression(self, start: int) -> int:
        depth = 0
        for m in re.compile(r"[(\[{)\]}\n]").finditer(self.code, start):
            token = m.group()
            if token in "([{":
                depth += 1
            elif token in ")]}":
                if not depth:
                    return m.start()
                depth -= 1
            elif not depth and self.code[start:m.start()].strip() and not _UNFINISHED.search(self.code, start, m.start()) \
                    and not _CONTINUES.match(self.code, m.end()):
                return m.start()
        return len(self.code)

    def around(self, offset: int) -> list[Function]:
        """The functions whose body has the offset, the outer one first."""
        return [f for f in self.functions if f.body[0] <= offset < f.body[1]]

    def classes_around(self, offset: int) -> list[str]:
        return [c.name for c in self.classes if c.body[0] <= offset < c.body[1]]

    @cached_property
    def constants(self) -> dict[str, str]:
        found = {}
        for m in _CONSTANT.finditer(self.code):
            literal = self.literals.get(m.end())
            if literal and literal.value is not None:
                found[m.group(1)] = literal.value
        return found

    @cached_property
    def symbols(self) -> frozenset[str]:
        """What the file declares outside function bodies."""
        names = [(f.offset, f.name) for f in self.functions] + [(c.offset, c.name) for c in self.classes]
        names += [(m.start(), m.group("name")) for m in _VALUE.finditer(self.code)]
        bodies = [f.body for f in self.functions]
        return frozenset(name for offset, name in names if not any(start <= offset < end for start, end in bodies))

    def enum_value(self, enum: str, entry: str, prop: str) -> str | None:
        """The text that the entry of an enum class passes for one of its properties."""
        for c in self.classes:
            if c.name != enum or not c.enum:
                continue
            opening = self.code.find("(", c.header, c.body[0])
            if opening < 0:
                return None
            names = [p.name for a in self.arguments(opening, types=True)[0] if (p := self._parameter(a))]
            called = re.compile(rf"\b{re.escape(entry)}\s*(?=\()").search(self.code, *c.body)
            if prop not in names or not called:
                return None
            values = self.arguments(called.end())[0]
            index = names.index(prop)
            value = next((a for a in values if a.name == prop), values[index] if index < len(values) else None)
            literal = value and self.literal(value.start, value.end)
            return literal.value if literal else None
        return None


@lru_cache(maxsize=1024)
def kotlin(path: str, text: str) -> KotlinFile:
    return KotlinFile(path, text)
