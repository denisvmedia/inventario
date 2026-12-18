// @ts-check
// Explicit heading ids: `## Валюта группы {#the-group-currency}`.
//
// A translated page keeps the anchors of the English page it was made from,
// so a link such as `../groups-and-sharing/#the-group-currency` lands on the
// same section in every language. A `{#id}` suffix at the end of a heading
// sets the heading's id and is removed from its text, so it shows neither on
// the page nor in "On this page". A heading without the suffix keeps the id
// Astro generates from its text.
//
// Astro 7 renders Markdown with Sätteri. The plugin below is a Sätteri mdast
// plugin; the integration adds it to the configured processor the same way
// Starlight adds its own plugins, so the site needs no extra dependency.
//
// In an .mdx page a `{` starts an expression, so write the suffix there as
// `\{#id}`. Markdown accepts the same escaped form.

import { readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

/**
 * Pages under `dir` (an Astro output directory) where two headings share an
 * id, as "page: id" strings.
 * @param {string} dir
 */
export function duplicateHeadingIds(dir) {
  /** @type {string[]} */
  const found = [];
  const walk = (/** @type {string} */ current) => {
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const path = join(current, entry.name);
      if (entry.isDirectory()) walk(path);
      else if (entry.name.endsWith('.html')) {
        const seen = new Set();
        for (const [, id] of readFileSync(path, 'utf8').matchAll(/<h[1-6]\b[^>]*?\sid="([^"]+)"/g)) {
          if (seen.has(id)) found.push(`${relative(dir, path)}: ${id}`);
          seen.add(id);
        }
      }
    }
  };
  walk(dir);
  return found;
}

const SUFFIX = /[ \t]*\{#([^\s{}]+)\}[ \t]*$/;

/**
 * Sätteri mdast plugin factory. Called once per document, so the set of ids
 * seen is per page.
 */
export function explicitHeadingIdsPlugin() {
  /** @type {Set<string>} */
  const seen = new Set();
  return {
    name: 'inventario-explicit-heading-ids',
    /**
     * @param {any} node mdast heading
     * @param {any} ctx Sätteri mdast visitor context
     */
    heading(node, ctx) {
      const last = node.children.at(-1);
      if (last?.type !== 'text') return;
      const match = SUFFIX.exec(last.value);
      if (!match) return;
      // Smart punctuation has already run in the parser and turned `--` into
      // an en dash and `---` into an em dash, so `{#help--support}` arrives
      // as `help–support`. A generated id never contains either dash, so
      // turning them back restores the id as written.
      const id = match[1].replaceAll('\u2014', '---').replaceAll('\u2013', '--');
      if (seen.has(id)) {
        const file = ctx.fileURL ? fileURLToPath(ctx.fileURL) : 'a Markdown page';
        throw new Error(`Duplicate heading id {#${id}} in ${file}`);
      }
      seen.add(id);
      const text = last.value.slice(0, match.index);
      if (text) ctx.setField(last, 'value', text);
      else ctx.removeNode(last);
      ctx.setField(node, 'data', {
        ...node.data,
        hProperties: { ...node.data?.hProperties, id },
      });
    },
  };
}

/**
 * Astro integration that registers the plugin.
 * @returns {import('astro').AstroIntegration}
 */
export function explicitHeadingIds() {
  return {
    name: 'inventario-explicit-heading-ids',
    hooks: {
      'astro:config:setup': ({ config }) => {
        const processor = /** @type {any} */ (config.markdown.processor);
        if (processor?.name !== 'satteri') {
          throw new Error(
            `explicit-heading-ids supports the satteri Markdown processor only, not "${processor?.name}"`,
          );
        }
        processor.options.mdastPlugins.push(explicitHeadingIdsPlugin);
      },
      // The plugin sees only the headings with a suffix. Astro gives the
      // others ids from their text without reserving the explicit ones, so
      // `## First {#target}` followed by `## Target` would give both headings
      // the id "target" and send both "On this page" links to the first.
      // Check the built pages for that.
      'astro:build:done': ({ dir }) => {
        const duplicates = duplicateHeadingIds(fileURLToPath(dir));
        if (duplicates.length > 0) {
          throw new Error(`Two headings share an id; change the {#id} suffix:\n  ${duplicates.join('\n  ')}`);
        }
      },
    },
  };
}
