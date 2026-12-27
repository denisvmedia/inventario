#!/usr/bin/env python3
"""Does the steps of a scenario that happen on the web, and checks what a scenario leaves on the server.

    oracle.py act S05 --server http://127.0.0.1:33460
    oracle.py check S01 S02 --server http://127.0.0.1:33460
    oracle.py check --done apple --server http://127.0.0.1:33460
    oracle.py list --done apple --app inventory

The scenarios are in ../scenarios.toml. Each one has a function check_<id> here, and act_<id> if a part of it happens
on the web. Exit code 1 means that the server is in another state, and 2 that the state could not be looked at.

Use it only with a server that was started for tests: seeded, and with its metrics on the port after the API, as the
smoke servers of both apps have it. It signs in and does not sign out, because S10 and A01 count the sign-outs.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from collections.abc import Callable
from pathlib import Path
from typing import Any

SCENARIOS = Path(__file__).resolve().parents[1] / "scenarios.toml"

# The accounts of go/debug/seeddata, which share one password.
OWNER = "admin@test-org.com"
TEAMMATE = "teammate@test-org.com"
PASSWORD = "TestPassword123"
SEEDED_ITEMS = ("Bicycle", "Bookshelf Set", "Camera Lens")

# Why a sign-out can be missing although the person has signed out in the app.
IMPATIENT = "The Android app waits only 2.5 seconds for the answer to it, so a slow server can be the reason"

DRILL = "smoke drill"  # in the name of every item that a test adds
AGENT = "inventario-oracle"  # tells the sign-ins of this script from those of an app

Json = dict[str, Any]


class Wrong(Exception):
    """The server is not in the state that the scenario leaves."""


class Unusable(Exception):
    """The state cannot be looked at. This is never a reason to pass."""


class Server:
    def __init__(self, address: str):
        parts = urllib.parse.urlsplit(address)
        if parts.scheme != "http" or not parts.hostname or not parts.port:
            raise Unusable(f"{address} is not the address of a test server. Write it like http://127.0.0.1:33460.")
        self.address = f"http://{parts.hostname}:{parts.port}"
        self.probe = f"http://{parts.hostname}:{parts.port + 1}"
        self._people: dict[str, Person] = {}

    def person(self, email: str) -> Person:
        """The account, signed in. It signs in once, however many scenarios ask for it."""
        if email not in self._people:
            self._people[email] = Person(self, email)
        return self._people[email]

    def inventory(self) -> Inventory:
        """The inventory that the scenarios use: the one that the owner owns."""
        return self.person(OWNER).inventories("owner")[0]

    def requests(self, method: str = "[A-Z]+", route: str = "/api/v1/.*") -> Counter[str]:
        """How many requests the server has answered, by the class of the status, such as 2xx.

        Both arguments are regular expressions. Name only routes that this script does not use itself.
        """
        answered: Counter[str] = Counter()
        for line in call(f"{self.probe}/metrics").decode().splitlines():
            name, _, rest = line.partition("{")
            labels = dict(re.findall(r'(\w+)="([^"]*)"', rest))
            if name == "inventario_http_requests_total" and re.fullmatch(method, labels["method"]) and re.fullmatch(route, labels["route"]):
                answered[labels["status_class"]] += int(float(rest.rpartition(" ")[2]))
        return answered


class Person:
    def __init__(self, server: Server, email: str):
        self.server, self.email = server, email
        self.headers: dict[str, str] = {}
        cookies: list[str] = []
        try:
            session = self.send("POST", "/auth/login", {"email": email, "password": PASSWORD}, cookies)
        except Wrong as error:
            raise Wrong(f"{email} cannot sign in. Is the server seeded? {error}") from error
        # The server deletes an old cookie by sending it without a value.
        pairs = [pair for cookie in cookies if not (pair := cookie.partition(";")[0]).endswith("=")]
        self.headers = {"Authorization": f"Bearer {session['access_token']}", "X-CSRF-Token": session["csrf_token"], "Cookie": "; ".join(pairs)}

    def get(self, path: str, **query: str) -> Json:
        found: Json = self.send("GET", path + ("?" + urllib.parse.urlencode(query) if query else ""))
        return found

    def send(self, method: str, path: str, body: Json | None = None, cookies: list[str] | None = None) -> Any:
        answer = call(f"{self.server.address}/api/v1{path}", method, self.headers, body, cookies)
        return json.loads(answer) if answer else None

    def download(self, link: str) -> bytes:
        """What is behind a link to a file, as an answer of the server has it."""
        return call(self.server.address + link, headers=self.headers)

    def inventories(self, *roles: str) -> list[Inventory]:
        """Those in which the person has one of the roles."""
        rows = [row["attributes"] for row in self.get("/groups")["data"]]
        found = [Inventory(self, row) for row in rows if row["current_user_role"] in roles]
        if not found:
            raise Wrong(f"{self.email} has no inventory as {' or '.join(roles)}, only as {[row['current_user_role'] for row in rows]}")
        return found

    def sign_ins_from_an_app(self) -> int:
        events = self.get("/users/me/login-history", limit="500")["events"]
        return sum((e["outcome"], e["method"]) == ("ok", "password") and e.get("user_agent") != AGENT for e in events)

    def open_sessions_of_an_app(self) -> int:
        return sum(session.get("user_agent") != AGENT for session in self.get("/users/me/sessions")["sessions"])


class Inventory:
    def __init__(self, person: Person, row: Json):
        self.person, self.id, self.path = person, row["id"], f"/g/{row['slug']}"

    def items(self, **query: str) -> list[Json]:
        return [row["attributes"] for row in self.person.get(f"{self.path}/commodities", per_page="100", **query)["data"]]

    def area(self) -> Json:
        """The first area."""
        areas: list[Json] = self.person.get(f"{self.path}/areas")["data"]
        if not areas:
            raise Wrong("the inventory has no area")
        return areas[0]

    def drills(self) -> list[Json]:
        """The items that tests have added, the latest one first."""
        found = [item for item in self.items(q=DRILL) if DRILL in item["name"]]
        return sorted(found, key=lambda item: item["asset_number"], reverse=True)

    def shown(self) -> list[Json]:
        """The items that S05 and S06 may be about. An app that cannot add items yet uses a seeded one."""
        return self.drills() or [item for item in self.items(q="Bicycle") if item["name"] == "Bicycle"]

    def photos(self, item: Json) -> list[Json]:
        """The pictures of the item, each with its content under "content"."""
        answer = self.person.get(f"{self.path}/files", linked_entity_type="commodity", linked_entity_id=item["id"])
        photos = [file for file in answer["data"] if file["mime_type"].startswith("image/")]
        return [file | {"content": self.person.download(answer["meta"]["signed_urls"][file["id"]]["url"])} for file in photos]


def call(
    address: str, method: str = "GET", headers: dict[str, str] | None = None, body: Json | None = None, cookies: list[str] | None = None,
) -> bytes:
    """The body of the answer. The cookies of the answer go into `cookies`."""
    request = urllib.request.Request(address, json.dumps(body).encode() if body is not None else None, headers or {}, method=method)
    request.add_header("User-Agent", AGENT)
    request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=30) as answer:
            if cookies is not None:
                cookies += answer.headers.get_all("Set-Cookie") or []
            content: bytes = answer.read()
            return content
    except urllib.error.HTTPError as error:
        raise Wrong(f"{method} {urllib.parse.urlsplit(address).path} answers {error.code}") from error
    except OSError as error:
        raise Unusable(f"{address.partition('?')[0]} does not answer: {error}") from error


def require(met: object, otherwise: str) -> None:
    if not met:
        raise Wrong(otherwise)


# ---- what each scenario leaves


def seeded_items_are_there(server: Server) -> None:
    names = {item["name"] for item in server.inventory().items()}
    missing = [name for name in SEEDED_ITEMS if name not in names]
    require(not missing, f"the inventory has no {', '.join(missing)}")


check_S01 = seeded_items_are_there


def check_S02(server: Server) -> None:
    require(server.person(OWNER).sign_ins_from_an_app(), f"no app has signed in as {OWNER} with the password")


def check_S03(server: Server) -> None:
    drills = server.inventory().drills()
    require(drills, f'no item has "{DRILL}" in its name')
    require(not any(item.get("draft") for item in drills), "the added item is a draft")


def check_S04(server: Server) -> None:
    inventory = server.inventory()
    counts = [len([photo for photo in inventory.photos(item) if photo["content"]]) for item in inventory.drills()]
    require(1 in counts, f'no item with "{DRILL}" in its name has one photo. The numbers of photos are {counts}')


def web_change_is_there(inventory: Inventory) -> None:
    area = inventory.area()
    # The server leaves the field out for an item without an area.
    moved = [item for item in inventory.shown() if item.get("area_id") == area["id"]]
    require(moved, f"the item is not in {area['attributes']['name']}")
    titles = {item["name"]: [photo["title"] for photo in inventory.photos(item) if photo["content"]] for item in moved}
    require(any(f"{name} attachment" in found for name, found in titles.items()), f"no photo has the new title. The titles are {titles}")


def check_S05(server: Server) -> None:
    web_change_is_there(server.inventory())


def check_S06(server: Server) -> None:
    teammate = server.person(TEAMMATE)
    require(teammate.sign_ins_from_an_app(), f"no app has signed in as {TEAMMATE} with the password")
    seen = [inventory for inventory in teammate.inventories("viewer") if inventory.id == server.inventory().id]
    require(seen, f"{TEAMMATE} is not a viewer of the inventory of {OWNER}")
    web_change_is_there(seen[0])


def check_S07(server: Server) -> None:
    found = [item["name"] for item in server.inventory().items(q="Bicycle")]
    require(found == ["Bicycle"], f"the search for the Bicycle finds {found}")


def check_S08(server: Server) -> None:
    inventory = server.inventory()
    lent = [loan["commodity"]["name"] for loan in inventory.person.get(f"{inventory.path}/loans", state="open")["data"]]
    require("Camera Lens" in lent, f"the Camera Lens is not lent out, only {lent}")


def check_S09(server: Server) -> None:
    server.person(OWNER).inventories("owner")
    server.person(OWNER).inventories("user")


def check_S10(server: Server) -> None:
    require(server.requests("POST", "/api/v1/auth/logout")["2xx"], f"no app has signed out. {IMPATIENT}")
    # The server also says yes to a sign-out that names no session.
    owner = server.person(OWNER)
    started, still_open = owner.sign_ins_from_an_app(), owner.open_sessions_of_an_app()
    require(started > still_open, f"the sign-out has ended no session. Sign-ins of an app as {OWNER}: {started}, open sessions: {still_open}")


def check_S11(server: Server) -> None:
    inventory = server.inventory()
    area = inventory.area()
    require(inventory.items(area_id=area["id"]), f"{area['attributes']['name']} has no item")


check_S12 = seeded_items_are_there


def check_S13(server: Server) -> None:
    """The server is B. It refuses a credential, a cookie and a link of A, because each server has keys of its own."""
    require(not (refused := server.requests()["4xx"]), f"the server had to refuse {refused} requests")
    require(not server.requests("POST", "/api/v1/g/{groupSlug}/uploads/.*").total(), "the server got an upload")
    require(server.person(OWNER).sign_ins_from_an_app(), f"no app has signed in as {OWNER} with the password")


def check_A01(server: Server) -> None:
    started = server.requests("POST", "/api/v1/admin/users/{userID}/impersonate")["2xx"]
    ended = server.requests("POST", "/api/v1/admin/impersonation/end")["2xx"]
    require(started, "the operator has not signed in as a user")
    require(started == ended, f"the operator has signed in as a user {started} times and ended it {ended} times. {IMPATIENT}")
    require(server.requests("POST", "/api/v1/backoffice/auth/logout")["2xx"], f"the operator has not signed out. {IMPATIENT}")
    server.person(TEAMMATE)  # Somebody who is blocked cannot sign in.


# ---- what happens on the web


def act_S05(server: Server) -> None:
    inventory = server.inventory()
    owner = inventory.person
    item = inventory.shown()[0]
    photos = inventory.photos(item)
    require(photos, f"{item['name']} has no photo")
    place, file = f"{inventory.path}/commodities/{item['id']}", photos[0]
    fields = owner.get(place)["data"]["attributes"] | {"area_id": inventory.area()["id"]}
    owner.send("PUT", place, {"data": {"id": item["id"], "type": "commodities", "attributes": fields}})
    fields = {name: file[name] for name in ("description", "tags", "category")} | {"title": f"{item['name']} attachment"}
    owner.send("PUT", f"{inventory.path}/files/{file['id']}", {"data": {"id": file["id"], "type": "files", "attributes": fields}})


def act_S06(server: Server) -> None:
    inventory = server.inventory()
    members = f"/groups/{inventory.id}/members"
    ids = [row["attributes"]["member_user_id"] for row in inventory.person.get(members)["data"] if row["attributes"]["user"]["email"] == TEAMMATE]
    require(ids, f"{TEAMMATE} is not in the inventory of {OWNER}")
    inventory.person.send("PATCH", f"{members}/{ids[0]}", {"data": {"type": "group_memberships", "attributes": {"role": "viewer"}}})


# ---- the command line


def step(kind: str, scenario: str) -> Callable[[Server], None]:
    found: Callable[[Server], None] | None = globals().get(f"{kind}_{scenario}")
    if not found:
        known = sorted(name.removeprefix(f"{kind}_") for name in globals() if re.fullmatch(rf"{kind}_[A-Z]\d+", name))
        raise Unusable(f"There is nothing to {kind} for {scenario}, only for {', '.join(known)}.")
    return found


def done_on(platform: str, app: str | None = None) -> list[str]:
    """The ids of the scenarios of APP, or of both apps. An app can have none yet, a platform cannot."""
    rows = [row for row in tomllib.loads(SCENARIOS.read_text("utf-8"))["scenario"] if row[platform]["status"] == "done"]
    if not rows:
        raise Unusable(f"No scenario is done on {platform}.")
    return [row["id"] for row in rows if app in (None, row["app"])]


def check(server: Server, scenarios: list[str]) -> int:
    failed = 0
    for scenario, look in [(scenario, step("check", scenario)) for scenario in scenarios]:
        try:
            look(server)
            print(f"{scenario}: ok")
        except Wrong as error:
            failed = 1
            print(f"{scenario}: FAILED, {error}")
    return failed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    act = commands.add_parser("act", help="do the step of a scenario that happens on the web")
    act.add_argument("scenario", metavar="ID")
    look = commands.add_parser("check", help="fail when the server is not in the state that the scenarios leave")
    look.add_argument("scenarios", metavar="ID", nargs="*")
    look.add_argument("--done", choices=("android", "apple"), help="check every scenario that is done on this platform")
    names = commands.add_parser("list", help="print the ids of the scenarios that are done on a platform")
    names.add_argument("--done", choices=("android", "apple"), required=True)
    for command in (look, names):
        command.add_argument("--app", choices=("inventory", "admin"), help="with --done, only the scenarios of this app")
    for command in (act, look):
        command.add_argument("--server", required=True, metavar="URL", help="such as http://127.0.0.1:33460")
    args = parser.parse_args(argv)
    if args.command == "check" and bool(args.scenarios) == bool(args.done):
        parser.error("name the scenarios to check, or use --done")
    if args.command == "check" and args.app and not args.done:
        parser.error("--app needs --done")
    try:
        if args.command == "list":
            for scenario in done_on(args.done, args.app):
                print(scenario)
            return 0
        server = Server(args.server)
        if args.command == "check":
            scenarios = args.scenarios or done_on(args.done, args.app)
            if not scenarios:
                raise Unusable(f"No scenario of the {args.app} app is done on {args.done}, so there is nothing to check.")
            return check(server, scenarios)
        step("act", args.scenario)(server)
        print(f"{args.scenario}: the step on the web is done")
        return 0
    except Wrong as error:
        print(f"oracle: {args.scenario} cannot be done: {error}.", file=sys.stderr)
        return 1
    except Unusable as error:
        print(f"oracle: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
