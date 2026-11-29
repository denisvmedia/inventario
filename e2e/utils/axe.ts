import { writeFile } from 'node:fs/promises';

import AxeBuilder from '@axe-core/playwright';
import { expect, test, type Page } from '@playwright/test';

export interface AxeAuditOptions {
  /**
   * Severities that should fail the test. Defaults to `['serious', 'critical']`
   * — `minor` / `moderate` are warnings only because the design mock has
   * known historical noise we don't want to gate on for every spec. Tests
   * that want a stricter audit (e.g. forms, dialogs) can pass
   * `['minor', 'moderate', 'serious', 'critical']`.
   */
  failOnImpact?: Array<'minor' | 'moderate' | 'serious' | 'critical'>;
  /**
   * CSS selector(s) that scope the scan. Defaults to the whole page.
   */
  include?: string | string[];
  /**
   * CSS selector(s) explicitly excluded from the scan. Use sparingly —
   * suppressing a violation should be a last resort and the comment at
   * the call site should say why.
   */
  exclude?: string | string[];
  /**
   * Axe rule ids to disable. Same caveat as `exclude`: prefer fixing the
   * underlying issue.
   */
  disableRules?: string[];
  /**
   * Record a failure with `expect.soft` and let the test go on, so one test
   * can audit several states (light and dark, say) and report all of them.
   */
  soft?: boolean;
  /**
   * Names the audited state in the failure message, for example `dark`.
   */
  label?: string;
}

/**
 * Wait for every CSS animation / transition currently running on the
 * document to finish before letting axe sample colors. Capped to keep a
 * runaway animation from hanging the suite — anything that takes more
 * than 1s to settle is a real bug worth catching another way.
 *
 * Why this matters: webkit reports color-contrast violations on Radix
 * dropdowns when axe runs while the menu is mid-fade-in (the items'
 * effective foreground is `rgba(text, ~0.2)`, which composites against
 * the background to ~#cdcbc8 / #cfcecd → 1.56:1 contrast, well below
 * AA's 4.5:1). Chromium and Firefox happen to schedule axe AFTER the
 * fade completes; webkit lands inside the animation. Pre-existing flake
 * across multiple specs (commodity-bulk-and-filter type-filter +
 * sort-by-registered-date, see CI run 25370390043 on PR #1515) — the
 * earlier `data-state="open"` scope tightening covered the close-edge
 * but not the open-edge. Fix the root cause once, in the shared utility.
 */
async function waitForAnimations(page: Page, timeoutMs = 1000): Promise<void> {
  await page.evaluate(
    (timeout) =>
      new Promise<void>((resolve) => {
        const timer = setTimeout(resolve, timeout);
        Promise.all(
          document
            .getAnimations()
            .map((a) => a.finished.catch(() => undefined)),
        ).then(() => {
          clearTimeout(timer);
          resolve();
        });
      }),
    timeoutMs,
  );
}

/**
 * Firefox does not run the scan. When an element's
 * `ariaLabelledByElements` has been read both in the page's main world,
 * where axe runs, and in Playwright's isolated world, which reads it to
 * compute an accessible name, the Firefox content process segfaults
 * (Mozilla bug 2090055, microsoft/playwright#43967). Radix dialogs, menus
 * and listboxes all carry aria-labelledby, so a scan followed by a role or
 * label lookup crashes the page on whatever the test does next (#2943).
 * Disabling the axe rules the upstream issue names is not enough here.
 * Chromium and WebKit scan the same markup. Remove this once the
 * Playwright release in use ships a Firefox without the bug: 1.65.1 ships
 * build 1572, which has it.
 */
function skipsScan(page: Page): boolean {
  if (page.context().browser()?.browserType().name() !== 'firefox') {
    return false;
  }
  test.info().annotations.push({
    type: 'axe skipped',
    description: 'Firefox crashes after an axe scan: microsoft/playwright#43967',
  });
  return true;
}

/**
 * Run an axe audit against the current page and assert no violations of
 * the configured severity. Wire this into every page-level spec — `@axe`
 * is part of the issue #1419 acceptance criteria. The default severity
 * floor (`serious` + `critical`) keeps day-to-day noise out of the CI
 * signal while still catching keyboard-trap, contrast, missing-label
 * style regressions.
 */
export async function axeAudit(page: Page, options: AxeAuditOptions = {}): Promise<void> {
  if (skipsScan(page)) {
    return;
  }
  const failOnImpact = options.failOnImpact ?? ['serious', 'critical'];

  // Settle CSS animations / transitions before sampling colors — see
  // waitForAnimations comment for the webkit dropdown background.
  await waitForAnimations(page);

  // The commit badge is a build stamp, not content: aria-hidden, without
  // pointer events, and deliberately faint. It shows only in builds that
  // carry a commit (CI's, and the e2e dev stack's), and axe measures it
  // wherever the page is short enough to leave it over plain background.
  let builder = new AxeBuilder({ page }).exclude('[data-testid="commit-badge"]');
  if (options.include) {
    builder = Array.isArray(options.include)
      ? options.include.reduce((b, sel) => b.include(sel), builder)
      : builder.include(options.include);
  }
  if (options.exclude) {
    builder = Array.isArray(options.exclude)
      ? options.exclude.reduce((b, sel) => b.exclude(sel), builder)
      : builder.exclude(options.exclude);
  }
  if (options.disableRules?.length) {
    builder = builder.disableRules(options.disableRules);
  }

  const results = await builder.analyze();

  const blockers = results.violations.filter((v) =>
    failOnImpact.includes((v.impact ?? 'minor') as (typeof failOnImpact)[number])
  );

  // Surface the blocker list, with the first few offending elements of each
  // rule, in the failure message so traces don't have to be opened to
  // triage which rule regressed and where.
  const describe = (v: (typeof blockers)[number]) => {
    const targets = v.nodes.slice(0, 5).map((n) => `      ${n.target.join(' ')}`);
    if (v.nodes.length > 5) targets.push(`      … and ${v.nodes.length - 5} more`);
    return [`  - ${v.id} (${v.impact}): ${v.description}`, ...targets].join('\n');
  };
  // The full findings (HTML snippets, failure summaries) go into an
  // attachment, which the HTML report and test-results/ keep.
  if (blockers.length > 0) {
    const name = `axe-${options.label ?? 'scan'}.json`;
    const file = test.info().outputPath(name);
    await writeFile(file, JSON.stringify(blockers, null, 2));
    await test.info().attach(name, { path: file, contentType: 'application/json' });
  }
  const state = options.label ? ` (${options.label})` : '';
  const assert = options.soft ? expect.soft : expect;
  assert(
    blockers.map((v) => v.id),
    `axe found ${blockers.length} blocker(s)${state} at impact ≥ ${failOnImpact.join(
      '/'
    )}:\n${blockers.map(describe).join('\n')}`
  ).toEqual([]);
}
