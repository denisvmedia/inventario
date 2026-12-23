"""Route Android CI from the merge diff and the API surface used by the app."""

import argparse
import json
import re
import subprocess
from pathlib import Path

SWAGGER = "go/docs/swagger.json"
GROUP = "/g/{groupSlug}"
PATHS = {
    "/auth/login", "/auth/login/mfa", "/auth/logout", "/auth/refresh", "/auth/me", "/feature-flags", "/groups",
    "/auth/oauth/{provider}/callback",
    "/auth/oauth/mobile/providers", "/auth/oauth/mobile/{provider}/start", "/auth/oauth/mobile/exchange", "/auth/oauth/mobile/link",
    "/backoffice/auth/login", "/backoffice/auth/login/mfa", "/backoffice/auth/logout", "/backoffice/auth/me", "/backoffice/auth/refresh",
    "/admin/tenants", "/admin/tenants/{tenantID}", "/admin/tenants/{tenantID}/suspend", "/admin/tenants/{tenantID}/reactivate",
    "/admin/tenants/{tenantID}/ai-vision", "/admin/tenants/{tenantID}/ai-vision/models", "/admin/tenants/{tenantID}/ai-vision/test",
    "/admin/tenants/{tenantID}/users", "/admin/groups", "/admin/groups/{groupID}", "/admin/groups/{groupID}/members",
    "/admin/groups/{groupID}/members/{userID}", "/admin/users/{userID}", "/admin/users/{userID}/block", "/admin/users/{userID}/unblock",
    "/admin/users/{userID}/impersonate", "/admin/impersonation/end", "/admin/failed-jobs", "/admin/failed-jobs/bulk-discard",
    "/admin/failed-jobs/{jobType}/{jobID}/discard", "/admin/failed-jobs/{jobType}/{jobID}/retry",
    "/files/download/files/{fileID}", "/files/download/thumbnails/{fileID}/{size}",
    *(GROUP + suffix for suffix in (
        "/areas", "/areas/{areaID}", "/locations", "/locations/{locationID}", "/item-types",
        "/commodities", "/commodities/counts", "/commodities/values",
        "/commodities/{commodityID}", "/commodities/{commodityID}/cover", "/commodities/{commodityID}/draft",
        "/loans", "/loans/counts", "/services", "/services/counts", "/upcoming",
        "/commodities/{commodityID}/loans", "/commodities/{commodityID}/services",
        "/drafts", "/drafts/{draftID}", "/drafts/{draftID}/promote", "/inbox",
        "/intake/sessions", "/intake/sessions/{sessionID}", "/intake/sessions/{sessionID}/drafts",
        "/intake/sessions/{sessionID}/candidates/{candidateID}",
        "/trash/commodities", "/trash/commodities/{commodityID}/restore",
        "/trash/files", "/trash/files/{fileID}/restore",
        "/files", "/files/{fileID}", "/files/{fileID}/links", "/files/{fileID}/links/{linkID}",
        "/uploads/file",
        "/document-references", "/commodities/{commodityID}/document-references",
        "/commodities/{commodityID}/document-references/{referenceID}",
    )),
}
# Keep the workflow's path prefilter in sync with this API boundary.
SERVER = re.compile(
    r"go/(?:apiserver/(?:apiserver|admin_\w+|backoffice_\w+|failed_jobs|auth|auth_email|auth_mfa|oauth|oauth_mobile|feature_flags|groups\w*|commodities|commodity_(?:drafts|covers|loans|services|reminders)|"
    r"item_types|areas|locations|files\w*|uploads\w*|document_references\w*|inbox|intake\w*|trash|values|middlewares|csrf_middleware|"
    r"jwt_middleware|signed_url_middleware|security_middleware|tenant_context)|"
    r"jsonapi/(?:admin|auth|areas|locations|commodities|commodity_(?:drafts|loans|services|reminders)|upcoming|maintenance_schedules|item_types|files|groups|document_references|inbox|intake|trash|values)|"
    r"models/(?:backoffice_\w+|failed_job|tenant|area|location\w*|group_membership|commodity|commodity_(?:draft|loan|service|reminder)|maintenance_schedule|item_type|user|file\w*|document_reference|intake\w*)|"
    r"registry/(?:[^/]+/)*(?:backoffice_\w+|failed_jobs|tenants|areas|commodities|commodity_(?:drafts|loans|services|reminders)|maintenance_schedules|document_references|file_links|files|intake\w*|trash|"
    r"group_memberships|item_types|location_groups|locations|refresh_tokens|users)|"
    r"services/(?:admin/\w+|ai_vision_settings|auth_rate_limiter|group_service|impersonation_service|mfa_service|commodity_(?:draft|loan|service|reminder)_service|upcoming_service|file_link_service|file_service|"
    r"file_signing_service|thumbnail_sizes|commodity_cover_service|commodity_scan_service|commodityquery/[^/]+|oauth/[^/]+|"
    r"entity_service|inbox_service|intake\w*|trash_service)|"
    r"internal/valuation/[^/]+|appctx/auth_cookie)\.go|go/apiserver/oauth_mobile_return\.html"
)


def git(*args):
    return subprocess.check_output(["git", *args])


def schema(ref):
    document = json.loads(git("show", f"{ref}:{SWAGGER}"))
    paths = {path: operations for path, operations in document["paths"].items() if path in PATHS}
    definitions = {}
    pending = set(re.findall(r'"#/definitions/([^"]+)"', json.dumps(paths)))
    while pending:
        name = pending.pop()
        if name in definitions:
            continue
        definition = document["definitions"][name]
        definitions[name] = definition
        pending.update(re.findall(r'"#/definitions/([^"]+)"', json.dumps(definition)))
    return paths, definitions


def route(base, head):
    changed = set(git("diff", "--name-only", "-z", base, head).decode().split("\0")) - {""}
    android = any(
        name.startswith("apps/android/") and not name.startswith("apps/android/screenshots/")
        and not name.endswith((".md", ".gitignore"))
        for name in changed
    ) or ".github/workflows/android.yml" in changed
    server = any(SERVER.fullmatch(name) and not name.endswith("_test.go") for name in changed)
    contract = SWAGGER in changed and schema(base) != schema(head)
    return android or server or contract, server or contract


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--tag")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.tag:
        properties = dict(line.split("=", 1) for line in Path("apps/android/version.properties").read_text().splitlines())
        if args.tag != f"android/v{properties['versionName']}" or not re.fullmatch(r"android/v\d+\.\d+\.\d+", args.tag):
            raise SystemExit("Android tag must match versionName in apps/android/version.properties")
        current_code = int(properties["versionCode"])
        for previous in git("tag", "--list", "android/v*").decode().splitlines():
            if previous == args.tag:
                continue
            older = dict(line.split("=", 1) for line in
                         git("show", f"{previous}:apps/android/version.properties").decode().splitlines())
            if int(older["versionCode"]) >= current_code:
                raise SystemExit("Increment Android versionCode before cutting a new release")
        run, server = True, False
    elif args.base:
        run, server = route(args.base, args.head)
    else:
        raise SystemExit("Supply a Git base for a change or an Android tag for a release")
    with args.output.open("a") as out:
        print(f"run={str(run).lower()}\nserver={str(server).lower()}", file=out)


if __name__ == "__main__":
    main()
