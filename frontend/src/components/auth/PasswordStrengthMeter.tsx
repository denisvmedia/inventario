import type { TranslationKeys } from "@zxcvbn-ts/core"
import { useEffect, useMemo, useState } from "react"
import { useTranslation } from "react-i18next"

import { cn } from "@/lib/utils"

interface PasswordStrengthMeterProps {
  password: string
  // Personal-context strings (name, email, group). Fed into zxcvbn so a
  // password derived from these scores low. Internally stable: the array is
  // joined into a memoized key so the effect doesn't re-fire on each parent
  // render that produces a fresh array reference.
  userInputs?: string[]
  // Hint copy under the meter when the field is empty. Defaults to the
  // server's password rule, which the auth schemas check.
  hintKey?: string
  // data-testid for the meter root. The label and suggestion lines get
  // suffixed testIds (`-label`, `-suggestion`) so e2e can assert text.
  testId?: string
}

// Synchronous heuristic — used for the very first paint and as a fallback
// when zxcvbn-ts hasn't loaded yet (or the dynamic import failed). It's
// intentionally generous: we'd rather show a high score the user can lower
// once zxcvbn arrives than show 0 while typing. Length is the dominant
// signal, with extra points for character-class diversity. The classes take
// letters and digits of any script, so a Czech or Russian letter counts as a
// letter, not as a symbol. The server asks for 8 to 256 characters and
// refuses common, personal and patterned passwords; the score is advice.
export function scorePassword(password: string): 0 | 1 | 2 | 3 | 4 {
  if (!password) return 0
  let score = 0
  if (password.length >= 8) score++
  if (password.length >= 12) score++
  const classes =
    Number(/\p{Ll}/u.test(password)) +
    Number(/\p{Lu}/u.test(password)) +
    Number(/\p{Nd}/u.test(password)) +
    Number(/[^\p{L}\p{N}]/u.test(password))
  if (classes >= 2) score++
  if (classes >= 3 && password.length >= 10) score++
  return Math.min(score, 4) as 0 | 1 | 2 | 3 | 4
}

interface ZxcvbnScore {
  score: 0 | 1 | 2 | 3 | 4
  // The key of zxcvbn's first suggestion, such as "anotherWord".
  suggestion?: string
}

interface ZxcvbnState extends ZxcvbnScore {
  // The (password, userInputs) pair this score is for. When the parent
  // updates either, render falls back to the heuristic until the new score
  // arrives — ensures the displayed score never drifts from the typed
  // password mid-keystroke.
  password: string
  userInputsKey: string
}

type ZxcvbnScorer = (password: string, userInputs?: string[]) => ZxcvbnScore

let zxcvbnLoader: Promise<ZxcvbnScorer> | null = null

// Lazy-load zxcvbn-ts core + the English/common dictionaries the first
// time someone requests scoring. Dictionaries are large (the English word
// list alone weighs in around half a megabyte gzipped) and ship as their
// own Vite chunks via dynamic import — keeping the auth pages out of the
// main bundle. The promise is memoized: every subsequent call shares the
// same configured scorer. Exposed for tests via `__resetZxcvbnLoader`.
async function loadZxcvbn(): Promise<ZxcvbnScorer> {
  if (!zxcvbnLoader) {
    zxcvbnLoader = (async () => {
      // @zxcvbn-ts/language-en publishes on a slower cadence than core and
      // language-common, so their versions in package.json differ.
      const [core, common, en] = await Promise.all([
        import("@zxcvbn-ts/core"),
        import("@zxcvbn-ts/language-common"),
        import("@zxcvbn-ts/language-en"),
      ])
      // v4 dropped the global zxcvbn()/zxcvbnOptions singletons in favour of
      // an instance: build one configured factory and reuse it for every
      // score. The dictionaries are large, so we only ever want a single one.
      // The English pack gives its word lists only. Without `translations`
      // zxcvbn returns its feedback as keys, which the meter looks up in
      // the auth namespace, so the hint follows the user's language.
      const zxcvbn = new core.ZxcvbnFactory({
        graphs: common.adjacencyGraphs,
        dictionary: {
          ...common.dictionary,
          ...en.dictionary,
        },
      })
      const scorer: ZxcvbnScorer = (password, userInputs) => {
        const result = zxcvbn.check(password, userInputs)
        return {
          score: result.score as 0 | 1 | 2 | 3 | 4,
          suggestion: result.feedback?.suggestions?.[0],
        }
      }
      return scorer
    })().catch((err) => {
      // Reset on failure so a transient network blip on the chunk download
      // doesn't permanently keep the meter in heuristic-only mode for the
      // session — the next typed character retries the load.
      zxcvbnLoader = null
      throw err
    })
  }
  return zxcvbnLoader
}

// Test-only escape hatch — lets unit tests start each test with a fresh
// loader so a previous test's failed import doesn't leak into the next.
export function __resetZxcvbnLoader() {
  zxcvbnLoader = null
}

