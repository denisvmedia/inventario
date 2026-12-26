# Mobile parity

The Android and the Apple apps have to do the same things. This directory has
the list of what they do and the tool that compares the list with the source
code of both. CI runs it on every pull request (`mobile-parity.yml`), so a
feature that appears, changes, or goes away on one platform only is a red
check until somebody writes down what happens on the other one.

```bash
python3 apps/parity/tools/parity.py check
```

It needs Python 3.11 or newer and nothing else.

- `capabilities/` has one file for each area of the apps. An entry is one thing
  a user can do, with its server operations and its state on each platform.
- `vectors/` has test cases for the rules that both apps implement.
- `scenarios.toml` has the ways through the apps that the UI tests of both take
  with a real server.
- `strings.toml` has the texts that are meant to differ.
- `parity.toml` says where the sources are.
- `tools/` has the checker, the oracle that looks at the server after the UI
  tests, and the router that decides when a server change starts the CI of an app.

## Record a feature

Build the feature, then run `check`. It prints the entry to add:

```text
E-OP-ORPHAN  apps/android/app/src/main/java/uk/vojt/denis/inventario/Organize.kt:472
  android calls POST /g/{groupSlug}/saved-views/reorder, and no capability that is done on android accounts for it. No capability lists it.
  Add it to the operations of the capability it belongs to in apps/parity/capabilities/. The closest ones are:
  ...
```

If it belongs to a capability that exists, add one line to its `operations`.
Otherwise paste the printed entry into the file of its area and fill in the id,
the title, and the issue for the other platform:

```toml
[[capability]]
id = "organize.saved-view-order"
title = "Drag saved views into another order"
apps = ["inventory"]
operations = ["POST /g/{groupSlug}/saved-views/reorder"]
android.status = "done"
android.evidence = ["Organize.kt#SavedViewsScreen"]
apple.status = "pending"
apple.issue = 3600
```

A new operation on a capability that is already done on both platforms fails on
the platform that does not call it. Give the new part a capability of its own
until that platform has it too.

| Field | Meaning |
| --- | --- |
| `id` | `area.name`. The area is the name of the file. |
| `apps` | `inventory`, `admin`, or both |
| `operations` | `METHOD /path`, as in `go/docs/swagger.json`. Leave it out when the server is not involved. |
| `vectors` | Optional: the files in `vectors/` with the rules of this capability |
| `scenarios` | Optional: the ids of the scenarios that use this capability |
| `<platform>.status` | `done`, `pending`, or `exception` |
| `<platform>.evidence` | For `done`: the code that does it, as `File.kt#Symbol` |
| `<platform>.routes` | The screens it opens, by the name the navigation has for them |
| `<platform>.tests` | Optional tests, as `FileTest.kt#name` |
| `<platform>.shared` | Code of the inventory app that a capability of the admin app relies on. It is checked like evidence. |
| `<platform>.issue` | For `pending` and `exception`: the GitHub issue |

A `pending` entry is allowed while `phase` in `parity.toml` is `building`. On a
platform that is `complete`, a missing feature needs an exception.

## Remove or rename a feature

CI compares the ids of the catalog with the commit before the change. When an
entry is gone, because no app has the feature any more or because it has another
id now, write one line under `[removed]` in `parity.toml`:

```toml
[removed]
"organize.saved-view-order" = "The views are sorted by name now."
```

`check --base origin/master` makes the same comparison on your machine. When
only one platform loses a feature, the entry stays and records an exception.

## Record an exception

Use `platform` when a platform cannot have the feature, and `deferred` when it
comes later. An exception needs a reason, an issue, and a date at most 365 days
ahead. After that date the check fails until somebody looks at it again. `check`
warns 30 days before.

```toml
apple.status = "exception"
apple.kind = "platform"
apple.reason = "iOS has no home screen shortcut that an app can pin by itself."
apple.issue = 3451
apple.expires = 2027-12-01
```

Differences in texts go into `strings.toml`, each with `key`, `reason`, `issue`,
and `expires`:

- `[[android_only]]` and `[[apple_only]]` for a text that one platform has.
- `[[wording]]` for a text that says something else on Apple. It also has
  `android_sha`, the checksum of the Android text. When the Android text
  changes, the check fails. Read the new text, change the Apple one if it has to
  follow, and accept it with
  `python3 apps/parity/tools/parity.py strings --accept <key>`.

## Shared vectors

Both apps have rules of their own: which addresses they accept, which parameters
a filter becomes, when a form field is wrong. `vectors/` has the cases for them.
The unit tests of each app read the same files, so a rule that changes on one
platform only turns a test red.

