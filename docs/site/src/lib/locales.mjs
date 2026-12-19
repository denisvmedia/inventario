// @ts-check
// The guide's locales. astro.config.mjs passes LOCALES to Starlight, and the
// scripts that cannot load Astro (scripts/translation-status.mjs and
// scripts/gen-versions.mjs) read the list from here, so a new language is
// added in one place.
//
// English is the root locale: it has no URL prefix and its pages sit directly
// in src/content/docs/. Every other key is both the URL prefix (/cs/) and the
// directory of the locale's pages (src/content/docs/cs/).

export const LOCALES = {
  root: { label: 'English', lang: 'en' },
  cs: { label: 'Čeština', lang: 'cs' },
  ru: { label: 'Русский', lang: 'ru' },
};

/** The locales pages are translated into: every key but `root`. */
export const TRANSLATION_LOCALES = Object.keys(LOCALES).filter((key) => key !== 'root');
