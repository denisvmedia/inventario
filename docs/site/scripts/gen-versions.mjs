#!/usr/bin/env node
// gen-versions.mjs — generate the docs version index for the site root.
//
// Given a directory (the assembled `_site/` artifact containing one folder per
// published version), this:
//   (a) lists immediate subdirs that look like a version: `edge` or
//       `vX.Y` / `vX.Y.Z` (semver-ish, optional patch),
//   (b) computes the default = highest stable semver tag, else `edge`,
//   (c) writes `<dir>/versions.json` and `<dir>/index.html`
//       (meta-refresh + JS redirect to `<PAGES_PREFIX>/<default>/`),
//   (d) writes `<dir>/<locale>/index.html` for each translation locale of
//       src/lib/locales.mjs (`cs`, `ru`), a redirect to
//       `<PAGES_PREFIX>/<tag>/<locale>/` for the newest tag translated into
//       that locale, else to `<PAGES_PREFIX>/edge/<locale>/`.
//
// A tag counts as translated into a locale when every English page of the
// guide at that tag has a page of the same name under `<locale>/`. The script
// reads the tag's tree with `git ls-tree`, so it runs inside a clone that has
// the tags (the Docs workflow checks out with fetch-depth: 0). A partial
// translation does not count: v0.6.0 has two Czech pages, and its other Czech
// URLs show the English page with a "not translated" note. The script warns
// (a workflow annotation in CI) when git cannot read a built tag and when a
// locale redirects to a tag older than the latest release.
//
// It is idempotent: running it repeatedly on the same tree yields byte-identical
// output. Node built-ins only — no dependencies.
//
// Usage:
//   node scripts/gen-versions.mjs <site-dir>
//   node scripts/gen-versions.mjs --selftest   # runs the in-process tests
//
// A local run against a made-up `<site-dir>` works with empty version folders;
// a folder named after a tag this clone does not have counts as untranslated.
//
// versions.json shape:
//   { "default": "edge", "versions": [ { "slug": "edge", "label": "edge" }, ... ] }
//
// Folder/URL mapping (must match astro.config.mjs `base`):
//   _site/<ver>/  ->  https://denisvmedia.github.io/inventario/<ver>/
// so the redirect target and versions.json both live at the site ROOT,
// served from https://denisvmedia.github.io/inventario/.

import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { TRANSLATION_LOCALES } from '../src/lib/locales.mjs';

// The public path prefix the site is served under (the GitHub Pages project
// sub-path). Versions live as siblings beneath it. Keep in lockstep with
// astro.config.mjs `base` (which is `${PAGES_PREFIX}/<DOCS_VERSION>/`).
export const PAGES_PREFIX = '/inventario';

const EDGE = 'edge';
// The guide's pages, relative to the repository root, in every version's tree.
const CONTENT_DIR = 'docs/site/src/content/docs';
const PAGE_RE = /\.mdx?$/;
// vX.Y or vX.Y.Z (patch optional). No pre-release/build metadata — releases
// here are plain tags.
const VERSION_RE = /^v(\d+)\.(\d+)(?:\.(\d+))?$/;

/** Is `name` a recognised version folder? */
export function isVersionFolder(name) {
  return name === EDGE || VERSION_RE.test(name);
}

/** Parse a `vX.Y[.Z]` tag into a comparable [major, minor, patch] tuple, or null. */
export function parseSemver(name) {
  const m = VERSION_RE.exec(name);
  if (!m) return null;
  return [Number(m[1]), Number(m[2]), m[3] === undefined ? 0 : Number(m[3])];
}

/** Compare two semver tuples; returns >0 if a>b, <0 if a<b, 0 if equal. */
function cmpSemver(a, b) {
  for (let i = 0; i < 3; i++) {
    if (a[i] !== b[i]) return a[i] - b[i];
  }
  return 0;
}

/**
 * Compute the default version: highest stable semver tag among `slugs`, or
 * `edge` if there are no tags. Returns `edge` even when `edge` itself is
 * absent (callers always publish edge first), so the redirect never dangles
 * worse than the existing fallback.
 */
export function computeDefault(slugs) {
  let best = null;
  for (const slug of slugs) {
    const sv = parseSemver(slug);
    if (sv && (best === null || cmpSemver(sv, best.sv) > 0)) {
      best = { slug, sv };
    }
  }
  return best ? best.slug : EDGE;
}

/**
 * Build the versions.json object for a set of folder slugs.
 * Ordering: `edge` first (if present), then semver tags newest-first.
 */
export function buildIndex(slugs) {
  const tags = slugs
    .filter((s) => parseSemver(s))
    .sort((a, b) => cmpSemver(parseSemver(b), parseSemver(a)));
  const ordered = [];
  if (slugs.includes(EDGE)) ordered.push(EDGE);
  ordered.push(...tags);
  return {
    default: computeDefault(slugs),
    versions: ordered.map((slug) => ({ slug, label: slug })),
  };
}

