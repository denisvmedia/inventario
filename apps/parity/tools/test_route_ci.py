"""Tests of route_ci.py against the workflow and the sources of this repository."""

from __future__ import annotations

import contextlib
import io
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True

import route_ci as router  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
WORKFLOW = (ROOT / router.APPS["android"].workflow).read_text("utf-8")


def setUpModule() -> None:
    os.chdir(ROOT)


class ChangedFiles(unittest.TestCase):
    def expect(self, paths: list[str], expected: tuple[bool, bool], app: str = "android") -> None:
        for path in paths:
            with self.subTest(path=path), patch.object(router, "git", return_value=f"{path}\0".encode()):
                self.assertEqual(router.route(app, "base", "head"), expected)

    def test_a_change_of_the_app_uses_the_released_server(self) -> None:
        self.expect([
            "apps/android/app/src/main/AndroidManifest.xml",
            ".github/workflows/android.yml",
            "apps/parity/tools/route_ci.py",
        ], (True, False))

    def test_documents_and_pictures_do_not_run_the_app(self) -> None:
        self.expect([
            "apps/android/README.md",
            "apps/android/screenshots/phone-portrait-light/20-sso.webp",
            "apps/parity/README.md",
            "apps/parity/capabilities/items.toml",
        ], (False, False))

    def test_a_change_of_the_api_uses_the_changed_server(self) -> None:
        self.expect([
            "go/apiserver/item_types.go",
            "go/apiserver/inbox.go",
            "go/apiserver/intake.go",
            "go/apiserver/trash.go",
            "go/apiserver/commodity_covers.go",
            "go/apiserver/commodity_loans.go",
            "go/apiserver/commodity_services.go",
            "go/apiserver/commodity_reminders.go",
            "go/jsonapi/upcoming.go",
            "go/services/upcoming_service.go",
            "go/services/commodityquery/query.go",
            "go/services/commodity_cover_service.go",
            "go/services/commodity_scan_service.go",
            "go/services/thumbnail_sizes.go",
            "go/internal/valuation/valuation.go",
            "go/apiserver/oauth_mobile.go",
            "go/apiserver/oauth_mobile_return.html",
            "go/services/oauth/mobile.go",
            "go/services/group_service.go",
            "go/registry/postgres/commodities.go",
            "go/registry/memory/file_links.go",
            "go/registry/memory/users.go",
            "go/registry/postgres/refresh_tokens.go",
            "go/registry/postgres/trash.go",
            "go/registry/postgres/commodity_reminders.go",
            "go/registry/memory/maintenance_schedules.go",
            "go/apiserver/admin_impersonation.go",
            "go/apiserver/backoffice_auth.go",
            "go/apiserver/failed_jobs.go",
            "go/services/admin/tenants.go",
            "go/registry/postgres/backoffice_users.go",
            "go/apiserver/saved_views.go",
            "go/registry/postgres/saved_views.go",
            "go/services/saved_view_service.go",
            "go/apiserver/commodities_bulk.go",
            "go/services/file_bulk_service.go",
            "go/apiserver/tags.go",
            "go/apiserver/sellers.go",
            "go/models/custom_field.go",
            "go/apiserver/exports.go",
            "go/apiserver/export_restores.go",
            "go/backup/restore/service.go",
            "go/apiserver/maintenance_schedules.go",
            "go/apiserver/commodity_supply_links.go",
            "go/apiserver/settings.go",
            "go/apiserver/group_item_sets.go",
            "go/apiserver/storage_usage.go",
            "go/apiserver/currency_migrations.go",
            "go/services/failed_job_service.go",
            "go/registry/memory/group_invites.go",
            "go/apiserver/users_me.go",
            "go/apiserver/personal_data_exports.go",
            "go/apiserver/feedback.go",
            "go/registry/postgres/user_mfa_secrets.go",
        ], (True, True))

    def test_other_changes_do_not_run_the_app(self) -> None:
        self.expect([
            "frontend/src/pages/Overview.tsx",
            "go/apiserver/search.go",
            "go/apiserver/seed.go",
            "go/registry/registrytest/saved_views.go",
            "go/services/commodity_draft_service_test.go",
            "go/services/oauth/state_test.go",
            "go/services/admin/tenants_test.go",
            "go/services/weekly_digest_worker.go",
        ], (False, False))

    def test_every_operation_the_app_calls_has_its_handler_in_the_list(self) -> None:
        """A new family of the API has to be added to the paths of the workflow."""
        handlers: dict[str, set[str]] = {}
        for path in sorted((ROOT / "go/apiserver").glob("*.go")):
            if not path.name.endswith("_test.go"):
                for route in re.findall(r"@Router\s+(\S+)", path.read_text("utf-8")):
                    handlers.setdefault(route, set()).add(path.relative_to(ROOT).as_posix())
        sources = router.server_files(WORKFLOW)
        called = router.called_paths("android")
        self.assertGreater(len(called), 100)
        for path in sorted(called):
            self.assertIn(path, handlers, "no @Router comment in go/apiserver has this path")
            for name in sorted(handlers[path]):
                self.assertTrue(sources.fullmatch(name), f"the app calls {path}; add {name} to the paths of android.yml")


