"""Tests of oracle.py without a server: how it reads the answers, and that it never passes when it could not look."""

from __future__ import annotations

import contextlib
import io
import sys
import unittest
from unittest.mock import Mock, patch

sys.dont_write_bytecode = True

import oracle  # noqa: E402

ADDRESS = "http://127.0.0.1:34599"
METRICS = """\
# TYPE inventario_http_requests_total counter
inventario_http_requests_total{method="POST",route="/api/v1/auth/login",status_class="2xx"} 3
inventario_http_requests_total{method="POST",route="/api/v1/auth/login",status_class="4xx"} 1
inventario_http_requests_total{method="POST",route="/api/v1/admin/users/{userID}/impersonate",status_class="2xx"} 1
inventario_http_requests_total{method="GET",route="/metrics",status_class="4xx"} 1.2e+01
inventario_http_request_duration_seconds_count{method="POST",route="/api/v1/auth/login",status_class="2xx"} 3
"""


class Requests(unittest.TestCase):
    def counted(self, method: str, route: str) -> dict[str, int]:
        with patch.object(oracle, "call", return_value=METRICS.encode()) as call:
            answered = oracle.Server(ADDRESS).requests(method, route)
        call.assert_called_once_with("http://127.0.0.1:34600/metrics")
        return dict(answered)

    def test_counts_the_answers_of_a_route(self) -> None:
        self.assertEqual(self.counted("POST", "/api/v1/auth/login"), {"2xx": 3, "4xx": 1})
        self.assertEqual(self.counted("POST", "/api/v1/admin/users/{userID}/impersonate"), {"2xx": 1})
        self.assertEqual(self.counted("GET", "/api/v1/auth/login"), {})

    def test_counts_only_the_api(self) -> None:
        with patch.object(oracle, "call", return_value=METRICS.encode()):
            self.assertEqual(oracle.Server(ADDRESS).requests(), {"2xx": 4, "4xx": 1})


class SignOut(unittest.TestCase):
    def check(self, sign_outs: int, open_sessions: int) -> None:
        def event(agent: str) -> dict[str, str]:
            return {"outcome": "ok", "method": "password", "user_agent": agent}
        answers = {
            "/users/me/login-history": {"events": [event("app"), event("app"), event(oracle.AGENT)]},
            "/users/me/sessions": {"sessions": [{"user_agent": "app"}] * open_sessions + [{"user_agent": oracle.AGENT}]},
        }
        with patch.object(oracle.Person, "__init__", lambda *_: None), patch.object(oracle.Person, "get", lambda _, path, **__: answers[path]), \
                patch.object(oracle.Server, "requests", return_value=oracle.Counter({"2xx": sign_outs})):
            oracle.check_S10(oracle.Server(ADDRESS))

    def test_a_sign_out_ends_a_session(self) -> None:
        self.check(1, 1)
        with self.assertRaisesRegex(oracle.Wrong, "no app has signed out"):
            self.check(0, 1)
        with self.assertRaisesRegex(oracle.Wrong, "ended no session.* open sessions: 2"):
            self.check(1, 2)


class WebChange(unittest.TestCase):
    def check(self, *items: dict[str, str]) -> None:
        photo = {"title": "Drill attachment", "content": b"picture"}
        inventory = Mock(spec=oracle.Inventory)
        inventory.area.return_value = {"id": "office", "attributes": {"name": "Office"}}
        inventory.shown.return_value = [*items]
        inventory.photos.side_effect = lambda item: [photo] if item["name"] == "Drill" else []
        oracle.web_change_is_there(inventory)

    def test_an_item_without_an_area_is_none_that_was_moved(self) -> None:
        self.check({"name": "Hammer"}, {"name": "Drill", "area_id": "office"})
        with self.assertRaisesRegex(oracle.Wrong, "the item is not in Office"):
            self.check({"name": "Drill"})


class CommandLine(unittest.TestCase):
    def run_main(self, *arguments: str) -> tuple[int, str]:
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(printed):
            code = oracle.main([*arguments] if arguments[0] == "list" else [*arguments, "--server", ADDRESS])
        return code, printed.getvalue()

    def test_list_prints_what_is_done(self) -> None:
        self.assertEqual(self.run_main("list", "--done", "apple"), (0, "\n".join(oracle.done_on("apple")) + "\n"))
        with patch.object(oracle, "done_on", side_effect=oracle.Unusable("No scenario is done.")):
            self.assertEqual(self.run_main("list", "--done", "apple")[0], 2)

    def test_a_wrong_state_fails_and_the_other_scenarios_are_still_checked(self) -> None:
        def wrong(_: oracle.Server) -> None:
            raise oracle.Wrong("the item is missing")
        with patch.object(oracle, "check_S03", wrong), patch.object(oracle, "check_S04", lambda _: None):
            self.assertEqual(self.run_main("check", "S03", "S04"), (1, "S03: FAILED, the item is missing\nS04: ok\n"))
            self.assertEqual(self.run_main("check", "S04"), (0, "S04: ok\n"))

    def test_a_server_that_does_not_answer_is_no_pass(self) -> None:
        with patch.object(oracle.urllib.request, "urlopen", side_effect=ConnectionRefusedError("refused")):
            code, printed = self.run_main("check", "S01")
        self.assertEqual(code, 2)
        self.assertIn("does not answer", printed)

    def test_an_unknown_scenario_is_no_pass(self) -> None:
        for command, scenario in (("check", "S99"), ("act", "S01")):
            code, printed = self.run_main(command, scenario)
            self.assertEqual(code, 2)
            self.assertIn(f"There is nothing to {command} for {scenario}", printed)

    def test_done_takes_the_scenarios_of_the_platform(self) -> None:
        self.assertIn("S02", oracle.done_on("apple"))
        self.assertIn("A01", oracle.done_on("android"))
        self.assertNotIn("S13", oracle.done_on("android"))

    def test_done_can_take_the_scenarios_of_one_app(self) -> None:
        inventory, admin = oracle.done_on("android", "inventory"), oracle.done_on("android", "admin")
        self.assertIn("S02", inventory)
        self.assertEqual(admin, ["A01"])
        self.assertEqual(sorted(inventory + admin), sorted(oracle.done_on("android")))
        self.assertEqual(self.run_main("list", "--done", "android", "--app", "admin"), (0, "A01\n"))
        with patch.object(oracle, "check_A01", lambda _: None):
            self.assertEqual(self.run_main("check", "--done", "android", "--app", "admin"), (0, "A01: ok\n"))

    def test_an_app_without_a_scenario_has_an_empty_list_and_nothing_to_check(self) -> None:
        rows = '[[scenario]]\nid = "S01"\napp = "inventory"\napple.status = "done"\n'
        with patch.object(oracle, "SCENARIOS") as file:
            file.read_text.return_value = rows
            self.assertEqual(self.run_main("list", "--done", "apple", "--app", "admin"), (0, ""))
            self.assertEqual(self.run_main("check", "--done", "apple", "--app", "admin")[0], 2)
            file.read_text.return_value = rows.replace("done", "pending")
            self.assertEqual(self.run_main("list", "--done", "apple", "--app", "admin")[0], 2)

    def test_no_scenario_is_a_mistake(self) -> None:
        for arguments in (("check",), ("check", "S01", "--done", "apple"), ("check", "S01", "--app", "admin")):
            with self.assertRaises(SystemExit):
                self.run_main(*arguments)


if __name__ == "__main__":
    unittest.main()
