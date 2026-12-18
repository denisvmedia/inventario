/**
 * Drives a flow the way a VoiceOver user does and writes down what VoiceOver
 * says (#3323).
 *
 * The keys go through VoiceOver, as macOS key events to the frontmost app.
 * Tab and Shift+Tab move between controls and VoiceOver follows the focus;
 * Safari's Tab skips links, so a link is reached with VO+Command+L, VoiceOver's
 * next-link command. VO+Space acts on the item in the VoiceOver cursor,
 * VO+Right reads on, and Enter, Space, the arrow keys and Escape reach the
 * page as they do for a user. Nothing is clicked or filled through a locator;
 * the DOM is only read, to know when the focus has arrived where a step needs
 * it.
 *
 * Every step is written to a transcript, `transcripts/<test>.md`: the keys
 * pressed and the phrases VoiceOver spoke until it fell quiet. The walk reads
 * VoiceOver's last phrase every 100 ms or so, so a phrase cut off sooner can be
 * missing, and the same phrase said twice in a row shows once.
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
  /** Where the DOM focus went meanwhile, for a step that is not a Tab. */
  focus?: string[];
  /** The pointer, click and focus-out events VO+Space dispatched. */
  events?: string[];
  note?: string;
}

interface Section {
  title: string;
  steps: Step[];
}

/** The element or condition that shows an action took effect. */
type Effect = Locator | (() => Promise<boolean>);

interface Listen {
  /** After the keys, keep reading what VoiceOver says for this long. */
  listen?: number;
  /** Stop listening once a phrase matches. */
  until?: RegExp;
  /** Keep listening for at least this long, to see where the focus settles. */
  min?: number;
}

declare global {
  interface Window {
    __walkEvents?: string[];
  }
}

/**
 * Logs the events an action dispatches in the page: what VO+Space turns
 * into (a click, with or without a pointer press) and where the focus goes
 * when a control loses it.
 */
function logEvents() {
  const log: string[] = (window.__walkEvents = []);
  const name = (target: EventTarget | null) => {
    if (!(target instanceof Element)) return target ? String(target) : 'nothing';
    const id = target.getAttribute('data-testid') ?? target.id;
    return `${target.tagName.toLowerCase()}${id ? `[${id}]` : ''}`;
  };
  for (const type of ['pointerdown', 'mousedown', 'click', 'focusout']) {
    document.addEventListener(
      type,
      (event) => {
        const to = event instanceof FocusEvent ? ` to ${name(event.relatedTarget)}` : '';
        log.push(`${type}${event.isTrusted ? '' : ' (untrusted)'} on ${name(event.target)}${to}`);
      },
      true,
    );
  }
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
    .evaluate((el) => el === document.activeElement || el.contains(document.activeElement), null, {
      timeout: 1_000,
    })
    .catch(() => false);
}

export class Walk {
  readonly sections: Section[] = [{ title: '', steps: [] }];
  readonly notes: string[] = [];
  /** The phrase VoiceOver had when the walk last looked. */
  private lastHeard = '';
  /** The DOM focus when the walk last looked. */
  private lastFocus = '';

  constructor(
    readonly page: Page,
    readonly vo: VoiceOverPlaywright,
    private readonly info: TestInfo,
  ) {}

  async begin() {
    this.lastHeard = await lastPhraseNow();
  }

  private get steps(): Step[] {
    return this.sections[this.sections.length - 1].steps;
  }

  /** Starts a new part of the transcript, for a test that walks two flows. */
  section(title: string) {
    this.sections.push({ title, steps: [] });
  }

  /** Writes an observation into the transcript, next to the last step. */
  note(text: string) {
    this.notes.push(text);
    const last = this.steps.at(-1);
    if (last) last.note = last.note ? `${last.note} ${text}` : text;
  }

