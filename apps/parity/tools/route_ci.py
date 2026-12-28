#!/usr/bin/env python3
"""Decides whether a change has to run the CI of one mobile app, and with which server.

It writes two outputs: `run`, and `server`, which is true when the app has to be tested with the server of this
revision and not with a released one. When the answer cannot be computed for a change, both are true.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tomllib
from collections.abc import Iterable
from pathlib import Path
from typing import Any, NamedTuple

sys.dont_write_bytecode = True

from checker.config import PLATFORMS  # noqa: E402
from checker.facts import gather  # noqa: E402
from checker.problem import ToolError  # noqa: E402
from checker.rules import floors  # noqa: E402
from checker.tree import MANIFEST, ORACLE, SCENARIOS, SWAGGER, VECTORS  # noqa: E402
from parity import load, today  # noqa: E402


class App(NamedTuple):
    directory: str
    workflow: str
    version_file: str
    version: str  # the names in the version file
    build: str


APPS = {
    "android": App("apps/android/", ".github/workflows/android.yml", "apps/android/version.properties", "versionName", "versionCode"),
    "apple": App("apps/apple/", ".github/workflows/apple.yml", "apps/apple/version.xcconfig", "MARKETING_VERSION", "CURRENT_PROJECT_VERSION"),
}
# A change of the rules in here has to show that they work.
ROUTER = "apps/parity/tools/route_ci.py"


# One entry of `paths`, with * as the only wildcard. GitHub knows more of them, and _pattern does not.
_ENTRY = re.compile(r"""-\s+(?:'(?P<single>[^'?+\[\]]+)'|"(?P<double>[^"\\?+\[\]]+)"|(?P<plain>[\w./][^\s'":#?+\[\]]*))(?:\s+\#.*)?""")


def git(*args: str) -> bytes:
    return subprocess.check_output(["git", *args])


def server_files(workflow: str) -> re.Pattern[str]:
    """The Go sources behind the API of the app: the entries for go/ in the `paths` of its workflow.

    GitHub starts the workflow by the same list, so there is one list and not two that can differ. The OpenAPI file
    is not part of it, because only some of its changes matter.
    """
    block = re.search(r"^    paths:.*\n((?:      .*\n|\s*\n)+)", workflow, re.M)
    lines = [line.strip() for line in block.group(1).splitlines()] if block else []
    entries = []
    for line in lines:
        if line and not line.startswith("#"):
            entry = _ENTRY.fullmatch(line)
            if not entry:
                raise ToolError(f"The paths of the workflow have a line that cannot be read: {line}")
            entries.append(entry.group("single") or entry.group("double") or entry.group("plain"))
    wanted = [e for e in entries if e.startswith("go/") and e != SWAGGER]
    unwanted = [e[1:] for e in entries if e.startswith("!go/")]
    if not wanted:
        raise ToolError("The workflow has no list of server sources in its paths.")
    without = f"(?!(?:{'|'.join(map(_pattern, unwanted))})$)" if unwanted else ""
    return re.compile(f"{without}(?:{'|'.join(map(_pattern, wanted))})")


def _pattern(glob: str) -> str:
    """A path filter of GitHub: ** is any number of directories, * is a part of one name."""
    parts = {"**/": "(?:[^/]+/)*", "**": ".*", "*": "[^/]*"}
    return "".join(parts.get(part) or re.escape(part) for part in re.split(r"(\*\*/|\*\*|\*)", glob))


def called_paths(app: str) -> set[str]:
    """The API paths the app calls, read from its sources."""
    facts = gather(load(Path.cwd()), today())
    broken = [*facts.calls[app].problems, *(p for p in floors(facts) if app in p.found)]
    if broken:
        raise ToolError(f"The operations of the app are not known:\n{broken[0]}")
    return {operation.split(" ")[1] for operation in facts.calls[app].operations}


def schema(ref: str, called: set[str]) -> tuple[dict[str, Any], dict[str, Any]]:
    """The called paths of the OpenAPI file, with every definition they lead to."""
    document = json.loads(git("show", f"{ref}:{SWAGGER}"))
    paths = {path: operations for path, operations in document["paths"].items() if path in called}
    definitions: dict[str, Any] = {}
    pending = _references(paths)
    while pending:
        name = pending.pop()
        if name not in definitions:
            definitions[name] = document["definitions"][name]
            pending |= _references(definitions[name])
    return paths, definitions


def _references(part: Any) -> set[str]:
    return set(re.findall(r'"#/definitions/([^"]+)"', json.dumps(part)))