const STRENGTH_LABELS = [
  "auth:passwordStrength.veryWeak",
  "auth:passwordStrength.weak",
  "auth:passwordStrength.fair",
  "auth:passwordStrength.good",
  "auth:passwordStrength.strong",
] as const

type SuggestionKey = keyof TranslationKeys["suggestions"]

// The auth key of the hint for each suggestion key zxcvbn can return. The
// Record type fails the typecheck when a zxcvbn upgrade adds a key.
const SUGGESTIONS: Record<SuggestionKey, string> = {
  allUppercase: "auth:passwordStrength.suggestions.allUppercase",
  anotherWord: "auth:passwordStrength.suggestions.anotherWord",
  associatedYears: "auth:passwordStrength.suggestions.associatedYears",
  capitalization: "auth:passwordStrength.suggestions.capitalization",
  dates: "auth:passwordStrength.suggestions.dates",
  l33t: "auth:passwordStrength.suggestions.l33t",
  longerKeyboardPattern: "auth:passwordStrength.suggestions.longerKeyboardPattern",
  noNeed: "auth:passwordStrength.suggestions.noNeed",
  pwned: "auth:passwordStrength.suggestions.pwned",
  recentYears: "auth:passwordStrength.suggestions.recentYears",
  repeated: "auth:passwordStrength.suggestions.repeated",
  reverseWords: "auth:passwordStrength.suggestions.reverseWords",
  sequences: "auth:passwordStrength.suggestions.sequences",
  useWords: "auth:passwordStrength.suggestions.useWords",
}

// A key the map does not know shows no hint rather than the raw key.
function suggestionI18nKey(key: string | undefined): string | undefined {
  return key && Object.hasOwn(SUGGESTIONS, key) ? SUGGESTIONS[key as SuggestionKey] : undefined
}

const BAR_COLORS = [
  "bg-destructive/80",
  "bg-destructive/70",
  "bg-amber-500/70",
  "bg-emerald-500/70",
  "bg-emerald-500",
] as const

export function PasswordStrengthMeter({
  password,
  userInputs,
  hintKey = "auth:passwordStrength.hint",
  testId,
}: PasswordStrengthMeterProps) {
  const { t } = useTranslation()
  const [zxcvbnState, setZxcvbnState] = useState<ZxcvbnState | null>(null)
  // Pin a stable key for the user-inputs array so a fresh `[name, email]`
  // every parent render doesn't re-fire the effect — only an actual change
  // in the underlying values should trigger a re-score.
  const userInputsKey = useMemo(() => userInputs?.join("\u0000") ?? "", [userInputs])

  useEffect(() => {
    if (!password) return
    let cancelled = false
    loadZxcvbn()
      .then((scorer) => {
        if (cancelled) return
        const result = scorer(password, userInputs)
        setZxcvbnState({ ...result, password, userInputsKey })
      })
      .catch(() => {
        // Heuristic stays in place; nothing more to do.
      })
    return () => {
      cancelled = true
    }
    // userInputsKey stands in for the userInputs array dependency.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [password, userInputsKey])

  // Only honor zxcvbn output when it matches the current input. As the
  // user types, we fall back to the heuristic until the next async score
  // lands — keeps the bars from briefly showing a stale score for the
  // previous keystroke (and lets us derive the empty-password case in
  // render instead of via a cascading setState in the effect).
  const liveZxcvbn =
    password && zxcvbnState?.password === password && zxcvbnState.userInputsKey === userInputsKey
      ? zxcvbnState
      : null
  const score = liveZxcvbn?.score ?? scorePassword(password)
  const labelText = t(STRENGTH_LABELS[score])
  // Keep at least one bar lit while the user is typing so "very weak"
  // (score 0) is visually distinct from the empty/no-input state — the
  // bars row itself is omitted entirely when the password is empty (per
  // the #1381 acceptance criterion: "empty = no bars rendered").
  const litBars = Math.max(score, 1)
  const suggestionKey = suggestionI18nKey(liveZxcvbn?.suggestion)
  return (
    <div className="space-y-1.5" data-testid={testId}>
      {password ? (
        <div
          className="flex gap-1"
          role="meter"
          aria-label={t("auth:passwordStrength.label")}
          aria-valuemin={0}
          aria-valuemax={4}
          aria-valuenow={score}
          aria-valuetext={labelText}
        >
          {[1, 2, 3, 4].map((i) => (
            <div
              key={i}
              className={cn(
                "h-1 flex-1 rounded-full transition-colors",
                i <= litBars ? BAR_COLORS[score] : "bg-muted"
              )}
            />
          ))}
        </div>
      ) : null}
      <p
        className="text-xs text-muted-foreground"
        data-testid={testId ? `${testId}-label` : undefined}
      >
        {password ? labelText : t(hintKey)}
      </p>
      {suggestionKey ? (
        <p
          className="text-xs text-muted-foreground"
          data-testid={testId ? `${testId}-suggestion` : undefined}
        >
          {t(suggestionKey)}
        </p>
      ) : null}
    </div>
  )
}
