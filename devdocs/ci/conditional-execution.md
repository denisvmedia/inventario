# CI conditional execution

This document explains how Inventario's CI workflows decide which jobs run on
a pull request and which are skipped. The rules and rationale live here; the
machine-readable form lives in `.github/filters.yml`.

## Why this exists

Most of our PRs touch a single ecosystem. A frontend-only PR doesn't need to
re-run the Postgres bootstrap suite; a backend-only PR doesn't need to
rebuild the React bundle, run Lighthouse, or spin up Firefox and Webkit
Playwright lanes; a README fix doesn't need any of it. Running the full
matrix every time costs developer wait, CI minutes, and ghcr storage churn
without adding signal.

The existing backend and web checks run on eligible pushes to `master` and
backend release tags (`v*`). A push that only changes files of the Android or
the Apple apps skips those workflows; each platform has a standalone workflow.
Android releases use `android/v*` and run the Android workflow.

## How it works

1. `.github/filters.yml` defines named filters (`go`, `frontend`, `e2e`,
   `image_inputs`, etc.). Each filter is a list of path globs.
2. Each PR-event workflow has a `changes` job that runs `dorny/paths-filter@v4`
   against that file and exposes the result as job outputs. The filter diffs
   with git (`token: ''`), not with the pull request files API, which would
   spend the repository's hourly request budget
   ([GitHub API budget](github-api-budget.md)). Its `base` is the first
   parent of the merge commit the run checked out, found by
   `.github/actions/pr-merge-base`: the base commit GitHub merged the pull
   request onto, so the diff lists the same files as the API.
   `github.event.pull_request.base.sha` is not a substitute; it can be days
   behind the base branch, and a diff against it adds every base change in
   between. On push events the action outputs nothing and paths-filter keeps
   its push behavior.
3. Every existing job in the workflow gains a `needs: changes` dependency and
   an `if:` predicate of the form:

   ```yaml
   if: >-
     github.event_name != 'pull_request' ||
     needs.changes.outputs.<ecosystem> == 'true' ||
     needs.changes.outputs.ci == 'true'
   ```

   The first clause runs the job on pushes that pass the workflow's event
   filters. The third clause reruns the backend and web pipeline when a PR
   edits their workflows, shared actions, or this filter file.
4. A job that evaluates to `false` in its `if:` is reported as `success`
   (skipped) by GitHub. It does not block merges.
5. A **matrix** job is the exception, and it matters for branch protection.
   The matrix expands only when the job runs, so a matrix job that skips
   reports one check run under its unexpanded name, the literal string
   `E2E Tests (${{ matrix.browser }})`, rather than `E2E Tests (chromium)`.
   A required context that sometimes does not exist stays "Expected — waiting
   for status" and blocks the merge forever, so a matrix job meant to be
   required has to run and decide inside its steps. `e2e-tests-linux` in
   `docker.yml` does that: its first step reads the result of the build and
   manifest jobs it needs and either runs the suite, reports green because the
   diff builds no image, or fails because the build did.

## Filter quick-reference