/**
 * Is `locale` translated in a tree whose content files are `files` (paths
 * relative to CONTENT_DIR)? It is when every English page has a page of the
 * same name, `.md` or `.mdx`, under `<locale>/`. `locales` lists every
 * translation locale, whose directories are not English pages.
 */
export function isTranslated(files, locale, locales = TRANSLATION_LOCALES) {
  const pages = files.filter((f) => PAGE_RE.test(f)).map((f) => f.replace(PAGE_RE, ''));
  const english = pages.filter((p) => !locales.some((l) => p.startsWith(`${l}/`)));
  const prefix = `${locale}/`;
  const translated = new Set(pages.filter((p) => p.startsWith(prefix)).map((p) => p.slice(prefix.length)));
  return english.length > 0 && english.every((p) => translated.has(p));
}

/**
 * The version each locale's redirect points at: the newest tag among `slugs`
 * for which `translatedIn(tag, locale)` holds, else `edge`.
 */
export function computeLocaleTargets(slugs, locales, translatedIn) {
  const tags = buildIndex(slugs).versions.map((v) => v.slug).filter((s) => s !== EDGE);
  return Object.fromEntries(locales.map((locale) => [locale, tags.find((tag) => translatedIn(tag, locale)) ?? EDGE]));
}

/**
 * The content files of the guide at git `ref`, relative to CONTENT_DIR, or
 * null when git cannot read them (no such ref in this clone, or no guide).
 */
