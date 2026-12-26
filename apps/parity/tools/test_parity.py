"""Tests of the parity checker: one for each rule and for each form of code it reads.

They change the small repository in testdata/repo, which has one done capability of each kind, and look at the
problems the change causes.
"""

from __future__ import annotations

import contextlib
import io
import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from datetime import UTC, date
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True

import parity  # noqa: E402
from checker import github  # noqa: E402
from checker.facts import Facts, gather  # noqa: E402
from checker.problem import Problem, ToolError  # noqa: E402
from checker.rules import check, closed_issues, ending, release  # noqa: E402
from checker.texts import normal, unescape  # noqa: E402
from checker.tree import CONFIG, MANIFEST, ORACLE, SCENARIOS, STRINGS, SWAGGER, VECTORS, Tree  # noqa: E402
from checker.vectors import layout  # noqa: E402

REPOSITORY = Path(__file__).resolve().parent / "testdata/repo"
TREE = parity.load(REPOSITORY)
TODAY = date(2030, 1, 1)
APPLE_COMPLETE = {CONFIG: TREE.files[CONFIG].replace('"building"', '"complete"').replace(
    "[floors]", "[floors]\napple_call_sites = 1\napple_operations = 1\napple_texts = 1\napple_routes = 1")}

API = "apps/android/app/src/main/java/sample/Api.kt"
SCREENS = "apps/android/app/src/main/java/sample/Screens.kt"
OFFICE = "apps/android/app/src/admin/java/sample/Office.kt"
RES = "apps/android/app/src/main/res"
ADMIN_RES = "apps/android/app/src/admin/res"
SWIFT = "apps/apple/InventarioKit/Sources"
OPERATIONS = f"{SWIFT}/InventarioCore/API/Operations"
ITEMS_SWIFT = f"{SWIFT}/InventarioApp/ItemsScreen.swift"
ROUTE_SWIFT = f"{SWIFT}/InventarioApp/Route.swift"
CATALOG = f"{SWIFT}/InventarioApp/Localizable.xcstrings"
ADMIN_CATALOG = f"{SWIFT}/InventarioAdminApp/Admin.xcstrings"
ITEMS = "apps/parity/capabilities/items.toml"
ADMIN = "apps/parity/capabilities/admin.toml"
AMOUNTS = f"{VECTORS}/amounts.json"
ENUMS = f"{VECTORS}/enums.json"
KOTLIN_TESTS = "apps/android/app/src/test/java/sample/ItemsTest.kt"
SWIFT_TESTS = "apps/apple/InventarioKit/Tests/ItemsTests.swift"
SWIFT_VECTORS = "apps/apple/InventarioKit/Tests/ItemVectors.swift"


def without(tree: Tree, start: str) -> Tree:
    return Tree({name: text for name, text in tree.files.items() if not name.startswith(start)})


def pending_on_apple(tree: Tree) -> Tree:
    """The catalog, the manifest and the scenarios as they are before the first Apple screen."""
    changes = {name: re.sub(r"apple\.status = .*(\napple\..*)*", 'apple.status = "pending"\napple.issue = 9', text)
               for name, text in tree.files.items() if name in (ITEMS, ADMIN, SCENARIOS)}
    android_only = re.search(r"\[\[android_only\]\]\n(?:.+\n)+", tree.files[STRINGS]).group()
    return waiting_vectors(tree).edited(changes | {STRINGS: android_only})


def waiting_vectors(tree: Tree) -> Tree:
    """The vectors as they are before the first Apple runner."""
    states = tree.files[MANIFEST].replace('"apple": "done"', '"apple": {\n      "pending": 9\n    }')
    return without(tree, SWIFT_VECTORS).edited({MANIFEST: states})


class Case(unittest.TestCase):
    tree = TREE
    maxDiff = None

    def facts(self, changes: dict[str, str] | None = None) -> Facts:
        return gather(self.tree.edited(changes or {}), TODAY)

    def replaced(self, path: str, old: str, new: str) -> dict[str, str]:
        text = self.tree.files[path]
        self.assertEqual(text.count(old), 1, f"{old!r} in {path}")
        return {path: text.replace(old, new)}

    def added(self, path: str, code: str) -> dict[str, str]:
        return {path: f"{self.tree.files[path]}\n{code}\n"}

    def expect(self, changes: dict[str, str], *expected: tuple[str, str]) -> list[Problem]:
        """The change causes exactly these problems, each given by its code and a part of its text."""
        problems = check(self.facts(changes))
        shown = "\n\n".join(map(str, problems))
        self.assertEqual([p.code for p in problems], [code for code, _ in expected], shown)
        for problem, (_, part) in zip(problems, expected, strict=True):
            self.assertIn(part, str(problem))
            self.assertTrue(problem.path and problem.todo, shown)
        return problems


class Clean(Case):
    def test_the_sample_repository_has_no_problems(self) -> None:
        self.expect({})

    def test_no_apple_directory(self) -> None:
        self.tree = without(pending_on_apple(TREE), "apps/apple/")
        self.expect({})

    def test_an_apple_skeleton_without_content(self) -> None:
        self.tree = without(pending_on_apple(TREE), "apps/apple/")
        self.expect({
            f"{SWIFT}/InventarioCore/AppInfo.swift": "public enum AppInfo {}\n",
            f"{SWIFT}/InventarioApp/RootView.swift": 'struct RootView: View { var body: some View { Text("Not built yet") } }\n',
            "apps/apple/Apps/Inventario/InventarioMain.swift": "@main struct InventarioMain: App {}\n",
            "apps/apple/Apps/Shared/InfoPlist.xcstrings": '{"strings": {"CFBundleName": {}}}',
        })

    def test_the_result_does_not_depend_on_the_order_of_the_files(self) -> None:
        changes = self.replaced(ITEMS, 'id = "items.edit"', 'id = "Items"') | self.replaced(SCREENS, "fun ItemForm", "fun ItemSheet")
        expected = check(self.facts(changes))
        backwards = Tree(dict(reversed(self.tree.edited(changes).files.items())))
        self.assertGreater(len(expected), 1)
        self.assertEqual(check(gather(backwards, TODAY)), expected)


