"""Kotlin and Swift text in a form that patterns can search.

`code` is the text with comments and the contents of strings blanked. It has the length of the text, so an
offset means the same in both. The code inside a string template stays.
"""

from __future__ import annotations

import re
from bisect import bisect_right
from functools import lru_cache
from typing import NamedTuple

from .problem import ToolError

BLANK = "\0"
_CODE = re.compile(r"""(?=[/#"'`{}()])(?://[^\n]*|/\*|(\#*)(\"{3}|")|'(?:\\[^\n][^'\n]{0,5}|[^\\'\n])'|`[^`\n]*`|[{}()])""")
_COMMENT = re.compile(r"/\*|\*/")
_BRACKET = re.compile(r"<[\w\s,.?*<>]*>(?=\s*\()|[()\[\]{},]")
_TYPE_BRACKET = re.compile(r"(?<!-)>|[<()\[\]{},]")
_OPEN = {"}": "{", ")": "("}


class Literal(NamedTuple):
    start: int
    end: int
    value: str | None  # None when the string has a template


class Argument(NamedTuple):
    name: str | None
    start: int
    end: int


class Source:
    def __init__(self, path: str, text: str):
        self.path = path
        self.text = text
        self.literals: dict[int, Literal] = {}
        self.comments: dict[int, str] = {}  # // comments that have a line of their own, by line
        self._swift = path.endswith(".swift")
        self._starts = [0, *(m.end() for m in re.finditer("\n", text))]
        self._chars = list(text)
        self._read_code(0, None)
        self.code = "".join(self._chars)
        del self._chars

    def line(self, offset: int) -> int:
        return bisect_right(self._starts, offset)

    def offset(self, line: int) -> int:
        return self._starts[line - 1]

    def literal(self, start: int, end: int) -> Literal | None:
        """The string that is the whole of text[start:end], if there is one."""
        found = self.literals.get(start)
        return found if found and found.end == end else None

    def arguments(self, opening: int, types: bool = False) -> tuple[list[Argument], int]:
        """The arguments of the call whose bracket is at `opening`, and the offset after the closing bracket.

        With `types` the list is a parameter list, where < and > are brackets too.
        """
        depth, start, found = 0, opening + 1, []
        for m in (_TYPE_BRACKET if types else _BRACKET).finditer(self.code, opening + 1):
            token = m.group()
            if token in ("(", "[", "{", "<"):
                depth += 1
            elif token in (")", "]", "}", ">") and depth:
                depth -= 1
            elif not depth and token in (",", ")"):
                if argument := self._argument(start, m.start()):
                    found.append(argument)
                start = m.end()
                if token == ")":
                    return found, start
        raise ToolError(f"{self.path}:{self.line(opening)}: this bracket is never closed, as far as the checker can read")

    def _argument(self, start: int, end: int) -> Argument | None:
        while start < end and self.code[start].isspace():
            start += 1
        while end > start and self.code[end - 1].isspace():
            end -= 1
        if start == end:
            return None
        name = re.compile(r"(\w+)\s*=(?!=)\s*").match(self.code, start, end)
        return Argument(name.group(1), name.end(), end) if name else Argument(None, start, end)

    def _blank(self, start: int, end: int, filler: str) -> None:
        self._chars[start:end] = [c if c == "\n" and filler == " " else filler for c in self._chars[start:end]]

    def _read_code(self, i: int, closing: str | None) -> int:
        """Reads up to the bracket that closes a template, or to the end of the text."""
        depth = 0
        while m := _CODE.search(self.text, i):
            start, i, token = m.start(), m.end(), m.group()
            if token.startswith("//"):
                line = self.line(start)
                if not self.text[self._starts[line - 1]:start].strip():
                    self.comments[line] = token[2:].strip()
                self._blank(start, i, " ")
            elif token == "/*":
                i = self._read_comment(start)
            elif m.group(2):
                i = self._read_string(start, m.group(1), m.group(2), i)
            elif token[0] == "'":
                self._blank(start + 1, i - 1, BLANK)
            elif closing and token == closing and not depth:
                return i
            elif closing:
                depth += (token == _OPEN[closing]) - (token == closing)
        if closing:
            raise ToolError(f"{self.path}: a template in a string is never closed, as far as the checker can read")
        return len(self.text)

    def _read_comment(self, start: int) -> int:
        depth = 0
        for m in _COMMENT.finditer(self.text, start):
            depth += 1 if m.group() == "/*" else -1
            if not depth:
                self._blank(start, m.end(), " ")
                return m.end()
        raise ToolError(f"{self.path}:{self.line(start)}: this comment is never closed")

    def _read_string(self, start: int, hashes: str, quote: str, i: int) -> int:
        end = re.escape(quote + hashes)
        if self._swift:
            opener, closing = f"\\{hashes}(", ")"
            stops = rf"\\{hashes}\(|\\.|{end}"
        else:
            opener, closing = "${", "}"
            stops = (r'"""+' if quote == '"""' else r'\\.|"') + r"|\$\{|\$[A-Za-z_`]"
        if quote == '"':
            stops += r"|\n"
        pattern, plain, template = re.compile(stops, re.S), i, False
        while m := pattern.search(self.text, i):
            token = m.group()
            if token == opener:
                template = True
                self._blank(plain, m.end(), BLANK)
                i = self._read_code(m.end(), closing)
                self._blank(i - 1, i, BLANK)
                plain = i
            elif token[0] == "$":
                template = True
                i = m.end()
            elif token[0] == "\\":
                i = m.end()
            elif token == "\n":
                break
            else:
                self._blank(plain, m.end() - len(quote + hashes), BLANK)
                inner = self.text[start + len(hashes + quote):m.end() - len(quote + hashes)]
                self.literals[start] = Literal(start, m.end(), None if template else inner)
                return m.end()
        raise ToolError(f"{self.path}:{self.line(start)}: this string is never closed, as far as the checker can read")


@lru_cache(maxsize=1024)
def source(path: str, text: str) -> Source:
    return Source(path, text)