class Workflow(unittest.TestCase):
    def test_reads_the_filters_as_github_does(self) -> None:
        sources = router.server_files("""\
on:
  pull_request:
    paths: &inputs
      - 'apps/android/**'
      # a comment
      - 'go/docs/swagger.json'
      - 'go/models/file*.go'
      - 'go/**/tag*.go'
      - 'go/backup/**'

      - '!go/**/*_test.go'
  push:
    paths: ['go/other.go']
""")
        for name, expected in {
            "go/models/file.go": True, "go/models/file_link.go": True, "go/models/sub/file.go": False, "go/models/files_test.go": False,
            "go/tags.go": True, "go/registry/memory/tags.go": True, "go/registry/memory/tags_test.go": False, "go/models/tagxgo": False,
            "go/backup/export/parser/data.xml": True, "go/docs/swagger.json": False, "apps/android/a.kt": False, "go/other.go": False,
        }.items():
            with self.subTest(name=name):
                self.assertEqual(bool(sources.fullmatch(name)), expected)

    def test_the_exceptions_are_at_the_end_of_the_list(self) -> None:
        """GitHub lets a later entry win, and route_ci.py lets an exception win. At the end both are the same."""
        entries = re.findall(r"^      - '([^']+)'", WORKFLOW.split("\n  push:\n")[0], re.M)
        exceptions = [entry.startswith("!") for entry in entries]
        self.assertEqual(exceptions, sorted(exceptions))

    def test_a_workflow_without_the_list_is_an_error(self) -> None:
        with self.assertRaises(router.ToolError):
            router.server_files("on:\n  pull_request:\n    paths:\n      - 'apps/apple/**'\n")


class OpenAPI(unittest.TestCase):
    @staticmethod
    def document(shared: str, unrelated: str) -> bytes:
        return json.dumps({
            "paths": {
                "/auth/login": {"post": {"schema": {"$ref": "#/definitions/Login"}}},
                "/unrelated": {"get": {"description": unrelated}},
            },
            "definitions": {
                "Login": {"properties": {"session": {"$ref": "#/definitions/Session"}}},
                "Session": {"description": shared, "parent": {"$ref": "#/definitions/Session"}},
            },
        }).encode()

    def route(self, before: bytes, after: bytes) -> tuple[bool, bool]:
        with patch.object(router, "git", side_effect=[b"go/docs/swagger.json\0", before, after]):
            return router.route("android", "base", "head")

    def test_a_change_counts_when_a_called_operation_leads_to_it(self) -> None:
        self.assertEqual(self.route(self.document("same", "before"), self.document("same", "after")), (False, False))
        self.assertEqual(self.route(self.document("before", "same"), self.document("after", "same")), (True, True))