  /**
   * The phrases VoiceOver says from now on: each new one, until VoiceOver has
   * been quiet for `quiet` ms after the first, `until` matched, or `max` ms
   * passed. With `focus`, also where the DOM focus goes meanwhile.
   */
  private async collect({
    quiet = 900,
    max = 2_500,
    min = 0,
    until,
    focus,
  }: {
    quiet?: number;
    max?: number;
    min?: number;
    until?: RegExp;
    focus?: string[];
  } = {}): Promise<string[]> {
    const heard: string[] = [];
    const start = Date.now();
    let changed = start;
    let matched = false;
    for (;;) {
      if (focus) {
        const at = await describeFocus(this.page).catch(() => '');
        if (at && at !== this.lastFocus) focus.push(at);
        if (at) this.lastFocus = at;
      }
      const phrase = await lastPhraseNow();
      if (phrase && phrase !== this.lastHeard) {
        heard.push(phrase);
        this.lastHeard = phrase;
        changed = Date.now();
        if (until?.test(phrase)) matched = true;
      }
      const now = Date.now();
      if (now - start >= Math.max(max, min)) break;
      if (now - start < min) {
        await delay(80);
        continue;
      }
      if (matched && now - changed >= 500) break;
      if (!until && heard.length && now - changed >= quiet) break;
      await delay(80);
    }
    return heard;
  }

  /**
   * Runs `action` and records `keys` with what VoiceOver said after it:
   * until it falls quiet, or for `listen` ms when asked.
   */
  async step(keys: string, action: () => Promise<unknown>, opts: Listen = {}): Promise<string[]> {
    const step: Step = { keys, heard: [], focus: [] };
    this.steps.push(step);
    this.lastFocus = await describeFocus(this.page).catch(() => '');
    const events = keys === 'VO+Space';
    if (events) await this.page.evaluate(() => window.__walkEvents?.splice(0)).catch(() => {});
    await action();
    const heard = await this.collect({
      ...(opts.listen ? { max: opts.listen, quiet: opts.listen, until: opts.until } : {}),
      min: opts.min,
      focus: step.focus,
    });
    step.heard.push(...heard);
    if (events) {
      step.events = await this.page.evaluate(() => window.__walkEvents?.splice(0) ?? []).catch(() => []);
    }
    return step.heard;
  }

  /** Loads `url` and moves VoiceOver into the page, as after opening a link. */
  async open(url: string, ready: Locator): Promise<string[]> {
    await this.page.goto(url);
    await ready.waitFor();
    return this.step(`open ${url}, VO+I to the web content, VO+Right`, () =>
      this.vo.navigateToWebContent({ capture: false }),
    );
  }

  /** Presses `key` through VoiceOver, as a key a user presses. */
  press(key: string, opts: Listen = {}): Promise<string[]> {
    return this.step(key, () => this.vo.press(key, { capture: false }), opts);
  }

  /** Types `text` into the focused field. The echo of each letter is not judged. */
  async type(text: string, opts: Listen & { secret?: boolean } = {}): Promise<string[]> {
    const step: Step = { keys: opts.secret ? 'type the password' : `type "${text}"`, heard: [] };
    this.steps.push(step);
    await this.vo.type(text, { capture: false });
    const heard = await this.collect(
      opts.listen
        ? { max: opts.listen, quiet: opts.listen, until: opts.until }
        : { quiet: 500, max: 1_500 },
    );
    step.heard.push(...heard);
    return step.heard;
  }

  /** Selects what the focused field holds and types `text` over it. */
  async retype(text: string, opts: Listen = {}): Promise<string[]> {
    await this.step('Command+A', () => this.vo.press('Command+a', { capture: false }));
    return this.type(text, opts);
  }

  /** VO+Right: VoiceOver reads the next item. */
  next(opts: Listen = {}): Promise<string[]> {
    return this.step('VO+Right', () => this.vo.next({ capture: false }), opts);
  }

  /**
   * Tab (or Shift+Tab) until `target` has the focus. Fails with the path the
   * focus took when it does not get there, or comes round to where it began.
   */
  async tabTo(
    target: Locator,
    { backwards = false, max = 60 }: { backwards?: boolean; max?: number } = {},
  ): Promise<string[]> {
    if (await isFocused(target)) return [];
    const key = backwards ? 'Shift+Tab' : 'Tab';
    return this.until(key, () => this.vo.press(key, { capture: false }), target, max);
  }