export function gitContentFiles(ref) {
  try {
    const out = execFileSync(
      'git',
      // `<ref>:<path>` names the path from the repository root, and
      // --full-tree stops ls-tree from listing only what lies under the
      // current directory, so any directory of the clone works.
      ['ls-tree', '-r', '-z', '--full-tree', '--name-only', `${ref}:${CONTENT_DIR}`],
      { cwd: fileURLToPath(new URL('.', import.meta.url)), encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
    );
    return out.split('\0').filter(Boolean);
  } catch {
    return null;
  }
}

/** Minimal HTML that redirects to `<PAGES_PREFIX>/<path>/`. */
export function renderRedirectHtml(path) {
  const target = `${PAGES_PREFIX}/${path}/`;
  return `<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8" />
    <meta http-equiv="refresh" content="0; url=${target}" />
    <link rel="canonical" href="${target}" />
    <title>Inventario documentation</title>
    <script>location.replace(${JSON.stringify(target)});</script>
  </head>
  <body>
    <p>Redirecting to the <a href="${target}">Inventario documentation</a>&hellip;</p>
  </body>
</html>
`;
}

/** Stable, pretty JSON with a trailing newline (idempotent on re-run). */
function renderVersionsJson(index) {
  return JSON.stringify(index, null, 2) + '\n';
}

/**
 * Generate versions.json, index.html and `<locale>/index.html` into `dir`
 * from its version subfolders. `contentFiles(tag)` lists the guide's content
 * files at a tag, or returns null (see gitContentFiles); the self-test passes
 * its own. Returns the computed index, the locale targets and the tags whose
 * files could not be read, for logging/testing.
 */
export function generate(
  dir,
  { contentFiles = (tag) => gitContentFiles(`refs/tags/${tag}`), locales = TRANSLATION_LOCALES } = {},
) {
  const entries = readdirSync(dir, { withFileTypes: true });
  const slugs = entries
    .filter((e) => e.isDirectory() && isVersionFolder(e.name))
    .map((e) => e.name);
  const index = buildIndex(slugs);
  writeFileSync(join(dir, 'versions.json'), renderVersionsJson(index));
  writeFileSync(join(dir, 'index.html'), renderRedirectHtml(index.default));

  const files = new Map();
  const translatedIn = (tag, locale) => {
    if (!files.has(tag)) files.set(tag, contentFiles(tag));
    const list = files.get(tag);
    return list !== null && isTranslated(list, locale, locales);
  };
  const localeTargets = computeLocaleTargets(slugs, locales, translatedIn);
  for (const [locale, slug] of Object.entries(localeTargets)) {
    mkdirSync(join(dir, locale), { recursive: true });
    writeFileSync(join(dir, locale, 'index.html'), renderRedirectHtml(`${slug}/${locale}`));
  }
  const unreadable = [...files].filter(([, list]) => list === null).map(([tag]) => tag);
  return { index, localeTargets, unreadable };
}

/**
 * Warnings about a generate() result. A built tag whose guide git cannot read
 * counts as untranslated, which is right only for a local run against
 * made-up folders. A locale whose redirect lands on a tag older than the
 * latest release means that release is not fully translated, and the
 * redirect falls further behind with each such release.
 */
export function warnings({ index, localeTargets, unreadable }) {
  const out = unreadable.map((tag) => `cannot read the guide of ${tag} with git; counting it as untranslated`);
  for (const [locale, slug] of Object.entries(localeTargets)) {
    if (slug !== EDGE && slug !== index.default) {
      out.push(
        `${index.default} is not fully translated into ${locale} (node docs/site/scripts/translation-status.mjs lists the missing pages); ${PAGES_PREFIX}/${locale}/ redirects to ${slug}`,
      );
    }
  }
  return out;
}

// --- self-test --------------------------------------------------------------
function selftest() {
  const assert = (cond, msg) => {
    if (!cond) {
      console.error(`FAIL: ${msg}`);
      process.exitCode = 1;
      throw new Error(msg);
    }
  };

  // Pure-function checks.
  assert(isVersionFolder('edge'), 'edge is a version folder');
  assert(isVersionFolder('v1.0.0'), 'v1.0.0 is a version folder');
  assert(isVersionFolder('v1.2'), 'v1.2 (no patch) is a version folder');
  assert(!isVersionFolder('latest'), 'latest is not a version folder');
  assert(!isVersionFolder('_astro'), '_astro is not a version folder');
  assert(!isVersionFolder('v1'), 'v1 (no minor) is not a version folder');

  assert(computeDefault(['edge']) === 'edge', 'no tags -> default edge');
  assert(
    computeDefault(['edge', 'v1.0.0', 'v1.2.0']) === 'v1.2.0',
    'highest minor wins',
  );
  assert(
    computeDefault(['edge', 'v1.2.0', 'v1.2.10', 'v1.2.2']) === 'v1.2.10',
    'numeric (not lexical) patch comparison',
  );
  assert(
    computeDefault(['v2.0.0', 'v10.0.0', 'edge']) === 'v10.0.0',
    'numeric major comparison',
  );

  const idx = buildIndex(['v1.0.0', 'edge', 'v1.2.0']);
  assert(idx.default === 'v1.2.0', 'sample default v1.2.0');
  assert(idx.versions[0].slug === 'edge', 'edge listed first');
  assert(idx.versions[1].slug === 'v1.2.0', 'newest tag second');
  assert(idx.versions[2].slug === 'v1.0.0', 'older tag last');

  // Translation detection. English pages sit at the top level, translations
  // one directory deeper under their locale.
  const locales = ['cs', 'ru'];
  const english = ['index.mdx', 'items.md', 'guide/setup.md', 'assets/note.txt'];
  const csComplete = ['cs/index.mdx', 'cs/items.md', 'cs/guide/setup.md'];
  // The shape of v0.6.0: the home page and one more, the rest falls back.
  const ruPartial = ['ru/index.mdx', 'ru/items.md'];
  assert(isTranslated([...english, ...csComplete], 'cs', locales), 'every English page translated -> translated');
  assert(!isTranslated([...english, ...ruPartial], 'ru', locales), 'some English pages missing -> not translated');
  assert(
    isTranslated(['index.mdx', 'items.md', 'cs/index.md', 'cs/items.mdx'], 'cs', locales),
    '.md and .mdx are the same page',
  );
  assert(
    isTranslated([...english, ...csComplete, ...ruPartial], 'cs', locales),
    "another locale's pages are not English pages",
  );
  assert(!isTranslated(['cs/index.mdx'], 'cs', locales), 'no English pages -> not translated');
  assert(!isTranslated([], 'cs', locales), 'no pages -> not translated');
  assert(!isTranslated([...english, 'cs/index.mdx'], 'cs', locales), 'home page alone -> not translated');

  const targets = computeLocaleTargets(
    ['edge', 'v1.0.0', 'v1.2.0'],
    locales,
    (tag, locale) => locale === 'cs' && tag === 'v1.0.0',
  );
  assert(targets.cs === 'v1.0.0', 'newest translated tag wins even when a newer tag is not translated');
  assert(targets.ru === 'edge', 'no translated tag -> edge');
  const behind = warnings({ index: buildIndex(['edge', 'v1.0.0', 'v1.2.0']), localeTargets: targets, unreadable: [] });
  assert(
    behind.length === 1 && behind[0].includes('into cs') && behind[0].includes('redirects to v1.0.0'),
    'warns when a locale redirects to a tag older than the latest release, not when it falls back to edge',
  );
  assert(computeLocaleTargets(['edge'], locales, () => true).cs === 'edge', 'no tags -> edge');
  assert(
    computeLocaleTargets(['edge', 'v1.2.0', 'v1.10.0'], locales, () => true).cs === 'v1.10.0',
    'semver (not lexical) order for locale targets',
  );

  // The real git lookup, from this checkout: run from the script's directory,
  // it must still list the whole content tree.
  const head = gitContentFiles('HEAD');
  assert(head !== null && head.includes('index.mdx'), 'git lists the guide at HEAD');
  assert(gitContentFiles('refs/tags/v999.999.999') === null, 'a tag this clone does not have -> null');
  assert(
    TRANSLATION_LOCALES.length > 0 && !TRANSLATION_LOCALES.includes('root'),
    'translation locales come from src/lib/locales.mjs without root',
  );

  // Idempotent filesystem round-trip on a sample {edge, v0.9.0, v1.0.0,
  // v1.2.0}: Czech is translated in v1.0.0 and v1.2.0, Russian in no tag
  // (partial in v1.2.0, absent in v1.0.0, and git cannot read v0.9.0), so
  // cs goes to v1.2.0 and ru to edge.
  const contentFiles = (tag) =>
    ({
      'v1.2.0': [...english, ...csComplete, ...ruPartial],
      'v1.0.0': [...english, ...csComplete],
    })[tag] ?? null;
  const tmp = mkdtempSync(join(tmpdir(), 'gen-versions-'));
  try {
    for (const v of ['edge', 'v0.9.0', 'v1.0.0', 'v1.2.0', '_astro', 'assets']) {
      mkdirSync(join(tmp, v));
    }
    const read = () =>
      ['versions.json', 'index.html', 'cs/index.html', 'ru/index.html'].map((f) => readFileSync(join(tmp, f), 'utf8'));
    const first = generate(tmp, { contentFiles, locales });
    assert(first.index.default === 'v1.2.0', 'fs sample default v1.2.0');
    assert(first.localeTargets.cs === 'v1.2.0', 'fs sample cs -> v1.2.0');
    assert(first.localeTargets.ru === 'edge', 'fs sample ru -> edge');
    assert(first.unreadable.join() === 'v0.9.0', 'fs sample: v0.9.0 unreadable');
    const notes = warnings(first);
    assert(notes.length === 1 && notes[0].includes('v0.9.0'), 'warns about the unreadable tag only');
    const [json1, html1, cs1, ru1] = read();
    assert(html1.includes('/inventario/v1.2.0/'), 'redirect points at default');
    assert(!json1.includes('_astro') && !json1.includes('assets'), 'non-version dirs ignored');
    for (const [html, target] of [
      [cs1, '/inventario/v1.2.0/cs/'],
      [ru1, '/inventario/edge/ru/'],
    ]) {
      assert(html.includes(`content="0; url=${target}"`), `meta refresh to ${target}`);
      assert(html.includes(`<link rel="canonical" href="${target}" />`), `canonical ${target}`);
      assert(html.includes(`location.replace("${target}")`), `script redirect to ${target}`);
      assert(html.includes(`<a href="${target}">`), `visible link to ${target}`);
    }
    // Re-run must be byte-identical (idempotent).
    generate(tmp, { contentFiles, locales });
    const second = read();
    assert([json1, html1, cs1, ru1].every((text, i) => text === second[i]), 'idempotent on re-run');

    console.log('versions.json for {edge, v0.9.0, v1.0.0, v1.2.0}:');
    console.log(json1);
    console.log('index.html redirect target: /inventario/v1.2.0/');
    console.log('cs/index.html redirect target: /inventario/v1.2.0/cs/ (translated in v1.2.0)');
    console.log('ru/index.html redirect target: /inventario/edge/ru/ (no tag translated)');
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }

  if (!process.exitCode) console.log('gen-versions.mjs --selftest: OK');
}

// --- CLI --------------------------------------------------------------------
function main() {
  const arg = process.argv[2];
  if (arg === '--selftest') {
    selftest();
    return;
  }
  if (!arg) {
    console.error('usage: node scripts/gen-versions.mjs <site-dir> | --selftest');
    process.exitCode = 2;
    return;
  }
  if (!existsSync(arg)) {
    console.error(`error: directory not found: ${arg}`);
    process.exitCode = 2;
    return;
  }
  const result = generate(arg);
  const { index, localeTargets } = result;
  console.log(`wrote ${join(arg, 'versions.json')} (default=${index.default}, versions=${index.versions.map((v) => v.slug).join(', ')})`);
  for (const [locale, slug] of Object.entries(localeTargets)) {
    console.log(`wrote ${join(arg, locale, 'index.html')} (redirect to ${PAGES_PREFIX}/${slug}/${locale}/)`);
  }
  // A workflow annotation in GitHub Actions; the deploy goes on regardless.
  for (const note of warnings(result)) {
    console.warn(process.env.GITHUB_ACTIONS === 'true' ? `::warning::${note}` : `warning: ${note}`);
  }
}

// Run only when invoked directly (not when imported for tests).
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  main();
}