A file covers one topic:

```json
{
  "description": "The state of a warranty that ends on a day, and whether something due on a day is overdue.",
  "cases": [
    {
      "name": "it ends in 60 days",
      "rule": "state",
      "input": {
        "expires": "2027-02-22",
        "today": "2026-12-24",
        "status": "in_use",
        "draft": false
      },
      "expect": "expiring"
    }
  ]
}
```

| Field | Meaning |
| --- | --- |
| `description` | What the file covers, and whatever a runner has to know about `input` and `expect` |
| `name` | What the case shows. It is unique in the file, and a failure prints it. |
| `rule` | Which rule of the file the case is about, when there is more than one |
| `input` | The values the rule gets, each with a name. A runner has to use all of them, also those inside an object. |
| `expect` | What the rule gives, or `null` for nothing. Numbers are compared by value, and the order of a list counts. |
| `platforms`, `reason` | For a case that one platform cannot have: `["android"]` or `["apple"]`, and why |
| `swagger` | For a list of values: the place in `swagger.json` that has the same ones. `check` compares them. |
| `unused` | Next to `swagger`: the values of the server that the apps do not offer |

A place is a definition (`models.CommodityStatus`), a property of one
(`apiserver.FeedbackRequest#type`), or a parameter
(`GET /g/{groupSlug}/loans?state`). An empty value in the list of the apps stands
for "all" and is not compared.

`vectors/manifest.json` says for each file whether a platform runs it:

```json
  "warranty.json": {
    "android": "done",
    "apple": {
      "pending": 3485
    }
  },
```

The files are in alphabetical order, and each value has a line of its own. That
way two branches that finish different files merge without a conflict. `check`
fails on any other layout.

In each app one test reads the manifest. It fails when a file is `done` and has
no runner, when it has a runner and is still pending, when the directory and the
manifest do not list the same files, and when no runner answered a case. A runner
with `@Ignore` counts as missing. On Apple the same test also compares the
answers, so there is no test of a single file that could be disabled.

### Add a case

Write what the rule has to give, not what the code gives today. Add the case to
its file and run the tests of both apps:

```bash
(cd apps/android && ./gradlew testInventoryDebugUnitTest --tests '*ParityVectorsTest')
apps/apple/tools/test.sh --core
```

An app that fails has to change its code, in the same pull request. If only one
platform can have the case, add `platforms` and `reason`.

The server writes what `oauth-return.json` describes, so a test of the server
reads that file too: `(cd go && go test -count=1 ./services/oauth)`. Without
`-count=1`, Go can answer from its cache, which does not notice a change of the file.

A runner can name a list of the app that needs a case for each value: `every` in
`check` on Android and in the runner on Apple. `failures.json` uses it, so a new
failure in one app needs a case with its text.

### Add a file

1. Add the file, and its entry in `manifest.json`. A platform without a runner
   gets the issue that adds it.
2. On Android, add a test to `ParityVectorsTest.kt`:

   ```kotlin
   @Test fun invitations() = cases("invitations.json").check { Endpoint.parse(text("server")).invitation(text("value")) }
   ```

3. For Apple, add a file to `InventarioKit/Tests/InventarioCoreTests/`, such as
   `InvitationVectors.swift`. The tests find the class by themselves:

   ```swift
   final class InvitationVectors: VectorRunner {
       override class var file: String { "invitations.json" }

       override class func answer(_ vector: VectorCase) throws -> VectorValue {
           let server = try Endpoint(vector.text("server"))
           return VectorValue(server.invitation(try vector.text("value")))
       }
   }
   ```

4. Change the entry of the platform to `"done"`.

A runner takes an object with names of the vectors, such as a form, with `part`,
and a list of them with `parts`. A misspelled name in there then fails the test.
`raw` and `value` hand a value over as it is, for an answer of the server or for
values by the id of a field. Nobody checks the names inside.

`check` finds a runner by the name of the file, written as a text in the tests of
the platform. Do not write that name in another test.

## Scenarios

`scenarios.toml` lists what the UI tests of both apps do with a real server, step
by step. Each scenario has an id, `S01` and on for the inventory app and `A01` and
on for the admin app:

```toml
[[scenario]]
id = "S08"
title = "Activity shows the lent item under \"Lent out\""
app = "inventory"
steps = [
  "Open Activity, and there the items that are lent out.",
  "The seeded Camera Lens is in the list.",
]
leaves = "Nothing new. The loan of the Camera Lens is open."
android.status = "done"
android.tests = ["InventorySmokeTest.kt"]
apple.status = "pending"
apple.issue = 3492
```

