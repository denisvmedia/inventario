#!/usr/bin/env node
// Reports, per locale, which English pages of the docs site are translated
// and whether each translation is current.
//
//   current  the page's `sourceHash` is the blob SHA of the English file now
//   stale    the English file changed after the translation, or the page has
//            no valid `sourceHash`
//   missing  no translation; the site serves the English page
//   orphaned a translation whose English page no longer exists
//
// It also lists headings in translated pages that lack a `{#id}` suffix.
//
// Usage (from the repository root or anywhere):
//   node docs/site/scripts/translation-status.mjs             plain text
//   node docs/site/scripts/translation-status.mjs --markdown  GitHub Markdown, for a job summary
//   node docs/site/scripts/translation-status.mjs --strict    exit 1 unless every page is current and
//                                                              every translated heading has a {#id}
//
// No dependencies: Node's standard library only.
import { readdirSync, readFileSync } from 'node:fs';
import { join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gitBlobSha, SOURCE_HASH_PATTERN } from '../src/lib/source-hash.mjs';

// The non-root locales of astro.config.mjs; each is a directory under
// src/content/docs/.
const LOCALES = ['cs', 'ru'];

const docsDir = fileURLToPath(new URL('../src/content/docs/', import.meta.url));
const repoRelDocsDir = 'docs/site/src/content/docs';
const args = new Set(process.argv.slice(2));
const unknown = [...args].filter((a) => !['--markdown', '--strict', '--help', '-h'].includes(a));
if (args.has('--help') || args.has('-h') || unknown.length > 0) {
  if (unknown.length > 0) console.error(`Unknown argument: ${unknown.join(' ')}`);
  console.error('Usage: node docs/site/scripts/translation-status.mjs [--markdown] [--strict]');
  process.exit(unknown.length > 0 ? 2 : 0);
}
const markdown = args.has('--markdown');
const strict = args.has('--strict');

/** Page files under `dir`, keyed by slug ("items", "index"). */
function pages(dir, skipDirs = []) {
  /** @type {Map<string, string>} */
  const found = new Map();
  const walk = (current) => {
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const path = join(current, entry.name);
      if (entry.isDirectory()) {
        if (current === dir && skipDirs.includes(entry.name)) continue;
        walk(path);
      } else if (/\.mdx?$/.test(entry.name)) {
        found.set(relative(dir, path).split(sep).join('/').replace(/\.mdx?$/, ''), path);
      }
    }
  };
  walk(dir);
  return found;
}

/** The `sourceHash` frontmatter value, or undefined. */
function sourceHashOf(text) {
  const frontmatter = /^---\r?\n([\s\S]*?)\r?\n---\r?\n/.exec(text)?.[1] ?? '';
  // A quoted or bare value, optionally followed by a YAML comment.
  const match = /^sourceHash:[ \t]*(?:"([^"]*)"|'([^']*)'|([^\s#"']+))[ \t]*(?:#.*)?$/m.exec(frontmatter);
  return match ? (match[1] ?? match[2] ?? match[3]) : undefined;
}

