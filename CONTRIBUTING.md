# Contributing to Inventario

Thanks for your interest in contributing! Inventario is a personal inventory
management system with a Go backend and a React frontend. This guide covers how
to set up your environment, the build/test/lint commands, the migration policy,
and the conventions we expect on pull requests.

By participating in this project you agree to abide by our
[Code of Conduct](CODE_OF_CONDUCT.md). Security issues must **not** be filed as
public issues — see [SECURITY.md](SECURITY.md) for the private disclosure
process.

## Where things live

- **Backend (`go/`)** — Go 1.26+ with a Chi router and PostgreSQL.
  - `go/models` — domain models with Ptah migration annotations.
  - `go/registry` — repository-pattern implementations (PostgreSQL, in-memory).
  - `go/apiserver` — HTTP API handlers and tenant-context middleware.
  - `go/services` — business logic.
  - `go/internal` — internal utilities (validation, error handling, logging).
  - `go/backup` — export/import functionality.
  - `go/schema/migrations/_sqldata` — **generated** SQL migrations (see below).
- **Frontend (`frontend/`)** — React 19 + TypeScript + Tailwind v4 + shadcn/ui.
  - `frontend/src/app` — application shell, providers, router.
  - `frontend/src/pages` — one folder per route.
  - `frontend/src/features` — feature slices (auth, group, commodity, file, …).
  - `frontend/src/components/ui` — shadcn primitives.
  - `frontend/src/types` — OpenAPI-generated DTOs plus hand-written types.
- **End-to-end tests (`e2e/`)** — Playwright tests for full user workflows.
- **Design mock (`design-mocks/`)** — read-only mirror of the upstream
  `inventario-design` repo. **Never edit anything under `design-mocks/`**; local
  changes are wiped on the next sync. It is the canonical visual contract for the
  frontend.

For the full architecture and developer guidance, read [AGENTS.md](AGENTS.md).
Before touching anything under `frontend/src/`, also read
[`devdocs/frontend/README.md`](devdocs/frontend/README.md). Before adding or
changing a log line in `go/`, read [`devdocs/logging.md`](devdocs/logging.md).

## Prerequisites

