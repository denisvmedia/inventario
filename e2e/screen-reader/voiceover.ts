/**
 * Drives a flow the way a VoiceOver user does and writes down what VoiceOver
 * says (#3323).
 *
 * The keys go through VoiceOver, as macOS key events to the frontmost app:
 * Tab and Shift+Tab move the focus and VoiceOver follows it, VO+Space acts on
 * the item in the VoiceOver cursor, VO+Right reads on, and Enter, Space, the
 * arrow keys and Escape reach the page as they do for a user. Nothing is
 * clicked or filled through a locator; the DOM is only read, to know when the
 * focus has arrived where a step needs it.
 *
 * Every step is written to a transcript, `transcripts/<test>.md`, with the
 * keys pressed and the phrases VoiceOver spoke meanwhile. Guidepup reads
 * VoiceOver's last phrase every 50 ms, so a phrase interrupted within that
 * time can be missing, and the same phrase spoken twice in a row shows once.
 */
import { execFile } from 'node:child_process';
import { mkdir, writeFile } from 'node:fs/promises';
import { release } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { voiceOverTest, type VoiceOverPlaywright } from '@guidepup/playwright';
import { expect, type Locator, type Page, type TestInfo } from '@playwright/test';

import { ensureAuthenticated } from '../tests/includes/auth.js';
import { describeFocus } from '../utils/keyboard.js';

export const TRANSCRIPTS = fileURLToPath(new URL('./transcripts/', import.meta.url));

interface Step {
  keys: string;
  heard: string[];
  note?: string;
}

interface Section {
  title: string;
  steps: Step[];
}

/** An action, or the element or condition that shows it took effect. */
type Effect = Locator | (() => Promise<boolean>);

interface Listen {
  /** After the keys, keep reading what VoiceOver says for up to this long. */
  listen?: number;
  /** Stop listening once a phrase matches. */
  until?: RegExp;
}

const delay = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

function clean(phrase: string): string {
  return phrase
    .trim()
    .replace(/^missing value$/, '')
    .replace(/\s\s+/g, ' ');
}

/** VoiceOver's last phrase, read from VoiceOver at this moment. */
function lastPhraseNow(): Promise<string> {
  const script = [
    'tell application "VoiceOver"',
    'with transaction',
    'return content of last phrase',
    'end transaction',
    'end tell',
  ].join('\n');
  return new Promise((resolve) => {
    const child = execFile('/usr/bin/osascript', [], { timeout: 5_000 }, (error, stdout) => {
      resolve(error ? '' : clean(String(stdout)));
    });
    child.stdin?.end(script);
  });
}

async function holds(effect: Effect): Promise<boolean> {
  if (typeof effect === 'function') return effect();
  return effect.isVisible().catch(() => false);
}

async function isFocused(target: Locator): Promise<boolean> {
  return target
    .evaluate((el) => el === document.activeElement || el.contains(document.activeElement))
    .catch(() => false);
}

export class Walk {
  readonly sections: Section[] = [];
  readonly notes: string[] = [];

  constructor(
    readonly page: Page,
    readonly vo: VoiceOverPlaywright,
    private readonly info: TestInfo,
  ) {
    this.sections.push({ title: '', steps: [] });
  }

  private get steps(): Step[] {
    return this.sections[this.sections.length - 1].steps;
  }

  /** Starts a new part of the transcript, for a test that walks two flows. */
  section(title: string) {
    this.sections.push({ title, steps: [] });
  }

  /** Writes an observation into the transcript, next to the steps. */
  note(text: string) {
    this.notes.push(text);
    const last = this.steps.at(-1);
    if (last) last.note = last.note ? `${last.note} ${text}` : text;
  }

  /**
   * Runs `action` and records `keys` with what VoiceOver said meanwhile, and
   * for `listen` ms after it when asked.
   */
  async step(keys: string, action: () => Promise<unknown>, opts: Listen = {}): Promise<string[]> {
    const step: Step = { keys, heard: [] };
    this.steps.push(step);
    const from = (await this.vo.spokenPhraseLog()).length;
    try {
      await action();
    } finally {
      step.heard.push(...(await this.vo.spokenPhraseLog()).slice(from).filter(Boolean));
    }
    if (opts.listen) step.heard.push(...(await this.listen(opts.listen, opts.until)));
    return step.heard;
  }