class AndroidCalls(Case):
    """The forms of a call in Kotlin. Each test adds code and compares the operations it reaches."""

    def reaches(self, code: str, *operations: str) -> None:
        facts = self.facts({f"{SCREENS[:-10]}New.kt": f"package sample\n\n{code}\n"})
        found = facts.calls["android"]
        self.assertEqual([str(p) for p in found.problems], [])
        new = {operation for site in found.sites if site.path.endswith("New.kt") for operation in site.operations}
        self.assertEqual(new, set(operations))

    def fails(self, code: str, problem: str, part: str) -> None:
        problems = self.facts({f"{SCREENS[:-10]}New.kt": f"package sample\n\n{code}\n"}).calls["android"].problems
        self.assertEqual([p.code for p in problems], [problem], "\n\n".join(map(str, problems)))
        self.assertIn(part, str(problems[0]))

    def test_words_and_values(self) -> None:
        self.reaches('suspend fun load(api: InventoryApi, id: String) = api.call("g", group.slug, "items", id)', "GET /g/{groupSlug}/items/{itemID}")

    def test_a_method(self) -> None:
        self.reaches('suspend fun new(api: InventoryApi) = api.call("g", slug, "items", method = "POST")', "POST /g/{groupSlug}/items")

    def test_a_method_that_depends(self) -> None:
        self.reaches('suspend fun f(api: InventoryApi) = api.call("g", slug, "items", method = if (new) "POST" else "GET")',
                     "GET /g/{groupSlug}/items", "POST /g/{groupSlug}/items")

    def test_several_lines(self) -> None:
        self.reaches("""
suspend fun load(api: InventoryApi) = api.call(
    "g", slug, // the inventory, not "group"
    "items", item.id,
    "photos",
    method = "POST", body = obj("name" to "a, b", "text" to "${call("x")}"),
)""".replace('"${call("x")}"', '"${name("x")}"'), "POST /g/{groupSlug}/items/{itemID}/photos")

    def test_a_choice_between_two_words(self) -> None:
        self.reaches('suspend fun load(api: InventoryApi) = api.call("g", slug, if (lent) "loans" else "services")',
                     "GET /g/{groupSlug}/loans", "GET /g/{groupSlug}/services")

    def test_both_words_of_a_choice_have_to_exist(self) -> None:
        self.fails('suspend fun load(api: InventoryApi) = api.call("g", slug, if (lent) "loans" else "lends")', "E-OP-UNKNOWN", "/g/{…}/lends")

    def test_a_constant(self) -> None:
        self.reaches('private const val KIND = "loans"\nsuspend fun load(api: InventoryApi) = api.call("g", slug, KIND)', "GET /g/{groupSlug}/loans")

    def test_save_creates_and_changes(self) -> None:
        self.reaches('suspend fun f(api: InventoryApi) = api.save(id, fields, "g", slug, "items")',
                     "POST /g/{groupSlug}/items", "PATCH /g/{groupSlug}/items/{itemID}")

    def test_a_component_that_takes_the_path_as_an_array(self) -> None:
        self.reaches('@Composable\nfun Page(api: InventoryApi) = Settings(api, arrayOf("admin", "tenants"), "Title")', "GET /admin/tenants")

    def test_an_extension_calls_without_a_receiver(self) -> None:
        self.reaches('suspend fun InventoryApi.items(slug: String) = call("g", slug, "items")', "GET /g/{groupSlug}/items")

    def test_a_template_is_a_value(self) -> None:
        self.reaches('suspend fun f(api: InventoryApi) = api.call("g", "${group.slug}", "items", "$id")', "GET /g/{groupSlug}/items/{itemID}")

    def test_an_address_of_its_own(self) -> None:
        self.reaches('suspend fun f(c: Connection) = json(c.endpoint.api("g", slug, "items"), "POST", fields)', "POST /g/{groupSlug}/items")

    def test_the_only_method_of_an_address(self) -> None:
        self.reaches('fun address(endpoint: Endpoint) = endpoint.api("g", slug, "loans")', "GET /g/{groupSlug}/loans")

    def test_comments_and_texts_are_not_calls(self) -> None:
        self.reaches('// api.call("nothing")\n/* api.call("a") /* nested */ api.call("b") */\nval text = "api.call(\\"c\\")"\n'
                     'val raw = """api.call("d")"""')

    def test_functions_of_the_same_name_elsewhere(self) -> None:
        self.reaches('fun f(names: MutableList<String>, json: JSONObject) { names.remove("a"); json.remove("name"); preferences.edit { remove("key") } }')

    def test_a_declared_call(self) -> None:
        self.reaches("""
suspend fun f(api: InventoryApi, action: String) {
    // parity-ops: POST /g/{groupSlug}/files/bulk-delete,
    //             POST /g/{groupSlug}/files/bulk-move
    api.call("g", slug, "files", action, method = "POST")
}""", "POST /g/{groupSlug}/files/bulk-delete", "POST /g/{groupSlug}/files/bulk-move")

    def test_a_declared_download(self) -> None:
        self.reaches("""
suspend fun f(endpoint: Endpoint, address: String) {
    // parity-ops: GET /files/download/{fileID}
    val url = endpoint.base.resolve(address)
}""", "GET /files/download/{fileID}")

    def test_an_address_that_is_only_shown(self) -> None:
        self.reaches("""
fun f(endpoint: Endpoint) {
    // parity-ops: none, the person copies the address
    show(endpoint.api("g", slug, "items").toString())
}""")

    # ---- what the reader refuses

    def test_a_variable_for_a_fixed_word(self) -> None:
        self.fails('suspend fun f(api: InventoryApi) = api.call("g", slug, kind)', "E-OP-UNREADABLE",
                   "// parity-ops: GET /g/{groupSlug}/items, GET /g/{groupSlug}/loans, GET /g/{groupSlug}/services")

    def test_a_word_for_a_parameter(self) -> None:
        self.fails('suspend fun f(api: InventoryApi) = api.call("g", slug, "items", "counts")', "E-OP-UNKNOWN",
                   "Only GET /g/{groupSlug}/items/{itemID} is similar")
        self.reaches("""
suspend fun f(api: InventoryApi) {
    // parity-ops: GET /g/{groupSlug}/items/{itemID}
    api.call("g", slug, "items", "sample")
}""", "GET /g/{groupSlug}/items/{itemID}")

    def test_a_path_in_a_variable(self) -> None:
        self.fails('suspend fun f(api: InventoryApi, path: Array<String>) = api.call(*path)', "E-OP-UNREADABLE", "parity-ops")

    def test_a_path_in_one_text(self) -> None:
        self.fails('suspend fun f(api: InventoryApi) = api.call("admin/tenants")', "E-OP-UNREADABLE", "slash")

    def test_a_new_helper(self) -> None:
        self.fails('suspend fun InventoryApi.load(vararg path: String) = call(*path)', "E-OP-UNREADABLE", "call(*path)")

    def test_a_method_in_a_variable(self) -> None:
        self.fails('suspend fun f(api: InventoryApi) = api.call("g", slug, "items", method = verb)', "E-OP-UNREADABLE", "verb")

    def test_a_function_reference(self) -> None:
        for reference in ("api::call", "LocalApi.current::call", "::call"):
            with self.subTest(reference=reference):
                self.fails(f'fun f(api: InventoryApi) = listOf("admin").map({reference})', "E-OP-UNREADABLE", "::call")

    def test_an_unknown_receiver_with_a_path(self) -> None:
        self.reaches('suspend fun f() = things.first().call("g", slug, "items")', "GET /g/{groupSlug}/items")

    def test_an_unknown_receiver_and_another_function_with_the_name(self) -> None:
        """Only a call that is known to mean the other function is left out."""
        other = "\nobject Printer { fun call(page: Page) = page }"
        for call in ('with(api) { call("admin") }', 'api?.let { it.call("admin") }', 'LocalApi.current.call("admin")', 'make().call("admin")',
                     "with(api) { call(page) }", "api.run { call(page) }"):
            with self.subTest(call=call):
                self.fails(f"suspend fun f(api: InventoryApi) = {call}{other}", "E-OP-UNKNOWN", "It sends GET /")
        mine = "\nprivate fun call(page: Page) = page"
        for call in ("with(LocalApi.current) { call(page) }", "make().run { call(page) }", "with(make(1)) { listOf(1).map { call(page) } }"):
            with self.subTest(call=call):
                self.fails(f"suspend fun f() = {call}{mine}", "E-OP-UNKNOWN", "It sends GET /")
        self.reaches(f"suspend fun f() {{\n    with(make(1)) {{ close() }}\n    call(page)\n}}{mine}")
        for call in ("LocalApi.current.call(root, id)", "with(LocalApi.current) { call(root, id) }"):
            with self.subTest(call=call):
                self.fails(f"suspend fun f(api: InventoryApi) = {call}{other}", "E-OP-UNREADABLE", "fixed word")
        for call in ("Printer.call(page)", "Printer.call(first(page))"):
            with self.subTest(call=call):
                self.reaches(f"suspend fun f(api: InventoryApi) = {call}{other}")
        self.reaches("fun f(call: (Page) -> Unit) = call(page)")
        self.reaches("fun f() {\n    fun call(page: Page) = page\n    call(first)\n    listOf(first).map(::call)\n}")

    def test_a_name_that_libraries_use_too(self) -> None:
        for call in ("with(api) { remove(root, id) }", "LocalApi.current.remove(root, id)", "with(api) { remove(key) }", "things.remove(*path)",
                     "LocalApi.current.remove(path = path)"):
            with self.subTest(call=call):
                facts = self.facts({f"{SCREENS[:-10]}New.kt": f"package sample\n\nsuspend fun f(api: InventoryApi) = {call}\n"})
                self.assertEqual([p.code[:6] for p in facts.calls["android"].problems], ["E-OP-U"])
        self.reaches('fun f() { shots.remove(shot); preferences.edit { remove("lock"); remove("draft-$id") } }')

    def test_a_path_after_other_parameters_of_a_library_name(self) -> None:
        api = self.tree.files[API].replace("suspend fun upload(file: File,", "suspend fun send(file: File,")
        self.assertIn("fun send(", api)
        config = self.tree.files[CONFIG].replace("Api.kt#upload", "Api.kt#send")
        for call in ("LocalApi.current.send(file, root)", "wire.send(file, path = path)", "with(wire) { send(file, *path) }"):
            with self.subTest(call=call):
                facts = self.facts({API: api, CONFIG: config, f"{SCREENS[:-10]}New.kt": f"package sample\n\nsuspend fun f() = {call}\n"})
                self.assertEqual([p.line for p in facts.calls["android"].problems if p.path.endswith("New.kt")], [3])
        facts = self.facts({API: api, CONFIG: config, f"{SCREENS[:-10]}New.kt": "package sample\n\nsuspend fun f() = channel.send(root)\n"})
        self.assertEqual([p for p in facts.calls["android"].problems if p.path.endswith("New.kt")], [])

    def test_the_server_deletes_nothing_at_a_path_of_one_segment(self) -> None:
        """The reader leaves `remove(value)` out when the receiver is not known."""
        paths = json.loads((parity.ROOT / SWAGGER).read_text("utf-8"))["paths"]
        self.assertEqual([path for path, methods in paths.items() if path.count("/") == 1 and "delete" in methods], [])

    def test_a_connection_of_its_own(self) -> None:
        self.fails("fun f() = OkHttpClient()", "E-OP-UNREADABLE", "OkHttpClient")
        self.fails("fun f() = url.openConnection()", "E-OP-UNREADABLE", "openConnection")
        self.fails("fun f(address: String) = java.net.URL(address).readText()", "E-OP-UNREADABLE", "`URL`")

    def test_an_address_the_server_sent(self) -> None:
        self.fails("fun f(endpoint: Endpoint) = endpoint.base.resolve(address)", "E-OP-UNREADABLE", "nothing says which operations")

    def test_an_address_in_one_text(self) -> None:
        self.fails('suspend fun f(c: Connection) = c.fetch("${c.endpoint.origin}/api/v1/admin/tenants")', "E-OP-UNREADABLE", "written in one text")
        self.fails('suspend fun f(c: Connection) = c.fetch("$base/g/$slug/items")', "E-OP-UNREADABLE", "written in one text")
        self.reaches("""
fun isInventory(link: String): Boolean {
    // parity-ops: none, this reads a link to the website
    return "/g/" in link
}""")

    def test_a_path_the_server_does_not_have(self) -> None:
        self.fails('suspend fun f(api: InventoryApi) = api.call("g", slug, "lists")', "E-OP-UNKNOWN", "make swagger-backend")

    def test_a_method_the_server_does_not_have(self) -> None:
        self.fails('suspend fun f(api: InventoryApi) = api.call("admin", "tenants", method = "DELETE")', "E-OP-UNKNOWN", "DELETE /admin/tenants")

    def test_a_source_set_the_checker_does_not_read(self) -> None:
        self.expect({"apps/android/app/src/debug/java/Debug.kt": "class Debug\n"}, ("E-OP-UNREADABLE", "android.sources"))
        self.expect({"apps/android/app/src/main/java/sample/Old.java": "class Old {}\n"}, ("E-OP-UNREADABLE", "Java"))

    def comment(self, comment: str, call: str = 'api.call("g", slug, "files", action, method = "POST")') -> str:
        return f"suspend fun f(api: InventoryApi, action: String) {{\n    {comment}\n    {call}\n}}"

    def test_a_comment_that_names_an_unknown_operation(self) -> None:
        self.fails(self.comment("// parity-ops: POST /g/{groupSlug}/files/bulk-copy"), "E-OP-UNKNOWN", "bulk-copy")

    def test_a_comment_that_does_not_fit(self) -> None:
        self.fails(self.comment("// parity-ops: GET /admin/tenants"), "E-OP-UNREADABLE", "names no operation that fits")

    def test_a_comment_that_names_too_much(self) -> None:
        self.fails(self.comment("// parity-ops: POST /g/{groupSlug}/files/bulk-move, GET /admin/tenants"), "E-OP-UNREADABLE", "which this line cannot send")

    def test_a_comment_that_forgets_a_word_of_the_file(self) -> None:
        code = self.comment("// parity-ops: POST /g/{groupSlug}/files/bulk-move") + '\nval delete = "bulk-delete"'
        self.fails(code, "E-OP-UNREADABLE", "does not name POST /g/{groupSlug}/files/bulk-delete")

    def test_an_addition_of_the_server_is_not_a_forgotten_word(self) -> None:
        code = """
const val PLACE = "files"
suspend fun f(api: InventoryApi) {
    // parity-ops: POST /g/{groupSlug}/files/bulk-move, POST /g/{groupSlug}/files/bulk-delete
    api.call("g", slug, kind, action, method = "POST")
}"""
        document = json.loads(self.tree.files[SWAGGER])
        document["paths"]["/g/{groupSlug}/files/bulk-copy"] = {"post": {}}
        self.tree = self.tree.edited({SWAGGER: json.dumps(document)})
        self.reaches(code, "POST /g/{groupSlug}/files/bulk-move", "POST /g/{groupSlug}/files/bulk-delete")
        self.fails(f'{code}\nval copy = "bulk-copy"', "E-OP-UNREADABLE", "does not name POST /g/{groupSlug}/files/bulk-copy")

    def test_a_comment_that_is_not_needed(self) -> None:
        self.fails(self.comment("// parity-ops: GET /g/{groupSlug}/items", 'api.call("g", slug, "items")'), "E-OP-UNREADABLE", "not needed")

    def test_a_comment_without_a_call(self) -> None:
        self.fails("// parity-ops: GET /g/{groupSlug}/items\nval nothing = 1", "E-OP-UNREADABLE", "no call")

    def test_a_comment_in_another_form(self) -> None:
        self.fails("/* parity-ops: GET /g/{groupSlug}/items */\nval nothing = 1", "E-OP-UNREADABLE", "of its own")
        self.fails(self.comment("// parity-ops: the bulk actions"), "E-OP-UNREADABLE", "METHOD /path")
        self.fails(self.comment("// parity-ops: none"), "E-OP-UNREADABLE", "needs a reason")

    def test_a_function_of_the_list_that_is_gone(self) -> None:
        self.expect(self.replaced(CONFIG, "Api.kt#Settings", "Api.kt#Setup"), ("E-OP-UNREADABLE", "call(*path)"), ("E-OP-UNREADABLE", "Api.kt#Setup"))

    def test_a_function_of_the_list_that_does_not_send_its_path(self) -> None:
        self.expect(self.replaced(API, "api.call(*path) }", 'api.call("admin", "tenants") }'), ("E-OP-UNREADABLE", "does not send its parameter"))


