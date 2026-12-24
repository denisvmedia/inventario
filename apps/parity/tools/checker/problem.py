"""What a check found, with the place and the next step."""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass


@dataclass(frozen=True, order=True)
class Problem:
    code: str
    path: str
    line: int
    found: str
    todo: str = ""

    def __str__(self) -> str:
        place = f"{self.path}:{self.line}" if self.line else self.path
        lines = [f"{self.code}  {place}", *self.found.split("\n"), *self.todo.split("\n")]
        return "\n    ".join(line for line in lines if line)


class ToolError(Exception):
    """The checker cannot do its work. It is never a reason to pass."""


def ordered(problems: Iterable[Problem]) -> list[Problem]:
    return sorted(set(problems))