  /**
   * Reads what VoiceOver says for up to `ms`, for the announcements that
   * come after the keys: a live region, a dialog that opens late, a page
   * that loads. The phrases join Guidepup's log, so the next command does
   * not take one of them for its own.
   */
  private async listen(ms: number, until?: RegExp): Promise<string[]> {
    const log = await this.vo.spokenPhraseLog();
    let last = log.at(-1) ?? '';
    const heard: string[] = [];
    const end = Date.now() + ms;
    while (Date.now() < end) {
      const phrase = await lastPhraseNow();
      if (phrase && phrase !== last) {
        heard.push(phrase);
        last = phrase;
        if (until?.test(phrase)) {
          // The phrase that matched may still be followed by its end.
          await delay(400);
          const tail = await lastPhraseNow();
          if (tail && tail !== last) heard.push(tail);
          break;
        }
      }
      await delay(150);
    }
    log.push(...heard);
    return heard;
  }

  /** Loads `url` and moves VoiceOver into the page, as after opening a link. */
  async open(url: string, ready: Locator): Promise<string[]> {
    await this.page.goto(url);
    await ready.waitFor();
    return this.step(`open ${url}, VO+I to the web content, VO+Right`, () =>
      this.vo.navigateToWebContent({ capture: true }),
    );
  }

  /** Presses `key` through VoiceOver, as a key a user presses. */
  press(key: string, opts: Listen & { settle?: boolean } = {}): Promise<string[]> {
    return this.step(
      key,
      () => this.vo.press(key, { capture: opts.settle || opts.listen ? true : 'initial' }),
      opts,
    );
  }

  /** Types `text` into the focused field. The echo is not judged. */
  type(text: string, opts: Listen & { secret?: boolean } = {}): Promise<string[]> {
    return this.step(
      opts.secret ? 'type the password' : `type "${text}"`,
      () => this.vo.type(text, { capture: false }),
      { listen: opts.listen ?? 800, until: opts.until },
    );
  }

  /** Selects what the focused field holds and types `text` over it. */
  async retype(text: string, opts: Listen = {}): Promise<string[]> {
    await this.step('Command+A', () => this.vo.press('Command+a', { capture: false }));
    return this.type(text, opts);
  }

  /** VO+Right: VoiceOver reads the next item. */
  next(opts: Listen = {}): Promise<string[]> {
    return this.step('VO+Right', () => this.vo.next({ capture: true }), opts);
  }

  /** VO+Command+H: VoiceOver moves to the next heading. */
  nextHeading(opts: Listen = {}): Promise<string[]> {
    return this.step('VO+Command+H', () => this.vo.nextHeading({ capture: true }), opts);
  }

  /**
   * Tab (or Shift+Tab) until `target` has the focus. Fails with the path
   * the focus took when it does not get there.
   */
  async tabTo(
    target: Locator,
    { backwards = false, max = 60 }: { backwards?: boolean; max?: number } = {},
  ): Promise<string[]> {
    if (await isFocused(target)) return [];
    const key = backwards ? 'Shift+Tab' : 'Tab';
    const step: Step = { keys: key, heard: [] };
    this.steps.push(step);
    const from = (await this.vo.spokenPhraseLog()).length;
    const path: string[] = [];
    try {
      for (let presses = 1; ; presses++) {
        await this.vo.press(key);
        step.keys = `${key} ×${presses}`;
        path.push(await describeFocus(this.page));
        if (await isFocused(target)) break;
        if (presses >= max) {
          throw new Error(`${key} ×${max} did not reach ${target}. The focus went:\n${path.join('\n')}`);
        }
      }
    } finally {
      step.heard.push(...(await this.vo.spokenPhraseLog()).slice(from).filter(Boolean));
    }
    return step.heard;
  }

