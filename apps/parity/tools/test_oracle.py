"""Tests of oracle.py without a server: how it reads the answers, and that it never passes when it could not look."""

from __future__ import annotations

import contextlib
import io
import sys
import unittest
from unittest.mock import patch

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


class CommandLine(unittest.TestCase):
    def run_main(self, *arguments: str) -> tuple[int, str]:
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(printed):
            code = oracle.main([*arguments, "--server", ADDRESS])
        return code, printed.getvalue()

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

    def test_no_scenario_is_a_mistake(self) -> None:
        for arguments in (("check",), ("check", "S01", "--done", "apple")):
            with self.assertRaises(SystemExit):
                self.run_main(*arguments)


if __name__ == "__main__":
    unittest.main()