class AppleCalls(Case):
    def test_unknown_operation(self) -> None:
        self.expect(self.replaced(f"{OPERATIONS}/Admin.swift", "/admin/tenants", "/admin/tenant"),
                    ("E-OP-MISSING", "GET /admin/tenants"), ("E-OP-UNKNOWN", "GET /admin/tenant,"))

    def test_unused_operation(self) -> None:
        self.expect(self.replaced(ITEMS_SWIFT, "        try await client.send(Items.delete)\n", ""),
                    ("E-OP-MISSING", "DELETE /g/{groupSlug}/items/{itemID}"), ("E-OP-UNUSED", "Items.delete"))

    def test_a_name_in_a_comment_is_no_use(self) -> None:
        self.expect(self.replaced(ITEMS_SWIFT, "        try await client.send(Items.delete)", "        // Items.delete"),
                    ("E-OP-MISSING", "DELETE"), ("E-OP-UNUSED", "Items.delete"))

    def test_an_operation_outside_the_directory(self) -> None:
        code = 'let other = APIOperation(.get, "/g/{groupSlug}/loans")'
        self.expect(self.added(ITEMS_SWIFT, code), ("E-OP-UNREADABLE", OPERATIONS))
        self.expect({"apps/apple/Apps/Share/Share.swift": code}, ("E-OP-UNREADABLE", "apple.sources"))

    def test_an_operation_that_cannot_be_read(self) -> None:
        for code in ('static let x = APIOperation(.get, "/g/\\(slug)/loans")', "static let x = APIOperation(.get, path)",
                     'static let x: APIOperation = .init(.get, "/g/{groupSlug}/loans")', 'static func x() { APIOperation(.get, "/admin/tenants") }'):
            with self.subTest(code=code):
                self.expect({f"{OPERATIONS}/New.swift": f"enum New {{ {code} }}\n"}, ("E-OP-UNREADABLE", "static let name = APIOperation"))

    def test_a_constant_whose_use_cannot_be_told_from_other_names(self) -> None:
        self.expect({f"{OPERATIONS}/New.swift": 'extension APIOperation { static let tenants = APIOperation(.get, "/admin/tenants") }\n'},
                    ("E-OP-UNREADABLE", "enum Sellers"))
        self.expect({f"{OPERATIONS}/New.swift": 'enum Tenants { static let list = APIOperation(.get, "/admin/tenants") }\n'},
                    ("E-OP-UNREADABLE", "declares Tenants.list too"))

    def test_a_request_of_its_own(self) -> None:
        for code in ("let request = URLRequest(url: address)", "let request = URLRequest.init(url: address)",
                     "let session = URLSession(configuration: .default)", "let session = URLSession.init(configuration: .default)",
                     "let session: URLSession = .shared", "typealias Session = URLSession",
                     "let connection = NWConnection(to: endpoint, using: .tls)"):
            with self.subTest(code=code):
                self.expect(self.added(ITEMS_SWIFT, code), ("E-OP-UNREADABLE", "Transport.swift"))
        self.expect(self.added(ITEMS_SWIFT, "let configuration = URLSessionConfiguration.default"))

    def test_a_loader(self) -> None:
        for code in ("let data = try Data(contentsOf: url)", "let text = try String( contentsOf: url, encoding: .utf8)", "AsyncImage(url: url)",
                     "let page = WKWebView()"):
            with self.subTest(code=code):
                self.expect(self.added(ITEMS_SWIFT, code), ("E-OP-UNREADABLE", "the line above"))
                self.expect(self.added(ITEMS_SWIFT, f"// parity-ops: none\n{code}"), ("E-OP-UNREADABLE", "the line above"))
                self.expect(self.added(ITEMS_SWIFT, f"// parity-ops: none,\n{code}"), ("E-OP-UNREADABLE", "the line above"))
                self.expect(self.added(ITEMS_SWIFT, f"// parity-ops: GET /admin/tenants\n{code}"), ("E-OP-UNREADABLE", "the line above"))
                self.expect(self.added(ITEMS_SWIFT, f"// parity-ops: none, the photo is a local file\n{code}"))
        self.expect(self.added(ITEMS_SWIFT, "photos.append(contentsOf: more)"))
        self.expect(self.added(ITEMS_SWIFT, "// parity-ops: none, nothing here\nlet nothing = 1"), ("E-OP-UNREADABLE", "above nothing"))
        self.expect({"apps/apple/Apps/Share/Share.swift": "let data = try Data(contentsOf: url)"}, ("E-OP-UNREADABLE", "apple.sources"))

    def test_an_operation_with_the_type_of_its_answer(self) -> None:
        for constant in ('static let list = APIOperation<Loans>(.get, "/g/{groupSlug}/loans")',
                         'static let list: APIOperation<[Loan]> = APIOperation<[Loan]>(.get, "/g/{groupSlug}/loans")'):
            with self.subTest(constant=constant):
                self.expect({f"{OPERATIONS}/Loans.swift": f"enum Loans {{ {constant} }}\n"}, ("E-OP-UNUSED", "Loans.list (GET /g/{groupSlug}/loans)"))
        for code in ('let other = APIOperation<Loans>(.get, "/g/{groupSlug}/loans")', "typealias Call = APIOperation",
                     "typealias Call<T> = Core.APIOperation<T>"):
            with self.subTest(code=code):
                self.expect(self.added(ITEMS_SWIFT, code), ("E-OP-UNREADABLE", OPERATIONS))

    def test_an_operation_nobody_lists(self) -> None:
        self.expect({f"{OPERATIONS}/Loans.swift": 'enum Loans { static let list = APIOperation(.get, "/g/{groupSlug}/loans") }\n'}
                    | self.added(ITEMS_SWIFT, "func loans() async throws { try await client.send(Loans.list) }"),
                    ("E-OP-ORPHAN", "apple calls GET /g/{groupSlug}/loans"))