  /**
   * VO+Space on the item in the VoiceOver cursor, which follows the focus.
   * When nothing happens within a few seconds the transcript says so and
   * the key a VoiceOver user tries next (Enter, or `fallback`) does it.
   */
  async act(
    effect: Effect,
    what: string,
    opts: Listen & { fallback?: string } = {},
  ): Promise<string[]> {
    const { fallback = 'Enter', ...listen } = opts;
    const heard = await this.step('VO+Space', () => this.vo.act({ capture: true }), listen);
    if (await this.waitFor(effect, 3_000)) return heard;
    this.note(`VO+Space did nothing on ${what}; ${fallback} does it.`);
    const after = await this.press(fallback, { settle: true, ...listen });
    expect(await this.waitFor(effect, 5_000), `${fallback} on ${what} takes effect`).toBe(true);
    return [...heard, ...after];
  }

  async waitFor(effect: Effect, ms: number): Promise<boolean> {
    const end = Date.now() + ms;
    while (Date.now() < end) {
      if (await holds(effect)) return true;
      await delay(100);
    }
    return holds(effect);
  }

  /**
   * VoiceOver said something that matches `pattern` in `heard`. Soft, so
   * the flow goes on and the transcript stays whole; the test still fails.
   * Keep the pattern to the words the app controls: VoiceOver's own words
   * ("web dialog", "edit text") change between macOS versions.
   */
  expectHeard(heard: string[], pattern: RegExp, what: string) {
    expect.soft(heard.join(' | '), `VoiceOver announces ${what}`).toMatch(pattern);
  }

  /** Writes the transcript and attaches it to the test. */
  async write(browserVersion: string) {
    const name = this.info.titlePath
      .slice(1)
      .join(' ')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-|-$/g, '');
    const lines = [
      `# ${this.info.title}`,
      '',
      `VoiceOver ${this.vo.version ?? ''} on macOS (Darwin ${release()}), Playwright WebKit ${browserVersion}.`,
      `Result: ${this.info.status ?? 'unknown'}${this.info.error ? `: ${this.info.error.message?.split('\n')[0]}` : ''}.`,
      '',
      'Each step is the keys pressed, then what VoiceOver said until the next step.',
      'VO is Control+Option. The phrases are polled every 50 ms: one cut off sooner',
      'can be missing, and the same phrase said twice in a row shows once.',
    ];
    if (this.notes.length) {
      lines.push('', '## Notes', '', ...this.notes.map((n) => `- ${n}`));
    }
    let n = 0;
    for (const section of this.sections) {
      if (!section.steps.length) continue;
      lines.push('', `## ${section.title || 'Steps'}`, '');
      for (const step of section.steps) {
        n++;
        lines.push(`${n}. \`${step.keys}\`${step.note ? ` (${step.note})` : ''}`);
        if (!step.heard.length) lines.push('   - (nothing)');
        for (const phrase of step.heard) lines.push(`   - ${phrase.replace(/\n/g, ' ')}`);
      }
    }
    await mkdir(TRANSCRIPTS, { recursive: true });
    const file = path.join(TRANSCRIPTS, `${name}.md`);
    await writeFile(file, `${lines.join('\n')}\n`);
    await this.info.attach('voiceover-transcript', { path: file, contentType: 'text/markdown' });
  }
}

export const test = voiceOverTest.extend<{ signedIn: boolean; walk: Walk }>({
  /** Sign in before VoiceOver starts; the sign-in flow itself turns it off. */
  signedIn: [true, { option: true }],

  page: async ({ page, signedIn }, use) => {
    if (signedIn) {
      await page.goto('/');
      await ensureAuthenticated(page);
      // The sign-in clicked; keep the pointer off the page, where a menu
      // could open under it.
      await page.mouse.move(0, 0);
    }
    await use(page);
  },

  walk: async ({ page, voiceOver, browser }, use, testInfo) => {
    const walk = new Walk(page, voiceOver, testInfo);
    try {
      await use(walk);
    } finally {
      await walk.write(browser.version());
    }
  },
});

export { expect };
