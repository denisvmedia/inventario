"""Tests of route_ci.py against the workflow and the sources of this repository."""

from __future__ import annotations

import contextlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True

import route_ci as router  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
WORKFLOWS = {name: (ROOT / app.workflow).read_text("utf-8") for name, app in router.APPS.items()}
WORKFLOW = WORKFLOWS["android"]


def setUpModule() -> None:
    os.chdir(ROOT)


def paths(trigger: str) -> list[str]:
    """The `paths` of one trigger of a workflow."""
    return re.findall(r"^      - '([^']+)'", trigger, re.M)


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

    def test_a_change_of_the_apple_app_uses_the_released_server(self) -> None:
        self.expect(["apps/apple/UITests/Shared/AppTestCase.swift", "apps/apple/tools/ios26-runtime.txt", ".github/workflows/apple.yml"], (True, False), "apple")
        self.expect(["apps/apple/README.md", "apps/android/app/src/main/AndroidManifest.xml", ".github/workflows/android.yml"], (False, False), "apple")

    def test_what_the_apps_share_runs_both(self) -> None:
        for app in router.APPS:
            self.expect(["apps/parity/vectors/endpoint.json", "apps/parity/tools/oracle.py"], (True, False), app)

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
            "go/jsonapi/trash.go",
            "go/services/trash_service.go",
            "go/registry/memory/trash.go",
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
            "go/services/account_deletion.go",
            "go/registry/postgres/user_purger.go",
            "go/registry/memory/user_content_ownership_checker.go",
            "go/registry/postgres/user_owned_content.go",
            "go/registry/postgres/oauth_identities.go",
            "go/models/oauth_identity.go",
            "go/services/thumbnail_generation_service.go",
            "go/services/thumbnail_generation_worker.go",
            "go/registry/memory/thumbnail_generation_jobs.go",
            "go/services/commodity_quantity_guard.go",
            "go/apiserver/commodity_quantity_bump.go",
            "go/jsonapi/uploads.go",
            "go/jsonapi/commodity_scan.go",
            "go/internal/aivision/prompt.go",
            "go/internal/aivision/anthropic/anthropic.go",
            "go/apiserver/middleware/upload_limiter.go",
            "go/apiserver/errors.go",
            "go/jsonapi/errors.go",
            "go/apiserver/internal/downloadutils/download_utils.go",
            "go/registry/postgres/commodity_custom_fields.go",
            "go/registry/commodity_search.go",
            "go/services/commodity_rewrite.go",
            "go/services/open_holding_checker.go",
            "go/services/concurrent_upload_service.go",
            "go/services/inbox_checks.go",
            "go/apiserver/password_rule.go",
            "go/services/imageprocessor/orientation.go",
        ], (True, True))

    def test_a_change_of_what_apple_calls_uses_the_changed_server(self) -> None:
        self.expect([
            "go/apiserver/auth.go",
            "go/apiserver/auth_email.go",
            "go/apiserver/backoffice_auth_mfa.go",
            "go/apiserver/admin_groups.go",
            "go/apiserver/admin_impersonation.go",
            "go/apiserver/currency_migrations.go",
            "go/apiserver/group_ai_vision.go",
            "go/apiserver/group_delivered_document_scan.go",
            "go/apiserver/feature_flags.go",
            "go/jsonapi/errors.go",
            "go/models/tenant.go",
            "go/registry/memory/refresh_tokens.go",
            "go/registry/postgres/tenants.go",
            "go/services/token_blacklist.go",
        ], (True, True), "apple")
        self.expect([
            "go/apiserver/commodities.go",
            "go/apiserver/commodity_drafts.go",
            "go/apiserver/files.go",
            "go/apiserver/signed_url_middleware.go",
            "go/jsonapi/groups.go",
            "go/models/item_type_custom_field.go",
            "go/registry/memory/group_invites.go",
            "go/registry/postgres/location_groups.go",
            "go/apiserver/values.go",
            "go/internal/valuation/valuation.go",
            "go/services/entity_service.go",
            "go/services/commodity_quantity_guard.go",
            "go/services/file_signing_service.go",
            "go/services/inbox_checks.go",
        ], (True, True), "apple")
        self.expect([
            "go/apiserver/trash.go",
            "go/apiserver/exports.go",
            "go/apiserver/export_restores.go",
            "go/jsonapi/trash.go",
            "go/services/trash_service.go",
            "go/registry/memory/trash.go",
        ], (True, True), "apple")
        self.expect(["go/apiserver/search.go", "go/apiserver/auth_test.go", "frontend/src/pages/Overview.tsx"], (False, False), "apple")

    def test_a_change_of_the_seeded_data_uses_the_changed_server(self) -> None:
        for app in router.APPS:
            self.expect(["go/debug/seeddata/seeddata_members.go"], (True, True), app)
            self.expect(["go/debug/seeddata/seeddata_test.go"], (False, False), app)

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
        for app, at_least in (("android", 100), ("apple", 10)):
            sources = router.server_files(WORKFLOWS[app])
            called = router.called_paths(app)
            self.assertGreater(len(called), at_least)
            for path in sorted(called):
                self.assertIn(path, handlers, "no @Router comment in go/apiserver has this path")
                for name in sorted(handlers[path]):
                    self.assertTrue(sources.fullmatch(name), f"the app calls {path}; add {name} to the paths of {app}.yml")