class Operations(Case):
    LOANS = 'suspend fun loans(api: InventoryApi) = api.call("g", slug, "loans")'

    def test_an_operation_nobody_lists(self) -> None:
        problem, = self.expect(self.added(SCREENS, self.LOANS), ("E-OP-ORPHAN", "android calls GET /g/{groupSlug}/loans"))
        self.assertEqual(problem.line, self.tree.files[SCREENS].count("\n") + 2)
        self.assertIn("items.list", problem.todo)

    def test_the_entry_to_paste_only_lacks_what_the_checker_cannot_know(self) -> None:
        problem, = self.expect(self.added(SCREENS, self.LOANS), ("E-OP-ORPHAN", ""))
        entry = re.search(r"  \[\[capability\]\](?:\n  .+)+", problem.todo).group()
        filled = entry.replace("area.name", "items.loans").replace('title = ""', 'title = "What is lent"').replace("issue = 0", "issue = 9")
        self.expect(self.added(SCREENS, self.LOANS) | self.added(ITEMS, filled))
        self.expect(self.added(SCREENS, self.LOANS) | self.added(ITEMS, entry),
                    ("E-FORMAT", "title"), ("E-ID", "area.name"), ("E-PENDING", "apple.issue"))

    def test_an_operation_of_an_exception_is_not_accounted_for(self) -> None:
        listed = self.replaced(ITEMS, 'title = "The colors of the wallpaper"\napps = ["inventory", "admin"]',
                               'title = "The colors of the wallpaper"\napps = ["inventory", "admin"]\noperations = ["GET /g/{groupSlug}/loans"]')
        loans = {f"{OPERATIONS}/Loans.swift": 'enum Loans { static let list = APIOperation(.get, "/g/{groupSlug}/loans") }\n'} \
            | self.added(ITEMS_SWIFT, "func loans() async throws { try await client.send(Loans.list) }")
        self.expect(listed | loans | self.added(SCREENS, self.LOANS), ("E-OP-ORPHAN", "items.wallpaper (exception on apple)"))

    def test_an_operation_that_is_no_longer_called(self) -> None:
        self.expect(self.replaced(SCREENS, 'api.remove("g", group, "items", id)', "close()"),
                    ("E-FLOOR", "4 places"), ("E-OP-MISSING", "items.edit is done on android and lists DELETE"))

    def test_missing_operations_wait_for_an_unreadable_call(self) -> None:
        self.expect(self.replaced(SCREENS, 'api.call("g", group, "items", id)', 'api.call("g", group, kind, id)'),
                    ("E-FLOOR", "4 places"), ("E-OP-UNREADABLE", "kind"))

    def test_an_operation_the_server_lost(self) -> None:
        document = json.loads(self.tree.files[SWAGGER])
        del document["paths"]["/admin/tenants"]
        self.expect({SWAGGER: json.dumps(document)}, ("E-FLOOR", ""), ("E-OP-UNKNOWN", OFFICE), ("E-OP-UNKNOWN", "GET /admin/tenants"),
                    ("E-OP-UNKNOWN", "admin.tenants lists GET /admin/tenants"))

    def test_a_wrong_operation_in_the_catalog(self) -> None:
        for wrong, hint in (("PUT /admin/tenants", "Did you mean GET /admin/tenants?"), ("GET /admin/tenant", "Did you mean GET /admin/tenants?"),
                            ("DELETE /admin/sellers", "when the server lost the operation.")):
            with self.subTest(wrong=wrong):
                problems = check(self.facts(self.replaced("apps/parity/capabilities/admin.toml", "GET /admin/tenants", wrong)))
                self.assertTrue(any(p.code == "E-OP-UNKNOWN" and p.todo.endswith(hint) for p in problems), problems)

    def test_an_openapi_file_that_cannot_be_read(self) -> None:
        with self.assertRaises(ToolError):
            self.facts({SWAGGER: "{"})


class Routes(Case):
    def test_a_route_nobody_claims(self) -> None:
        self.expect(self.added(SCREENS, 'fun NavGraphBuilder.more() { composable("trash") { } }'), ("E-ROUTE-ORPHAN", '"trash"'))
        self.expect(self.added(SCREENS, 'fun NavGraphBuilder.more() { composable(\n    route = "trash",\n) { } }'), ("E-ROUTE-ORPHAN", '"trash"'))

    def test_a_route_of_the_other_app_is_not_claimed(self) -> None:
        self.expect(self.added(OFFICE, 'fun NavGraphBuilder.more() { composable("items") { } }'), ("E-ROUTE-ORPHAN", "The admin app"))

    def test_a_route_that_is_gone(self) -> None:
        self.expect(self.replaced(SCREENS, '"item/{id}"', '"thing/{id}"'), ("E-ROUTE", 'no route "item/{id}"'), ("E-ROUTE-ORPHAN", '"thing/{id}"'))

    def test_a_route_that_cannot_be_read(self) -> None:
        for route in ("route", '"item/$id"', "Tab.Items.path"):
            with self.subTest(route=route):
                self.expect(self.added(SCREENS, f"fun NavGraphBuilder.more(route: String) {{ composable({route}) {{ }} }}"), ("E-ROUTE-UNREADABLE", route))
        self.expect(self.added(SCREENS, "fun NavGraphBuilder.more() { composable<Trash> { } }\nfun NavGraphBuilder.typed() { composable<Trash>() { } }"),
                    ("E-ROUTE-UNREADABLE", "composable<Trash>"), ("E-ROUTE-UNREADABLE", "composable<Trash>"))

    def test_the_ways_to_register_a_screen(self) -> None:
        for number, code in enumerate((
            'fun NavGraphBuilder.more() { this.composable("trash") { } }',
            'import androidx.navigation.compose.dialog\nfun NavGraphBuilder.more() { dialog("trash") { } }',
            'import androidx.navigation.compose.*\nfun NavGraphBuilder.more() { dialog("trash") { } }',
            'import androidx.navigation.compose.composable as page\nfun NavGraphBuilder.more() { page("trash") { } }',
            'import androidx.navigation.navigation\nfun NavGraphBuilder.more() { navigation("first", route = "trash") { } }',
            'import androidx.navigation.navigation\nfun NavGraphBuilder.more() { navigation("first", "trash") { } }',
        )):
            with self.subTest(code=code):
                self.expect({f"{SCREENS[:-10]}New{number}.kt": code}, ("E-ROUTE-ORPHAN", '"trash"'))
        self.expect(self.added(SCREENS, "fun f() { dialog(1); navigation(2) }"))

    def test_an_apple_case_nobody_claims(self) -> None:
        self.expect(self.replaced(ROUTE_SWIFT, "case items, item(id: String)", "case items, item(id: String)\n    case trash"), ("E-ROUTE-ORPHAN", '"trash"'))

    def test_an_apple_case_that_is_gone(self) -> None:
        self.expect(self.replaced(ROUTE_SWIFT, "case items, item(id: String)", "case items"), ("E-ROUTE", 'no route "item"'))