| Field | Meaning |
| --- | --- |
| `steps` | What the person does and sees |
| `leaves` | What is on the server afterwards. The oracle checks it. |
| `<platform>.status` | `done` when a UI test goes through it, `unit` when unit tests cover it instead, or `pending` |
| `<platform>.tests` | For `done` and `unit`: the files with the test |
| `<platform>.issue` | For `pending`: the GitHub issue that adds the test |

The test has the comment `// parity:<id>` above the step or the method that does
it. `check` fails when a named file lacks the comment, and when the comment is in
a file that the scenario does not name.

### The oracle

A UI test sees only the app. `tools/oracle.py` looks at the server after the
tests, through the API and the metrics, and fails when the state is not the one
that the scenarios leave:

```bash
python3 apps/parity/tools/oracle.py check S01 S02 --server http://127.0.0.1:33460
python3 apps/parity/tools/oracle.py check --done android --server http://127.0.0.1:33450
```

The state does not say whether each test ran, so `apps/apple/tools/test.sh` also wants a
test that passed for each scenario in `oracle.py list --done apple`. With
`--app inventory` or `--app admin`, `--done` takes the scenarios of one app.

It also does the steps that happen on the web, between two steps of a test:

```bash
python3 apps/parity/tools/oracle.py act S05 --server http://127.0.0.1:33460
```

Use it only with a new server from `apps/apple/tools/smoke-server.sh` or
`apps/android/tools/start-smoke-server.sh`. Some scenarios leave no data. For
those the oracle checks that the data they show is there, and that is all it can
say: only the test itself knows what was on the screen.

### Add a scenario

1. Add the entry to `scenarios.toml`. A platform without the test gets the issue
   that adds it.
2. Add `check_<id>` to `tools/oracle.py`, and `act_<id>` if a step happens on the
   web. A check raises `Wrong` with what it found. Make sure that it fails on a
   server where nobody did the scenario, or on one that is not seeded.
3. Write the test on each platform with its comment.

## Read a failure

A failure has a code, the place, what was found, and what to do.

| Code | What it means |
| --- | --- |
| `E-OP-ORPHAN` | An app calls an operation that no capability done on this platform lists. |
| `E-OP-MISSING` | A capability is done and lists an operation that the app does not call. |
| `E-OP-UNKNOWN` | The code or the catalog names an operation that `swagger.json` does not have. |
| `E-OP-UNREADABLE` | The checker cannot tell which operation a call means. See the next section. |
| `E-OP-UNUSED` | The Apple code declares an operation and never uses it. |
| `E-ROUTE` | A capability names a screen that the app does not register. |
| `E-ROUTE-ORPHAN` | An app registers a screen that no capability claims. |
| `E-ROUTE-UNREADABLE` | A screen is registered without a literal name. |
| `E-EVIDENCE` | The file or the symbol in `evidence` does not exist, or there is none. |
| `E-TEST` | The same for `tests`. |
| `E-ADMIN-LEAK` | Something of the admin app is in the code or the texts of the inventory app, or the other way round. |
| `E-PENDING` | A pending entry, vector file or scenario has no issue, or its platform is `complete`. |
| `E-EXCEPTION` | An exception lacks its kind, reason, issue, or date, or the date is too far away. |
| `E-EXPIRED` | The date of an exception has passed. |
| `E-ID` | An id is taken, is written wrong, is in the file of another area, or is under `[removed]` too. |
| `E-ID-GONE` | With `--base <commit>`: a capability of that commit is no longer in the catalog. CI compares with the commit before the change. |
| `E-FORMAT` | A catalog or vector file has a mistake in its syntax, a field, or a value, or the manifest has another layout. |
| `E-VECTOR` | A vector file is done without a runner, or pending with one. Or the directory, the manifest, and the capabilities do not name the same files. |
| `E-ENUM` | A list of values in the vectors is not the one at the place it names in `swagger.json`. |
| `E-SCENARIO` | A scenario has no test with its comment, no check in the oracle, or an id that is taken or wrong. Or a comment or a capability names a scenario that does not exist or does not name the file. |
| `E-TRANSLATION` | A text lacks English, Czech, or Russian. |
| `E-PLURAL` | A plural has other forms than its language needs. |
| `E-PLACEHOLDER` | The placeholders of a text differ between languages. |
| `E-KEY-ANDROID-ONLY`, `E-KEY-APPLE-ONLY` | A text exists on one platform. The first is checked when Apple is `complete`; until then the report counts these texts. |
| `E-TEXT` | A text is not the same on both platforms. |
| `E-TEXT-STALE` | The Android text changed after a different Apple text was accepted. |
| `E-TEXT-UNREADABLE` | A file with texts cannot be read, is in a place that the checker does not read, or has a name twice. A `<string>` and a `<plurals>` cannot share a name. |
| `E-STRINGS-DEAD` | An entry of `strings.toml` explains a difference that is gone. |
| `E-FLOOR` | The checker found far fewer calls, texts, or screens than there were. It probably reads the wrong place. |
| `E-RELEASE` | With `--release <platform>`: the platform has pending entries, vector files or scenarios. |
| `E-ISSUE-CLOSED` | With `--online`: the issue of a pending or deferred entry, or of a pending vector file or scenario, is closed. CI asks once a night. |