- **Go** 1.26 or higher.
- **Node.js and npm**, managed via [mise](https://mise.jdx.dev/), with exact
  versions pinned in [`mise.toml`](mise.toml).
- **Git**.
- **Make**, and a POSIX shell for the Makefile (on Windows, Git Bash or WSL).
- **PostgreSQL** for anything beyond the in-memory backend: the user and tenant
  CLI commands and migrations need it. The Go tests start their own embedded
  PostgreSQL (see [Testing](#testing)).

Install the tools for your platform:

- **macOS**: with [Homebrew](https://brew.sh/), `brew install go mise`.
- **Linux**: Go from your distribution (on Ubuntu or Debian,
  `sudo apt update && sudo apt install golang-go`) or from
  [go.dev/dl](https://go.dev/dl/), and mise with
  `curl -fsSL https://mise.run | sh`, then
  `export PATH="$HOME/.local/bin:$PATH"`.
- **Windows**: Go from [go.dev/dl](https://go.dev/dl/), Git from
  [git-scm.com](https://git-scm.com/download/win), and mise with the
  [official installer](https://mise.jdx.dev/installing-mise.html#windows),
  `scoop install mise` or `winget install jdx.mise`. Install Make separately
  and run the commands below in Git Bash or WSL.

Then clone the repository and build it from its root:

```bash
git clone git@github.com:denisvmedia/inventario.git
cd inventario
mise trust
mise install
mise exec -- make build
```

The root configuration applies in `frontend/`, `e2e/` and `docs/site/` too.
Use `mise exec --` before the commands below, or enable
[shell activation](https://mise.jdx.dev/shells.html) once to
select the pinned tools automatically when entering the repository:

```bash
# Bash: add to ~/.bashrc
eval "$(mise activate bash)"

# Zsh: add to ~/.zshrc instead
eval "$(mise activate zsh)"
```

## Building

Run from the repository root:

- `make build` (or `make all`) — build both frontend and backend into
  `bin/inventario`.
- `make build-frontend` — build the React frontend only.
- `make build-backend` — build the Go backend with the embedded frontend.
- `make build-backend-nofe` — build the Go backend without the frontend.

## Running locally

- `make run-backend` — run the backend server on `:3333`.
- `make run-frontend` — run the React (Vite) dev server.
- `make run-dev` — run both servers concurrently.

Or run the built binary directly; it uses the in-memory database, which loses
data on restart. To seed development data, start the server with
`--enable-seed-endpoint`. That flag mounts the unauthenticated
`/api/v1/seed` route; it is off by default and must stay off in production.

```bash
cd bin && ./inventario run --enable-seed-endpoint
# In another terminal:
curl -X POST http://localhost:3333/api/v1/seed
```

On Windows, run `.\inventario.exe run --enable-seed-endpoint` from `bin`, and
seed with `Invoke-RestMethod -Method POST -Uri "http://localhost:3333/api/v1/seed"`
in PowerShell, or with the `curl` command above. Then open
<http://localhost:3333/>.

The [CLI reference](devdocs/cli.md) covers the database backends and the
commands that prepare a PostgreSQL database.

## Testing

- `make test` — run all tests (Go + frontend, excluding PostgreSQL).
- `make test-go` — run Go tests (excluding PostgreSQL registry tests).
- `make test-go-postgres` — run PostgreSQL registry tests (requires the
  `POSTGRES_TEST_DSN` environment variable).
- `make test-go-all` — run all Go tests including PostgreSQL.
- `make test-frontend` — run frontend unit tests with Vitest.
- `make test-e2e` — run the Playwright end-to-end tests.

Unit tests run with plain `go test`:

```bash
cd go
go test ./...
```

Tests that need PostgreSQL get it from
[`go/internal/pgtest`](go/internal/pgtest/pgtest.go). With
`POSTGRES_TEST_DSN` unset, it downloads an embedded PostgreSQL once, caches it
in `~/.embedded-postgres-go`, and starts it on a free port the first time a
test asks. Set `POSTGRES_TEST_DSN` to run them against your own database
instead; `go test -short` skips them. There is no build tag to enable them.

```bash
export POSTGRES_TEST_DSN="postgres://user:password@localhost:5432/test_db?sslmode=disable"
cd go && go test ./...
```

The CLI workflow integration test runs the path an operator takes, from a fresh
database to API access: bootstrap and migrations, a failed login, tenant and
user creation with the CLI, a successful login, and an API call with the
token. [`go/integration/README.md`](go/integration/README.md) describes it.

```bash
cd go
go test ./integration/ -run TestCLIWorkflowIntegration -v
```

## Linting and formatting

- `make lint` — run all linters (`lint-go` + `lint-frontend`).
- `make lint-go` — run `golangci-lint` on the Go code. Prefer
  `golangci-lint run --fix` to auto-correct import order and formatting; do not
  invoke `gci`/`gofmt`/`gofumpt` binaries directly.
- `make lint-frontend` — run ESLint (`eslint .`) on the frontend.
- Frontend formatting is checked separately by Prettier. ESLint does **not**
  catch Prettier drift, so run `npm run format:check` (or `npm run format` to
  fix) from `frontend/` before pushing frontend changes.
- `npm run typecheck` (from `frontend/`) — TypeScript type checking.

## Database migrations (important)

**Never hand-write migration SQL.** Schema migrations under
`go/schema/migrations/_sqldata/` are **generated** from the Go model annotations
(Ptah `//ptah:schema:*` tags). The CI schema-drift check regenerates from
the models and fails on any mismatch, so a freehand file will not pass review.

To add or change a migration:

1. Edit the Go model in `go/models/` — add fields, indexes, and RLS policies via
   `//ptah:schema:*` annotations.
2. Run `./scripts/generate-migration.sh <descriptive_name>`. It spins up an
   ephemeral Postgres container, applies every existing migration, diffs the
   live schema against your model annotations, and writes the resulting
   `<unix-timestamp>_<name>.up.sql` / `.down.sql` pair.
3. Review the generated SQL and commit both files. If the output looks wrong,
   fix the **model annotations** and regenerate — do not edit the SQL by hand,
   and do not rename a generated file to bump its timestamp prefix.

The generator picks its own timestamp (a real UTC Unix timestamp at or before
wall-clock now); a CI guard fails the build if any prefix is in the future.

A migration must keep the previous release working while both run during a
rolling upgrade (expand and contract: add, backfill, switch, then drop in a
later release). Among the migrations a pull request adds, the `Migrations
Lint` check refuses a dropped column, a table or column rename, and an
in-place column type change (`ALTER COLUMN ... TYPE`), including a longer
`VARCHAR(n)`, a new `DECIMAL(p,s)` precision and a new collation. An
exception is an entry in `go/schema/migrations/_sqldata/.ptah-lint.yaml`
naming the up file and the reason; a pattern, a path, a `disabled-rules`
entry, a `ptah:nolint` comment in a migration, and lint settings in a
`ptah.yaml` or `atlas.hcl` are refused. A dropped column also needs the
`allow-destructive` label. A rename or a type change also needs the
`breaks-previous-release` label and an `### Operators` entry that says what
the previous release's pods do during the upgrade and whether going back
needs the backup restored, which a widening does not (see
[Changelog](#changelog)).

Every up migration a pull request adds must also state
`-- +ptah lock_timeout=` and `-- +ptah statement_timeout=`, at no more than
3 s and 30 s, so a wait for a busy table ends instead of holding every query
on it. The generator writes both at those values, except into a file that
runs outside a transaction (a concurrent index build); such a file, or one
whose statements need longer than 30 s, needs an entry with the reason in
`go/schema/migrations/gatecheck/timeout_exceptions.go`.

**Exception:** some changes (data backfills, multi-step `ALTER`s, custom DDL)
cannot be expressed via annotations. In those rare cases, **stop and ask the
maintainer for explicit approval before writing SQL by hand.**

## Pull request conventions

- **Branch** off `master`; do not push directly to `master`.
- Keep each PR focused on a single change. Reference the related issue (for
  example, `Closes #1234`) in the PR description.
- Run the relevant `make` targets locally before opening a PR: at minimum
  `make lint` and `make test`, plus `npm run format:check` for frontend changes.
- If your change adds or modifies API endpoints, update the Swagger
  documentation and regenerate the OpenAPI-derived frontend types.
- If you change the database schema, follow the migration workflow above and
  ensure the schema-drift / `make lint-migrations` check passes.
- Write tests for new behavior; add or update unit, integration, and e2e tests
  as appropriate for the layer you touched.

## Dependency advisories

Two gates, and they answer different questions:

- **`dependency-review`** reads the dependency *diff* of a pull request and
  fails when the change introduces a HIGH or CRITICAL advisory.
- **`npm Audit`** audits the whole resolved tree of each npm workspace, on
  every push and weekly on a schedule. An advisory published today against a
  dependency nobody has touched in months is invisible to the first gate and
  caught by the second.

When one goes red:

```bash
cd <workspace>            # frontend | e2e | docs/site
npm audit                 # what and why
npm audit fix --package-lock-only
```

If it cannot be fixed — no patched version exists, or the fix is a breaking
major — say so in the PR rather than raising the threshold. A gate that was
loosened to go green stops meaning anything.

Go dependencies are covered by `govulncheck`, which is reachability-aware:
it reports a vulnerability only when your code can actually reach the affected
symbol, so a finding there is never noise.

## Bot auto-merge is held until required checks exist

Dependabot and Renovate **patch** updates are eligible for auto-merge, and the
workflow only enables it when the base branch has at least one required status
check.

The reason is narrow: `gh pr merge --auto` waits for *required* checks. On a
branch with no protection rule that set is empty, so `--auto` merges the moment
it is enabled — before a single workflow reports. A patch bump that breaks the
build would land unreviewed and untested (#1819).

`master` is guarded by a repository ruleset, not by classic branch protection.
The gate (`.github/scripts/required-checks-configured.sh`) counts required
checks from both, so patch updates auto-merge once the required checks pass.
If a branch has no required checks, the workflow posts a notice and leaves the
pull request for a human.

`./scripts/set-branch-protection.sh` writes the required-check set into that
ruleset, and `--show` prints the checks `master` requires. Choosing the
contexts is the part that needs care, so the reasoning lives in the script next
to the list rather than in someone's shell history: a job skipped by its `if:`
reports `skipped` and passes, but a workflow skipped by a workflow-level
`paths:` filter creates no check run at all, and requiring one of those blocks
every unrelated pull request forever. See #2569 for how the twelve contexts
were verified.

## GitHub Actions are pinned to commit SHAs

Every third-party action is referenced by commit SHA with the version in a
trailing comment:

```yaml
- uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7
```

A tag is a movable pointer. Whoever controls the action's repository can
repoint `v7` at any commit they like, and that commit runs with whatever
permissions the job has — in the release workflow, a token that can publish.
The SHA is the only reference that means one specific tree.

When adding an action, resolve the SHA rather than writing the tag:

```bash
gh api repos/<owner>/<repo>/git/ref/tags/<tag> -q '.object.sha + " " + .object.type'
# type "tag" means an annotated tag — dereference it to the commit:
gh api repos/<owner>/<repo>/git/tags/<sha> -q '.object.sha'
```

Keep the `# vX` comment: it is what makes a diff readable, and Dependabot
maintains it when it bumps the pin. Dependabot's `github-actions` ecosystem is
enabled precisely so a pin stays a reviewable dependency instead of a
permanent freeze.

## Changelog

[`CHANGELOG.md`](CHANGELOG.md) is the source of truth for release notes: the
release workflow reads the section matching the tag and publishes it as the
GitHub Release body. Entries are written as the change lands, not
reconstructed at tag time by someone reading two months of commit subjects.

A pull request does not add entries to `CHANGELOG.md`: two pull requests that
add entries at the same spot conflict, and each resolution costs a push and a
CI run. Instead it adds one file under `changelog.d/`, named after the branch,
with its entries exactly as they will read in the changelog, each under its
heading: `### Added`, `### Changed`, `### Deprecated`, `### Removed`,
`### Fixed`, `### Security` or `### Operators`.
[`changelog.d/README.md`](changelog.d/README.md) describes the format, and
`.github/scripts/changelog-assemble.sh --check` validates it. Markdown Lint runs the
same check on every pull request that changes a Markdown file, and it also
fails when `## [Unreleased]` holds text: that section stays empty until a
release is cut. A correction to
a release that is already in `CHANGELOG.md` is made in the file itself.
Between the release pull request and the tag, an entry for a change that
ships in that release goes into that release's section of `CHANGELOG.md`.

Add an entry when your change is one a user or an operator would notice:

- a feature, or a change to how an existing one behaves;
- a bug they could have hit;
- anything that changes how the thing is deployed, configured or upgraded;
- a security fix.

An entry for the people who run the server goes under `### Operators`, the
last heading of the release, whether it adds, changes or fixes something. It
belongs there when it is about installing, configuring, upgrading or
monitoring Inventario and someone using the app sees no difference: a Helm
chart value, a CLI command or flag, an environment variable, a database
migration, a Secret, the container image, a port, a probe, a metric or a
dashboard, or a step of an upgrade or a runbook. An entry about what users
see stays under the other headings even when it names a flag that tunes the
feature, such as a worker interval or a retention period, because whoever
runs the server reads those headings too. A security fix to what the app does
stays under `Security`; one that only touches the deployment, such as a Secret
reaching pods that do not need it, is an operator entry. The release body
carries every heading, `Operators` included.

A change the previous release cannot run against needs an `### Operators`
entry that says so, because going back to the previous release after it ran
needs the backup restored: a migration that breaks the expand-contract rule,
or new data the previous release cannot read, such as a new status value.
Appendix D of [`PRODUCTION.md`](PRODUCTION.md) lists what counts. The
Previous Release Compatibility check runs the previous release's registry
tests against the schema a pull request's migrations build and fails when the
migrations break one; a pull request that breaks the previous release on
purpose carries that entry and the `breaks-previous-release` label, added
before the push that carries the entry.

Skip it for refactors, test-only changes, CI plumbing and dependency bumps —
they are in the git history, and a changelog nobody can skim is a changelog
nobody reads. Write for the person who hits the problem, not for the reviewer:
say what was wrong, not which function changed. Link the issue.

The entries also render in the app, on the What's new page, which reads
`CHANGELOG.md` when the frontend is built, so an entry shows there once a
release carries it. The heading must be spelled exactly
`### Operators`, because that spelling decides that only system administrators
see the section. The page renders inline code, bold, `[text](url)` links and
list items that start with `-`, with indented continuation lines. Code fences,
tables, nested lists, italics and reference-style links show as plain text. Relative links
resolve against the repository's `blob/master`. A test in
`frontend/src/lib/__tests__/changelog.test.ts` fails on a release heading or a
section heading the page cannot read.

### Cutting a release

1. Run `.github/scripts/changelog-assemble.sh X.Y.Z`, with
   `--date YYYY-MM-DD` when the release is not dated today in UTC. The
   version must be newer than the newest release in the file. It inserts `## [X.Y.Z] - YYYY-MM-DD`
   under the empty `## [Unreleased]` with the entries of every fragment in
   `changelog.d/`, under the headings in the order listed above, updates the
   link definitions at the foot of the file, and deletes the fragments.
   Commit the deletions with the changelog. Under one heading the entries
   follow the fragments' file names, so read the new section and reorder or
   edit entries where needed. `--check X.Y.Z` prints the section and changes
   nothing.
2. In `helm/inventario/Chart.yaml`, set `appVersion` to `vX.Y.Z` and `version`
   to `X.Y.Z`. The chart shares the release version, so every release ships a
   chart, changed or not. Helm Lint fails when the two lines disagree, and the
   release workflow refuses a tag that does not match them. The workflow
   publishes the chart to `oci://ghcr.io/denisvmedia/charts/inventario` and
   attaches the package to the GitHub Release. If the chart needs a change the
   operator must act on, say so in the changelog and in the chart README's
   upgrade notes.
3. In `k8s/prod/deployment.yaml` and `k8s/prod/job-setup.yaml`, set every
   `ghcr.io/denisvmedia/inventario` image to `:vX.Y.Z`. The manifests follow
   master, so an older pin pairs them with a binary they were not written
   for. The release workflow refuses a tag they do not name.
4. Tag `vX.Y.Z` and push. The workflow publishes the section as the release
   body.
5. When the release is published, put `vX.Y.Z` into
   `apps/apple/tools/fixture.txt` as the first version and the release before
   it as the second, in a pull request of its own. CI downloads these servers
   for the UI tests of the Apple apps, so the file can only name a release that
   is already there.

Nothing else carries the version. The binary and the UI both get it from the
tag at build time, so the `version` in `frontend/package.json` is not used and
needs no bump.

A release that wants an announcement rather than a change list — the first
one did — can commit `.github/release-notes/vX.Y.Z.md` instead, which takes
precedence. Keep the changelog section too, pointing at it.

## User documentation

The end-user docs site is an [Astro Starlight](https://starlight.astro.build)
project in [`docs/site/`](docs/site), deployed to GitHub Pages by
[`.github/workflows/docs.yml`](.github/workflows/docs.yml) (decided in #2146).
To add or edit a page, edit the Markdown under `docs/site/src/content/docs/`.
English is the default locale. Screenshots live in
`docs/site/src/assets/screenshots/` and are embedded with relative paths.
Translations are described in [Translating a page](#translating-a-page).

The site is **versioned** (mike-style) and deployed via the GitHub Actions
Pages flow — **no `gh-pages` branch, no deploy history** (one copy). Each
version lives at its own sub-path:

- `master` builds to `/edge/` (URL `…/inventario/edge/`).
- The newest **N** `vX.Y.Z` tags build to `/vX.Y.Z/` (URL `…/inventario/vX.Y.Z/`);
  `N` is `MAX_DOC_TAG_VERSIONS` (default 10, set via a repo variable), and older
  tags are dropped.
- The site root `…/inventario/` is a generated redirect to the **latest
  release** (the highest semver tag, or `edge` while no tag exists).
- `…/inventario/cs/` and `…/inventario/ru/` are generated redirects to the
  newest kept release whose guide is translated into that language, or to
  `edge/cs/` and `edge/ru/` while no release is. A release counts as
  translated when every English page has a page in that language; the
  languages come from `docs/site/src/lib/locales.mjs`, which
  `astro.config.mjs` reads too.

Because the Pages artifact replaces the whole site each deploy, the workflow
rebuilds edge + the kept tags into one artifact per run; an in-page version
switcher lets readers move between them. The version is chosen by the
`DOCS_VERSION` env var (default `edge`), which drives the build's base path.

Preview locally with `cd docs/site && npm install && DOCS_VERSION=edge npm run dev`.

### Translating a page

English is the source: a page is written in English first, and the Czech and
Russian guides follow it. A pull request that adds or changes an English page
updates its `cs` and `ru` pages in the same pull request: translate what
changed and set `sourceHash` to the new value. On a pull request the docs
workflow fails while a translation is missing, older than its English page or
has a heading without `{#id}`; `node docs/site/scripts/translation-status.mjs`
lists each such page, with the `git diff` that shows the English change. A
translated page whose English page changed anyway shows a note with a link to
the English page.

A translation of `docs/site/src/content/docs/items.md` lives at
`docs/site/src/content/docs/cs/items.md` or `.../ru/items.md`: the same file
name one directory deeper. Write it like this:

```markdown
---
title: Предметы
description: Добавление, редактирование и поиск предметов.
sourceHash: "5b1cf8779da27b50e7baa55706fa809c4d1d6c99"
---

## Валюта группы {#the-group-currency}
```

- Translate `title` and `description`.
- `sourceHash` is the git blob SHA of the English file you translated, as
  `git hash-object docs/site/src/content/docs/items.md` prints it. Quote it:
  YAML reads some hex strings as numbers. The build compares it with the
  English file and shows the note when they differ or when `sourceHash` is
  missing. When you bring a translation up to date, set `sourceHash` to the
  new value in the same change. `git diff <old sourceHash> -- <English file>`
  shows what changed in the English page.
- End every heading with `{#id}`, where `id` is the anchor of the matching
  English heading: `## The group currency` has the anchor
  `the-group-currency` (copy it from the heading's link icon on the English
  page). The suffix sets the heading's id and does not show on the page or in
  "On this page", so links such as `../groups-and-sharing/#the-group-currency`
  work in every language. In an `.mdx` page write it as `\{#id}`, because `{`
  starts an expression there.
- Links to other pages and anchors stay as they are in English
  (`../groups-and-sharing/#the-group-currency`): they are relative to the page
  URL, and the locale prefix keeps the reader in the same language. Image and
  import paths are relative to the file, which is one directory deeper, so
  they need one more `../`: `../../assets/screenshots/items-list.png` becomes
  `../../../assets/screenshots/items-list.png`. All languages use the English
  screenshots.
- Name buttons, fields and menus as the app does in that language. The app's
  strings are in `frontend/src/i18n/locales/cs/` and
  `frontend/src/i18n/locales/ru/`.

`node docs/site/scripts/translation-status.mjs` lists, per locale, the pages
that are current, stale (the English page changed, or `sourceHash` is
missing) or missing, and the headings that have no `{#id}`. With `--strict` it
exits 1 unless every page is current. The Docs workflow writes the same table
to its job summary and never fails on it. Check a translated page with the
same build and `markdownlint-cli2` run as any other docs change.

### Translating the README

`README.md` has two translations at the repository root, `README.cs.md` and
`README.ru.md`. The rule is the guide's: a pull request that changes
`README.md` updates both translations in the same pull request.

The first line of each translation is `<!-- sourceHash: <sha> -->`, where
`<sha>` is what `git hash-object README.md` prints for the English file it
was translated from. `.github/scripts/readme-translations.sh` compares it
with `README.md` as it is now, and Markdown Lint fails while the two differ;
the message shows the `git diff` of the English change. A change that needs
no translation, such as a typo fix, still sets both hashes, after checking
that the translations do not change.

Translate the prose, headings, link text, alt text and the status note. Keep
commands, code blocks, configuration keys, file names, badges and
screenshots as they are in English. Link the user guide in the reader's
language and say in the link text when a linked document is in English only.
In-page links such as `#quick-start` follow the translated headings. Name the
app's screens and buttons as the app does in that language, as for a guide
page.

The images under `.github/readme/` come from
[`e2e/readme-screenshots.mjs`](e2e/readme-screenshots.mjs); its header says
how to regenerate them.

## Questions

If something here is unclear or out of date, open a regular issue (for
non-security topics) so we can fix the docs.
