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

import { fileURLToPath } from 'node:url';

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
    },
  };
}