Exit code 1 means problems. Exit code 2 means that the tool could not run, for
example because `parity.toml` has a mistake.

## How calls are found

**Android.** The checker follows the functions listed under `pass_through` in
`parity.toml` to the places that call them, and compares the segments of the
path with `swagger.json`. When a segment is computed, or the address comes from
the server, a comment above the call says which operations it means:

```kotlin
// parity-ops: POST /g/{groupSlug}/trash/files/restore, POST /g/{groupSlug}/trash/files/purge
api.call("g", group.slug, "trash", "files", action, body = body)
```

A comment that does not fit the call is a failure too. Write
`// parity-ops: none, <reason>` when an address is only shown or compared.

A new helper that takes a path from its caller belongs in `pass_through`. The
checker reports one that is not there. Only the files in `network` may use the
HTTP client directly.

A call counts as a call of the app unless the checker knows that another
function with the same name is meant. If it is wrong about that, give your
function another name.

**Apple.** An operation is a constant in an enum of its area, in
`InventarioCore/API/Operations/`. The path is a literal, and the code uses the
constant by its full name:

```swift
enum Sellers {
    static let list = APIOperation(.get, "/g/{groupSlug}/sellers")
}
// elsewhere
try await client.send(Sellers.list, ...)
```

`URLRequest`, `URLSession` and `NWConnection` belong in the files listed under
`network`. `Data(contentsOf:)` and its relatives, `AsyncImage`, and `WKWebView`
open a file as well as an address. When it is a file, say so on the line above:

```swift
// parity-ops: none, the photo is a file that the user picked
let photo = try Data(contentsOf: url)
```

Screens are the cases of `enum Route` in the inventory app and
`enum AdminRoute` in the admin app. Texts are in string catalogs (`.xcstrings`)
under `Sources`, with the keys that Android has.

## Finish a capability on Apple

Replace `pending` and the issue in the entry:

```toml
apple.status = "done"
apple.evidence = ["SellersScreen.swift#SellersScreen"]
apple.routes = ["sellers"]
```

The check now fails unless the Apple code uses every operation of the entry.

## What the check does not see

- An operation belongs to a capability, not to one of the apps. Code of the
  inventory app that calls an operation of the admin app passes.
- A dialog that is not a screen of the navigation, and a text that is written
  in the code and not in the resources.

## Other commands

```bash
python3 apps/parity/tools/parity.py report                         # the state of both platforms
python3 apps/parity/tools/parity.py operations --platform android  # what an app calls
python3 apps/parity/tools/parity.py check --release apple          # before a release
python3 apps/parity/tools/parity.py check --base origin/master     # also fails when an entry is gone
python3 apps/parity/tools/parity.py check --online                 # also asks GitHub about the issues, uses gh
python3 apps/parity/tools/parity.py selftest
python3 apps/parity/tools/test_parity.py
python3 apps/parity/tools/test_oracle.py
```

`selftest` changes the real tree in memory, one mistake at a time, and fails
when the check does not notice one. CI runs it before the check: if a refactoring
hides the calls from the reader, a green check would mean nothing. The floors in
`parity.toml` guard against the same thing, so a platform that is `complete`
needs all of them.

## The router

`tools/route_ci.py` decides whether a change runs the CI of an app, and whether
the app is tested with the server of that change. It says yes when

- the app, its workflow, the router, the oracle, or a file in `vectors/` changed.
  In `manifest.json` only what it says about this app counts, and in
  `scenarios.toml` only which scenarios are done on it,
- a Go file changed that matches a `go/` entry in the `paths` of the workflow of
  the app, or
- an operation that the app calls changed in `swagger.json`, or a schema it uses.

If it cannot tell, it says yes and prints a warning. When an app starts to use a
new part of the server, add the Go files to the `paths` of its workflow.
`test_route_ci.py` fails when the handler of a call is missing there. It
does not know the services and registries behind a handler, so add those too.
Code that every request uses, such as the start of the server, the rate limits,
and `registry.go`, is left out on purpose.