class Workflow(unittest.TestCase):
    def test_what_the_apps_share_starts_both_workflows(self) -> None:
        for app, workflow in WORKFLOWS.items():
            for path in ("apps/parity/vectors/**", router.SCENARIOS, router.ORACLE, router.ROUTER, router.SWAGGER):
                self.assertIn(f"      - '{path}'\n", workflow.split("\n  push:\n")[0], app)

    def test_a_push_starts_the_apple_workflow_by_the_same_list(self) -> None:
        request, push = WORKFLOWS["apple"].split("\npermissions:\n")[0].split("\n  push:\n")
        self.assertEqual(paths(push), paths(request))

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

    def test_reads_an_entry_with_any_quotes(self) -> None:
        sources = router.server_files("""\
on:
  pull_request:
    paths:
      - 'go/a.go'
      - "go/b.go"  # with a comment
      - go/c*.go
      - "!go/c_test.go"
      - go/**/d.go # another one
""")
        for name, expected in {"go/a.go": True, "go/b.go": True, "go/cc.go": True, "go/c_test.go": False, "go/x/d.go": True}.items():
            with self.subTest(name=name):
                self.assertEqual(bool(sources.fullmatch(name)), expected)

    def test_an_entry_that_cannot_be_read_is_an_error(self) -> None:
        for entry in ("- *inputs", "- 'go/b.go", "- !go/b.go", "- 'go/[ab].go'", "- 'go/b?.go'", "- go/b.go go/c.go", "- [go/b.go]", "- ", "go/b.go"):
            with self.subTest(entry=entry), self.assertRaisesRegex(router.ToolError, "cannot be read"):
                router.server_files(f"on:\n  pull_request:\n    paths:\n      - 'go/a.go'\n      {entry}\n")

    def test_the_exceptions_are_at_the_end_of_the_list(self) -> None:
        """GitHub lets a later entry win, and route_ci.py lets an exception win. At the end both are the same."""
        for app, workflow in WORKFLOWS.items():
            exceptions = [entry.startswith("!") for entry in paths(workflow.split("\n  push:\n")[0])]
            self.assertIn(True, exceptions, app)
            self.assertEqual(exceptions, sorted(exceptions), app)

    def test_a_workflow_without_the_list_is_an_error(self) -> None:
        with self.assertRaises(router.ToolError):
            router.server_files("on:\n  pull_request:\n    paths:\n      - 'apps/apple/**'\n")


class Manifest(unittest.TestCase):
    BEFORE = {"csv.json": {"android": "done", "apple": {"pending": 3502}}, "lock.json": {"android": "done", "apple": "done"}}

    def route(self, after: object, *others: str, before: object = BEFORE) -> tuple[bool, bool]:
        changed = "\0".join([router.MANIFEST, *others, ""]).encode()
        with patch.object(router, "git", side_effect=[changed, json.dumps(before).encode(), json.dumps(after).encode()]):
            return router.route("android", "base", "head")

    def test_the_value_of_the_other_app_does_not_run_this_one(self) -> None:
        self.assertEqual(self.route(self.BEFORE | {"csv.json": {"android": "done", "apple": "done"}}), (False, False))
        self.assertEqual(self.route(self.BEFORE | {"csv.json": {"android": "done", "apple": {"pending": 1}}}, "apps/apple/a.swift"), (False, False))

    def test_any_other_change_runs_it(self) -> None:
        apple_done = self.BEFORE | {"csv.json": {"android": "done", "apple": "done"}}
        self.assertEqual(self.route(self.BEFORE | {"csv.json": {"android": {"pending": 1}, "apple": {"pending": 3502}}}), (True, False))
        self.assertEqual(self.route(self.BEFORE | {"new.json": {"android": "done", "apple": "done"}}), (True, False))
        self.assertEqual(self.route({"csv.json": self.BEFORE["csv.json"]}), (True, False))
        self.assertEqual(self.route(self.BEFORE | {"csv.json": {"android": "done", "apple": "done", "windows": "done"}}), (True, False))
        self.assertEqual(self.route(apple_done, "apps/parity/vectors/csv.json"), (True, False))

    def test_the_value_of_the_app_itself_runs_it(self) -> None:
        states = [json.dumps(self.BEFORE).encode(), json.dumps(self.BEFORE | {"csv.json": {"android": "done", "apple": "done"}}).encode()]
        with patch.object(router, "git", side_effect=states):
            self.assertNotEqual(router.vector_states("apple", "base"), router.vector_states("apple", "head"))

    def test_a_manifest_that_cannot_be_compared_runs_it(self) -> None:
        missing = subprocess.CalledProcessError(128, ["git", "show"])
        for before in (missing, b"{", b"[]", b'{"csv.json": "done"}'):
            changed = f"{router.MANIFEST}\0".encode()
            with self.subTest(before=before), tempfile.TemporaryDirectory() as directory, contextlib.redirect_stdout(io.StringIO()), \
                    patch.object(router, "git", side_effect=[changed, before, json.dumps(self.BEFORE).encode()]), \
                    patch.object(sys, "argv", ["route_ci.py", "--app", "android", "--base", "base", "--output", f"{directory}/out"]):
                router.main()
                self.assertIn("run=true\n", Path(directory, "out").read_text("utf-8"))


