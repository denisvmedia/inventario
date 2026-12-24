"""Asks GitHub for the state of issues, with the gh command line tool."""

from __future__ import annotations

import json
import os
import subprocess

from .problem import ToolError


def _gh(*arguments: str) -> str:
    try:
        return subprocess.run(["gh", *arguments], check=True, capture_output=True, text=True, timeout=60).stdout
    except FileNotFoundError as error:
        raise ToolError("The option --online needs the command gh (https://cli.github.com).") from error
    except subprocess.TimeoutExpired as error:
        raise ToolError("GitHub did not answer within a minute, so the state of the issues is not known. Run the check again.") from error
    except subprocess.CalledProcessError as error:
        raise ToolError(f"gh failed, so the state of the issues is not known: {error.stderr.strip()}") from error


def issue_states(numbers: list[int]) -> dict[int, str]:
    """"open", "closed", or "not an issue of this repository"."""
    if not numbers:
        return {}
    repository = os.environ.get("GITHUB_REPOSITORY") or json.loads(_gh("repo", "view", "--json", "nameWithOwner"))["nameWithOwner"]
    owner, name = repository.split("/")
    fields = " ".join(f"i{n}: issueOrPullRequest(number: {n}) {{ ... on Issue {{ state }} }}" for n in numbers)
    query = f'query {{ repository(owner: "{owner}", name: "{name}") {{ {fields} }} }}'
    try:
        answer = json.loads(_gh("api", "graphql", "-f", f"query={query}"))["data"]["repository"]
        return {n: (answer[f"i{n}"] or {}).get("state", "not an issue of this repository").lower() for n in numbers}
    except (ValueError, KeyError, TypeError) as error:
        raise ToolError(f"GitHub sent an answer that cannot be read: {error!r}") from error