| Filter             | Triggers when …                                                                                                                                          |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `go`               | Any path under `go/**`, plus `cmd/**`, `.golangci.yml`, `Makefile`, `.goreleaser.yaml`                                                                   |
| `go_swagger`       | Any path under `go/**` or `Makefile`. Intentionally as broad as `go` plus `Makefile` — `swag init` walks transitively imported packages, so narrowing risks silently missing drift cases. |
| `go_schema_plan`   | `go/models/**`, `go/schema/**`, `go/go.mod`, `ptah.yaml` — the inputs to the migration plan Ptah builds and the state it is compared against. Gates `migration-plan.yml` |
| `go_migrations`    | `go/schema/migrations/_sqldata/**` and `.github/scripts/previous-release-compat.sh`. Gates `previous-release-compat.yml` |
| `frontend`         | Any `frontend/**`, `Makefile`                                                                                                                            |
| `changelog`        | `CHANGELOG.md` alone. Gates the `changelog` job of `frontend-test.yml`, which runs the CHANGELOG.md guard of the What's new page when no other frontend input changed. The file is in neither `frontend` nor `image_inputs`: what a change to it alone can break is the parse. New entries go in `changelog.d/`, which the build does not read |
| `deployment_guide` | `DEPLOYMENT.md` alone. Gates `go-test.yml`, whose `go/cmd/inventario/initconfig` test checks the config.yaml example in the file against the keys the config reader accepts |
| `oauth_return_vectors` | `apps/parity/vectors/oauth-return.json` alone. Gates `go-test.yml`, whose `go/services/oauth` test checks that the server names itself in a sign-in the way the mobile apps read it |
| `frontend_codegen` | The codegen script, `frontend/package*.json`, `frontend/src/types/api.d.ts`, plus any Go file or `Makefile` (Go drives `swagger.json`, the codegen input) |
| `frontend_i18n`    | `frontend/src/**`, `frontend/i18next.config.ts`, `frontend/scripts/i18n-check.mjs`, `frontend/package*.json`                                            |
| `e2e`              | `e2e/**` or `docker-compose.e2e.yaml`                                                                                                                    |
| `image_inputs`     | Anything that makes a fresh Docker image necessary or that a lane testing the image (the e2e, kind and Helm kind lanes of `docker.yml`) needs an image for: `Dockerfile`, `.dockerignore`, `docker-compose*.yaml`, `go/**`, `frontend/**`, `scripts/**`, `init-scripts/**`, `Makefile`, `.goreleaser.yaml`, `e2e/**`, `k8s/dev/**` |
| `helm_kind`        | `Dockerfile`, `go/**`, `helm/**`, `infra/argocd/**`, `infra/helm-overlays/**`, `.github/scripts/preview-manifests.py`: what the Helm kind lane of `docker.yml` installs into kind. Gates that lane on pull requests together with `ci`; the image itself is built whenever `image_inputs` or `ci` matches |
| `markdown`         | Any `**/*.md`, plus the linter's own config (`.markdownlint.jsonc`, `.markdownlint-cli2.jsonc`), `.github/scripts/changelog-assemble.sh` and `.github/scripts/readme-translations.sh`. Gates `markdown-lint.yml`, which also runs the changelog fragment check and the README translation check |
| `ci`               | Shared actions, `.github/filters.yml`, `mise.toml`, and workflows other than `android.yml`, `apple.yml`, `apple-gallery.yml` and `mobile-parity.yml`              |

Markdown-only diffs at the repository root (e.g. `README.md`) match only the
`markdown` filter, so the markdown-lint workflow is the only PR-gated job
that runs. A markdown change *inside* a tracked subtree (`go/README.md`,
`frontend/CONTRIBUTING.md`) matches both `markdown` and that ecosystem's
filter, so the ecosystem's checks run alongside the markdown lint — a
deliberate tradeoff to avoid the fragility of composing negation patterns
under `dorny/paths-filter`'s default semantics.

## Decision table — representative PR scenarios