class Texts(Case):
    def text(self, folder: str, old: str, new: str, root: str = RES) -> dict[str, str]:
        return self.replaced(f"{root}/{folder}/strings.xml", old, new)

    def test_a_missing_translation(self) -> None:
        problem, = self.expect(self.text("values-cs", '    <string name="wallpaper">Barvy tapety</string>\n', ""),
                               ("E-TRANSLATION", '"wallpaper" has no "cs" version'))
        self.assertEqual(problem.path, f"{RES}/values/strings.xml")
        self.expect(self.text("values", '    <string name="wallpaper">Colors of the wallpaper</string>\n', ""), ("E-TRANSLATION", 'no "en" version'))

    def test_a_missing_translation_on_apple(self) -> None:
        self.expect(self.replaced(CATALOG, '"value": "Věci"', '"value": ""'), ("E-TRANSLATION", 'apple: the text "items" has no "cs" version'))
        document = json.loads(self.tree.files[CATALOG])
        document["strings"]["items"]["localizations"]["ru"]["stringUnit"]["state"] = "new"
        self.expect({CATALOG: json.dumps(document)}, ("E-TRANSLATION", 'no "ru" version'))

    def test_a_text_that_is_not_translated_on_purpose(self) -> None:
        self.expect(self.text("values", '<string name="app" translatable="false">', '<string name="app">'),
                    ("E-TRANSLATION", 'no "cs" version'), ("E-TRANSLATION", 'no "ru" version'))

    def test_placeholders(self) -> None:
        self.expect(self.text("values-ru", "%1$s: \\\"%2$s\\\"", "%1$s"),
                    ("E-PLACEHOLDER", "has the placeholders 1:text, and \"en\" has 1:text, 2:text"), ("E-TEXT", "owner"))

    def test_a_plural_form_for_one_number_can_leave_the_number_out(self) -> None:
        self.tree = pending_on_apple(without(TREE, "apps/apple/"))
        self.expect(self.text("values", "%d item<", "An item<"))
        self.expect(self.text("values-cs", "%d věc<", "Věc<"))
        self.expect(self.text("values-ru", "%d вещь<", "Вещь<"), ("E-PLACEHOLDER", '"count" in "ru" (one)'))
        self.expect(self.text("values-cs", "%d věcí<", "Věcí<"), ("E-PLACEHOLDER", '"count" in "cs" (other)'))

    def test_plural_forms(self) -> None:
        self.tree = pending_on_apple(without(TREE, "apps/apple/"))
        self.expect(self.text("values-cs", '        <item quantity="many">%d věci</item>\n', ""), ("E-PLURAL", "it lacks many"))
        self.expect(self.text("values", '        <item quantity="one">', '        <item quantity="few">%d items</item>\n        <item quantity="one">'),
                    ("E-PLURAL", "it has the unused few"))
        plural = re.search(r"    <plurals.*</plurals>", self.tree.files[f"{RES}/values-ru/strings.xml"], re.S).group()
        self.expect(self.text("values-ru", plural, '    <string name="count">%d вещей</string>'), ("E-PLURAL", "a plain text in another"))

    def test_a_text_that_differs(self) -> None:
        problem, = self.expect(self.text("values", ">Items<", ">Things<"), ("E-TEXT", '"items" is not the same'))
        self.assertIn("Android: 'Things'", problem.found)
        self.assertIn("android_sha = ", problem.todo)
        self.expect(self.text("values-ru", "%d вещей<", "%d штук<"), ("E-TEXT", "ru, many"))

    def test_the_admin_app_has_its_own_words(self) -> None:
        self.expect(self.text("values", ">Tenants<", ">Customers<", ADMIN_RES), ("E-TEXT", '"items" is not the same'))
        document = json.loads(self.tree.files[ADMIN_CATALOG])
        del document["strings"]["items"]
        self.expect({ADMIN_CATALOG: json.dumps(document)}, ("E-TEXT", "Android: 'Tenants'"))

    def test_an_accepted_difference_is_for_one_android_text(self) -> None:
        problem, = self.expect(self.text("values-cs", ">Potáhněte zpět<", ">Zpět<"), ("E-TEXT-STALE", "back"))
        self.assertIn("strings --accept back", problem.todo)

    def test_a_text_on_apple_only(self) -> None:
        document = json.loads(self.tree.files[CATALOG])
        document["strings"]["new_text"] = document["strings"]["open_settings"]
        self.expect({CATALOG: json.dumps(document)}, ("E-KEY-APPLE-ONLY", "new_text"))

    def test_a_text_on_android_only_counts_once_apple_is_complete(self) -> None:
        document = json.loads(self.tree.files[CATALOG])
        del document["strings"]["owner"]
        changes = {CATALOG: json.dumps(document)}
        self.expect(changes)
        self.expect(changes | APPLE_COMPLETE, ("E-KEY-ANDROID-ONLY", "owner"))

    def test_an_admin_text_in_the_inventory_app(self) -> None:
        shared, admin = (json.loads(self.tree.files[name]) for name in (CATALOG, ADMIN_CATALOG))
        shared["strings"]["suspend"] = admin["strings"].pop("suspend")
        self.expect({CATALOG: json.dumps(shared), ADMIN_CATALOG: json.dumps(admin)}, ("E-ADMIN-LEAK", "suspend"))

    def test_entries_that_explain_nothing(self) -> None:
        entries = "".join(f'\n[[{table}]]\nkey = "{key}"\nreason = "r"\nissue = 1\nexpires = 2030-02-01\n' for table, key in
                          (("android_only", "items"), ("apple_only", "gone"), ("wording", "items")))
        self.expect(self.added(STRINGS, entries), ("E-STRINGS-DEAD", "[[android_only]] items"), ("E-STRINGS-DEAD", "no platform has it"),
                    ("E-STRINGS-DEAD", "the texts are the same"))

    def test_entries_need_what_an_exception_needs(self) -> None:
        self.expect(self.replaced(STRINGS, "issue = 12\nexpires = 2030-06-01", 'expires = "2030-06-01"'),
                    ("E-EXCEPTION", "no date"), ("E-EXCEPTION", "no issue"))
        self.expect(self.added(STRINGS, self.tree.files[STRINGS]), *[("E-ID", "is there twice")] * 3)

    def test_texts_that_cannot_be_read(self) -> None:
        for path, text, part in (
            (f"{RES}/values/arrays.xml", '<resources><string-array name="days" /></resources>', "string-array"),
            (f"{RES}/values-de/strings.xml", '<resources><string name="items">Dinge</string></resources>', '"de"'),
            ("apps/android/app/src/debug/res/values/strings.xml", '<resources><string name="x">X</string></resources>', "android.texts"),
            (f"{SWIFT}/InventarioApp/More.xcstrings", "{}", "not a string catalog"),
            (f"{RES}/values/more.xml", "<resources>", "not valid XML"),
            ("apps/apple/Apps/Shared/Localizable.xcstrings", '{"strings": {}}', "does not read this file"),
            (f"{SWIFT}/InventarioApp/en.lproj/Localizable.strings", '"items" = "Items";', "does not read this file"),
        ):
            with self.subTest(path=path):
                self.expect({path: text}, ("E-TEXT-UNREADABLE", part))

    def test_a_name_that_is_there_twice(self) -> None:
        for again in ('<plurals name="items"><item quantity="one">Item</item><item quantity="other">Items</item></plurals>',
                      '<string name="items">Items</string>'):
            with self.subTest(again=again):
                facts = self.facts({f"{RES}/values/more.xml": f"<resources>{again}</resources>"})
                problem, = facts.texts["android"].problems
                self.assertIn('"items" is there twice in "en"', problem.found)

    def test_a_form_of_an_apple_text_that_cannot_be_read(self) -> None:
        document = json.loads(self.tree.files[CATALOG])
        document["strings"]["items"]["localizations"]["en"] = {"variations": {"device": {"iphone": {"stringUnit": {"state": "translated", "value": "Items"}}}}}
        self.expect({CATALOG: json.dumps(document)}, ("E-TEXT-UNREADABLE", "items in en"), ("E-TRANSLATION", "items"))

    def test_placeholders_are_the_same_on_both_platforms(self) -> None:
        for android, apple in (("%s", "%@"), ("%1$s and %2$s", "%1$@ and %2$@"), ("%s, %s", "%2$@, %1$@"), ("%d", "%lld"), ("%1$d", "%d"),
                               ("%.1f", "%.1lf"), ("100 %%", "100 %%")):
            with self.subTest(android=android):
                self.assertEqual(sorted(re.findall(r"⟨.*?⟩|%", normal(android))), sorted(re.findall(r"⟨.*?⟩|%", normal(apple))))
        self.assertNotEqual(normal("%d"), normal("%s"))
        self.assertNotEqual(normal("%.1f"), normal("%.2f"))

    def test_android_escapes(self) -> None:
        for written, shown in {
            r"It\'s \"here\"": 'It\'s "here"', r"a\nb": "a\nb", "a\n      b": "a b", '"  a  b "': "a  b", r"\@name \? \\": "@name ? \\", r"\u2026": "…",
        }.items():
            with self.subTest(written=written):
                self.assertEqual(unescape(written), shown)


