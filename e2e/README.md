# End-to-End Testing for Inventario

This directory contains end-to-end tests for the Inventario application using Playwright.

## Directory Structure

```
e2e/
├── fixtures/       # Test fixtures and helpers
├── setup/          # Setup scripts for the test environment
├── tests/          # Test files
├── screen-reader/  # The VoiceOver pass (own config, macOS CI only)
├── playwright.config.ts  # Playwright configuration
├── tsconfig.json   # TypeScript configuration
└── package.json    # E2E-specific dependencies and scripts
```

## Running Tests

### Prerequisites

- Node.js and npm, using the versions in [`mise.toml`](../mise.toml)
- Go (v1.26 or later)

Follow the [mise setup instructions](../CONTRIBUTING.md#prerequisites) first.
Enable shell activation or prefix the commands below with `mise exec --`.

### Installation

```bash
# From the root directory
cd e2e
npm install
npm run install-browsers
```

### Running the Tests

1. Start the application stack (backend + frontend):

```bash
# From the e2e directory
npm run stack
```

This will:
- Start the Go backend server
- Seed the database with test data
- Start the React frontend (Vite dev server)

2. In a separate terminal, run the tests for a specific browser:

```bash
# From the e2e directory
npx playwright test --project=chromium
npx playwright test --project=firefox
npx playwright test --project=webkit
```

`npm run test` runs all browser projects.

## Project layout

The Playwright config defines one project per browser (`chromium`, `firefox`, `webkit`). The Go binary serves the React bundle at startup; there is no longer an env-var toggle to choose between frontends.

### Running Tests with Screenshots and Videos

```bash
# From the e2e directory
npm run test:record
```

This will run all tests with video and screenshot recording enabled. The artifacts will be saved in the `test-results` directory.

### Running Tests with UI

```bash
# From the e2e directory
npm run ui
```

### Viewing Test Reports

```bash
# From the e2e directory
npm run report
```

## Writing Tests

Tests are written using Playwright's test framework. See the [Playwright documentation](https://playwright.dev/docs/intro) for more information.

Example test:

```typescript
import { test, expect } from '@playwright/test';

test('should navigate to the home page', async ({ page }) => {
  await page.goto('/');
  await expect(page.locator('h1')).toContainText('Welcome to Inventario');
});
```

## Working with Screenshots and Videos

### Automatic Screenshots and Videos

The Playwright configuration (`playwright.config.ts`) is set up to automatically:
- Take screenshots for all tests (`screenshot: 'on'`)
- Record videos for all tests (`video: 'on'`)

These artifacts are saved in the `test-results` directory.

### Manual Screenshots

You can take manual screenshots in your tests using the `page.screenshot()` method:

```typescript
await page.screenshot({
  path: 'test-results/screenshots/my-screenshot.png',
  fullPage: true
});
```

### Using the TestRecorder Helper

We've created a `TestRecorder` helper class to make it easier to take screenshots:

```typescript
import { TestRecorder } from '../utils/test-recorder';

// Create a recorder
const recorder = new TestRecorder(page, 'My Test');

// Take a full page screenshot
await recorder.takeScreenshot('page-name');

// Take a screenshot of a specific element
await recorder.takeElementScreenshot('h1', 'header');
```

### Using the Recorder Fixture

The `recorder` fixture is available in all tests:

```typescript
test('my test', async ({ page, recorder }) => {
  await page.goto('/');
  await recorder.takeScreenshot('home-page');
});
```

### Cleaning Up Artifacts

To clean up all test artifacts:

```bash
npm run clean:artifacts
```

## Email delivery tests (Mailpit)

`tests/mailpit-email.spec.ts` (issue #1282) asserts the full transactional
email pipeline — verification, password reset, welcome, password-changed —
by fetching delivered mail out of Mailpit via its HTTP API. The helper lives
at `tests/includes/mailpit.ts` and wraps Mailpit's `/api/v1/messages` and
`/api/v1/message/{id}` endpoints.

**Mailpit is not started by this suite.** It piggybacks on whatever stack is
already up. The tests probe `MAILPIT_URL` (default `http://localhost:8025`)
once in `beforeAll`; if it's unreachable, all tests in the spec `test.skip()`
cleanly.

Where Mailpit comes from in each run mode:

| Mode                              | Mailpit source                                               | mailpit-email.spec.ts |
| --------------------------------- | ------------------------------------------------------------ | --------------------- |
| CI Linux (`chromium`, `firefox`)  | Transitive dep of `inventario` in `docker-compose.yaml`      | Runs                  |
| CI macOS (`webkit`)               | Not present — binary runs without docker                     | Skips                 |
| Local `docker compose up`         | Same transitive dep (plus host port `8025:8025`)             | Runs                  |
| Local `npm run stack` (dev mode)  | Not started; `go run` backend uses the stub email provider   | Skips                 |

The Linux CI lane doesn't explicitly name Mailpit in the `docker compose up`
command — `inventario`'s `depends_on` list includes `mailpit` and
`mailpit-sidecar` (a busybox sidecar whose healthcheck probes Mailpit's
`/api/v1/info`), so `--wait` blocks until Mailpit is reachable before any
test starts. The host port mapping `8025:8025` is defined in the base
`docker-compose.yaml`, which is how the Playwright runner sees it at
`http://localhost:8025`.

### Running the email tests locally

The fast path is the same compose stack CI uses:

```bash
# From the project root
INVENTARIO_IMAGE=inventario-inventario:latest \
  docker compose -f docker-compose.yaml -f docker-compose.e2e.yaml \
  up -d --wait --no-build inventario

# From e2e/
USE_PREBUILT=true npx playwright test mailpit-email.spec.ts
```

The `docker-compose.e2e.yaml` override disables the auth + global rate
limits; without it, the suite's parallel `POST /register` calls trip
`429 Too Many Requests` after the first few. If you run without it and see
rate-limit failures, bring the stack up again using both compose files.

Override `MAILPIT_URL` to point at a different Mailpit instance if needed:

```bash
MAILPIT_URL=http://mailpit.internal:8025 USE_PREBUILT=true \
  npx playwright test mailpit-email.spec.ts
```

## Screen reader pass (VoiceOver)

`screen-reader/` runs the main flows with VoiceOver through
[Guidepup](https://www.guidepup.dev/) and writes down what VoiceOver says,
one transcript per flow under `screen-reader/transcripts/` (#3323). The
browser is Playwright's WebKit; Playwright cannot drive Safari itself. The
specs assert the announcements a regression would silence: a dialog's name
when it opens, a field error, a toast and the item count of the list.

It runs in the `Screen reader` workflow on a GitHub-hosted macOS runner:
every night on master, on demand (`workflow_dispatch`) and on a pull request
that changes `screen-reader/` or the workflow. The transcripts are the run's
`voiceover-transcripts` artifact.

Do not run it on your own Mac. Guidepup changes the VoiceOver settings and
the automation permissions, then takes over VoiceOver and the keyboard while
the flows run.