class CommandLine(unittest.TestCase):
    def run_main(self, *arguments: str) -> tuple[str, str]:
        with tempfile.TemporaryDirectory() as directory:
            output, printed = Path(directory, "output"), io.StringIO()
            with patch.object(sys, "argv", ["route_ci.py", *arguments, "--output", str(output)]), contextlib.redirect_stdout(printed):
                router.main()
            return output.read_text("utf-8"), printed.getvalue()

    def test_a_change_that_cannot_be_compared_runs_everything(self) -> None:
        missing = "0" * 40
        with patch.object(router, "git", side_effect=router.subprocess.CalledProcessError(128, ["git", "diff", missing])):
            output, printed = self.run_main("--app", "android", "--base", missing)
        self.assertEqual(output, "run=true\nserver=true\n")
        self.assertIn("::warning", printed)

    def test_an_app_whose_calls_cannot_be_read_runs_everything(self) -> None:
        with patch.object(router, "git", return_value=b"go/docs/swagger.json\0"), \
                patch.object(router, "called_paths", side_effect=router.ToolError("no")):
            output, _ = self.run_main("--app", "android", "--base", "base")
        self.assertEqual(output, "run=true\nserver=true\n")

    def test_an_app_without_a_workflow_runs_everything(self) -> None:
        apple = router.APPS["apple"]._replace(workflow=".github/workflows/no-such-file.yml")
        with patch.object(router, "git", return_value=b"README.md\0"), patch.dict(router.APPS, apple=apple):
            output, _ = self.run_main("--app", "apple", "--base", "base")
        self.assertEqual(output, "run=true\nserver=true\n")

    def test_writes_the_answer(self) -> None:
        with patch.object(router, "git", return_value=b"README.md\0"):
            self.assertEqual(self.run_main("--app", "android", "--base", "base")[0], "run=false\nserver=false\n")


class Tags(unittest.TestCase):
    def check(self, app: str, tag: str, current: str, earlier: dict[str, str]) -> None:
        def git(*args: str) -> bytes:
            if args[0] == "tag":
                return "\n".join([*earlier, tag]).encode()
            return earlier[args[1].split(":")[0]].encode()
        with tempfile.TemporaryDirectory() as directory:
            version = Path(directory, "version")
            version.write_text(current, "utf-8")
            with patch.object(router, "git", git), patch.dict(router.APPS, {app: router.APPS[app]._replace(version_file=str(version))}):
                router.check_tag(app, tag)

    def test_android(self) -> None:
        earlier = {"android/v0.1.0": "versionName=0.1.0\nversionCode=1\n"}
        self.check("android", "android/v0.2.0", "versionName=0.2.0\nversionCode=2\n", earlier)
        with self.assertRaisesRegex(SystemExit, "versionName"):
            self.check("android", "android/v0.3.0", "versionName=0.2.0\nversionCode=2\n", earlier)
        with self.assertRaisesRegex(SystemExit, "Increase versionCode"):
            self.check("android", "android/v0.2.0", "versionName=0.2.0\nversionCode=1\n", earlier)

    def test_apple(self) -> None:
        text = '// The version.\nMARKETING_VERSION = 0.2.0\nCURRENT_PROJECT_VERSION = 2\n#include? "Local.xcconfig"\n'
        earlier = {"apple/v0.1.0": "MARKETING_VERSION = 0.1.0\nCURRENT_PROJECT_VERSION = 1\n"}
        self.check("apple", "apple/v0.2.0", text, earlier)
        with self.assertRaisesRegex(SystemExit, "Increase CURRENT_PROJECT_VERSION"):
            self.check("apple", "apple/v0.2.0", text.replace("= 2\n", "= 1\n"), earlier)


if __name__ == "__main__":
    unittest.main()
