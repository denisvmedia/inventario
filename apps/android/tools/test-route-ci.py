"""Regression tests for the Android workflow's changed-path routing."""

import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("route_ci", Path(__file__).with_name("route-ci.py"))
router = importlib.util.module_from_spec(spec)
spec.loader.exec_module(router)


class RoutingTest(unittest.TestCase):
    def check_paths(self, paths, expected):
        names = "\0".join([*paths, ""]).encode()
        with patch.object(router, "git", return_value=names):
            self.assertEqual(router.route("base", "head"), expected, paths)

    def test_android_changes_only_use_the_compatibility_fixture(self):
        self.check_paths(["apps/android/app/src/main/AndroidManifest.xml"], (True, False))
        self.check_paths([".github/workflows/android.yml"], (True, False))
        self.check_paths(["apps/android/README.md"], (False, False))
        self.check_paths(["apps/android/screenshots/phone-portrait-light/20-sso.webp"], (False, False))
        self.check_paths(["apps/android/screenshots/phone-portrait-light/04-item.webp"], (False, False))

    def test_api_implementation_changes_use_the_changed_server(self):
        for path in (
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
        ):
            with self.subTest(path=path):
                self.check_paths([path], (True, True))

    def test_unrelated_changes_skip_android(self):
        self.check_paths([
            "frontend/src/pages/Overview.tsx",
            "go/apiserver/commodities_bulk.go",
            "go/registry/postgres/saved_views.go",
            "go/services/commodity_draft_service_test.go",
            "go/services/oauth/state_test.go",
            "go/services/admin/tenants_test.go",
        ], (False, False))

    def test_swagger_changes_follow_schemas_referenced_by_mobile_endpoints(self):
        def swagger(shared, unrelated):
            return json.dumps({
                "paths": {
                    "/auth/login": {"post": {"schema": {"$ref": "#/definitions/Login"}}},
                    "/unrelated": {"get": {"description": unrelated}},
                },
                "definitions": {
                    "Login": {"properties": {"session": {"$ref": "#/definitions/Session"}}},
                    "Session": {"description": shared},
                },
            }).encode()

        with patch.object(router, "git", side_effect=[
            b"go/docs/swagger.json\0", swagger("same", "before"), swagger("same", "after"),
        ]):
            self.assertEqual(router.route("base", "head"), (False, False))

        with patch.object(router, "git", side_effect=[
            b"go/docs/swagger.json\0", swagger("before", "same"), swagger("after", "same"),
        ]):
            self.assertEqual(router.route("base", "head"), (True, True))


if __name__ == "__main__":
    unittest.main()
