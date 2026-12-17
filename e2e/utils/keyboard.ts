/**
 * Keyboard helpers for e2e specs that drive a flow without a mouse.
 *
 * `tabTo` presses Tab until a control has the focus and checks that the
 * control shows it. A control Tab never reaches makes it fail with the list
 * of everything the focus passed through, so an unreachable control or a
 * focus trap shows up as a readable failure.
 */
import { expect, type Locator, type Page } from '@playwright/test';

/** One line about the focused element, for failure messages. */
export async function describeFocus(page: Page): Promise<string> {
  return page.evaluate(() => {
    const el = document.activeElement;
    if (!el || el === document.body) return '<body>';
    const attr = (name: string) => el.getAttribute(name);
    const inputLabel = el instanceof HTMLInputElement ? el.labels?.[0]?.textContent : undefined;
    const label = attr('aria-label') ?? inputLabel ?? el.textContent ?? '';
    const parts = [el.tagName.toLowerCase()];
    if (el.id) parts.push(`#${el.id}`);
    if (attr('role')) parts.push(`[role=${attr('role')}]`);
    if (attr('data-testid')) parts.push(`[data-testid=${attr('data-testid')}]`);
    parts.push(` "${label.replace(/\s+/g, ' ').trim().slice(0, 60)}"`);
    return parts.join('');
  });
}

interface FocusStyle {
  /** An outline, or a ring (a box shadow with a spread and no offset or blur). */
  shown: boolean;
  /** The outline and box shadow, to tell the focused look from the resting one. */
  key: string;
}

/**
 * The focus indicator of a control. A visually hidden control (a file input
 * inside its drop zone) shows its focus on the label or wrapper around it.
 */
async function focusStyle(target: Locator): Promise<FocusStyle> {
  return target.evaluate((el) => {
    const rect = el.getBoundingClientRect();
    const shown =
      rect.width <= 1 || rect.height <= 1 ? (el.closest('label') ?? el.parentElement ?? el) : el;
    const cs = getComputedStyle(shown);
    const outline = cs.outlineStyle !== 'none' && parseFloat(cs.outlineWidth) > 0;
    const ring = /0px 0px 0px [1-9]/.test(cs.boxShadow);
    return {
      shown: outline || ring,
      key: `${cs.outlineStyle} ${cs.outlineWidth} ${cs.outlineColor} | ${cs.boxShadow}`,
    };
  });
}

/**
 * The key that moves the focus to the next control. WebKit on macOS follows
 * the system setting that leaves links and buttons out of Tab, and takes
 * them in with Option+Tab.
 */
export function tabKey(page: Page, { backwards = false }: { backwards?: boolean } = {}): string {
  const browser = page.context().browser()?.browserType().name();
  const key = browser === 'webkit' && process.platform === 'darwin' ? 'Alt+Tab' : 'Tab';
  return backwards ? `Shift+${key}` : key;
}

async function hasFocus(target: Locator): Promise<boolean> {
  return target.evaluate((el) => el === document.activeElement).catch(() => false);
}

/**
 * Checks that a focused control shows the focus: it matches :focus-visible
 * and draws an outline or a ring that it does not draw at rest. `atRest` is
 * its look before it got the focus, when known.
 */
export async function expectFocusVisible(target: Locator, atRest?: FocusStyle): Promise<void> {
  await expect(target).toBeFocused();
  await expect
    .poll(
      async () => {
        if (!(await target.evaluate((el) => el.matches(':focus-visible')))) {
          return 'does not match :focus-visible';
        }
        const now = await focusStyle(target);
        if (!now.shown) return 'has no outline or ring';
        if (atRest && atRest.key === now.key) return 'looks the same as without the focus';
        return 'shows the focus';
      },
      { message: `${target} shows keyboard focus` },
    )
    .toBe('shows the focus');
}

/**
 * Presses Tab (Shift+Tab with `backwards`) until `target` has the focus, then
 * checks that it shows it. Fails after `max` presses with the path the focus
 * took.
 */
export async function tabTo(
  page: Page,
  target: Locator,
  { backwards = false, max = 80 }: { backwards?: boolean; max?: number } = {},
): Promise<void> {
  await expect(target).toBeAttached();
  const atRest = (await hasFocus(target)) ? undefined : await focusStyle(target);
  const key = tabKey(page, { backwards });
  const path: string[] = [];
  while (!(await hasFocus(target))) {
    if (path.length >= max) {
      throw new Error(
        `${key} did not reach ${target} in ${max} presses. The focus went through:\n${path.join('\n')}`,
      );
    }
    await page.keyboard.press(key);
    path.push(await describeFocus(page));
  }
  await expectFocusVisible(target, atRest);
}

/**
 * Presses `key` until the focus is on `target`, for the arrow keys of a menu,
 * listbox or radio group. Fails after `max` presses.
 */
export async function arrowTo(page: Page, target: Locator, key: string, max = 30): Promise<void> {
  for (let i = 0; i < max && !(await hasFocus(target)); i++) await page.keyboard.press(key);
  await expect(target).toBeFocused();
}

/** Selects what the focused field holds and types `text` over it. */
export async function retype(page: Page, text: string): Promise<void> {
  await page.keyboard.press('ControlOrMeta+A');
  await page.keyboard.type(text);
}