class Catalog(Case):
    def test_ids(self) -> None:
        self.expect(self.replaced(ITEMS, 'id = "items.edit"', 'id = "items.list"'), ("E-ID", "is taken by"))
        self.expect(self.replaced(ITEMS, 'id = "items.edit"', 'id = "items.Edit it"'), ("E-ID", "is not an id"))
        self.expect(self.replaced(ITEMS, 'id = "items.edit"', 'id = "form.edit"'), ("E-ID", "capabilities/form.toml"))

    def test_evidence(self) -> None:
        self.expect(self.replaced(SCREENS, "fun ItemsScreen(", "fun ItemsList("), ("E-EVIDENCE", "declares no ItemsScreen"))
        self.expect(self.replaced(ITEMS, "Screens.kt#ItemsScreen", "Screen.kt#ItemsScreen"), ("E-EVIDENCE", "Did you mean Screens.kt?"))
        self.expect(self.replaced(ITEMS, "ItemsScreen.swift#save", "ItemsScreen.swift"), ("E-EVIDENCE", "does not name a symbol"))
        self.expect(self.replaced(ITEMS_SWIFT, "func save(", "func store("), ("E-EVIDENCE", "declares no save"))
        self.expect(self.replaced(ITEMS, 'android.evidence = ["Screens.kt#ItemsScreen"]\n', ""), ("E-EVIDENCE", "without evidence"))

    def test_a_symbol_in_a_comment_or_a_body_is_no_evidence(self) -> None:
        self.expect(self.replaced(SCREENS, "fun ItemsScreen(", "// fun ItemsScreen(\nfun ItemsList("), ("E-EVIDENCE", "ItemsScreen"))
        self.expect(self.replaced(SCREENS, "fun ItemsScreen(", "fun more() { val ItemsScreen = 1 }\nfun ItemsList("), ("E-EVIDENCE", "ItemsScreen"))

    def test_tests(self) -> None:
        self.expect(self.replaced(ITEMS, "ItemsTest.kt#shows the items", "ItemsTest.kt#shows them"), ("E-TEST", "shows them"))

    def test_admin_evidence(self) -> None:
        self.expect(self.replaced(ADMIN, 'android.evidence = ["Office.kt#TenantsScreen"]', 'android.evidence = ["Screens.kt#ItemsScreen"]'),
                    ("E-ADMIN-LEAK", "android.shared"))
        self.expect(self.replaced(ITEMS, "Screens.kt#ItemsScreen", "Office.kt#TenantsScreen"), ("E-ADMIN-LEAK", "is admin code"))

    def test_pending(self) -> None:
        done = 'apple.status = "done"\napple.evidence = ["ItemsScreen.swift#save"]'
        self.expect(self.replaced(ITEMS, done, 'apple.status = "pending"'), ("E-PENDING", "without an issue"))
        self.expect(self.replaced(ITEMS, done, 'apple.status = "pending"\napple.issue = 9'))
        self.expect(self.replaced(ITEMS, done, 'apple.status = "pending"\napple.issue = 9') | APPLE_COMPLETE,
                    ("E-OP-ORPHAN", "items.edit (pending on apple)"), ("E-PENDING", "apple is complete"))

    def test_exceptions(self) -> None:
        self.expect(self.replaced(ITEMS, 'apple.kind = "platform"', 'apple.kind = "never"'), ("E-EXCEPTION", "kind"))
        self.expect(self.replaced(ITEMS, 'apple.reason = "iOS gives apps no colors of the wallpaper."\n', ""), ("E-EXCEPTION", "no reason"))
        self.expect(self.replaced(ITEMS, "2030-06-01", "2031-01-02"), ("E-EXCEPTION", "more than 365 days"))
        self.expect(self.replaced(ITEMS, "2030-06-01", "2031-01-01"))
        self.expect(self.replaced(ITEMS, "2030-06-01", "2030-01-01"))
        self.expect(self.replaced(ITEMS, "2030-06-01", "2029-12-31"), ("E-EXPIRED", "2029-12-31"))

    def test_exceptions_that_end_soon(self) -> None:
        self.assertEqual(ending(self.facts()), [])
        (day, name, _), = ending(self.facts(self.replaced(ITEMS, "2030-06-01", "2030-01-31")))
        self.assertEqual((day, name), (date(2030, 1, 31), "items.wallpaper on apple"))

    def test_mistakes_in_the_files(self) -> None:
        self.expect(self.replaced(ITEMS, 'android.tests = ["ItemsTest.kt#shows the items"]', 'android.test = ["ItemsTest.kt#shows the items"]'),
                    ("E-FORMAT", 'no field "test"'))
        self.expect(self.replaced(ITEMS, 'apple.routes = ["items", "item"]', 'apple.routes = "items"'),
                    ("E-FORMAT", "list of texts"), ("E-ROUTE-ORPHAN", '"item"'), ("E-ROUTE-ORPHAN", '"items"'))
        self.expect({"apps/parity/capabilities/new.toml": "[[capability]\n"}, ("E-FORMAT", "not valid TOML"))
        with self.assertRaises(ToolError):
            self.facts(self.replaced(CONFIG, '"building"', '"started"'))
        with self.assertRaises(ToolError):
            self.facts(self.replaced(CONFIG, "android_texts", "android_text"))

    def test_floors(self) -> None:
        self.expect(self.replaced(CONFIG, "android_texts = 5", "android_texts = 50"), ("E-FLOOR", "8 texts"))

    def test_a_complete_platform_needs_every_floor(self) -> None:
        for changes in (self.replaced(CONFIG, "android_texts = 5\n", ""), self.replaced(CONFIG, "android_texts = 5", "android_texts = 0"),
                        self.replaced(CONFIG, '"building"', '"complete"')):
            with self.assertRaisesRegex(ToolError, "needs (android_texts|apple_call_sites)"):
                self.facts(changes)

    def test_a_removed_capability_has_a_reason_and_no_entry(self) -> None:
        with self.assertRaisesRegex(ToolError, "no reason for items.gone"):
            self.facts(self.added(CONFIG, '[removed]\n"items.gone" = " "'))
        self.expect(self.added(CONFIG, '[removed]\n"items.gone" = "No app needs it."'))
        self.expect(self.added(CONFIG, '[removed]\n"items.edit" = "No app needs it."'), ("E-ID", "items.edit is under [removed]"))


