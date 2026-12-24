"""What an exception needs, in the catalog and in strings.toml."""

from __future__ import annotations

from collections.abc import Iterator
from datetime import date, timedelta

from .problem import Problem

MAX_DAYS = 365
NO_ISSUE = "Write the number of the GitHub issue, as in {field} = 3451."


def latest(today: date) -> date:
    """The last day on which a new exception can end."""
    return today + timedelta(days=MAX_DAYS)


def exception_fields(today: date, path: str, line: int, name: str, prefix: str, reason: str, issue: int, expires: date | None) -> Iterator[Problem]:
    """A reason, an issue, and an end that is not past. `prefix` stands before the names of the fields."""
    if not reason.strip():
        yield Problem("E-EXCEPTION", path, line, f"{name}: the exception has no reason.",
                      f'Write {prefix}reason = "..." for the person who reads it in a year.')
    if not issue:
        yield Problem("E-EXCEPTION", path, line, f"{name}: the exception has no issue.", NO_ISSUE.format(field=f"{prefix}issue"))
    if not expires:
        yield Problem("E-EXCEPTION", path, line, f"{name}: the exception has no date on which it ends.",
                      f"Write {prefix}expires = {latest(today).isoformat()} or earlier, without quotes.")
    elif expires > latest(today):
        yield Problem("E-EXCEPTION", path, line, f"{name}: the exception ends on {expires}, more than {MAX_DAYS} days ahead.",
                      f"Write {prefix}expires = {latest(today).isoformat()} or earlier.")
    elif expires < today:
        yield Problem("E-EXPIRED", path, line, f"{name}: the exception ended on {expires}.",
                      f'Look at it again. Its reason was: "{reason}"\n'
                      f"Remove the exception, or keep it with a new date: {prefix}expires = {latest(today).isoformat()} or earlier.")