| PR diff                              | Jobs that run                                                                                                                                                                              |
| ------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `CHANGELOG.md` only                  | `markdown-lint` and the `changelog` job of `frontend-test` (the CHANGELOG.md guard alone) |
| A changelog fragment only (`changelog.d/*.md`) | `markdown-lint` only: markdownlint skips the fragment, and the step after it runs `.github/scripts/changelog-assemble.sh --check` |
| Root markdown only (`README.md`)     | `markdown-lint` only; its README translation check fails until `README.cs.md` and `README.ru.md` record the new `README.md`. The 13 ecosystem-gated workflows skip; the narrowly-filtered ones (helm-lint, cli-integration-test, smoke tests, release dry-run, renovate-config) also skip          |
| `DEPLOYMENT.md` only                 | `markdown-lint` and `go-test` (a test checks the file's config.yaml example) |
| Backend only (`go/**`)               | `go-test`, `go-test-postgres`, `go-lint`, `go-swagger-docs`, `frontend-codegen` (Go drives swagger.json), `frontend-embed-smoke-test`, `docker.yml` with `e2e-tests-linux[chromium]`, the kind smoke test and the Helm kind smoke test; Firefox + macOS-webkit + the other frontend-* workflows skip |
| Model annotations or the migration chain (`go/models/**`, `go/schema/**`) | `migration-plan` on top of the backend set — it posts the schema delta against a base-state database and fails on a destructive one unless the PR carries the `allow-destructive` label |
| A migration (`go/schema/migrations/_sqldata/**`) | `previous-release-compat` on top of the two rows above — it runs the previous release's registry tests against the new schema and fails on a test the change breaks unless the PR carries the `breaks-previous-release` label |
| Frontend code only (e.g. `frontend/src/App.tsx`) | `frontend-test`, `frontend-lint`, `frontend-i18n`, `frontend-lhci`, `frontend-size`, `frontend-embed-smoke-test`, `docker.yml` with the full e2e matrix. `frontend-codegen` skips because no codegen driver changed |
| Frontend codegen driver only (`frontend/scripts/codegen.mjs`) | `frontend-codegen`, plus (via `frontend/**`) `frontend-test`, `frontend-lint`, `frontend-lhci`, `frontend-size`, `frontend-embed-smoke-test`, and `docker.yml` with the full e2e matrix. `frontend-i18n` skips because no i18n input changed |
| E2E only (`e2e/**`)                  | `docker.yml` (`e2e/**` is in `image_inputs` so a fresh image is built) with the full e2e matrix                                                                                             |
| Helm only (`helm/**`)                | `helm-lint`, `docker.yml` (a preview needs the `sha-<7>` image) with the kind smoke test, `e2e-tests-linux[chromium]` and the Helm kind smoke test                                       |
| Preview manifests only (`infra/argocd/**`, `infra/helm-overlays/**`) | `helm-lint` (the AppProject kind check), `docker.yml` (a preview needs the `sha-<7>` image) with the kind smoke test, `e2e-tests-linux[chromium]` and the Helm kind smoke test (Pod Security of the preview renders) |
| Dockerfile / compose / scripts / init-scripts | `docker.yml` with the kind smoke test and e2e-tests-linux[chromium] (webkit + firefox skip unless the change is also frontend/e2e; the Helm kind smoke test runs for `Dockerfile`), `docker-compose-smoke-test` |
| `k8s/dev/**` only                    | `docker.yml` with the kind smoke test and `e2e-tests-linux[chromium]`                                                                                                                      |
| `renovate.json` only                 | `renovate-config-validation`                                                                                                                                                              |
| Shared CI workflow or action edit | Full backend and web pipeline (the `ci` filter forces it)                                                                                                                                                  |
| Backend or web push to `master`, or a `v*` tag | Existing backend and web integration workflows                                                                                                                                      |

## Mobile parity

- `mobile-parity.yml` compares the Android and the Apple apps with the catalog
  in [`apps/parity`](../../apps/parity/README.md) on every pull request and every
  push to `master`. It has no path filter, because a change of the server alone
  can break what the catalog says. It needs a checkout and Python, and builds
  nothing.
- Its nightly job asks GitHub whether the issues of pending entries are still
  open.
- It compares the ids of the catalog with the commit before the change, so an
  entry that goes away has to be recorded.
- A push to `master` that changes only `apps/parity/**` or `mobile-parity.yml`
  skips the backend and web workflows through `paths-ignore`. On a pull
  request the `ci` filter leaves `mobile-parity.yml` out.
- The unit tests of both apps read `apps/parity/vectors/**`, so a change there
  also runs `android.yml` and `apple.yml` with the published backend. So does a
  change of `apps/parity/tools/oracle.py`, which checks the server after the UI
  tests of both apps. A Go test reads `oauth-return.json` too, so a pull request
  that changes that file runs `go-test.yml`. When only the values of one app
  change in `vectors/manifest.json` or `scenarios.toml`, the router skips the
  jobs of the other one.

## Android build and release

- Android source and build changes run Android unit tests, lint, packaging,
  and an emulator smoke test with the published compatible backend. The
  backend and web workflows still report any required PR checks through
  their existing change gates, without building images or running suites.
- Changes to a server implementation used by the app, or its OpenAPI
  operations and referenced schemas, run the Android smoke test with that
  revision of the server. Unrelated Go, web, and OpenAPI changes skip the
  Android build. The path prefilter in `android.yml` and
  `apps/parity/tools/route_ci.py` define that boundary. The router reads the
  server sources from the prefilter and the operations from the app's code, and
  answers yes when it cannot compute the answer.
- `android/v*` tags build and publish Android artifacts. Backend version
  discovery only considers root `v*` tags.

## Apple build

- `apple.yml` starts on pull requests and pushes to `master` that match its path
  prefilter. As for Android, the job `changes` then asks
  `apps/parity/tools/route_ci.py` whether the change concerns the apps and
  whether it changes the server they use. The other jobs are skipped when it does
  not, for example for a change of `apps/apple/README.md`.
- The jobs with tests run on GitHub's `xcode-27` image and select Xcode 27.2,
  because the default Xcode of the image is another version. `checks` runs
  SwiftLint and the core tests. `device` runs the unit and UI tests of each app,
  once on an iPhone and once on an iPad simulator. Each of the four has a runner
  of its own: two simulators on one runner slow each other down until a UI test
  gives up, and the UI tests of both apps take too long for one job. All
  jobs call `apps/apple/tools/test.sh`, which runs the same checks on a
  developer's Mac.
- A push to `master` runs `checks` and one of the four, the inventory app on the
  iPhone. Its pull request has run them all, so this is for two changes that do
  not fit together, and there are few macOS runners for the pull requests that
  wait. The night runs the rest.
- On routed pull requests the `ui` matrix gives each device 20 minutes for
  S01 and S02 against its own seeded server. A later sign-in cannot satisfy
  the password check. Both tests and the four named screenshots must pass.
  These jobs run alongside the complete `device` matrix.
- `ui` and `device` test with the pinned release listed first in
  `apps/apple/tools/fixture.txt`. When the change concerns the server, the job
  `server` builds it once for macOS on an Ubuntu runner, and all jobs use that
  one. The prefilter names the Go files behind the few operations that the Apple
  apps call, and grows with them; `test_route_ci.py` fails when a handler is
  missing. A pull request for another part of the backend starts no macOS runner.
- A run that tested nothing fails: `test.sh` wants a test that passed in each
  target and for each scenario that is done on Apple, and `apps/parity/tools/oracle.py`
  looks at the state that the scenarios leave on the server. Every start is a new
  server, so nothing is left from another run.
- Each push to `master` has a concurrency group of its own. A push is compared
  only with the commit before it, so no newer push may cancel its run.
- At 02:00 UTC, and on a manual run with the default inputs, `device` runs with
  the server of `master` and with the other releases in `fixture.txt`, and `ios26`
  runs each device on iOS 26 in a job of its own. No image has that runtime next to
  Xcode 27, so the job deletes what it does not need from the runner and downloads the
  build in `apps/apple/tools/ios26-runtime.txt`. On a pull request it runs only when the job
  itself, the Xcode of the workflow, that file or `ios26-simulators.sh` changes. The
  step that deletes stops on any machine that is not a runner of GitHub.
- On the schedule and on manual runs with the default inputs, the jobs with the
  built server run accessibility audits on both apps. The iOS 26 jobs also run
  these audits whenever they run. Each audit covers light and dark mode at the
  default and largest text sizes. The full test step gets 235 minutes per app
  on iOS 27. Each iOS 26 job shares 320 minutes between runtime installation
  and tests of both apps. Installation has a 60-minute limit. Its duration
  rounds up to whole minutes, leaving at least 260 minutes for tests and
  simulator recovery. The sign-in smoke jobs keep their separate 20-minute limit.
- At 05:15 UTC and on manual dispatch, `apple-gallery.yml` captures the gallery
  on a portrait iPhone and on a portrait and landscape iPad. It checks all 29
  scenes in both appearances against the Android list before uploading the 174
  pictures as `inventario-apple-gallery`.
- The screenshots of the scenario tests are the artifact
  `inventario-apple-screenshots`, with a folder for each device, server and app.
  The sign-in checks have their own folders for each device and server. The
  ones of iOS 26 are `inventario-apple-screenshots-ios26-iphone` and
  `inventario-apple-screenshots-ios26-ipad`. The artifacts of the single
  devices stay for a week, so that a rerun of one device can be merged with the others.
- A pull request that changes only `apps/apple/**` starts none of the backend
  or web suites: their `changes` jobs match no filter, and `ci` leaves
  both `apple.yml` and `apple-gallery.yml` out. A push to `master` with only such changes skips their
  workflows through `paths-ignore`. Markdown Lint does run on a pull request
  that changes `apps/apple/README.md`.
- XcodeGen and SwiftLint are not on the image.
  `apps/apple/tools/install-tools.sh` downloads the versions pinned in
  `apps/apple/mise.toml` and compares them with the checksums it holds, so a
  new version needs a new checksum there.
- Simulator builds are signed ad hoc, which uses no identity. Nothing else is
  signed.

### Apple releases

A push of an `apple/v*` tag starts `apple.yml` regardless of the changed files.
A manual run with `release_dry_run` selected runs the same checks and packaging
without a tag. Both paths use the full tag history to check the version in
`apps/apple/version.xcconfig` and require a build number higher than every
earlier Apple build. The manual run derives its proposed tag from the version
and refuses a tag that already exists, even if the build number increased.

- `changes` runs `python3 apps/parity/tools/parity.py check --release apple`.
  The Apple phase must be complete. Both apps run against the first release
  in `apps/apple/tools/fixture.txt` on iPhone and iPad simulators on iOS 27
  and iOS 26. The server build is skipped.
- `archive` requires successful `checks`, `device` and `ios26` jobs.
  `apps/apple/tools/archive.sh` builds an unsigned Xcode archive and a
  Simulator app for each scheme. The `inventario-apple-release` artifact
  contains the four ZIPs and `SHA256SUMS`.
- Only a push of an Apple tag can start `release`. It verifies the downloads
  and creates a GitHub release with `apps/apple/RELEASE.md` and
  `--latest=false`, preserving the latest server release. Only this job
  gets write access. Signing and distribution through TestFlight and the
  App Store remain with the owner.

## e2e browser-matrix scoping

The e2e lanes of `docker.yml` run three Playwright browsers in the worst
case: Chromium and Firefox on Linux, Webkit on macOS. Each browser is its own
~30-minute critical-path job. The `changes` job of `docker.yml` emits two extra
outputs to scope the matrix:

- `linux_browsers` — a JSON array. `["chromium","firefox"]` whenever the diff
  matches the `frontend`, `e2e`, or `ci` filter (or any non-PR event);
  `["chromium"]` otherwise.
- `run_webkit` — boolean; same predicate as the Firefox toggle.

Note that `image_inputs` alone does **not** widen the browser matrix.
A backend-only, Dockerfile-only, or `k8s/dev/**`-only PR sets
`image_inputs=true` (so the image is rebuilt and Chromium e2e runs against
it), but Firefox and Webkit stay skipped — those diffs can't plausibly
shift cross-browser rendering, so the per-PR matrix-decision predicate
narrows to `frontend OR e2e OR ci OR non-PR`.

| PR diff                                                    | Linux runs              | macOS webkit runs |
| ---------------------------------------------------------- | ----------------------- | ----------------- |
| Backend (`go`) only                                        | chromium                | no                |
| `image_inputs` only (Dockerfile, `k8s/dev/**`, scripts/…)  | chromium                | no                |
| Frontend or e2e                                            | chromium + firefox      | yes               |
| `ci` (workflow / action / filters edit)                    | chromium + firefox      | yes               |
| push to master or `v*` tag                                 | chromium + firefox      | yes               |

## Image build and the lanes that test it

`docker.yml` builds the image and runs every lane that pulls it: the e2e
lanes, the kind smoke test and the Helm kind smoke test. They wait for the
manifest job through `needs`, so a pull request whose build is queued costs no
Actions API requests while it waits. The Helm kind lane also needs `changes`:
on a pull request it runs only when `helm_kind` or `ci` matches, and it runs
on every master push. The request budget these
choices are sized against is in
[`github-api-budget.md`](github-api-budget.md).

## Markdown lint

`markdown-lint.yml` is the only PR-gated workflow that runs when the diff is
documentation-only. It follows the same `changes` + `if:`-gate pattern as
every other workflow and is short-circuited unless the `markdown` or `ci`
filter matches. Its job also runs `.github/scripts/changelog-assemble.sh --check`,
which validates the fragments in `changelog.d/` that markdownlint skips (the
format is in [`changelog.d/README.md`](../../changelog.d/README.md)), and
`.github/scripts/readme-translations.sh`, which fails when `README.cs.md` or
`README.ru.md` does not record the current `README.md` in its `sourceHash`.

Rules live in `.markdownlint.jsonc` (also picked up by VS Code's
`DavidAnson.vscode-markdownlint` extension). Globs and ignore list live in
`.markdownlint-cli2.jsonc`. The baseline is deliberately permissive — only
high-signal, near-zero-false-positive rules are on (heading levels, trailing
whitespace, hard tabs, top-level heading at file start, plus a handful of
syntactic bug-catchers). Tighten by adding rules to `.markdownlint.jsonc`
in a follow-up PR; the existing corpus may need fixes before each rule is
enabled.

To run the same lint locally:

```sh
# from the repo root
brew install markdownlint-cli2   # or: npx markdownlint-cli2
markdownlint-cli2                # uses .markdownlint-cli2.jsonc + .markdownlint.jsonc
markdownlint-cli2 --fix          # auto-fix what's auto-fixable
```

## Workflows not modified

| Workflow                          | Reason                                                                       |
| --------------------------------- | ---------------------------------------------------------------------------- |
| `cli-integration-test.yml`        | Already has `paths: [go/**, .github/workflows/cli-integration-test.yml]`     |
| `docker-compose-smoke-test.yml`   | Already has a conservative path filter                                       |
| `kind-smoke-test.yml`             | `workflow_call` only, from `docker.yml` once the image is published          |
| `helm-kind-smoke-test.yml`        | `workflow_call` only, from `docker.yml` once the image is published; on pull requests gated on `helm_kind` or `ci` |
| `helm-lint.yml`                   | Already gated on `helm/**`                                                   |
| `renovate-config-validation.yml`  | Already gated on `renovate.json`                                             |
| `release.yml`                     | Already gated on a narrow PR path filter (PR dry-run); tag push unaffected   |
| `dependabot-automerge.yml`        | Only fires on PRs by `dependabot[bot]` / `renovate[bot]`                     |
| `copilot-setup-steps.yml`         | `workflow_dispatch` only                                                     |
| `screen-reader.yml`               | Nightly on master, `workflow_dispatch`, and PRs that change its specs or the workflow; not a PR gate |

## Adding a new conditional check

1. Add the filter to `.github/filters.yml` if no existing filter matches.
2. In the workflow, add a `changes` job using the established pattern (see
   `go-test.yml` for the canonical minimal example): checkout, the
   `pr-merge-base` step, then `dorny/paths-filter` with `token: ''` and
   `base: ${{ steps.base.outputs.sha }}`.
3. Add `needs: changes` and the `if:` predicate to each real job.
4. Always include the `ci` clause in the OR so workflow-config changes force
   the check back on.
5. Don't add workflow-level `paths:` filters — they don't compose well with
   `paths-filter`'s base-detection logic and bypass the `ci` escape hatch.

## What we did not do (deliberately)

- **No structural refactor** of the frontend workflows. `npm ci` and
  `npm run build` are still repeated across four workflows; deduplication
  is tracked separately.
- **No new aggregator/required-check job.** A skipped job's implicit `success`
  is sufficient for every check name here, with the matrix caveat in rule 5
  above.
- **No `merge_group` trigger.** Merge-queue compatibility is a separate
  feature; this PR keeps the existing trigger surface intact.