class Scenarios(unittest.TestCase):
    def test_a_scenario_runs_the_app_that_finished_it(self) -> None:
        def scenario(android: str, apple: str, title: str = "", app: str = "inventory") -> bytes:
            return (f'[[scenario]]\nid = "S01"\ntitle = "{title}"\napp = "{app}"\n'
                    f'android.status = "{android}"\napple.status = "{apple}"\n').encode()
        before = scenario("done", "pending")
        for after, android, apple in (
            (scenario("done", "done"), False, True),
            (scenario("done", "pending", "New"), False, False),
            (scenario("done", "pending", app="admin"), True, False),
            (b"", True, False),
        ):
            for app, expected in (("android", android), ("apple", apple)):
                answers = [f"{router.SCENARIOS}\0".encode(), before, after or b"scenario = []"]
                with self.subTest(app=app, after=after), patch.object(router, "git", side_effect=answers):
                    self.assertEqual(router.route(app, "base", "head"), (expected, False))


class Renames(unittest.TestCase):
    def test_a_file_that_leaves_the_list_counts(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            def git(*command: str) -> None:
                subprocess.run(["git", "-C", directory, "-c", "user.name=T", "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false", *command],
                               check=True, capture_output=True)
            for name in ("go/apiserver/seed.go", "go/apiserver/tags.go", router.APPS["android"].workflow):
                path = Path(directory, name)
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(WORKFLOW if name.endswith(".yml") else f"package apiserver // {name}\n" * 20, "utf-8")
            git("init", "-q")
            git("add", "-A")
            git("commit", "-q", "-m", "before")
            git("mv", "go/apiserver/tags.go", "go/apiserver/labels.go")
            git("commit", "-q", "-m", "after")
            self.addCleanup(os.chdir, ROOT)
            os.chdir(directory)
            self.assertEqual(router.route("android", "HEAD^", "HEAD"), (True, True))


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
    def check(self, app: str, tag: str, current: str, earlier: dict[str, str], *, proposed: bool = False) -> None:
        def git(*args: str) -> bytes:
            if args[0] == "tag":
                return "\n".join(earlier if proposed else [*earlier, tag]).encode()
            return earlier[args[1].split(":")[0]].encode()
        with tempfile.TemporaryDirectory() as directory:
            version = Path(directory, "version")
            version.write_text(current, "utf-8")
            with patch.object(router, "git", git), patch.dict(router.APPS, {app: router.APPS[app]._replace(version_file=str(version))}):
                router.check_tag(app, tag, proposed=proposed)

    def test_apple_rehearsal_requires_an_unused_tag(self) -> None:
        current = "MARKETING_VERSION = 0.1.0\nCURRENT_PROJECT_VERSION = 2\n"
        tag = "apple/v0.1.0"
        self.check("apple", tag, current, {}, proposed=True)
        for build in (1, 2):
            with self.subTest(build=build), self.assertRaisesRegex(SystemExit, "already exists"):
                self.check("apple", tag, current, {tag: f"CURRENT_PROJECT_VERSION = {build}"}, proposed=True)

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
        with self.assertRaisesRegex(SystemExit, "MARKETING_VERSION"):
            self.check("apple", "apple/v0.3.0", text, earlier)
        # Compare against every tag, including a higher build released from another branch.
        with self.assertRaisesRegex(SystemExit, "apple/v0.1.1"):
            self.check("apple", "apple/v0.2.0", text, {"apple/v0.1.1": "CURRENT_PROJECT_VERSION = 3", **earlier})
        for invalid in ("0", "1.5", "-1", "two", ""):
            with self.subTest(build=invalid), self.assertRaisesRegex(SystemExit, "positive integer"):
                self.check("apple", "apple/v0.2.0", text.replace("= 2\n", f"= {invalid}\n"), {})
        with self.assertRaisesRegex(SystemExit, "Increase CURRENT_PROJECT_VERSION"):
            self.check("apple", "apple/v0.2.0", text.replace("= 2\n", "= 1\n"), earlier)


if __name__ == "__main__":
    unittest.main()
