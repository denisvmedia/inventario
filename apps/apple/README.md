# Inventario for iPhone and iPad

The two apps share a Swift and SwiftUI package with no third-party dependencies.

- **Inventario** is for items, places, photos, documents, loans, maintenance,
  reports, backups and account settings. The camera can read QR labels and send
  photos for recognition through the server.
  [User guide and privacy](https://denisvmedia.github.io/inventario/edge/ios/#privacy)
- **Inventario Admin** is for server operators. It manages tenants, users and
  inventories and lets an operator see the inventory as a user sees it.
  [Admin guide and privacy](https://denisvmedia.github.io/inventario/edge/ios-admin/#privacy)

## License

Inventario for iPhone and iPad is distributed under the
[PolyForm Strict License 1.0.0](LICENSE) (`PolyForm-Strict-1.0.0`). The license
and the [third-party notices](THIRD_PARTY_NOTICES) are bundled into both apps.
The server and web app use the repository's [MIT License](../../LICENSE).

## Requirements

Both apps run on iPhone and iPad with iOS or iPadOS 26 or later. They support
Inventario v0.10.0 and later. On v0.10.0, Files searches titles only and saves
edits without changing the kind of file. Starting with v0.11.0, search also
matches the name of the item or place and the server accepts a new file kind.

To build and test on a Mac, use the following tools.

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

By default `tools/test.sh` runs SwiftLint, the core tests on the Mac,
then the unit and UI tests on one iPhone and one iPad simulator. It generates the
project itself. Use `--audit` for the additional accessibility matrix. Options pick a part or a simulator:

```bash
tools/test.sh
tools/test.sh --lint --core
tools/test.sh --ui --iphone 'iPhone 18 Pro' --ipad 'iPad Pro 11-inch (M5)'
tools/test.sh --unit --only ipad
tools/test.sh --unit --ui --app admin
```

Without `--iphone` and `--ipad` every checkout uses the same two simulators. Name
your own when tests run in two worktrees at once, and give one of them another
`--port` for its [servers](#scenario-tests). They use this port and the three after it.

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

Use `tools/test.sh --smoke --only ipad` or `--only iphone` to check S01 and S02
on their own. The password sign-in is the only one on that server, so no other
test can satisfy its sign-in check. The run needs all four pictures of About,
the connection screen, sign-in and the open inventory. Each pull request that
runs the Apple tests gets this check on both devices with a 20-minute limit
per device. The full unit and UI jobs still exercise every scenario.

Some scenarios have a step that somebody else does on the web in the meantime.
`UITests/Shared/WebStep.swift` does these steps from inside the test, the same way as
`oracle.py act`.

`tools/test.sh --ui` does all of this for each simulator: it starts two new
Inventario servers with the seeded data in memory, runs the tests, and lets
`apps/parity/tools/oracle.py` check what they left on the server. It also fails when a
scenario that is done on Apple has no test that passed, or when there is no picture.
Each app must keep a picture. The admin screenshots are in the device’s `admin/`
subfolder. With `--app admin` the server checks cover only completed admin scenarios.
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

The second server is for S13 only, which wants one that got no upload.

To run one scenario, start the server yourself. It runs until you stop it. For S13 start
another one with `--port 33462`, and give its address to the tests in the place of the
second one below:

```bash
tools/smoke-server.sh "$(tools/released-server.sh v0.11.0 build/servers)"
```

Then, in another terminal:

```bash
tools/generate.sh
TEST_RUNNER_INVENTARIO_SERVER=http://127.0.0.1:33460 \
TEST_RUNNER_INVENTARIO_QUIET_SERVER=http://127.0.0.1:33460 xcodebuild test \
  -project Inventario.xcodeproj -scheme Inventario \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -only-testing:InventarioUITests/InventoryScenarioTests/testS02ThePasswordSignsIn
python3 ../parity/tools/oracle.py check S02 --server http://127.0.0.1:33460
```

Without these two addresses, as in Xcode, the scenario tests are skipped and say why.

A new scenario test is a method of a subclass of `ScenarioTestCase` whose name ends with
`ScenarioTests`. The name of the method starts with `test<id>`, such as
`testS02ThePasswordSignsIn`: this is how `tools/test.sh` finds out that the scenario ran.
The comment `// parity:<id>` above it is for `parity.py check`. All tests of a run share one server, so a test must
also pass after the others and after its own first try. `keepPicture` takes a picture
under a fixed name. The names of the items that S03 and S04 add contain "smoke drill", and
S05 and S06 use the last one with a photo, or a seeded item when S04 did not run.

### Screenshot gallery

The **Apple screenshot gallery** workflow runs nightly and on request. The
`inventario-apple-gallery` artifact contains six folders, one for each combination
of iPhone portrait, iPad portrait or iPad landscape and light or dark appearance.
Each folder has the 29 scenes listed in the [Android gallery](../android/screenshots/README.md).
The final job checks the names, PNG dimensions and orientation of all 174 pictures.
Review the pictures for clipped text, hidden controls and the expected screen in each language you test.

To reproduce one layout from `apps/apple`, pass the absolute path to the server
binary for the first version in `tools/fixture.txt`. Leave ports 33470 and 33471 free.

```bash
tools/gallery.sh phone-portrait /absolute/path/to/inventario
```

Use `tablet-portrait` or `tablet-landscape` for the other two layouts. Run one at a
time. Each invocation creates a temporary simulator, starts a fresh in-memory
server for each appearance and leaves pictures and test results in the directory
it prints under `build/gallery/`. The camera uses sample photos. Ordinary UI tests
skip the gallery. To check a downloaded artifact, run
`python3 -B tools/gallery.py --verify /path/to/unpacked/artifact` on its six folders.

### CI

`.github/workflows/apple.yml` runs `tools/test.sh` on an iPhone 18 Pro and an iPad
Pro 11-inch (M5) with iOS 27.2, in a job for each app and device. A push to `master` runs
only the job of the inventory app on the iPhone, because its pull request has run them all.
The server is the first release in `tools/fixture.txt`, or one built from the change when it
touches a part of the server that the apps use. Every night the same tests run against the server of `master` and
the other releases in `tools/fixture.txt`, and a job for each device runs them on iOS 26.
These jobs download the runtime that `tools/ios26-runtime.txt` names, so they are not
part of the pull request checks, except for a pull request that changes them, the Xcode of
the workflow, that file or `tools/ios26-simulators.sh`. To run all of it, start the
workflow by hand on GitHub.

`tools/password-autofill-off.sh` keeps iOS from filling in and saving passwords on every
simulator of CI. Its questions come at any moment after a sign-in and take the tap of a
test, and the simulator of iOS 26.0 keeps only the first letter of a new password while it
offers a strong one. The first boot that writes those preferences, the shutdown to apply
them and the boot for the tests each have a time limit. If a detached runtime leaves the
simulator stuck, `tools/simulator-start.sh` exits with status 124 even when the simulator
still prints progress. The iOS 26 workflow restarts the simulator service and retries.
Xcode can also lose the booted simulator before the first inventory unit test starts.
If its destination error names that simulator, the iOS 26 job saves the attempt and
uses the same recovery loop, with at most three attempts in total. A failed assertion
or an app crash does not qualify as a missing destination.
In the full iOS 27 device jobs, 15 minutes without a line of output from
`xcodebuild test-without-building` ends the test run and fails the job.
The upload step keeps the available logs and partial results. The job
does not restart the suite. The separate sign-in job keeps its 20-minute limit.
Local runs of `tools/test.sh` leave the password settings alone.

CI has simulators only. Test on a device what a simulator does not have: the question
of iOS about access to the local network, the camera, and the speed of an old iPad.

### Camera checks on a device

The camera, on an iPhone and on an iPad:

- After "Scan item" the picture is there at once, and it stays upright when the device
  turns. So do the photos.
- Five quick presses of the shutter, also with a volume button, make five photos.
- The light goes on and off, a tap focuses, and two fingers zoom, on an iPhone also out
  to the wide lens.
- A printed label opens its item. While the camera is for photos, it only offers to.
- A call or another app interrupts the camera. The photos stay, and the picture comes
  back. When the app ends in the meantime, the form comes back with the photos.
- "Photograph a document" opens the scanner of iOS. Two pages are two documents of the
  item, and Cancel adds nothing.
- Refuse the access, choose a photo, and allow the access in Settings. iOS can end the app
  at that. The camera works when the app is back.

**Uploads with the screen locked.** On a real iPhone, add five photos to an existing
item and immediately lock the screen. Check the system progress, unlock and verify
that the item has each photo once. Repeat with airplane mode on during the wait, then
restore the connection. Stop a third batch from the system progress display and use
Retry in the app. Repeat after closing and reopening the app. Look for duplicate photos
after each run. Switch servers during another upload and verify that the second server
receives none of the first server’s photos.

The app lock, on an iPhone with Face ID and on an iPad with Touch ID:

- Set a PIN and turn the shortcut on. iOS asks whether the app may use Face ID. Leave the
  app for the chosen time: the prompt opens by itself, and the app opens after it.
- Cancel the prompt. It does not come again by itself, and its key next to the 0 opens it.
- Enter the PIN with two thumbs, as fast as you can. No digit is lost, each one gives a
  tap that you can feel, and a wrong PIN gives another one.
- Add another face or finger in the settings of the device. The lock screen says so and
  wants the PIN, and the switch in the settings of the app is off.
- Forbid Face ID for the app in the settings of the device. The key says so, and so does
  the switch.
- Fail with Face ID until iOS wants the passcode. The key says that it is paused.
- Enter five wrong PINs, change the date of the device, and restart it. The wait is not
  shorter.
- Open the app switcher with an item, with a form and its keyboard, and with the camera
  open. Its picture shows the symbol of the lock and nothing else.
- Lock with a form open and a hardware keyboard connected. The digits go to the lock, its
  Delete key takes one away, and afterwards the text is still there.
- Restart the device and open the app as soon as it can be unlocked. It asks for the PIN.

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
| `FileCache` | The pictures and files of one inventory, see [Pictures and files](#pictures-and-files) |
| `Failure` | What went wrong, with the key of its text |
| `SessionStore` | Where the server and the session are kept: in the Keychain, or in a `MemorySessionStore` for tests |
| `OperatorProfile` | The role of an operator and the facts about the sign-in, from `Connection.operatorProfile()` |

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
- **A changed password.** The server ends every session of the account after a new
  password, and after the second step was turned off. `changePassword` and
  `turnOffTwoStep` sign in again before any other call goes out. If the server asks for
  the code, the session is over and `Active.secondStep` lets the sign-in screen go on with
  the code. If the sign-in fails, the session has ended like any other. This sign-in is
  not another one: calls that are under way go on with the new session.
- **Sign-out and another server.** The device forgets the session first, then the old
  server has 2.5 seconds to end it. If the device cannot store the change, nothing
  is sent and the session goes on. Everything that is kept for a server goes under
  `Connections.Active.scope`, which is new after each of the two.
- **Storage.** The server, the scope and the session are one Keychain item, readable
  after the first unlock and on this device only. An item that cannot be read is
  `Failure.storage` and never an app without a server. `Connections.reset()` forgets
  it, after a question to the person.
- **Operators.** `OperatorStore` keeps the server and the scope in the Keychain. It
  saves the session only while the app has a PIN. Setting a PIN saves the running
  session. Removing the PIN erases the stored session and keeps the operator signed
  in until the app closes. On launch without a PIN, the app erases any stored session
  before opening the connection.
- **First launch.** Keychain items outlive the app, and an encrypted backup brings them
  back to the same device. The file `installation` in Application Support does
  neither. An app without this file deletes every Keychain item it has, also the app
  lock, and creates the file. If the app cannot tell whether the file is there, it deletes nothing.
  Other features keep their files in the folder `accounts` beside it, see
  [Data of an account](#data-of-an-account). A cleanup works only inside that folder and
  never removes `installation`, because everybody would be signed out at the next start.
- **Secrets.** A type with a password, a token, an email address or an answer of the
  server conforms to `Confidential`, so its description and its mirror are empty of
  content. A `Failure` has no associated values.

Every operation of the server is a constant in `API/Operations/`.
`SwaggerContractTests` compares these constants, and the fields that a `WireModel`
reads, with `go/docs/swagger.json`.

The tests in `Tests/InventarioCoreTests/` talk to `StubServer`, a real server on this
Mac: `URLProtocol` gives no metrics, and the rules for lost answers depend on them.
Time is a `TestClock` that a test moves forward.

## Pictures and files

`FileCache` has the pictures and files of one inventory, in memory and on the device.
`Workspace` has the one of the open inventory, and `HomeView` hands it down with
`.files(cache)`. That also trims it, and empties its memory when the device is short of
it. Views without a cache above them show symbols only.

| To get | Use |
| --- | --- |
| The cover of an item in a list | `CoverImage(cover, size:symbol:)`. The caller sets the frame and the shape |
| The preview of a file | `PreviewImage(file, size:)`, or `CoverImage(file.preview, ...)` with another symbol |
| A picture for the first frame of a page | `cache.cached(fileID, size)`. It is in memory or nil, and any size will do |
| A photo in full | `cache.picture(ofOriginal: file, longerSide:)`, with 3,200 px for the viewer and 1,440 px for the item page |
| The complete file | `cache.original(of: file)`. The name has no ending, and the file can be deleted after 30 seconds |
| The complete file for another app, or for longer | `cache.copy(of: file, in: folder)`. The copy has a readable name, and the caller deletes its folder |
| Whether to load a photo in full without being asked | `cache.loadsUnasked(file)` |

- **Asking.** A view calls these methods from a `.task`. When it leaves the screen, its
  task is canceled, and the download ends if no other view waits for the same file. An
  inventory loads at most four files at once, and originals take at most three of the
  four places.
- **Links.** The server signs a link for some minutes and binds it to the refresh cookie
  of the session that asked for it. A refused link says nothing about the session:
  `FileCache` asks for a new link once, and only that question can need a renewal of the
  session. The answers with files have their links next to the rows, so read them with
  `Attachment.list(in:)`.
- **Placeholders.** The server sends a GIF while it makes a thumbnail. It is never
  stored. The app asks again after 0.6, 1.6 and 3.5 seconds.
- **Sign-in.** A request belongs to the sign-in it has begun with, also while it waits
  for a place or for a thumbnail. After another sign-in it ends with `Failure.expired`,
  and after a sign-out it does not bring the folder back.
- **Disk.** All inventories of an account can share one folder. Whoever makes the cache
  says where it is. A download is a hidden file until it is checked: an original must
  have the size that the server knows, and a thumbnail the end of a JPEG. When an
  inventory opens, the files that were used last stay, up to 300 MB. On a full disk they
  stay up to half of the bytes that are there. A file that was used in the last 30
  seconds stays in both cases.
- **Memory.** Decoded thumbnails take at most a sixty-fourth of the memory of the
  device. An original is not kept: it takes memory as long as its view holds it.

## Uploads

`UploadQueue` in `InventarioCore` sends the files that a person adds. `Uploads` in the
environment is the queue for the screens. A file stays on the device until the server has
it or the person deletes it, also when the app ends in between.

| To do | Use |
| --- | --- |
| Offer the menu "Add photos and documents" | `AttachMenu(attaching:title:)` for the button, and `.attaches(attaching, to: target, in: workspace)` once on the page |
| Offer the camera and the pickers without a target, as in a form | `.picksFiles(attaching, captures:onFailure:take:)`, which hands over each `PickedFile` |
| Add picked files | `uploads.take(files, to: target, onFailure:)`. The target is `workspace.target(id, kind)` |
| Offer it where files belong to nothing | `AttachMenu(attaching:offersExisting:title:)` with `offersExisting: false`, and the target `workspace.target(nil)` |
| Show the files of a page | `UploadsRow(uploads.files(for: target))`, and `UploadsLine` where files are added out of its sight |

- **Before the first request.** A file is copied into the folder `uploads` of the account.
  It gets a hidden name, then its record, then its final name. A start deletes what has no
  record and finishes what has one. While a photo or a document still comes from iCloud,
  the app has no copy, so it is lost when the app ends then.
- **Pictures.** The server takes JPEG, PNG, GIF and WebP. `UploadPicture` turns every other
  picture into a JPEG, such as the HEIC photos of an iPhone. All other files stay as they
  are.
- **One upload.** The queue stores the departure, sends the file, stores its ID, and
  attaches it. After a departure without an answer, the next try first looks for a file
  with the same checksum that the server got since then and that belongs to nothing. A
  file that has never left is not looked for. `apps/parity/vectors/upload-match.json` has
  the cases.
- **Order.** One file goes at a time. One that fails does not stop the others. The rate
  limit stops them all, because it is for the account.
- **Trying again.** Every 30 seconds and after each change of the session, the queue tries
  what the network, the session or the rate limit has stopped. After a 500, 502, 503 or
  504 it waits 30 seconds, 2 minutes and 8 minutes, and then for the person. A new sign-in
  starts this anew. A backup is not tried again after such an answer, because nothing
  tells whether it has arrived.
- **Accounts.** All requests of a try belong to the sign-in it has begun with. Only files
  of the signed-in account go. A sign-in to another account asks first when it would
  delete files. "Cancel" ends the new session and keeps them.
- **In the background** the inventory app asks iOS 26 or later for continued processing
  when a person adds files or retries a batch. The system shows progress by file and
  lets the person stop the batch. The title and count reveal no file or account names.
  The same transport refuses redirects in the foreground and while the device is locked.
  A background URL session would follow a redirect automatically.
- If iOS declines the request, the queue still has the short grace period when the app
  leaves the screen. If the person stops processing or the system ends its time, the app
  keeps the copies for Retry. After the process ends, the next launch resumes the queue
  for the same account. It checks for a copy on the server before resending a file whose
  answer was lost.
- **Tests.** iOS runs its pickers in another process. A Debug build with the argument
  `-inventario-sample-photo` takes a made-up photo when a test chooses "Choose a photo".

## Camera

`CameraScreen` is the camera over the whole window, and `CameraModel` drives it: for a new
item, for more files of something that is there, or for labels only.

- **The device.** `CameraDevice` is what the screen needs from a camera. `DeviceCamera` has
  the only code that talks to AVFoundation. A Debug build with the argument
  `-inventario-sample-camera` has `SampleCamera` in its place, with made-up things in
  front of it. The next argument is `on`, `denied`, `missing`, or the texts of QR codes
  with spaces between them. Then each tap on the picture shows the next code.
- **Photos.** Each photo is a file in a `CaptureFolder` as soon as the camera has delivered
  it. The folder belongs to the form, the item or the place that the photos are for. A
  photo leaves it when the form or the upload queue has it on the disk. So when the app
  ends while the camera is open, nothing is lost: a form for a new item exists from the
  first photo on and comes back with them, and an item or a place takes them when its page
  opens the next time.
- **Shutter.** It does not wait for the photo before. `CameraModel` counts the photos that
  are under way, for the limit and for the button that uses them.
- **Labels.** `Workspace.target(ofLabel:)` says what a code points to. Everything but a label
  of the open inventory on this server is refused, and no address is ever opened.
  For a picture from the library, if Vision fails or finds no code, Core Image reads QR
  codes from the same resized picture on the device. Both readers use the same inventory
  check.
- **Documents.** The scanner of iOS photographs them. Where it is missing, and where the
  access is off, the camera of the app does it.

## The viewer

`Route.viewer(files:start:item:)` shows files over the whole window. A page that opens it
does this:

- It marks each view that stands for a file with `.viewerSource(.list(file.id))`, and
  sets `workspace.items.sources.current` to the one that was tapped. The viewer opens out
  of this view and moves `current` along with the file in sight, so it goes back into
  another one after a swipe.
- It passes `item` only when it is the page of this item. Then the menu can change the
  cover and remove the attachment, and `workspace.items.photos` has the photo that was in
  sight last. Without an item the menu leads to what the file is attached to.

Each kind of file has its own view, and none of them leaves the person in front of an empty
page. `FilePage.isLoading` is true until there is something to see, and a file that cannot
be shown gets the page that says so and offers another app:

| File | View | Something to see | Damaged |
| --- | --- | --- | --- |
| Photo | `ZoomView` | The small picture, then the original | ImageIO cannot read it |
| PDF | `PaperView`, with PDFKit | The document is open | PDFKit cannot open it |
| Letter, table, slides | `OfficePage`, with WebKit | WebKit has loaded the page | WebKit reports an error |
| Film, sound | `MediaPage`, with AVKit | The player has a picture, or a sound can start | AVFoundation cannot play it |

WebKit has the same converter for office files as Quick Look. It keeps them away from the
network, and a web page with the name of a table runs no scripts.
`QLPreviewController` is not used: it tells neither that a preview is there nor that it has
failed, and it takes every swipe.

The viewer measures the full height of its controls, including the file position.
At accessibility text sizes in a narrow portrait window, the file name and position
sit below the buttons. They share the row with the buttons in landscape.
With the largest text size, open a PDF after a photo and check that the first line starts below the
controls. Change the text size with the PDF at the top, then again with a later page
in view. The first page should follow the bar, and a later page should keep its place.
With Increase Contrast or Reduce Transparency on, the black background should extend
to the bottom of the title row.

Two rules keep the viewer quick:

- What changes in every frame of a gesture stays in UIKit: the zoom and the drag of
  `ZoomView`, and the background that fades. SwiftUI gets to know when a photo starts or
  stops being enlarged or dragged.
- `FilePage` loads a file when `PagerController` says that its page has come to rest, and
  not in a `.task`. iOS 26 can leave out the last of several changes that come at once.

The copies of files are in the folder `viewer` of the account, and each one is deleted
with its page or when the other app has it. The next viewer deletes what the end of the
app has cut off.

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
  `Connections.settled()` returns, so that a sign-in or a renewal of the session can
  end.
- **Sign-in.** `SignInScreen` works for both kinds of session. `offersAccounts` adds
  the links for a forgotten password and a new account and the buttons of the
  providers, which operators do not have. Each app passes its own texts, and `remedy`
  gives what helps against a refusal: the admin app has a command there that sets up the
  second step on the server. The keyboard stays away while a remedy is on the screen.
- **Provider.** `Connection.authorize` sends the person to a provider such as Google and
  returns a grant, and `signIn(with:)` redeems it. The page opens in a `WebSession`,
  which is the sheet of the system in the app and a fake one in tests. The app asks for
  `return=redirect` on sign-in and linking. The server redirects to
  `uk.vojt.denis.inventario:/oauth2redirect` or, on an older server, shows a button
  that leads to the same address. The sheet notices
  that address itself, so no build registers the scheme, and a Debug build uses the same
  one. `ProviderReturn` accepts only what the server writes. A visit whose server or
  account has changed meanwhile ends with a `CancellationError`, and the sheet closes when
  the sign-in is gone.
- **Mark of a grant.** A sign-in ends only at the server it was started on. A grant
  starts with a hash of the host that made it. `GrantMark` compares it with the host of
  the connection, and another one ends the attempt as an expired one, without a request.
  The host is the one in the callback address of the server, so the app has to be
  connected to that name. A grant of an older server has no mark.
- **Offer.** `ProviderOffer` asks for the providers until the server has answered. A
  request that has failed is repeated after 2, 4, 8, 16 and 32 seconds, and then only when
  the network returns or changes, or when the app comes back to the screen. A 404 is a
  failure, too, because a proxy gives it while the server behind it is down. The buttons
  push the fields down when they come, so they take taps only half a second later.
- **Keyboard.** `SignInScreen` opens it by itself when no provider is known, or when an
  email is there already. No provider is known as soon as the first request has failed, and
  for operators from the start. On a small iPhone the keyboard can hide the buttons of the providers, for example in
  landscape. An answer that comes more than two seconds after the page opens no keyboard,
  and a late answer does not move or close one that is open.
- **First focus.** While a page takes the place of another one, SwiftUI can drop a new
  focus. A page that comes in this way also uses `insists(on:in:)`, which gives the field
  the keyboard itself, as a tap does, until it keeps it. A field of the page that the
  person has tapped meanwhile keeps the keyboard. `insists(on:in:)` finds a field by
  its `focusMark`, which every row with a field has.
- **Ended session.** `Active.hasEnded` is true when the session is over although nobody
  has signed out. It is stored, so a restart does not lose it. `SignInScreen` says it in
  a `NoticeRow`, which has room for a second sentence.
- **Second step.** `SignInScreen` begins with the code when `Active.secondStep` is set.
  The code is then the first page of the stack, not one that is pushed.

`OfficeView` shows tenants, inventories and failed tasks in a stack on iPhone and
beside their details on a wide iPad. `OfficePager` refreshes all the pages already
loaded when an operator changes a record. `OperatorModel` first has the role from
sign-in, then the one from the server profile. Controls for platform administrators
appear only after that profile confirms the role. The account picture opens
`OperatorPage` with the profile, app settings and sign-out.

`Design/` has the parts that every form uses: `ActionForm` keeps its `MainButton`
above the keyboard, scrolls to an `ErrorRow` and lets VoiceOver read it. In a sheet
on an iPhone in landscape, the button is in the navigation bar instead. `FieldRow`,
`LongFieldRow` and `PasswordRow` have the name above the text. They give each key to the
owner of the text at once, through `Entry`. A row that copies its text in `onChange` loses
keys that come quickly. `FailureRow` offers to try again, `EmptyState` stands in for an
empty list, and `Failure.text` is the text of a failure. `Brand.swift` has the colors. A page gets its color with `pageBackground()`,
which goes behind the keyboard. Otherwise a page of an iPad in landscape can have a black
or white part below, after a sheet with a keyboard. A page with a button at its lower edge and
without a field needs `ignoresSafeArea(.keyboard)` for the same reason.

`Resources/Common.xcstrings` has the texts that more than one feature uses. Xcode
makes a symbol of each key: `connect_title` in `Start.xcstrings` is
`.Start.connectTitle`. The symbols stay inside their module. `SharedTexts.swift` has
those that the admin module uses, too.

A UI test starts a Debug build with the argument `-inventario-reset` to get the app
as it is after its installation. `UITests/Shared/StubInventario.swift` is a server
with one made-up account, and the password says which inventories it has. "Home" and
"Library" have the items of `UITests/Shared/StubItems.swift` and the loans, repairs and
reminders of `UITests/Shared/StubCare.swift`, which change as on a real server. The items start as one
list in the order of their names, so that a test finds them. A test that needs the groups
by place sets `startsInGroups` before it launches the app.
`StubAccount.swift` has the pages of the account, `StubInbox.swift` the Inbox, which has
only drafts until a test adds something, and `UITests/Admin/StubOffice.swift` is a server
with a made-up operator. Elements are found by accessibility identifiers, which are the
same in every language. Tests that skip the sign-in form call
`launch(on:as:with:_:)`. In a debug build, the app reads the server address and test
account from `-inventario-sign-in` and signs in with them. After a sign-in with the
keyboard, iOS sometimes offers to save the password. That question covers the app, and
`AppTestCase.press` and `AppTestCase.scroll` say no to it. On a real device, `press` also
waits for the keyboard, which iOS hides while a test types. Text goes into a field through
`AppTestCase.type`, which does not tap a field that has the focus. The tap would open the
menu of iOS, which covers other fields. On an iPad, XCTest sometimes takes
a finished animation for a running one. Each later step of that test then waits a minute.
The log says "App animations complete notification not received", and the test goes on.
`AppTestCase.tab` finds a tab by its title, because SwiftUI sets the identifier of a tab
only after the first change of the bar.

Use `app.launchForTest()` to reopen the app without resetting its data. It sets English
for the app unless the test passes its own `-AppleLanguages` argument. System sheets and
the keyboard still use the device settings. On a Russian iPad, XCTest could type the
digits of the sample password into a secure field but dropped the Latin letters.
Check the keyboard layout if the password length check fails.

## Accessibility and keyboard

In the camera, take two photos and use the VoiceOver rotor to list buttons.
Check for “Remove photo 1” and “Remove photo 2” with hints off. After removing the
first, the remaining button should say “Remove photo 1”. In the item form, each
remove button names the file by position and, once copied, by file name. Two
photos called Photo.jpg still have different buttons.

On an iPad, the menu bar lists the shortcuts for the open inventory.

- **File** opens a new item with Command-N if you can add one. Arrow keys move the focus
  between rows and tiles. Return opens the focused row.
- **Edit** gives the list's search field the focus with Command-F. To check which list
  receives the search, open an area in Places and press Command-F on its Items tab.
  Type a few letters, close the search and switch to the inventory's Items tab.
  Command-F should now search the whole inventory. Delete asks before moving selected
  items to Trash. In a text field, Delete edits the text.
- **View** reloads the inventory with Command-R. Command-comma opens Settings from the app menu.
- **Go** opens Items, Places, Activity, Files or Inbox with Command-1 through Command-5.
- Escape closes a sheet or ends a selection. The form still asks before discarding edits.
  A secondary click opens the same menu as a long press. For a check with Full Keyboard
  Access, move through the buttons in the bar, the rows and their menus with the keyboard.

At the largest text size on iPad, open **Settings → Reports** and tap **Warranty expiring**.
The filtered list should load and Command-F should focus its search field. Each visible
list keeps its search command until it disappears. Replacing the command on each layout
pass could keep iPadOS 27.2 updating focus while the list opened.

Each app has one window. To check a resize, open an item, start a new one and type a
name. Turn the iPad, then narrow the window in Split View. Check that the name stays
and that closing the form takes you back to the same item. `KeyboardTests` checks
rotation, selection and shortcuts. XCTest cannot reliably send bare Delete to a view
outside a text field. The hosted tests `deleteOnlyAsksForTheVisibleSelection` and
`escapeClearsTheSelectionWithoutAnAction` dispatch commands through the responder
chain in a window. If iPadOS clears focus just after a selection starts, the list
can recover the keyboard once while the window has no other responder. To check
this with a physical keyboard before a release, cancel the Delete confirmation,
select an item in a narrow list and press Escape. The selection should end.
In a search field, Delete should still edit the text. `InventoryFrameTests.anotherWidthKeepsThePathAndTheSheet` also
changes the width while the form is open.

With the onscreen keyboard, open an item next to its list, choose **Change status**,
select **Sold** and enter a price. Turn the iPad to landscape with the price field
focused. The form should keep the price and save it to the same item. The tab measures
its columns behind the keyboard so the sheet keeps the page that presented it.
`FrameTests.testThePageAndTheSheetStayWhenTheDeviceTurns` checks this path.

## Navigation

`HomeView` is the root view of a signed-in person. `Home` decides which inventory is
open, `Workspace` is that inventory, and `Navigator` knows where in it the person is.

- **Which inventory opens.** The only one, or the last one of this account. `Home` keeps
  the list on the device, so the last one opens before the server has answered. The
  first start asks for `default_group_id`. Without an answer to the question, the
  person gets `ChooserScreen`, with the failure above the list.
- **What replaces an open inventory.** The choice of the person, and an inventory that
  they have just created. When the list cannot be loaded after a creation or after
  joining, `InventoriesSheet` says so, and the new inventory opens when the person tries
  again. No request that ends later takes them away from where they are.
- **Tabs.** Items, Places, Activity, Files and Inbox. Each tab has its own path. The
  bar with the tabs is at the bottom of a narrow window. In a wide one the tabs are in
  the top row until the person asks for the sidebar, which then stays in every inventory.
- **Account button.** In a narrow window every root has it. With one inventory it opens the
  settings, with several a list of them. Another inventory opens at the same tab.
- **Top row of a wide window.** `TabStack` draws it around its navigation stack, so the name of
  the inventory and the account button are at the same place on each page of each tab. The name
  opens the list of the inventories and stays during a selection, and the account button always
  opens the settings. A root adds its filter button or its plus with `WideRoot`, and `rootBar`
  uses the same view for a tab without a search. When the tabs are in the sidebar, both are at
  its top.
- **Search.** Items and Files have the title with the search field under it. When the
  list scrolls, the title goes away and the field moves up between the edge and the
  buttons, so it is always in sight. On an iPad on its side, the field is in the row of
  the tabs, and the tab is the title. A list on a later page has the
  bar of the system with the field under it. `ListPage` does all of this. It can also
  hold a row of chips below the field.
- **VoiceOver.** The items scroll under the field and the buttons. Of two elements at one
  place, VoiceOver takes the one that comes last in the order, which would be the item.
  `BelowBar` ends the list for VoiceOver where the bar begins, so a finger finds the
  field, and the order still starts with it. On iOS 26 the order starts with the items,
  whatever their priority is.
- **Wide window.** Only the size of the window counts, at any time: 700 points make it wide.
  An iPhone on its side stays narrow because it is low. Items, places and files are large
  square tiles there, `SquareTile`: three in a row in an upright window and four in one on its
  side. `FrameLayout.tileColumns` has the numbers for small and very large windows and for large
  text.
- **Page of an item.** It fills the window from every list. In a wide window its actions are at
  the leading edge, and the cross that closes it is alone at the trailing one. Escape closes
  it, too.
- **Scan button.** The root of Items has it for people who can write. A tap opens the
  camera, a long press a menu with the form as the second choice. When the bar with the
  tabs shrinks, the button moves down into its row. Files has the button to upload at the
  same place, which is the `corner` of `ListPage`.

### Routes

`Route` has a case for each page, sheet and cover of an open inventory, and `RouteView`
leads from the case to the screen. A screen gets the `Workspace` and what is in its
case, so another feature can open it without knowing it:

```swift
@Environment(\.open) private var open
@Environment(\.close) private var close

Button("Open") { open(.item(id: id)) }
```

- `open` adds a page after the one that calls it. In a row next to an open item it
  replaces this item. A sheet or a cover comes on top, and it goes away when it opens
  something itself.
- `close` leaves the page, sheet or cover. `dismiss` does nothing for an item next to
  its list.
- Both belong to the page that calls them. A request can end after the person has left
  its page, and then they do nothing. `open` also does nothing on a page that has a sheet
  or a cover over it.
- `\.openItem` is the ID of the item next to the list, for the mark in its row.
- `\.returns[tab]` changes when the person taps a tab whose root is in sight.
- A screen whose subject is gone (`Failure.missing`) shows `GonePage`.
- A review of scanned files is a page of the tab Inbox, from wherever it is opened.
- The message about work that has left its screen, such as a saved draft, goes to
  `Banners`, which is in the environment.

### Workspace

Every screen of an inventory gets it. It has the role (`canWrite`, `canManagePlaces`),
the `connection`, and the lists that several screens need: locations and areas, item
types, tags, sellers, custom fields, saved views and the number of Inbox entries.

- A screen loads with `.task(id: workspace.version)`. `reload()` changes the version. It
  is for a pull, a save and a finished upload.
- A screen that cannot load passes its failure to `missed(_:)`. When the network or the
  app comes back, the version changes.
- A list that cannot be loaded stays as it was. `placesFailure` and
  `customFieldsFailure` say so where a missing list would do harm.
- `customFields` is empty until `hasLoadedCustomFields` is true. A form that sends an item
  before that would delete the values of its custom fields.
- With one location, `hasSeveralLocations` is false, and no screen names the location.

### Data of an account

Everything that a feature writes to the device goes into a folder of `AccountFolders`.
`folder(_:of:in:)` makes it for `workspace.owner`. `location(_:of:in:)` only names it, for
a cache that makes its folder itself. `LocalCopy` keeps one value there as JSON.

- The folders are in `accounts` in Application Support and in Caches, one for each scope
  and account. The names are checksums, because an ID comes from a server. No backup
  has them.
- `Housekeeper` deletes the folders of all others at a sign-in, a sign-out, a change of
  the server and each start. A session that has ended (`Active.hasEnded`) deletes nothing,
  also at a start, because the same person may sign in again. Neither does a start that
  cannot read the Keychain.
- If the app ends while a sign-out waits for the server, the next start deletes the files:
  the store has the new scope before the server gets the request.
- A folder first moves to `accounts/removed` and is deleted there, so a screen that opens a
  file does not wait for the deletion. Each start deletes what is left in `removed`.
- Whoever still writes for an account that is gone gets no folder.
- The open tab and the paths are a `LocalCopy`, written when the app
  leaves the screen and taken once at the start. A path of another inventory is
  dropped, and only its tab stays. There is no `SceneStorage`, because the system
  decides where that is kept, and the app has one window.
- An open form is a file of its own, see [Item form](#item-form). It does not wait until
  the app leaves the screen, and it comes back with its inventory.
- A page can put a text of its own into this copy, such as its filters. It is a
  `KeptPage`, calls `open.keep(_:)` once, and finds the text in `open.kept` when it
  begins. Leaving the page drops the text.
- A session with `Active.isBorrowed` writes none of this. It has no Change server and no
  Sign out.

## Item list

`ItemList` is the model of a list, `Catalog` has its rows, and `CatalogQuery` in the core
is what it looks for. A query is written and read as the parameters of the server, so a
saved view or a report opens as `Route.items(query:)`.

- **Subject.** A list that opens for one place, type, seller, tag or for the archive keeps
  that: `ItemList.start`. Several conditions at once are filters that a person can
  remove.
- **In another page.** `ItemListContent` is the list without its head. Its `header` moves
  with the items.
- **Choosing one item.** `ItemPicker` is a sheet that gives back an item, or nil for "No
  value".
- **Forms.** Rows are a `List`, everything else a `LazyVGrid`. `ChosenShape` keeps the choice
  between rows and tiles, with one of its own for wide windows, which begin with tiles. An
  iPhone on its side has cards instead of rows. `ListPlace` keeps the place
  when one takes the turn of the other. In a `List`, only `ScrollViewReader` moves the
  rows, and only `anchor: .top` is exact. `ScrollPosition` does nothing there. The `List`
  of iOS 26 ends the app when the row is not there at that moment, so `RowScroll` looks
  first.
- **Place.** `ListSight` knows the items in sight without telling a view. All cells
  disappear when another page or tab covers the list, so the last ones in sight stay
  there. `ListPlace.held` is the item that the list was moved to. It counts as the first
  one until the person scrolls, or the list would move a bit further with each new form
  or width. The `List` of iOS 26 counts rows under the bar as in sight, so `RowScroll`
  looks there which cell is the first one below it. A `ScrollPosition` of iOS 26 does
  nothing when it goes to the item that it has already, so the grid needs the anchor of
  `scrollPosition(_:anchor:)` to keep that item at the top.
- **Groups.** The items are in groups by location and area unless the person turns that off in
  the filters. The server has no such order, so a list in groups loads all its items at once,
  and `PlaceOrder` sorts them. A list with more than 1,980 items, and a list of one area, stays
  in one piece. So does a list before the places are loaded. `PlacedList.groups` has the groups,
  and `rows` the same items in the order of the screen.
- **Width.** A window gets a new width, and the list gets the form for it, one after the
  other and in either order. In between, tiles of the wrong size are on the screen. So the
  grid goes back to its item at both, and `ListSight` counts nothing until the item is in
  sight. SwiftUI lays out the list several times in one frame then, and
  `onScrollVisibilityChange` loses reports for good, as does
  `onScrollTargetVisibilityChange`. So a view of its own in each cell reports, the
  `SightMark`, and all of them are renewed when the list is at rest.
- **Side.** SwiftUI can move a grid to the side by its margin when it scrolls to the top, and
  it does not tell that. `StraightScroll` takes the grid back.
- **Work per frame.** A row is drawn once while it is in sight. `ItemCell` compares what it
  shows, so a new page does not draw the rows around it again. No `@State` changes while
  the list moves. `HostedTests/ItemListTests.swift` counts this.
- **Icons.** `ItemType.symbol` has a system symbol for each icon of the server.

Other lists can use most of this, as the files do. `Pages` in `Design/` loads any rows page
by page, and `ListCourse` waits while somebody types and loads nothing twice. A model that is
a `PlacedList` gets `ListRows` and `ListGrid`, which keep the place.

## Files

The tab Files has all files of the inventory. `FileList` is its model, and `FileQuery` in the
core is what it looks for.

- **Forms.** `FileCell` is a file as a row, a card or a tile, in the tab and on the page of a
  place. The device keeps the choice
  apart from the one for items. A cell has several buttons: the file, the line with what
  it belongs to, and the menu.
- **Menu.** `Attachment.actions(others:canWrite:isInPlace:)` says what the menu has, for the
  tab and for the page of a place. `FileActs` does it, and `FileActsLayer` shows the questions
  and the forms.
- **Scan.** `FileActs` gives a review a key and keeps it until the server has answered. A second
  try after a lost answer opens the same review.
- **Edit.** `FileEditor` saves nothing before it has read the file, because a server up to
  version 0.10.0 deletes what a request leaves out. That server also keeps the kind of a file.
  The answer tells whether it did.
- **Uploads** from here belong to nothing. The tab shows all uploads of the inventory
  except backups.

## Selecting several

`Bulk/` handles changes to several items or files at once. The More button presents item
actions in a system dialog anchored to the button. On iOS 27 the software keyboard could
cover a menu opened from the bottom bar. `BulkTests` checks that the move action stays
visible and that the server can refuse one item while moving another.

- `Selection` has the IDs. `ListPage(selection:)` shows how many there are in its top row, and
  `ListRows(selection:)` lets the system select, also with two fingers. A grid draws a
  `SelectionMark`.
- `.selectionBar(_:isBusy:selectAll:actions:)` is the bar at the lower edge. In a narrow window
  it takes the place of the tabs. The system moves buttons of a bar into a menu when a text is
  too long, so the text in the middle gets smaller before that.
- `TagChangeSheet` gives back `TagChanges`: the tags to add and the tags to take away.
- `RefusalSheet` names the rows that stayed as they were.
- `Connection.change` in the core sends the IDs in parts of 100 and returns a `ChangeResult`. A part
  that fails ends the change, and the result still has what was done before.
- A list clears the selection when its query changes, and drops the rows that are gone after a
  reload. So an action never changes a row that is out of sight.

## Places

The tab Places has two forms, and `PlacesForm` decides which one: with one location its areas
are tiles, with several each location stands above the rows of its areas. In a wide window
areas are large tiles in both.

- **Route.** `Route.place(kind, id:)` opens the page of a location or an area from anywhere.
  `PlacePage` is its model. It keeps the open part and the search through a restart.
- **Totals.** `workspace.places.totals` has the number and the value of the items in use for
  each place. A screen calls `workspace.places.loadTotals(workspace)` in a task for
  `workspace.version`, and it has to be complete without them.
- **A place that is missing.** A link can lead to a place that is newer than the lists of the
  workspace. So `PlacePage.check` loads them once more before the page says that the place is
  gone.
- **Changes.** `PlaceEditLayer` shows the form for a `PlaceEdit`. Every change sends the whole
  record, because the server clears what is missing.
- **Deletion** always asks the server for `strategy=unlink`, so the items stay without an
  area. `workspace.places.deleted` has the places that this device has deleted. Every item
  list drops a filter for one of them.
- **Files.** `PlaceFiles` loads the files of a place page by page. They look and work like the
  ones of the tab Files, and name what else they belong to.

## Inbox

`InboxBoard` has one `InboxList` for each filter of the tab, and `BatchReview` is the model of the page
with what the server has found on scanned files.

- **Badge.** `Workspace.inboxCount` comes with the shared lists. The list without a filter tells its
  total, too, so the badge has the same number as the list.
- **Discarding a draft** takes its row away at once. When the server refuses it, the row comes back and a
  banner says why.
- **Names.** The server has no name for scanned files. Their row says when they came.
- **Waiting.** `BatchReview.follow` looks at the review every 2.5 seconds while the server reads the files.
  The page runs it in a `.task`, which ends when the page is out of sight or the app is in the background.
- **One choice for all.** The members of an inventory share the review and what is chosen in it, and the
  server makes the drafts of what is chosen at that moment. So `Connection.createDrafts(from:)` gets the
  review that the person has seen. It compares it with the present one before, and the new drafts with the
  choice after. Both can end with `Failure.batchChanged`, and then the page shows what is there now.
- **Late answers.** A switch moves before the server has the choice (`InstantSwitches`). An answer to a
  look from before that does not turn it back.

## Settings and account

`AppSettings` is the section with the theme, the language, the server, the privacy policy
and the version. Both apps use it, so it knows no inventory: an app says which server can
be changed, which page of the guide is its own, and what opens the pages. `chosenTheme()`
belongs to the root view of an app and applies the theme, which is in `UserDefaults`.

- **Person.** `HomeView` puts `Person` into the environment. It has the profile and the
  photo, so a new photo is in the account button, the settings and the account page at
  once. `Home.account` has the name, which comes from the session.
- **Pages.** `AccountPage` shows a list that a `PageLoader` gets from the server: the first
  load, a failure with Try again, and a pull. `Question` asks before something that cannot
  be taken back, and shows why it did not work.
- **Secrets on the screen.** The setup key, the backup codes and a new token are shown
  once, are only in memory, and disappear while the app is not in front
  (`hiddenInAppSwitcher()`). They are in sheets, because a tap on a tab takes its pages
  away, and `OncePage` has no way out but its button. `SecretRow` copies one with
  `UIPasteboard.setSecret`: it stays on this device and goes away after five minutes.
- **Copy of the data.** `CopyDownloads` brings the archive into a folder of the account,
  also while another page is open. Then the page asks where to put it, or a banner
  leads there. An archive without a place goes at the next start. The system moves the
  file with `fileMover`, and the app deletes what is left. A `fileExporter` would leave
  copies outside the folder of the account.

### Settings of an inventory

`Inventory/` has the settings of the open inventory, its members and the emails of the server.
`InventoryPart.shown(to:)` says what each role sees.

- **What the server answers.** `Home.changed(_:)` takes over the answer to a change, so every
  page knows it at once, and a list that was asked for before the change does not count.
  `Home.lost(_:)` takes an inventory away that the person has left or deleted, without
  asking the server. A sheet has to be closed first, because its page goes with the inventory.
- **Switches.** `InstantSwitches` saves each switch when it moves, one request after the other,
  and `InstantSwitch` shows it. When the server refuses, the switch goes back and says why.
  If the person has left the page by then, a banner says it.
- **Invitations.** The button of `InviteSheet` creates the invitation and opens the share sheet of
  iOS with the link. An invitation is for one person and for a day.
- **Emails.** The server keeps these settings for the account, although it wants to be asked in
  an inventory. A list of days that is blank goes back to the default with a bare `null`.

## App lock

Both apps have a PIN of their own. `AppLock` in the core has the rules, `LockKeeper` drives
them for the screens, and `LockGate` puts the lock in front of the app: `RootView` and
`AdminRootView` are inside of it.

- **Stored.** One Keychain item has a random salt, an HMAC of the PIN, the settings, the wrong
  tries and the end of a wait. Another one has the key. A state or a key that cannot be read
  keeps the app closed.
- **Tries.** `AppLock.check` stores a try before it looks at the PIN. So closing the app gives
  no try back, and a device that cannot store anything answers no PIN at all.
- **Time** is the one since the start of the device, with the time in which it slept. A change
  of the clock does not touch it. After a restart of the device a wait is at most its own
  length.
- **Before the first unlock** the content of `LockGate` does not exist: no request, no upload,
  no picture. When the app locks again, its views stay as they are.
- **The window.** `LockWindow` is a window of its own above everything in the app: sheets,
  questions, the camera, the viewer and the keyboard. It shows the lock screen, or a cover
  while the app is not in front of the person. While it is locked, the window of the app is
  invisible, takes no touch, and VoiceOver does not find it. The field that had the keyboard
  has it again after the unlock.
- **Away** begins when the app goes to the background. A question of the system, the
  notification center or a turn is not away, but the first two bring the cover. The prompt of
  Face ID that the app opens itself brings none.
- **Face ID and Touch ID.** `DeviceBiometrics` asks with the prompt and then reads a Keychain
  item that belongs to the faces and fingers of the moment in which the person turned it on.
  The system does not give this item to a new one. A match counts only while the app is on the
  screen.
- **Sign-out.** `Connections.whenForgotten` removes the lock as soon as the device has
  forgotten the session. "Forgot PIN?" does the same from the lock screen, which stays until
  the old session is gone. A session that ends by itself keeps the lock.
- **Under the lock.** `\.isLocked` in the environment is for what must not go on there. The
  camera rests, and the sign-in does not ask for the keyboard. A field that asks for it
  nevertheless does not get it.
- **Tests.** `LockSteps` has the steps for the UI tests. A Debug build with the argument
  `-inventario-pin` and a PIN starts as if somebody had set it before. A UI test can leave a
  PIN, so the scheme starts the app of the hosted tests with `-inventario-reset`. The Face ID
  of a simulator answers to `xcrun simctl spawn UDID notifyutil -p NAME`, where the name is
  `com.apple.BiometricKit_Sim.pearl.match` or `com.apple.BiometricKit_Sim.pearl.nomatch`.

## Item form

`FormPage` is the form for a new item, for a change and for a draft. `FormModel` drives it.
What it knows is an `ItemForm` in the core: the values, the files, two keys, and what the
server has said so far.

- **On the device.** Every change goes into `FormStore`, one folder for each open form with
  its values, its files, the open sections and the open sheet. It is deleted when the form
  is saved or discarded, and in no other case. So a form comes back after a restart, after
  the end of a session, and with its inventory after another one was open. When the
  app ends within two seconds after the form came back, three times in a row, the form stays
  closed, because it could be the reason. Its values stay on the device.
- **An update of the app** finds the forms of the version before. A new property of
  `ItemForm`, `FormValues` or `FormView` has to be optional.
- **A new item** is a draft first and an item then. The server makes one draft for
  `draftKey` and one item for `itemKey`, however often it gets them. Each step is on the disk
  before the next request. Without room for that, nothing is sent.
- **An answer that got lost.** The item may be there, so the values are locked, and "Try
  again" sends the same request. Only a refusal unlocks them. The rate limit is no refusal
  then, because it says nothing about the request before.
- **A change** goes the way of a new status: `Connection.rewrite` reads the record, compares
  the revision, and sends all of it back, also fields that this version does not know.
- **Somebody else** has changed the item or the draft: nothing is written. The form takes
  over their values, puts the changes of the person on top, says so, and names the fields
  that both have changed. The next Save writes. If the server has the values of the form
  already, the change was this one, and only its answer is missing.
- **Several pieces** have no warranty, and the server refuses a new quantity together with
  the end of the warranty. So the warranty goes in a request before that one. An item that is
  lent out or in service keeps both.
- **Files** go after the values, with the rules of the upload queue: a file whose answer got
  lost is looked for by its checksum first. A file that fails stays in the form.
- **Fields.** `FormRows` makes the rows. `FormModel.fieldOrder` has the way that Return and
  the buttons above the keyboard take. A field below the screen has no view, so
  `insists(on:)` waits until the form has scrolled there.
- **Problems.** `ItemForm.firstProblem` has their order. A text that typing on can still make
  valid is no mistake while the person is in the field. The message is a part of the row of
  its field, because the list keeps one row in sight and not two.
- **The buttons above the keyboard** are a bar of the form. A toolbar of the system for the
  keyboard floats over the list and hides the field that has the focus.
- **Recognition** starts by itself with the first photo or PDF of a new item without a name,
  once for each form, and it runs beside the form. `ScanCopies` makes the reduced copies
  for it. `ItemForm.use` puts a product into the form: only into fields that the person has
  not changed, which `ItemForm.written` knows. The field that has the keyboard shows its
  suggestion as an example and gets it when the person leaves it, so that no text appears
  between two keys. `isSuggested` marks a value until the person changes it.
- **Several products** open a list, unless the person is in a field or in another sheet. "Add
  all" sends the files and lets the server make a draft for each product. The draft key of
  the form is the key of that review, so a lost answer starts no second one.

## Layout of the app

`Sources/InventarioApp/` has a folder for each feature:

| Folder | Screens |
| --- | --- |
| `Start/`, `About/` | The server, the sign-in, the licenses |
| `Shell/` | The frame: inventories, tabs, routes, the workspace, sign-out |
| `Items/`, `Item/`, `Form/`, `Camera/` | The item list, an item, its form and the scan |
| `Bulk/` | Selecting several rows of a list and changing them together |
| `Places/`, `Care/`, `Files/`, `Inbox/`, `Viewer/` | The other tabs, and the pictures in full size |
| `Paper/`, `Reports/` | Labels and insurance, the values |
| `Inventory/`, `Organize/`, `Data/` | The settings of an inventory, its lists, Trash and backups |
| `Settings/`, `Account/`, `Lock/` | The settings of the person and of the app |
| `Uploads/` | The files on their way to the server |
| `Design/` | Parts that every feature uses |

When adding a screen, connect it to `Route` and `RouteView` in `Shell/` and
record its capability and evidence in [the parity catalog](../parity/README.md).
The release check rejects pending capabilities.

## Checks on a device

The tests cannot see some things. Try these on a real iPhone before a release.

**Printing.** Open an item and choose Print label. Print an A4 sheet on Avery
L7160 or a Letter sheet on Avery 5160, with one position skipped. Check that the
first position stays empty and the code fits the second label. Use matching
paper, since a printer can scale a sheet to another size. Scan the printed
code with the app and check that it opens the same item. Repeat with an area
label from Settings. Then open Reports and print an insurance report. Check
the photos, totals, inventory name, date and page numbers on the paper.

**A sign-in with a provider.** It needs a server with a provider, for example single
sign-on. Go through each of these:

1. Tap "Continue with …" and "Cancel" in the question of iOS. The screen says that the
   sign-in was canceled.
2. Tap it again, tap "Continue", and close the sheet. The screen says the same.
3. Tap it again and sign in at the provider. On a server with automatic return,
   the sheet closes and the app signs in without a tap. Repeat on v0.12.0 or earlier
   and tap "Open Inventario" on the last page to return to the app.
4. Do the same with an account that has a second step in Inventario. The app asks for
   the code after the sheet has closed.
5. Sign in with a password. Open Account, then Connected accounts. Tap Connect next
   to an available provider. Complete the visit. If the server shows Open Inventario,
   tap it. Check that the provider now shows the email used there. Go back and check
   the provider name on the account page.
6. Open Connected accounts again. Tap Disconnect, cancel, then repeat and confirm.
   Check that the provider is available again. Keep another sign-in method throughout
   the check. A borrowed account should offer neither action.
7. With VoiceOver hints turned off, use the Buttons rotor to find Connect and
   Disconnect. Each button should name its provider even when you skip the rest
   of the row. Move to the connected address. VoiceOver should read the localized
   email label followed by the full address.

For a simulator, a server and a provider on the same Mac are enough. The provider for
the web tests, `npm run oauth-stub` in `e2e/`, works, but it has no page of its own:
every person is let in at once. `docker-compose.e2e-oauth.yaml` lists the settings of
the server.

### Before a tag

Use disposable accounts and record the devices, system versions, build number,
results and any skipped steps in the release pull request.

- **Camera and documents.** Run the [camera checks](#camera-checks-on-a-device).
  Connect to a server with a recognition provider, scan a sample item and check
  that you can review and correct the suggestions before saving.
- **Printing.** Print a sheet of labels and an insurance report. Scan one of
  the printed codes in Inventario. The matching item should open. Check the
  page breaks, photos and totals against the report preview.
- **Uploads.** Add five photos to an item and lock the phone immediately.
  Verify progress, then unlock and check that each photo arrived once. Repeat
  with airplane mode on during the wait and restore connectivity. Cancel from
  the progress display, then retry or reopen the app and check for duplicates.
- **Lock.** In each app set a PIN, enable Face ID and open a sheet. The app
  switcher must hide its contents. Unlock with Face ID. On a dedicated test
  device, change enrollment and confirm the new enrollment cannot open the app
  until you unlock with the PIN and set up biometrics again.
- **Providers.** Use a real provider for the sign-in checks above. Sign in
  with a password, connect a provider in Account, check its email and use it
  on the next sign-in. Keep a working alternative before disconnecting.
- **Network.** Connect to a local server after a fresh install and refuse
  local network access. The app must explain the failure. Allow access in
  Settings and check that it connects. For a server using a private certificate
  authority, confirm the app rejects an untrusted chain and works on a test
  device that already trusts the issuing authority.
- **VoiceOver.** Connect, sign in, find an item, view a photo, add an item
  with a photo, lend it and sign out. In Admin, sign in, open a tenant and
  a user, then sign out. Check that the Users list reads the address with
  the name and that the user page reads it separately with the email label.
  Check names, focus order and announcements on both paths, including errors.
- **iPad.** Use a keyboard to search, switch tabs and open a new item. Type a
  name and resize the window in Split View. The draft must keep the name.
  Rotate with an item open and check that it stays open. Repeat the main
  paths on iPadOS 26. On an A12 iPad if available, scroll the wide item list,
  page through photos and take ten shots. Check for stalls, missing shots and
  lost edits.

## Release

Both apps share `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in
[`version.xcconfig`](version.xcconfig). Use three numbers for the version
and a positive integer greater than every earlier Apple build for the build
number. Update [the release notes](RELEASE.md). Run the device checks above.

1. From the repository root run
   `python3 apps/parity/tools/parity.py check --release apple`. Resolve every
   pending entry and use the complete Apple phase before tagging.
2. Run the Apple workflow with **Check and archive both apps without creating
   a release** selected. It checks the proposed tag and parity, tests both apps
   against the first release in `tools/fixture.txt` on iOS 26 and 27 and uploads
   `inventario-apple-release`. Download the artifact and run
   `shasum -a 256 -c SHA256SUMS` in the folder with the four ZIPs.
3. The owner tags the verified commit `apple/v<MARKETING_VERSION>`. A push of
   that tag repeats the checks and publishes the files to GitHub. The server
   keeps the latest release. For a local packaging run, use `tools/archive.sh`
   in this folder. Its output goes to `build/release-v<version>-<build>/`.
   The unsigned archives cannot be installed on devices. The simulator apps
   use ad hoc signatures for the Keychain.

### TestFlight and App Store Connect

The owner carries out the following steps with an Apple Developer account.
CI has no Apple signing identity and uploads nothing to Apple.

1. For the first build, create separate app records for
   `uk.vojt.denis.inventario` and `uk.vojt.denis.inventario.admin`. Answer
   App Privacy, age rating and export compliance for each app. Review the
   build's use of HTTPS and standard cryptography. Use each app's public
   privacy link above after verifying that the guide is live.
2. At the tag, set the team in [Local.xcconfig](#signing), run
   `tools/generate.sh` and open the project. For each of the Inventario and
   InventarioAdmin schemes choose a generic iOS device, check the version,
   build and team and choose Product → Archive. Upload the signed build from
   Organizer to App Store Connect, or export it and use Transporter.
3. Add internal testers in TestFlight. For external testing, describe what to
   test and submit the build for beta review. Distribute Inventario Admin
   through TestFlight first.
4. For App Review, provide a reachable server address and a dedicated review
   account for the app under review. Explain that users choose their own
   server, which determines the sign-in providers. In Inventario, direct
   reviewers to Settings → Delete account. Give the admin app a
   separate test environment with sample tenants.

## Accessibility audits

Run `tools/test.sh --audit` for both apps, or add `--only iphone` or `--only ipad` to choose a device.
Use the same simulator and server options as for `--ui`. As with other UI tests, use a dedicated
simulator. Test launches clear the app's local state. Xcode runs every audit type
in light and dark appearances, at the default and largest accessibility text sizes. The script restores
both simulator settings. If XCTest times out while inspecting a screen
(audit error -56 on iPadOS 26), the test logs the timeout and repeats only
the unfinished check once. Any reported issues still fail the test, as does a
second timeout. A test that fails runs one more time from a new launch, as the
other UI tests do, because XCTest can lose a tap or single labels on a slow Mac.
The script names each test that needed its second try. An issue that shows up
both times fails the run. Inspect the named scenes in `build/results/screenshots/` and the audit
diagnostics in the result bundles. The scheduled build checks both apps and the iOS 26 lane runs
the same audits.

At the largest text size on iPhone, the audit also checks Czech and Russian
text in Places, Files and an empty Inbox. To reproduce the narrowest layout,
run it on an iPhone SE (3rd generation). The location total should wrap
below the icon. Scroll the filter row sideways to see the full Tags and All
files labels. The Inbox heading should wrap without an ellipsis, and the
space above it should have no VoiceOver stop.

On iPad the system replaces the five floating tab labels during a text size
change. The tests audit the tab bar in portrait, then open the sidebar in
landscape for Dynamic Type. On iPadOS 26, also check clipping in the
sidebar because either check can resize the floating tabs and hang UIKit.
On iPadOS 27, check clipping with the portrait tab bar. The system sidebar
wraps the final letter of Places to a new line at maximum size. The entire
label is visible, but XCTest reports it as clipped at both starting sizes.
Keep the sidebar capture and its Dynamic Type check.
The tile check starts from a new launch after the list audit on iPad.
On iPadOS 26 and 27, reopen Activity, Files and Inbox in landscape before the
sidebar pass and verify that the same row is reachable. Return to portrait
with a fresh launch. Rotating a live tab during these audits can leave
XCTest waiting a minute for each subsequent action.
The system builds the header of the sidebar again for another text size, so XCTest
reports its two views as lost. The audit leaves out at most these two when they have
no frame, and `InventoryButtonTests` measures the name of the inventory in every size.
Each page keeps a picture before resizing and a separate one with the sidebar
open. The item and photo checks start from separate launches so that the
viewer opens at the chosen size. On iPadOS 26, open the item photo from
a landscape launch where all five tabs fit. The full-screen viewer covers
the tabs, but resizing them twice can stall UIKit. Request clipping and
Dynamic Type together on this screen. On iPhone with iOS 26, use the same
single resize for the viewer, Places, the area, Activity and Inbox. Two
consecutive resizes sometimes lose the entire group of labels. Keep both
audit types and measure the viewer title, area subtitle and filter buttons
on separate launches at default and maximum size on both device types.

Even a single resize can lose individual labels on iOS 26 phones. For
Dynamic Type only, match the measured heights of the four Activity buttons
and Next 30 days at default size. At maximum size, match Upcoming and
Next 30 days, both lines of the Wide photo title, the Kitchen subtitle
and Fridge. The tests measure the viewer header, subtitle, item row,
four buttons and filter across separate launches. Clipping and contrast
checks still apply.

On iOS 26 phones, the same resize can lose both lines of the photo title
at the default size. At maximum size it can also lose the Flat, Living room
and Kitchen labels and totals, or the All and Drafts filters and the Fridge
review entry in Inbox. The exceptions match the measured elements only.
The tests compare each row and filter at both sizes on separate launches.

On iPhone 17 with iOS 26, use dark mode and the largest text size. Open
Camera from the sample inventory, scroll to Photos and documents, and
open the second photo. The viewer must open and dismiss back to the same
tile. A lazy grid could keep measuring the first row as it entered the
screen. The item page now lays out up to ten photos directly on iOS 26.
Larger sets still load thumbnails as their rows approach the screen.

End the landscape viewer on iPadOS 26 and each sample camera session on
iPhone before rotating to portrait for the next launch. Check the Czech
and Russian camera controls in landscape.

On iPadOS 26, launch in landscape and open the form with Command-N from the
sidebar to keep the floating tabs out of the picture behind the sheet.
At maximum text size the first key can be lost even on a fresh launch.
Send Escape on the root list before opening the sidebar for the audit.
The separate keyboard test keeps the first shortcut on a cold launch.
Wait for the sidebar close button to settle before sending Command-N
once. Check clipping and Dynamic Type in one pass so a second resize
cannot replace the lower captions between checks.
On iPadOS 27, check contrast and clipping in the portrait form. At default
size, open a fresh landscape form with Command-N for the Dynamic Type
pass. Rotating the open form can replace its lower labels just before
XCTest measures them.
The lock test checks that the PIN screen appears on return, then
relaunches without resetting the app to audit the PIN screen on its own.

On iPadOS 26 a row keeps the focus of its own button. A second focus target
could outlive the row when rotation changed a list to a grid. The keyboard
tests rotate with both an open form and a selection. On iPadOS 26, when
XCTest replaces a running app it can lose the first synthesized key.
Start that case with Escape at the root of the list, where no sheet is open.
A cold launch in the tab test receives Command-2 immediately.

In the large text warranty test on iPadOS 27.2, the first synthesized key
could also get lost when XCTest reported that the app had stopped. Send
Escape on the root list before opening Reports in that test. Send each
shortcut once.

At maximum size on iPad mini the floating tabs can scroll.
When Inbox is offscreen, the audit selects it in landscape and returns to
portrait for the screenshot and the first checks.

On iOS 26 and iPadOS 26, Activity, Inbox and the place page put the filters
in a separate inset below the large title. This keeps the top edge of the
list from blurring the title or subtitle. On iOS 27 the place page also uses
the inset at accessibility sizes. On both versions the count and address
sit above the picker at accessibility sizes. The navigation bar can
collapse to a small title even at rest.
Check G14, G17 and G13-area at rest as well as after scrolling.

On iPhone the tab bar can fade rows in Items, item details, Places, Activity,
Settings and Account. On iOS 26 the fixed Connect and Sign in buttons can
also fade the last visible caption, including Server address on iPhone SE
and Create account on iPad mini at maximum size.
If XCTest reports low contrast on a known label in that strip,
the test scrolls it clear of the bar and repeats the contrast
check. In Activity the first drag can shrink the tab bar without moving
the row. In Account the Edit profile hint can span several lines.
Drag once more only if the text is still under the fade, then
check its original label, position and contrast. The overdue date must
match the one shown before scrolling.
On iPad at accessibility sizes the form has 44 extra points to let
the last link scroll clear. The test swipes up from Forgot password to
avoid dragging inside the password field. The same check applies to Notes and Model at the bottom of the New item
sheet on iPad. In a narrow window the account list has room to scroll
the last hint clear of the fade above the tabs. A missing label, a changed label or a label that is still covered
fails the test. The additional capture ends in `-contrast`.

In a wide window, keep the two account links in the sign-in form at every
text size. Moving them into the footer as the text shrinks replaces both
buttons during the audit. In a narrow window the links fit below Sign in
at regular sizes in portrait. The form gives their labels room to wrap.

On iPhone SE at maximum size, the first tile can extend below the window.
Check the title and search field at the top, scroll the whole tile into the
window and capture `G04-first-tile`. Return to the top for the tile audit.
Recheck the location and service labels that reach the fade. In Files,
the same check applies to Bicycle in the garden under the upload button
when its last line reaches the tab bar.

The item list uses four items, including the long camera name and both service
and warranty marks. The Kitchen list has exactly the one item counted in its
heading. This keeps the sample visible while the cards grow. Hosted tests also
measure how the same long name wraps on a wide card and in the narrowed row
beside an open item. The search test checks the clear button's 44-point target.

On iPad the system fade can cover the text document's size at the bottom of the
camera item. The contrast exclusion requires the exact detail label and a frame
ending within four points of the bottom edge. In Places the last area, Attic,
can move below the window when the rows stack. Only its static label at the
default size is exempt from the Dynamic Type check on iPad and iPhone. The test scrolls to the
area and checks its frame at both launch sizes.

On iPadOS 26, the Organize heading can move out of the short landscape
window when the Inventory rows stack. Only that heading at the default
size is exempt from the Dynamic Type check there. A hosted test measures
it at every larger size.

On the Account page the icons move above the text as the rows grow.
XCTest loses the two labels of each row that moves below the window. The
default-size Dynamic Type exception matches only the specific titles and
descriptions of Connected accounts (when present), Devices, Sign-in history,
Access tokens and Copy of my data on iPad. On iPhone it matches Change password,
Connected accounts, Devices and Sign-in history, including the descriptions of
the last two. On iOS 26 it also matches the Access tokens title.
The test scrolls to each button and measures its height at both sizes. All
checks still apply to the buttons and to the labels at the largest size.

The toolbar button keeps its action as its accessibility label and has a
large content viewer. When the button shows initials, it exposes them as
its value. The Inbox audit checks both the label and the initials on the
same button. XCTest sometimes treats
the initials as running text on the toolbar. Their actual contrast against the badge is 7.17:1
in light mode and 7.69:1 in dark mode. The audit handler disregards contrast and Dynamic Type
warnings only at the bounds of that named button. After scrolling, measure
the button again before the combined iOS 26 text pass. Compare all four
edges to within a millionth of a point because XCTest can report a
44-point height as 44.00000000000001.

After switching to tiles on iPhone, XCTest can report a second “Items” label over
the first two thumbnails. The captured area contains only the pictures. The contrast
check ignores that duplicate between the measured heading and the tab bar. It still
checks the visible heading and the tab label.

For the file tiles named “Frame number” and “Invoice of the shop.pdf”, XCTest includes
the whole square preview in the contrast sample for the caption. The caption sits
below it. Its contrast is 20.05:1 in light mode and 17.98:1 in dark mode. Only
contrast findings on these two file names with the combined bounds are excluded.

File tiles grow to show the full name at every text size. Hosted tests measure
wrapping across all Dynamic Type sizes. The Files audit uses the six original
samples at both text sizes, including all four long names. On iOS 26 the next
row of repeated PDFs sits behind the upload button and the tab bar fade.
The search test includes all 44 extra PDFs for pagination and checks the full
spoken names of the four long files.

On iPhone with iOS 26 at maximum size, keep the new item form in portrait
and request clipping and Dynamic Type together. A second resize can lose
the photo button, Item type and Other together. On iPhone SE the bottom edge
of the screen cuts through the Item type caption. If the fade fails contrast,
scroll that caption into view, check its position and audit its contrast again.
The lock test scrolls up from Change PIN to the delay picker. The Touch ID
explanation between them can fill a screen on its own. On return, wait
for the middle key to finish appearing. The app switcher cover can still
overlap that key when XCTest first finds the title on iOS 26.

At the default size, the new item form runs the Dynamic Type audit
in landscape. In portrait, SwiftUI can recycle the lower rows as the captions
grow, before XCTest can inspect them. All other checks run in portrait.
When the Item type and Quantity row stacks in landscape, it moves beneath
the sheet. Only Dynamic Type warnings for the static Item type, Other and
Quantity labels on iPhone are excluded. On iPad the next section moves out of
view instead. The corresponding exclusion covers only its static Brand, Model
and Notes labels. Hosted tests measure the growth of
the type picker and the Quantity, Brand, Model and Notes captions.
The UI test moves focus through Quantity, Brand, Model, Serial number and Notes
and checks each frame.

On iOS and iPadOS 26, end the previous inventory app session before each
audit test restores portrait. On iPad the form and viewer can immediately
request landscape. Replacing the app during either rotation can crash
SpringBoard and leave later tests in portrait. After rotation, wait for
the sidebar button and the Inbox tab coming out of the overflow menu to
settle inside the window before checking whether they can be tapped.
The frame can stop moving while the control still fades in. Wait for
matching images before tapping it and before auditing the account page.

On iPhone with iOS 26, check clipping and Dynamic Type together in
Settings. After two resizes XCTest can lose the element it reports.
Measure the account row on separate launches at default and maximum
text sizes to check that it grows when the picture moves above the text.
On iOS and iPadOS 26, relaunch with the same test data before opening
Inbox so the Activity and Files resizes do not affect its measurements.
On iPad, use a single text pass for Places and Inbox after opening the sidebar.
A second resize can lose the entire group of sidebar and filter labels.
The Inbox audit also checks the filter height on separate launches.

On iPad the admin sidebar uses the selected tab as its title so that the
account and sidebar buttons leave enough space for the text. At maximum
size on iOS 26, XCTest can flag the empty Search prompt on both devices
and the Tenants title in the iPad sidebar as clipped. The captures show
the full text on iPhone 17 and iPad mini. The test checks the two frames
and their separation. Only the matching sidebar title and empty field
at those dimensions or larger are exempt from the clipping check.

On the tenant page, the Suspend tenant and Delete tenant buttons move off the first screen as
the text grows. The default-size Dynamic Type audit loses track of them. The test scrolls to
both buttons, checks that their frames fit the screen and requires at least 64 points of
height at the largest size. The largest-size audit still checks both actions.

On iPhone the item list with and without groups, the tiles, area, files and account pages can scroll behind the bottom tab bar.
XCTest sometimes samples the bar instead of the row background. The contrast check
excludes unnamed static text nodes and file captions centered behind the measured
bar on those screens. It keeps the tab titles, controls and text in the visible part of the list.

At maximum size the Quantity label can sit under the bottom fade of the new item
sheet. Only its contrast warning within four points of the bottom edge is excluded.
The test then focuses Quantity, checks its position and captures `G12-quantity`.

VoiceOver should read each item and its state together. The Actions rotor offers the menu
commands for items, places, files, service records, activities and drafts. Lists also expose
their swipe actions. Check that viewers have no editing actions and selecting files only
changes the selection. The photo viewer supports zoom actions,
and the lock announces only the number of digits. With Reduce Transparency or Increase Contrast,
the viewer puts a black background behind its controls. On iOS 26, the camera button stays above
the minimized tab bar because the bar can intercept touches beside it.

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
