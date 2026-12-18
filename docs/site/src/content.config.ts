import { defineCollection } from 'astro:content';
import { z } from 'astro/zod';
import { docsLoader } from '@astrojs/starlight/loaders';
import { docsSchema } from '@astrojs/starlight/schema';
import { SOURCE_HASH_PATTERN } from './lib/source-hash.mjs';

export const collections = {
  docs: defineCollection({
    loader: docsLoader(),
    schema: docsSchema({
      extend: z.object({
        // On a translated page (cs/, ru/): the git blob SHA of the English
        // page it was translated from (`git hash-object <english file>`).
        // When the English file no longer has this SHA, the page shows a
        // note that links to the English page (src/components/MarkdownContent.astro).
        // Quote the value: YAML reads a SHA made of digits only, or of digits
        // around one `e`, as a number.
        sourceHash: z
          .string({ error: 'sourceHash must be a quoted string, e.g. sourceHash: "<git hash-object output>"' })
          .regex(SOURCE_HASH_PATTERN, 'sourceHash must be the 40-character output of `git hash-object`')
          .optional(),
      }),
    }),
  }),
};