class Vectors(Case):
    def manifest(self, name: str, platform: str, state: object) -> dict[str, str]:
        states = json.loads(self.tree.files[MANIFEST])
        states.setdefault(name, {"android": "done", "apple": "done"})[platform] = state
        return {MANIFEST: layout(states)}

    def test_a_file_that_the_manifest_does_not_have(self) -> None:
        self.expect({f"{VECTORS}/dates.json": self.tree.files[AMOUNTS]}, ("E-VECTOR", "dates.json is not in"))

    def test_an_entry_without_a_file(self) -> None:
        self.tree = without(TREE, AMOUNTS)
        self.expect({}, ("E-VECTOR", "items.edit lists the vectors amounts.json"),
                    ("E-VECTOR", "amounts.json is in the manifest, and there is no such file"))

    def test_done_without_a_runner(self) -> None:
        for path, platform in ((KOTLIN_TESTS, "android"), (SWIFT_VECTORS, "apple")):
            self.expect(self.replaced(path, '"amounts.json"', '"amount.json"'), ("E-VECTOR", f"amounts.json is done on {platform}, and no test"))

    def test_a_runner_in_a_comment_is_none(self) -> None:
        self.expect(self.replaced(KOTLIN_TESTS, "    @Test fun amounts()", "    // @Test fun amounts()"),
                    ("E-VECTOR", "amounts.json is done on android"))

    def test_a_runner_of_a_file_that_waits(self) -> None:
        self.expect(self.manifest("amounts.json", "apple", {"pending": 9}),
                    ("E-VECTOR", f"amounts.json is pending on apple, and {SWIFT_VECTORS} names it"))

    def test_a_file_that_waits(self) -> None:
        self.tree = waiting_vectors(TREE)
        self.expect({})
        self.expect(self.manifest("amounts.json", "apple", {"pending": 0}), ("E-PENDING", "amounts.json is pending on apple without an issue"))
        self.tree = TREE.edited(self.replaced(KOTLIN_TESTS, '"amounts.json"', '""'))
        self.expect(self.manifest("amounts.json", "android", {"pending": 9}), ("E-PENDING", "android is complete"))

    def test_a_capability_that_lists_no_file(self) -> None:
        self.expect(self.replaced(ITEMS, 'vectors = ["amounts.json"]', 'vectors = ["amount.json"]'), ("E-VECTOR", "Did you mean amounts.json?"))

    def test_the_manifest_has_one_layout(self) -> None:
        text = self.tree.files[MANIFEST]
        states = json.loads(text)
        for other, part in ((json.dumps(states), "Line 1 has to be: {"), (json.dumps(states, indent=2), "one line break"),
                            (f"{text}\n", "one line break"), (json.dumps(dict(reversed(states.items())), indent=2) + "\n", 'Line 2 has to be:   "amounts.json": {'),
                            (text.replace('    "apple": "done"\n', '    "apple": "done",\n    "apple": "done"\n', 1),
                             'Line 4 has to be:     "apple": "done"')):
            with self.subTest(part):
                self.expect({MANIFEST: other}, ("E-FORMAT", part))

    def test_branches_that_finish_different_files_merge(self) -> None:
        names = ("a.json", "b.json", "c.json")
        base = {name: {"android": "done", "apple": {"pending": 9}} for name in names}
        with tempfile.TemporaryDirectory() as directory:
            for file, done in (("base", ()), ("ours", names[:1]), ("theirs", names[1:2]), ("expected", names[:2])):
                states = base | {name: {"android": "done", "apple": "done"} for name in done}
                Path(directory, file).write_text(layout(states), "utf-8")
            merged = subprocess.run(["git", "merge-file", "-p", "ours", "base", "theirs"], cwd=directory, capture_output=True, text=True, check=False)
            self.assertEqual((merged.returncode, merged.stdout), (0, Path(directory, "expected").read_text("utf-8")))

    def test_mistakes_in_the_manifest(self) -> None:
        self.expect({MANIFEST: "{"}, ("E-FORMAT", "not a manifest"))
        self.expect({MANIFEST: "[]"}, ("E-FORMAT", "not an object"))
        self.expect(self.manifest("amounts.json", "apple", "ready"), ("E-FORMAT", 'amounts.json on apple is "ready"'))
        self.expect(self.replaced(MANIFEST, '  "amounts.json": {\n    "android": "done",\n', '  "amounts.json": {\n'),
                    ("E-FORMAT", "does not say what each platform does"))

    def test_mistakes_in_a_file(self) -> None:
        comma = '"name": "a comma",'
        for old, new, part in ((comma, "", "Case 1 has no name"), (comma, '"name": "the amount of the emulator",', "two cases"),
                               (comma, f'{comma} "expects": 1,', 'no field "expects"'), ('{"text": "1,5"}', '"1,5"', '"input" has to be an object'),
                               ('"input": {"text": "1,5"},\n      "expect": "1.5"', '"input": {}', 'no "expect"'),
                               (comma, f'{comma} "rule": "",', '"rule" has to be a text'),
                               ('["android"]', '["android", "apple"]', "names the one platform"), ('"platforms": ["android"],', "", 'no "platforms"'),
                               (comma, f'{comma} "swagger": "models.ItemStatus",', "needs a list of texts"),
                               (',\n      "reason": "A simulator has no such address."', "", "has no reason"),
                               ('"cases": [', '"cases": [,', "not valid JSON"),
                               ('{"text": "1,5"}', '{"text": "1,5", "text": "1.5"}', 'has the name "text" twice'),
                               (comma, f'{comma} "name": "another",', 'has the name "name" twice'),
                               (comma, f'{comma} "unused": ["1"],', '"unused" has to be a list of texts, next to "swagger"'),
                               ('"description": "An amount as people type it, and as it is sent.",', "", "has a description")):
            with self.subTest(part):
                self.expect(self.replaced(AMOUNTS, old, new), ("E-FORMAT", part))

    def test_a_list_that_the_server_has_changed(self) -> None:
        self.expect(self.replaced(SWAGGER, '["sold", "in_use"]', '["sold", "in_use", "lost"]'), ("E-ENUM", f"{SWAGGER} also has lost"))
        self.expect(self.replaced(SWAGGER, '["sold", "in_use"]', '["in_use"]'), ("E-ENUM", "the vectors also have sold"))
        self.expect(self.replaced(ENUMS, '["in_use", "sold"]', '["in_use", "sold", "sold"]'), ("E-ENUM", "a value twice"))
        self.expect(self.replaced(ENUMS, "models.ItemStatus", "models.ItemState"), ("E-ENUM", "Did you mean models.ItemStatus?"))
        self.expect(self.replaced(ENUMS, "models.ItemStatus", "models.Item"), ("E-ENUM", "has no list of values at models.Item."))

    def test_a_list_inside_a_definition_or_of_a_parameter(self) -> None:
        self.expect(self.replaced(SWAGGER, '["tool", "toy"]', '["tool", "toy", "book"]'),
                    ("E-ENUM", '"kinds" is not models.Item#kinds: go/docs/swagger.json also has book.'))
        self.expect(self.replaced(SWAGGER, '["all", "open", "returned"]', '["all", "open", "returned", "overdue"]'),
                    ("E-ENUM", "also has overdue"))
        for old, new in (("#kinds", "#kind"), ("?state", "?status"), ("GET /g/{groupSlug}/loans", "POST /g/{groupSlug}/loans"), ("/loans?", "/lent?")):
            with self.subTest(new):
                self.expect(self.replaced(ENUMS, old, new), ("E-ENUM", "has no list of values at"))

    def test_values_that_no_app_offers(self) -> None:
        self.expect(self.replaced(ENUMS, ',\n      "unused": ["all"]', ""), ("E-ENUM", "also has all"))
        self.expect(self.replaced(ENUMS, '["all"]', '["all", "lost"]'), ("E-ENUM", 'lost is under "unused"'))
        self.expect(self.replaced(ENUMS, '["all"]', '["all", "open"]'), ("E-ENUM", 'open is under "unused"'))
        self.expect(self.replaced(ENUMS, '["all"]', '"all"'), ("E-ENUM", "also has all"), ("E-FORMAT", '"unused" has to be a list of texts'))


class Scenarios(Case):
    def test_done_without_a_marker(self) -> None:
        self.expect(self.replaced(KOTLIN_TESTS, "// parity:S01", "// the items"),
                    ("E-SCENARIO", "S01 is done on android, and no ItemsTest.kt in the tests of android has the comment // parity:S01."))
        self.expect(self.replaced(KOTLIN_TESTS, "// parity:A01", "// the tenants"), ("E-SCENARIO", "A01 is unit on android, and no sample/ItemsTest.kt"))
        self.expect(self.replaced(SWIFT_TESTS, "// parity:S01", "// the items"), ("E-SCENARIO", "S01 is done on apple"))

    def test_done_without_a_test(self) -> None:
        self.expect(self.replaced(SCENARIOS, 'android.tests = ["ItemsTest.kt"]\n', ""),
                    ("E-SCENARIO", "S01 is done on android and does not name this file"), ("E-SCENARIO", "S01 is done on android without a test"))

    def test_a_marker_in_another_file(self) -> None:
        self.expect(self.added(SWIFT_VECTORS, "// parity:S01"), ("E-SCENARIO", "S01 is done on apple and does not name this file"))

    def test_a_marker_of_no_scenario(self) -> None:
        self.expect(self.added(SWIFT_TESTS, "// parity:S99"), ("E-SCENARIO", f"{SCENARIOS} has no scenario S99"))

    def test_a_scenario_that_waits(self) -> None:
        done = 'apple.status = "done"\napple.tests = ["ItemsTests.swift"]\n\n'
        waits = self.replaced(SCENARIOS, done, 'apple.status = "pending"\napple.issue = 9\n\n')
        self.expect(waits, ("E-SCENARIO", "S01 is pending on apple and does not name this file"))
        self.tree = TREE.edited(self.replaced(SWIFT_TESTS, "// parity:S01", "//"))
        self.expect(waits)
        self.expect(waits | APPLE_COMPLETE, ("E-PENDING", "S01 is pending on apple, and apple is complete"))
        self.expect(self.replaced(SCENARIOS, done, 'apple.status = "pending"\n\n'), ("E-PENDING", "S01 is pending on apple without an issue"))

    def test_a_scenario_that_nobody_checks_on_the_server(self) -> None:
        self.expect(self.replaced(ORACLE, "check_A01 = ", "check_A02 = "), ("E-SCENARIO", f"{ORACLE} does not check A01."))
        self.tree = without(TREE, ORACLE)
        self.expect({}, ("E-SCENARIO", "does not check S01"), ("E-SCENARIO", "does not check A01"))

    def test_the_ids(self) -> None:
        self.expect(self.added(SCENARIOS, self.tree.files[SCENARIOS].split("\n\n")[0]), ("E-SCENARIO", "The id S01 is taken by line 1"))
        self.expect(self.added(SCENARIOS, self.tree.files[SCENARIOS].split("\n\n")[0].replace("S01", "S1")),
                    *[("E-SCENARIO", part) for part in ('"S1" is not the id', "does not check S1", "S1 is done on android", "S1 is done on apple")])

    def test_a_capability_that_lists_no_scenario(self) -> None:
        self.expect(self.replaced(ITEMS, 'vectors = ["amounts.json"]', 'vectors = ["amounts.json"]\nscenarios = ["S01", "S11"]'),
                    ("E-SCENARIO", "lists the scenario S11"))

    def test_mistakes_in_the_fields(self) -> None:
        for old, new, part in (
            ('app = "admin"', 'app = "web"', '"app" names the app'),
            ('steps = ["Open the list."]', "steps = []", "it has no steps"),
            ('leaves = "A sign-in of the operator."\n', "", '"leaves" has to be a text'),
            ('android.status = "unit"', 'android.status = "later"', 'the status is "later"'),
            ('android.status = "unit"', 'android.status = "unit"\nandroid.issue = 9', 'there is no field "issue"'),
        ):
            with self.subTest(new=new):
                self.assertIn(part, "\n".join(str(p) for p in check(self.facts(self.replaced(SCENARIOS, old, new))) if p.code == "E-FORMAT"))


