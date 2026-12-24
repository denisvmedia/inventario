"""The operations of the server, as go/docs/swagger.json lists them, and how a path is matched to them."""

from __future__ import annotations

import json
import re
from collections.abc import Iterable, Sequence
from enum import Enum, IntEnum
from functools import cached_property, lru_cache
from itertools import product
from typing import NamedTuple

from .problem import ToolError
from .tree import SWAGGER

METHODS = ("GET", "POST", "PUT", "PATCH", "DELETE")
OPERATION = re.compile(rf"(?:{'|'.join(METHODS)}) /\S*")


class Unknown(Enum):
    """A part of a path that the code does not spell out."""
    VALUE = "one segment with a value"
    NAME = "one segment with the value of a variable"
    REST = "any number of segments"
    PATH = "the path the caller of the function gives"


class Word(NamedTuple):
    options: tuple[str, ...]


Segment = Word | Unknown


class Request(NamedTuple):
    """What a call sends. Without methods the code around the call does not tell the method."""
    methods: tuple[str, ...]
    segments: tuple[Segment, ...]

    def __str__(self) -> str:
        names = {Unknown.VALUE: "{…}", Unknown.NAME: "{…}", Unknown.REST: "…", Unknown.PATH: "…"}
        path = "/".join(names[s] if isinstance(s, Unknown) else "|".join(s.options) for s in self.segments)
        return f"{' or '.join(self.methods) or 'some method'} /{path}"

    def variants(self) -> list[Request]:
        """One request for each method and each choice of words."""
        choices: list[list[Segment]] = [[s] if isinstance(s, Unknown) else [Word((option,)) for option in s.options] for s in self.segments]
        return [Request((method,) if method else (), segments) for method in self.methods or ("",) for segments in product(*choices)]


class Match(IntEnum):
    """How a request is compared with a path of the server."""
    EXACT = 0  # a word is the same word, and a value stands for a {parameter}
    VALUES = 1  # a value can also be a word of the server
    ANY = 2  # and a word can also be the value of a parameter


class Server:
    def __init__(self, text: str):
        try:
            paths = json.loads(text)["paths"]
        except (ValueError, KeyError) as error:
            raise ToolError(f"{SWAGGER} cannot be read: {error!r}") from error
        self.operations = frozenset(f"{method.upper()} {path}" for path, item in paths.items() for method in item if method.upper() in METHODS)
        self._parts = [(operation, operation.split(" ")[0], operation.split("/")[1:]) for operation in sorted(self.operations)]
        self._matches: dict[tuple[Request, Match], frozenset[str]] = {}

    @cached_property
    def roots(self) -> frozenset[str]:
        """The first words of all paths."""
        return frozenset(operation.split("/")[1] for operation in self.operations)

    def matching(self, request: Request, match: Match = Match.EXACT) -> frozenset[str]:
        """The operations a request can mean."""
        key = (request, match)
        if key not in self._matches:
            self._matches[key] = frozenset(
                operation for operation, method, parts in self._parts
                if (not request.methods or method in request.methods) and _fits(request.segments, parts, match))
        return self._matches[key]


def _fits(segments: Sequence[Segment], parts: Sequence[str], match: Match) -> bool:
    if not segments:
        return not parts
    first, rest = segments[0], segments[1:]
    if first in (Unknown.REST, Unknown.PATH):
        return match > Match.EXACT and any(_fits(rest, parts[n:], match) for n in range(len(parts) + 1))
    if not parts:
        return False
    parameter = parts[0].startswith("{")
    if isinstance(first, Word):
        same = parts[0] in first.options or (match is Match.ANY and parameter)
    else:
        same = parameter or match > Match.EXACT
    return same and _fits(rest, parts[1:], match)


def nearest(operation: str, others: Iterable[str]) -> int:
    """How many leading path segments the operation shares with one of the others."""
    parts = operation.split(" ")[-1].split("/")

    def shared(other: str) -> int:
        count = 0
        for a, b in zip(parts, other.split(" ")[-1].split("/"), strict=False):
            if a != b:
                break
            count += 1
        return count - 1
    return max((shared(other) for other in others), default=0)


@lru_cache(maxsize=16)
def server(text: str) -> Server:
    return Server(text)
