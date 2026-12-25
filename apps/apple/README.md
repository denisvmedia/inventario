# Inventario for iPhone and iPad

This project builds two apps from the same code:

- **Inventario** is for the inventories of an account. It has nothing about
  running a server.
- **Inventario Admin** is the back office for the people who run a server.

Both run on iPhone and iPad with iOS or iPadOS 26 or later. They are written in
Swift and SwiftUI and use no third-party code. The apps are being built: a screen
that does not exist yet says so. What they will do and in which order is in
[#3451](https://github.com/denisvmedia/inventario/issues/3451).

## License

Inventario for iPhone and iPad is distributed under the
[PolyForm Strict License 1.0.0](LICENSE) (`PolyForm-Strict-1.0.0`). The license
and the [third-party notices](THIRD_PARTY_NOTICES) are bundled into both apps.
The server and web app use the repository's [MIT License](../../LICENSE).

## Requirements

- Xcode 27.2 with an iOS simulator runtime.
- XcodeGen and SwiftLint in the versions of [`mise.toml`](mise.toml). With
  [mise](https://mise.jdx.dev) run `mise install` in this folder. The scripts stop
  when they find another version.
- Python 3.11 or newer for the UI tests.

## Generate, build and test

The Xcode project is not in git. Generate it after a checkout, and again when
`project.yml` changes or a file is added under `Apps/`, `HostedTests/` or
`UITests/`:

```bash
tools/generate.sh
open Inventario.xcodeproj
```

The schemes `Inventario` and `InventarioAdmin` run one app each.

`tools/test.sh` runs everything CI runs: SwiftLint, the core tests on the Mac,
then the unit and UI tests on one iPhone and one iPad simulator. It generates the
project itself. Options pick a part or a simulator:

```bash
tools/test.sh
tools/test.sh --lint --core
tools/test.sh --ui --iphone 'iPhone 18 Pro' --ipad 'iPad Pro 11-inch (M5)'
tools/test.sh --unit --only ipad
tools/test.sh --unit --ui --app admin
```

Without `--iphone` and `--ipad` every checkout uses the same two simulators. Name
your own when tests run in two worktrees at once, and give one of them another
`--port` for its [server](#scenario-tests).

A UI test that fails runs one more time, because a busy simulator sometimes does not
start an app. A test that passes the second time does not fail the run, but the script
prints its name and the first failure after the word `Unstable`, and CI shows that as a
warning. A test that fails twice fails the run, and so does a crash of the app in either try. The other tests run once. An `async` UI
test gets no second try, because XCTest ends its process when it fails. So the tests on
`AppTestCase` are synchronous, and `finish` waits for asynchronous work.

Build output and result bundles go to `build/`. Set `INVENTARIO_APPLE_BUILD` to
put them in another folder.

The core tests need no simulator:

```bash
cd InventarioKit
swift test --test-product InventarioCoreTests
```

`swift test` needs the option. Without it, it also compiles the interface modules
for macOS, which has no UIKit.

The core tests also run the test vectors that both mobile apps share.
[`apps/parity`](../parity/README.md#shared-vectors) explains how to add a runner.

### Scenario tests

Most UI tests use a small server inside the test. The scenario tests, such as
`UITests/Inventory/InventoryScenarioTests.swift`, use a real one and go through
the scenarios that both mobile apps share. [`apps/parity`](../parity/README.md#scenarios)
has their list.

`tools/test.sh --ui` does all of this for each simulator: it starts a new
Inventario server with the seeded data in memory, runs the tests, and lets
`apps/parity/tools/oracle.py` check what they left on the server. It also fails when a
scenario that is done on Apple has no test that passed, or when there is no picture.
With `--app admin` it wants no picture, and it checks nothing on the server until a
scenario of that app is done.
The server is the first release in [`tools/fixture.txt`](tools/fixture.txt). It is
downloaded once, into `build/servers/`, and compared with the checksums of the
release. `--server` takes another release or a program that you built:

```bash
tools/test.sh --ui --only iphone --server v0.10.0
(cd ../../go && go build -o /tmp/inventario ./cmd/inventario)
tools/test.sh --ui --only iphone --server /tmp/inventario
```

The pictures that the tests take are in `build/results/screenshots/`, and the log of
the server is next to them.

To run one scenario, start the server yourself. It runs until you stop it:

```bash
tools/smoke-server.sh "$(tools/released-server.sh v0.11.0 build/servers)"
```

Then, in another terminal:

```bash
tools/generate.sh
TEST_RUNNER_INVENTARIO_SERVER=http://127.0.0.1:33460 xcodebuild test \
  -project Inventario.xcodeproj -scheme Inventario \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:InventarioUITests/InventoryScenarioTests/testS02ThePasswordSignsIn
python3 ../parity/tools/oracle.py check S02 --server http://127.0.0.1:33460
```

Without `INVENTARIO_SERVER`, as in Xcode, the scenario tests are skipped and say why.

A new scenario test is a method of a subclass of `ScenarioTestCase` whose name ends with
`ScenarioTests`. The name of the method starts with `test<id>`, such as
`testS02ThePasswordSignsIn`: this is how `tools/test.sh` finds out that the scenario ran.
The comment `// parity:<id>` above it is for `parity.py check`. All tests of a run share one server, so a test must
also pass after the others and after its own first try. `keepPicture` takes a picture
under a fixed name.

### CI

`.github/workflows/apple.yml` runs `tools/test.sh` on an iPhone 18 Pro and an iPad
Pro 11-inch (M5) with iOS 27.2, in a job for each app and device. The server is the first release in
`tools/fixture.txt`, or one built from the change when it touches a part of the server
that the apps use. Every night the same tests run against the server of `master` and
the other releases in `tools/fixture.txt`, and a job of its own runs them on iOS 26.
That job downloads the runtime that `tools/ios26-runtime.txt` names, so it is not part
of the pull request checks, except for a pull request that changes the job, the Xcode of
the workflow, that file or `tools/ios26-simulators.sh`. To run all of it, start the
workflow by hand on GitHub.

CI has simulators only. Test on a device what a simulator does not have: the question
of iOS about access to the local network, the camera, and the speed of an old iPad.

### Signing

Simulator builds are signed ad hoc. That needs no identity, team or provisioning
profile, and it gives the app the entitlements without which the Keychain refuses
it with `errSecMissingEntitlement` (-34018). `HostedTests/KeychainTests.swift` fails
when they are missing, for example in a build with `CODE_SIGNING_ALLOWED=NO`.

To run on a device, create `Local.xcconfig` in this folder with your team. The file
is not in git:

```text
DEVELOPMENT_TEAM = YOUR_TEAM_ID
```

## Layout

| Path | Content |
| --- | --- |
| `project.yml` | The two apps, their hosted and UI test bundles and Info.plist keys, for XcodeGen |
| `version.xcconfig` | The version and build number of both apps |
| `Apps/Inventario/`, `Apps/InventarioAdmin/` | The `@main` type, icon, colors and privacy manifest of each app |
| `Apps/Shared/` | The texts of the system's permission prompts |
| `InventarioKit/Sources/InventarioCore/` | Rules, server access and storage. It imports neither UIKit nor SwiftUI |
| `InventarioKit/Sources/InventarioApp/` | The interface of the inventory app |
| `InventarioKit/Sources/InventarioAdminApp/` | The interface of the administration |
| `InventarioKit/Tests/` | Unit tests of the three modules |
| `HostedTests/` | Unit tests that run inside the app `Inventario`, such as those of the Keychain |
| `UITests/Inventory/`, `UITests/Admin/` | UI tests of the two apps |
| `UITests/Shared/` | The base classes of the UI tests and the small server that answers the app in most of them |
| `tools/` | Scripts for generating, testing and CI |

The app `Inventario` links `InventarioApp` only, so it contains no administration
code. `InventarioAdmin` links both interface modules, because an operator can sign
in as a user.

A Debug build has the bundle identifier of the app with `.debug` at the end and
installs next to a Release build. Its Info.plist has App Transport Security
exceptions for `localhost` and `127.0.0.1`, for a server on the Mac that runs the
simulator. A Release build has none, and `tools/test.sh` checks that.

## Connection

`InventarioCore` does everything that involves a server. A screen uses these types:

| Type | What it does |
| --- | --- |
| `Endpoint` | A server address that the app may use, and every address that is built from it |
| `Connections` | The server in use. An app gets it from `stored(on:client:)` and calls `restore()` at the start, then `check`, `select` and `signOut` |
| `Connection` | The session on one server: `login`, `verify`, `ask`, `api`, `upload` and `fetch` |
| `Failure` | What went wrong, with the key of its text |
| `SessionStore` | Where the server and the session are kept: in the Keychain, or in a `MemorySessionStore` for tests |

The rules, in short:

- **Address.** HTTPS is meant when no scheme is typed. Plain HTTP works only in a
  Debug build and only for `localhost` and `127.0.0.1`. `Endpoint` refuses the rest
  itself, because the simulator lets every plain connection through.
- **Requests.** Nothing goes to another scheme, host or port, and no redirect is
  followed. The refresh cookie is set by hand on every request with a session, reads
  included, because the server binds file links to it. Writes carry the CSRF token.
  The system keeps no cookie, cache or password.
- **Waiting.** A read that gets no answer within 10 seconds is asked once more on a
  new connection, if the first request had left. A write is never repeated. A
  transfer has no limit for its whole length. A sign-in, a renewal and a sign-out
  have only a limit for everything, 60 seconds, because the system counts the time in
  which the app is suspended as silence.
- **Renewal.** A session is renewed 15 seconds before it ends and after a 401, once
  for all calls that wait. The stored session is deleted first, because the server
  ends every session of an account that uses a refresh token twice. A renewal that
  never left the device, or that the server refused with 429, keeps the session. A
  renewal without a readable answer ends it. A session that the Keychain did not take
  is stored by a later call.
- **Order.** One sign-in or renewal runs at a time. A call belongs to the sign-in it
  was made under: after another sign-in it ends with `Failure.expired`, also for the
  same account.
- **Sign-out and another server.** The device forgets the session first, then the old
  server has 2.5 seconds to end it. If the device cannot store the change, nothing
  is sent and the session goes on. Everything that is kept for a server goes under
  `Connections.Active.scope`, which is new after each of the two.
- **Storage.** The server, the scope and the session are one Keychain item, readable
  after the first unlock and on this device only. An item that cannot be read is
  `Failure.storage` and never an app without a server. `Connections.reset()` forgets
  it, after a question to the person.
- **First launch.** Keychain items outlive the app, and an encrypted backup brings them
  back to the same device. The file `installation` in Application Support does
  neither. An app without this file deletes every Keychain item it has, and creates
  the file. If the app cannot tell whether the file is there, it deletes nothing.
  Other features keep their files in subfolders of their own beside it. A cleanup
  works only inside such a subfolder and never removes `installation`, because
  everybody would be signed out at the next start.
- **Secrets.** A type with a password, a token, an email address or an answer of the
  server conforms to `Confidential`, so its description and its mirror are empty of
  content. A `Failure` has no associated values.

Every operation of the server is a constant in `API/Operations/`.
`SwaggerContractTests` compares these constants, and the fields that a `WireModel`
reads, with `go/docs/swagger.json`.

The tests in `Tests/InventarioCoreTests/` talk to `StubServer`, a real server on this
Mac: `URLProtocol` gives no metrics, and the rules for lost answers depend on them.
Time is a `TestClock` that a test moves forward.

## Start and sign-in

`ServerGate` is the first view of both apps. It shows the server screen, then the
sign-in, then the root view of the app, as `Connections.updates()` says. Each app
passes its own texts about the server, sign-in and root view. The app creates the
connections with `Connections.ofThisApp(plane:)` and hands them down.

- **Start.** Nothing is on the screen until the Keychain has answered. If it cannot be
  read, `UnreadableScreen` offers to try again and, after a question, to start over.
- **Identity.** The sign-in gets a new identity with each `scope`, and the root view
  with each `scope` and account. So no state of one person is left for another.
- **Another server.** A view calls `@Environment(\.changeServer)`. The server screen
  covers everything until the person cancels or the new server is in use. A sheet
  has to be closed first.
- **Local network.** The first request to an address in the local network can fail
  while iOS still asks for permission. If the app gets inactive within a second,
  `ServerModel` takes that for the question and checks again after it. iOS does not
  always say so, and it never tells the answer. So while the screen shows the
  refusal, `ServerModel` repeats the check every two seconds and goes on as soon as
  it is allowed. A simulator never asks.
- **Background.** When the app leaves the screen, it asks iOS for time until
  `Connections.settled()` returns, so that a renewal of the session can end.
- **Sign-in.** `SignInScreen` works for both kinds of session. `offersAccounts` adds
  the links for a forgotten password and a new account, which operators do not have.
- **First focus.** While a page takes the place of another one, SwiftUI can drop a new
  focus. A page that comes in this way also uses `insists(on:focus:)`, which sets the
  focus again until the field has the keyboard. It knows a field by its `focusMark`.
- **Ended session.** `Active.hasEnded` is true when the session is over although nobody
  has signed out. It is stored, so a restart does not lose it. `SignInScreen` says it in
  a `NoticeRow`, which has room for a second sentence.

`Design/` has the parts that every form uses: `ActionForm` keeps its `MainButton`
above the keyboard, scrolls to an `ErrorRow` and lets VoiceOver read it. In a sheet
on an iPhone in landscape, the button is in the navigation bar instead. `FieldRow`
and `PasswordRow` have the name above the text. `FailureRow` offers to try again,
`EmptyState` stands in for an empty list, and `Failure.text` is the text of a
failure. `Brand.swift` has the colors.

`Resources/Common.xcstrings` has the texts that more than one feature uses. Xcode
makes a symbol of each key: `connect_title` in `Start.xcstrings` is
`.Start.connectTitle`.

A UI test starts a Debug build with the argument `-inventario-reset` to get the app
as it is after its installation. `UITests/Shared/StubInventario.swift` is a server
with one made-up account. Elements are found by accessibility identifiers, which are
the same in every language. After a sign-in, iOS sometimes offers to save the password.
That question covers the app, and `AppTestCase.press` says no to it. Text goes into a
field through `AppTestCase.type`, which does not tap a field that has the focus. The tap
would open the menu of iOS, which covers other fields. On an iPad, XCTest sometimes takes
a finished animation for a running one. Each later step of that test then waits a minute.
The log says "App animations complete notification not received", and the test goes on.

## Conventions

- Each feature has one folder under `Sources/InventarioApp/`. A feature owns its
  folder, its String Catalog and its tests. A shared file is changed only by the
  issue that owns it.
- A `@State` property that an initializer assigns has no initial value at its
  declaration. The iOS 27 SDK makes `@State` a macro.
- A `TabView` selection never points at a hidden tab.
- A rule that a shared vector file covers (URL handling, query building,
  validation, limits) lives in `InventarioCore`. Its runner is a file of its own
  in `Tests/InventarioCoreTests/`.
- An `APIOperation` is created only under `Sources/InventarioCore/API/Operations/`.
  A `URLRequest` is created, and `URLSession` is used, only in
  `Sources/InventarioCore/API/Transport.swift`. SwiftLint checks this and the
  imports of the core. It cannot tell the address of `Data(contentsOf:)`: use that
  for local files only.
- The slowest supported device is an iPad with an A12 chip and 3 GB of memory. A
  picture is decoded at the size it is shown at, never at full size for a list, and
  nothing depends on a model that runs on the device.
- An item is written with all its writable fields. The ones a screen does not edit
  are taken from the current record as JSON and sent back untouched, never through a
  typed model.

### iOS 26 and iOS 27

The apps run on iOS and iPadOS 26 and later and are built with the iOS 27 SDK. An
API that needs iOS 27 is used only inside `if #available(iOS 27, *)`, next to code
that does the same job on iOS 26. The compiler refuses such an API outside the
check. It does not notice a behavior that differs between the two systems.

| Needs iOS 27 | On iOS 26 |
| --- | --- |
| `swipeActionsContainer()` | Swipe actions only on `List` rows |
| `toolbarMinimizationBehavior(_:for:)` and the other `toolbarMinimization` modifiers | `tabBarMinimizeBehavior(_:)` for the tab bar; the other bars behave as the system decides |
| The `tabs` picker style | The segmented style |
| `toolbarVisibility(_:for: .statusBar)` | `statusBarHidden(_:)` |
| `ReadableDocument`, `WritableDocument` | `fileExporter` with a `Transferable` item |
| Selecting a part of a selectable `Text` | A read-only `UITextView` |