class Options(Case):
    def test_release(self) -> None:
        self.assertEqual(release(self.facts(), "apple"), [])
        self.tree = pending_on_apple(TREE)
        problem, = release(self.facts(), "apple")
        self.assertIn("apple has 8 pending entries", problem.found)
        self.assertIn("items.edit (#9)", problem.found)
        self.assertIn(f"amounts.json (#9)  {MANIFEST}:2", problem.found)
        self.assertIn(f"A01 (#9)  {SCENARIOS}:12", problem.found)

    def test_online(self) -> None:
        self.tree = pending_on_apple(TREE)
        self.assertEqual(closed_issues(self.facts(), lambda numbers: dict.fromkeys(numbers, "open")), [])
        problems = closed_issues(self.facts(), lambda numbers: dict.fromkeys(numbers, "closed"))
        self.assertEqual({p.code for p in problems}, {"E-ISSUE-CLOSED"})
        self.assertEqual(len(problems), 8)
        self.assertEqual([p.line for p in problems if p.path == MANIFEST], [2, 8])

    def test_the_question_to_github(self) -> None:
        answer = json.dumps({"data": {"repository": {"i1": {"state": "OPEN"}, "i2": {"state": "CLOSED"}, "i3": {}, "i4": None}}})
        with patch.object(github, "_gh", return_value=answer) as gh, patch.dict("os.environ", GITHUB_REPOSITORY="owner/name"):
            self.assertEqual(github.issue_states([1, 2, 3, 4]), {
                1: "open", 2: "closed", 3: "not an issue of this repository", 4: "not an issue of this repository"})
        self.assertIn("i2: issueOrPullRequest(number: 2)", gh.call_args.args[-1])

    def test_no_answer_from_github_is_not_a_pass(self) -> None:
        with patch.object(github.subprocess, "run", side_effect=FileNotFoundError), patch.dict("os.environ", GITHUB_REPOSITORY="owner/name"), \
                self.assertRaises(ToolError):
            github.issue_states([1])


class CommandLine(unittest.TestCase):
    def run_in(self, root: Path, *arguments: str) -> tuple[int, str]:
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(printed):
            code = parity.main(["--root", str(root), "--today", TODAY.isoformat(), *arguments])
        return code, printed.getvalue()

    def test_check(self) -> None:
        code, printed = self.run_in(REPOSITORY, "check")
        self.assertEqual(code, 0, printed)
        self.assertIn("parity: ok", printed)

    def test_check_with_a_problem(self) -> None:
        with patch.object(parity, "check", return_value=[Problem("E-ID", "file", 3, "found", "to do")]):
            code, printed = self.run_in(REPOSITORY, "check")
        self.assertEqual(code, 1)
        self.assertIn("E-ID  file:3\n    found\n    to do\n", printed)

    def test_a_tree_without_the_files_is_not_a_pass(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            code, printed = self.run_in(Path(directory), "check")
        self.assertEqual(code, 2)
        self.assertIn("could not run", printed)

    def test_report(self) -> None:
        code, printed = self.run_in(REPOSITORY, "report", "--markdown")
        self.assertEqual(code, 0)
        self.assertIn("| items | 3 | 3 | 0 | 0 | 2 | 0 | 1 |", printed)
        self.assertIn("| **Total** | **4** |", printed)
        self.assertIn("| amounts.json | 2 | done | done |", printed)
        self.assertIn("| A01 Look at the tenants | unit | done |", printed)

    def test_operations(self) -> None:
        for platform in ("android", "apple"):
            code, printed = self.run_in(REPOSITORY, "operations", "--platform", platform)
            self.assertEqual(code, 0)
            self.assertEqual(printed.splitlines(), [
                "DELETE /g/{groupSlug}/items/{itemID}", "GET /admin/tenants", "GET /g/{groupSlug}/items", "GET /g/{groupSlug}/items/{itemID}",
                "PATCH /g/{groupSlug}/items/{itemID}", "POST /g/{groupSlug}/items"])

    def test_accepting_a_text(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory, "repo")
            shutil.copytree(REPOSITORY, root)
            czech = root / RES / "values-cs/strings.xml"
            czech.write_text(czech.read_text("utf-8").replace("Potáhněte zpět", "Zpět"), "utf-8")
            self.assertEqual(self.run_in(root, "check")[0], 1)
            self.assertEqual(self.run_in(root, "strings", "--accept", "back")[0], 0)
            self.assertEqual(self.run_in(root, "check")[0], 0)
            code, printed = self.run_in(root, "strings", "--accept", "items")
            self.assertEqual(code, 1)
            self.assertIn('[[wording]]\n  key = "items"', printed)
            self.assertEqual(self.run_in(root, "strings", "--accept", "nothing")[0], 2)

    def test_a_capability_that_is_gone(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory, "repo")
            shutil.copytree(REPOSITORY, root)

            def git(*command: str) -> None:
                subprocess.run(["git", "-C", str(root), "-c", "user.name=T", "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false", *command],
                               check=True, capture_output=True)
            git("init", "-q")
            git("commit", "-q", "--allow-empty", "-m", "no catalog")
            self.assertEqual(self.run_in(root, "check", "--base", "HEAD")[0], 0)
            git("add", "-A")
            git("commit", "-q", "-m", "catalog")
            self.assertEqual(self.run_in(root, "check", "--base", "HEAD")[0], 0)
            for file, name, new in ((ITEMS, "items.edit", "items.change"), (ADMIN, "admin.tenants", "admin.customers")):
                path = root / file
                path.write_text(path.read_text("utf-8").replace(f'id = "{name}"', f'id = "{new}"'), "utf-8")
            self.assertEqual(self.run_in(root, "check")[0], 0)
            code, printed = self.run_in(root, "check", "--base", "HEAD")
            self.assertEqual((code, printed.count("E-ID-GONE")), (1, 2), printed)
            self.assertIn(f"E-ID-GONE  {ITEMS}\n    The capability items.edit was here", printed)
            with (root / CONFIG).open("a", encoding="utf-8") as config:
                config.write('\n[removed]\n"items.edit" = "Is items.change now."\n"admin.tenants" = "Is admin.customers now."\n')
            self.assertEqual(self.run_in(root, "check", "--base", "HEAD")[0], 0)
            code, printed = self.run_in(root, "check", "--base", "no-such-commit")
            self.assertEqual(code, 2, printed)

    def test_an_exception_that_ends_soon(self) -> None:
        with patch.object(parity, "ending", return_value=[(date(2030, 1, 9), "items.wallpaper on apple", f"{ITEMS}:7")]):
            with patch.dict("os.environ", GITHUB_ACTIONS="true"):
                code, printed = self.run_in(REPOSITORY, "check")
            self.assertEqual(code, 0)
            self.assertIn(f"::warning file={ITEMS},line=7,title=Parity exception::items.wallpaper on apple ends on 2030-01-09.", printed)
            with patch.dict("os.environ", GITHUB_ACTIONS=""):
                self.assertNotIn("::warning", self.run_in(REPOSITORY, "check")[1])

    def test_today_is_the_same_day_everywhere(self) -> None:
        with patch.object(parity, "datetime") as clock:
            parity.today()
        clock.now.assert_called_once_with(UTC)

    def test_a_file_that_is_not_utf_8(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory, "repo")
            shutil.copytree(REPOSITORY, root)
            (root / RES / "values/more.xml").write_bytes("<resources/>".encode("utf-16"))
            self.assertEqual(self.run_in(root, "check")[0], 2)

    def test_the_readme_explains_every_code(self) -> None:
        sources = [path.read_text("utf-8") for path in Path(__file__).parent.joinpath("checker").glob("*.py")]
        codes = {code for source in sources for code in re.findall(r'"(E-[A-Z-]+)"', source)}
        self.assertGreater(len(codes), 25)
        explained = set(re.findall(r"`(E-[A-Z-]+)`", (parity.ROOT / "apps/parity/README.md").read_text("utf-8")))
        self.assertEqual(codes, explained)

    def test_selftest(self) -> None:
        code, printed = self.run_in(REPOSITORY, "selftest")
        self.assertEqual(code, 0, printed)
        self.assertIn("23 changes made, 0 skipped", printed)


if __name__ == "__main__":
    unittest.main()