  /**
   * VO+Command+L until the VoiceOver cursor is on the link `target`, whose
   * name `name` matches. Safari's Tab skips links; this is how a VoiceOver
   * user gets to one.
   */
  async linkTo(target: Locator, name: RegExp, { max = 40 } = {}): Promise<string[]> {
    if (await isFocused(target)) return [];
    return this.until(
      'VO+Command+L',
      () => this.vo.nextLink({ capture: false }),
      target,
      max,
      (heard) => heard.some((h) => name.test(h)),
    );
  }

  private async until(
    keys: string,
    move: () => Promise<void>,
    target: Locator,
    max: number,
    spoken?: (heard: string[]) => boolean,
  ): Promise<string[]> {
    const step: Step = { keys, heard: [] };
    this.steps.push(step);
    const path: string[] = [];
    for (let presses = 1; ; presses++) {
      await move();
      step.keys = `${keys} ×${presses}`;
      const heard = await this.collect();
      step.heard.push(...heard);
      if (await isFocused(target)) break;
      if (spoken?.(heard)) break;
      const at = await describeFocus(this.page);
      if (presses > 2 && at === path[0] && !spoken) {
        throw new Error(`${keys} came round without reaching ${target}:\n${path.join('\n')}`);
      }
      path.push(at);
      if (presses >= max) {
        throw new Error(`${keys} ×${max} did not reach ${target}:\n${path.join('\n')}`);
      }
    }
    return step.heard;
  }

  /**
   * VO+Space on the item in the VoiceOver cursor, which follows the focus.
   * When nothing happens within a few seconds the transcript says so, and the
   * key a VoiceOver user tries next (Enter, or `fallback`) does it, on `on`
   * when VO+Space took the focus off it. The walk keeps listening for at
   * least 2.5 s, to see where the focus settles.
   */
  async act(
    effect: Effect,
    what: string,
    opts: Listen & { fallback?: string; on?: Locator } = {},
  ): Promise<string[]> {
    const { fallback = 'Enter', on, ...listen } = opts;
    const heard = await this.step('VO+Space', () => this.vo.act({ capture: false }), {
      min: 2_500,
      ...listen,
    });
    if (await this.waitFor(effect, 3_000)) return heard;
    this.note(`VO+Space did nothing on ${what}; ${fallback} does it.`);
    if (on && !(await isFocused(on))) await this.tabTo(on);
    const after = await this.press(fallback, listen);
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
   * VoiceOver said something that matches `pattern` in `heard`. Soft, so the
   * flow goes on and the transcript stays whole; the test still fails. Keep
   * the pattern to the words the app controls: VoiceOver's own words ("web
   * dialog", "edit text") change between macOS versions.
   */
  expectHeard(heard: string[], pattern: RegExp, what: string) {
    expect.soft(heard.join(' | '), `VoiceOver announces ${what}`).toMatch(pattern);
  }

  /**
   * Like expectHeard, for an announcement VoiceOver is known to drop (the
   * report of #3323 lists them): a miss is written into the transcript, and
   * the test goes on.
   */
  listenFor(heard: string[], pattern: RegExp, what: string) {
    if (!pattern.test(heard.join(' | '))) this.note(`Not heard: ${what}.`);
  }

  /** Writes the transcript and attaches it to the test. */
  async write(browserVersion: string) {
    const name = this.info.titlePath
      .slice(1)
      .join(' ')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-|-$/g, '');
    const error = this.info.error?.message?.split('\n')[0];
    const lines = [
      `# ${this.info.title}`,
      '',
      `VoiceOver on macOS (Darwin ${release()}), Playwright WebKit ${browserVersion}.`,
      `Result: ${this.info.status ?? 'unknown'}${error ? `: ${error}` : ''}.`,
      '',
      'Each step is the keys pressed, then what VoiceOver said after them, and',
      'where the DOM focus moved meanwhile when it moved. VO is Control+Option.',
      'The phrases are read about every 100 ms: one cut off sooner can be',
      'missing, and the same phrase said twice in a row shows once.',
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
        if (step.focus?.length) lines.push(`   - *focus:* ${step.focus.join(' → ')}`);
        if (step.events?.length) lines.push(`   - *events:* ${step.events.join(', ')}`);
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
    await page.addInitScript(logEvents);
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
    await walk.begin();
    try {
      await use(walk);
    } finally {
      await walk.write(browser.version());
    }
  },
});

export { expect };