def is_app_change(name: str, app: App) -> bool:
    # The unit tests of both apps read the shared vectors, and the oracle checks what their UI tests did.
    if name in (app.workflow, ROUTER, ORACLE) or name.startswith(f"{VECTORS}/"):
        return True
    return (name.startswith(app.directory) and not name.startswith(f"{app.directory}screenshots/")
            and not name.endswith((".md", ".gitignore")))


def vector_states(app: str, ref: str) -> dict[str, dict[str, Any]]:
    """The manifest of the shared vectors without what it says about the other apps."""
    manifest = json.loads(git("show", f"{ref}:{MANIFEST}"))
    return {file: {name: state for name, state in states.items() if name == app or name not in APPS} for file, states in manifest.items()}


def checked_scenarios(app: str, ref: str) -> set[tuple[str, str | None]]:
    """The scenarios that the oracle checks after the UI tests of the platform, each with the app that goes through it."""
    scenarios = tomllib.loads(git("show", f"{ref}:{SCENARIOS}").decode())["scenario"]
    return {(scenario["id"], scenario.get("app")) for scenario in scenarios if scenario[app]["status"] == "done"}


def route(app: str, base: str, head: str) -> tuple[bool, bool]:
    changed = set(git("diff", "--no-renames", "--name-only", "-z", base, head).decode().split("\0")) - {""}
    own = any(is_app_change(name, APPS[app]) for name in changed - {MANIFEST})
    if not own and MANIFEST in changed:
        own = vector_states(app, base) != vector_states(app, head)
    if not own and SCENARIOS in changed:
        own = checked_scenarios(app, base) != checked_scenarios(app, head)
    sources = server_files(Path(APPS[app].workflow).read_text("utf-8"))
    server = any(sources.fullmatch(name) for name in changed)
    if not server and SWAGGER in changed:
        called = called_paths(app)
        server = schema(base, called) != schema(head, called)
    return own or server, server


def check_tag(app: str, tag: str, *, proposed: bool = False) -> None:
    """The tag has the version of the app, and the build number is higher than in every release before."""
    rules = APPS[app]
    current = _version(Path(rules.version_file).read_text("utf-8").splitlines())
    if tag != f"{app}/v{current[rules.version]}" or not re.fullmatch(rf"{app}/v\d+\.\d+\.\d+", tag):
        raise SystemExit(f"The tag {tag} must be {app}/v<{rules.version} of {rules.version_file}>, with three numbers.")
    if not re.fullmatch(r"[1-9][0-9]*", current.get(rules.build, "")):
        raise SystemExit(f"Set {rules.build} in {rules.version_file} to a positive integer.")
    for previous in git("tag", "--list", f"{app}/v*").decode().splitlines():
        if proposed and previous == tag:
            raise SystemExit(f"The proposed tag {tag} already exists. Increase {rules.version} and {rules.build}.")
        if previous != tag:
            older = _version(git("show", f"{previous}:{rules.version_file}").decode().splitlines())
            if int(older[rules.build]) >= int(current[rules.build]):
                raise SystemExit(f"Increase {rules.build} in {rules.version_file}: {previous} has {older[rules.build]}.")


def _version(lines: Iterable[str]) -> dict[str, str]:
    """The `name = value` lines of a properties or xcconfig file."""
    return {m.group(1): m.group(2) for line in lines if (m := re.fullmatch(r"\s*(\w+)\s*=\s*(.*?)\s*", line))}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", choices=PLATFORMS, required=True)
    change = parser.add_mutually_exclusive_group(required=True)
    change.add_argument("--base", help="the commit to compare with")
    change.add_argument("--tag", help="the tag of a release")
    change.add_argument("--proposed-tag", help="the unused tag for a release rehearsal")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.tag is not None or args.proposed_tag is not None:
        proposed = args.proposed_tag is not None
        check_tag(args.app, args.proposed_tag if proposed else args.tag, proposed=proposed)
        run, server = True, False
    else:
        try:
            run, server = route(args.app, args.base, args.head)
        except Exception as error:  # Whatever went wrong, a skipped run would look like a passed one.
            reason = " ".join(f"{type(error).__name__}: {error}".split())
            print(f"::warning title=Mobile CI routing::Running {args.app} CI because the change could not be routed. {reason}")
            run, server = True, True
    print(f"{args.app}: run={str(run).lower()} server={str(server).lower()}")
    with args.output.open("a", encoding="utf-8") as out:
        print(f"run={str(run).lower()}\nserver={str(server).lower()}", file=out)


if __name__ == "__main__":
    main()