/** Body headings (outside code fences) that do not end in `{#id}`. */
function headingsWithoutId(text) {
  const body = text.replace(/^---\r?\n[\s\S]*?\r?\n---\r?\n/, '');
  const missing = [];
  /** The open fence's marker ("```", "~~~~", ...), or null outside a fence. */
  let fence = null;
  for (const line of body.split(/\r?\n/)) {
    if (fence !== null) {
      // Only a run of the same character, at least as long, with nothing
      // after it, closes the fence.
      const closing = /^\s{0,3}(`{3,}|~{3,})\s*$/.exec(line)?.[1];
      if (closing && closing[0] === fence[0] && closing.length >= fence.length) fence = null;
      continue;
    }
    const opening = /^\s{0,3}(`{3,}|~{3,})/.exec(line)?.[1];
    if (opening) {
      fence = opening;
      continue;
    }
    if (/^#{1,6}\s/.test(line) && !/\\?\{#[^\s{}]+\}\s*$/.test(line)) {
      missing.push(line.trim());
    }
  }
  return missing;
}

const english = pages(docsDir, LOCALES);
/** @type {Map<string, string>} */
const englishSha = new Map([...english].map(([slug, path]) => [slug, gitBlobSha(readFileSync(path))]));

/**
 * @typedef {{ status: 'current' | 'stale' | 'missing' | 'orphaned', reason?: string, hint?: string, noId?: string[] }} Cell
 * @type {Map<string, Map<string, Cell>>} locale -> slug -> cell
 */
const report = new Map();
for (const locale of LOCALES) {
  const translated = pages(join(docsDir, locale));
  /** @type {Map<string, Cell>} */
  const cells = new Map();
  for (const slug of english.keys()) {
    const path = translated.get(slug);
    if (!path) {
      cells.set(slug, { status: 'missing' });
      continue;
    }
    const text = readFileSync(path, 'utf8');
    const noId = headingsWithoutId(text);
    const hash = sourceHashOf(text);
    const current = englishSha.get(slug);
    if (!hash) cells.set(slug, { status: 'stale', reason: 'no sourceHash', noId });
    else if (!SOURCE_HASH_PATTERN.test(hash)) cells.set(slug, { status: 'stale', reason: 'invalid sourceHash', noId });
    else if (hash !== current)
      cells.set(slug, {
        status: 'stale',
        reason: 'English changed',
        // The recorded blob against the English file as it is on disk, which
        // also works before the English change is committed.
        hint: `git diff ${hash.slice(0, 12)} -- ${repoRelDocsDir}/${relative(docsDir, english.get(slug)).split(sep).join('/')}`,
        noId,
      });
    else cells.set(slug, { status: 'current', noId });
  }
  for (const slug of translated.keys()) {
    if (!english.has(slug)) cells.set(slug, { status: 'orphaned', reason: 'no English page' });
  }
  report.set(locale, cells);
}

const slugs = [...new Set([...report.values()].flatMap((cells) => [...cells.keys()]))].sort((a, b) =>
  a === 'index' ? -1 : b === 'index' ? 1 : a.localeCompare(b),
);
const label = (cell) => (cell ? (cell.reason ? `${cell.status} (${cell.reason})` : cell.status) : '');
const counts = (cells) => {
  const n = { current: 0, stale: 0, missing: 0, orphaned: 0 };
  for (const cell of cells.values()) n[cell.status] += 1;
  return n;
};
const summary = (locale) => {
  const n = counts(report.get(locale));
  const parts = [`${n.current} current`, `${n.stale} stale`, `${n.missing} missing`];
  if (n.orphaned) parts.push(`${n.orphaned} orphaned`);
  return `${locale}: ${parts.join(', ')} of ${english.size} pages`;
};

/**
 * Per-page notes: how to see what changed, and headings without `{#id}`.
 * @param {(s: string) => string} code formats a command or a heading
 */
function notes(code) {
  const out = [];
  for (const [locale, cells] of report) {
    for (const slug of slugs) {
      const cell = cells.get(slug);
      if (!cell) continue;
      if (cell.hint) out.push(`${locale}/${slug}: English changed since the translation, see ${code(cell.hint)}`);
      if (cell.noId?.length) {
        out.push(`${locale}/${slug}: headings without {#id}: ${cell.noId.map(code).join(', ')}`);
      }
    }
  }
  return out;
}

if (markdown) {
  const out = ['## Docs translation status', ''];
  for (const locale of LOCALES) out.push(`- ${summary(locale)}`);
  out.push('', `| Page | ${LOCALES.join(' | ')} |`, `| --- | ${LOCALES.map(() => '---').join(' | ')} |`);
  for (const slug of slugs) {
    out.push(`| \`${slug}\` | ${LOCALES.map((l) => label(report.get(l).get(slug))).join(' | ')} |`);
  }
  const list = notes((x) => (x.includes('`') ? `\`\` ${x} \`\`` : `\`${x}\``));
  if (list.length) {
    out.push('', `Pages are under \`${repoRelDocsDir}/\`.`, '');
    for (const note of list) out.push(`- ${note}`);
  }
  console.log(out.join('\n'));
} else {
  for (const locale of LOCALES) console.log(summary(locale));
  console.log('');
  const width = Math.max(4, ...slugs.map((s) => s.length));
  const colWidth = Math.max(...LOCALES.map((l) => Math.max(l.length, ...slugs.map((s) => label(report.get(l).get(s)).length))));
  console.log(['Page'.padEnd(width), ...LOCALES.map((l) => l.padEnd(colWidth))].join('  ').trimEnd());
  for (const slug of slugs) {
    console.log([slug.padEnd(width), ...LOCALES.map((l) => label(report.get(l).get(slug)).padEnd(colWidth))].join('  ').trimEnd());
  }
  const list = notes((x) => `"${x}"`);
  if (list.length) {
    console.log('');
    for (const note of list) console.log(note);
  }
}

if (strict) {
  const incomplete = [...report.values()].some((cells) =>
    [...cells.values()].some((c) => c.status !== 'current' || (c.noId?.length ?? 0) > 0),
  );
  process.exit(incomplete ? 1 : 0);
}
