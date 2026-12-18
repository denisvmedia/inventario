import { devices } from '@playwright/test';
import { withGuidepup } from '@guidepup/playwright';
import { BASE_URL } from '../setup/urls.js';

/**
 * The VoiceOver pass (#3323): the main flows driven with VoiceOver running,
 * through Guidepup. It runs on macOS only, in the screen-reader workflow,
 * never in the regular e2e lanes (their testDir is ../tests).
 *
 * Playwright cannot drive Safari itself, so the browser is Playwright's
 * WebKit, the engine Safari is built on; VoiceOver reads it through the same
 * WebKit accessibility tree. VoiceOver is one instance per machine: one
 * worker, a headed browser (withGuidepup sets both).
 *
 * Do not run it on your own Mac: Guidepup takes over VoiceOver and the
 * keyboard while it runs.
 */
export default withGuidepup({
  testDir: '.',
  testMatch: '*.spec.ts',
  // A flow is a few dozen VoiceOver commands, each of which waits for the
  // speech to settle.
  timeout: 10 * 60 * 1000,
  expect: { timeout: 10_000 },
  forbidOnly: !!process.env.CI,
  // The walk reads VoiceOver's last phrase by polling it. On a busy GitHub
  // runner a poll can come too late and find the hint VoiceOver says after
  // an announcement instead of the announcement, and Guidepup can fail to
  // find the web content when it starts. A regression fails every attempt;
  // a test that passes on a retry is reported as flaky.
  retries: process.env.CI ? 2 : 0,
  reportSlowTests: null,
  reporter: process.env.CI
    ? [['list'], ['html', { open: 'never', outputFolder: './playwright-report' }]]
    : 'list',
  outputDir: './test-results/',
  use: {
    baseURL: BASE_URL,
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    video: 'retain-on-failure',
  },
  projects: [{ name: 'webkit', use: { ...devices['Desktop Safari'] } }],
  globalSetup: '../setup/global-setup.ts',
  globalTeardown: '../setup/global-teardown.ts',
});
