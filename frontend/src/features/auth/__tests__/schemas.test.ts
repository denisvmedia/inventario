import { describe, expect, it } from "vitest"
import type { z } from "zod"

import {
  changePasswordSchema,
  forgotPasswordSchema,
  loginSchema,
  PASSWORD_MAX_BYTES,
  registerSchema,
  resetPasswordSchema,
  setPasswordSchema,
} from "@/features/auth/schemas"
import { utf8Bytes } from "@/lib/text-length"

describe("auth schemas", () => {
  it("loginSchema requires non-empty email + password", () => {
    expect(loginSchema.safeParse({ email: "", password: "x" }).success).toBe(false)
    expect(loginSchema.safeParse({ email: "a@b.c", password: "" }).success).toBe(false)
    expect(loginSchema.safeParse({ email: "a@b.c", password: "x" }).success).toBe(true)
  })

  it("registerSchema enforces name, email, password, terms acceptance", () => {
    const base = { name: "Alex", email: "a@b.c", password: "Secret-pw1", acceptTerms: true }
    expect(registerSchema.safeParse(base).success).toBe(true)
    expect(registerSchema.safeParse({ ...base, acceptTerms: false }).success).toBe(false)
    expect(registerSchema.safeParse({ ...base, name: "" }).success).toBe(false)
    expect(registerSchema.safeParse({ ...base, name: "x".repeat(256) }).success).toBe(false)
  })

  it("forgotPasswordSchema only validates non-empty email", () => {
    expect(forgotPasswordSchema.safeParse({ email: "" }).success).toBe(false)
    expect(forgotPasswordSchema.safeParse({ email: "a@b.c" }).success).toBe(true)
  })

  it("resetPasswordSchema requires 8+ chars and matching confirm", () => {
    expect(
      resetPasswordSchema.safeParse({ password: "Short1", confirmPassword: "Short1" }).success
    ).toBe(false)
    expect(
      resetPasswordSchema.safeParse({ password: "LongEnough1", confirmPassword: "different" })
        .success
    ).toBe(false)
    const result = resetPasswordSchema.safeParse({
      password: "LongEnough1",
      confirmPassword: "LongEnough1",
    })
    expect(result.success).toBe(true)
  })

  it("resetPasswordSchema attaches mismatch error to confirmPassword", () => {
    const result = resetPasswordSchema.safeParse({
      password: "LongEnough1",
      confirmPassword: "different1",
    })
    if (result.success) throw new Error("expected validation failure")
    const issue = result.error.issues.find((i) => i.path.includes("confirmPassword"))
    expect(issue?.message).toBe("auth:validation.passwordsMismatch")
  })
})

// Every form that sets a password refuses one over 72 bytes, the most the
// server (bcrypt) takes. Each Cyrillic or Czech letter with a diacritic takes
// two bytes, so such a password reaches the limit in fewer characters.
type PasswordCase = {
  name: string
  schema: z.ZodType
  values: (password: string) => Record<string, unknown>
  field: string
}

const passwordCases: PasswordCase[] = [
  {
    name: "sign-up",
    schema: registerSchema,
    values: (password) => ({ name: "Alex", email: "a@b.c", password, acceptTerms: true }),
    field: "password",
  },
  {
    name: "password reset",
    schema: resetPasswordSchema,
    values: (password) => ({ password, confirmPassword: password }),
    field: "password",
  },
  {
    name: "password change",
    schema: changePasswordSchema,
    values: (newPassword) => ({
      currentPassword: "OldPassword1",
      newPassword,
      confirmPassword: newPassword,
    }),
    field: "newPassword",
  },
  {
    name: "first password",
    schema: setPasswordSchema,
    values: (newPassword) => ({ newPassword, confirmPassword: newPassword }),
    field: "newPassword",
  },
]

describe("password byte limit", () => {
  const ascii72 = "Password1" + "x".repeat(63)
  const russian72 = "Пароль1A" + "ж".repeat(29)
  const czech73 = "Heslo1A" + "č".repeat(33)

  it("counts the test passwords in bytes", () => {
    expect(PASSWORD_MAX_BYTES).toBe(72)
    expect(utf8Bytes(ascii72)).toBe(72)
    expect(utf8Bytes(russian72)).toBe(72)
    expect(russian72.length).toBe(37)
    expect(utf8Bytes(czech73)).toBe(73)
    expect(czech73.length).toBe(40)
  })

  it.each(passwordCases)("$name accepts a password of 72 bytes", ({ schema, values }) => {
    expect(schema.safeParse(values(ascii72)).error?.issues).toBeUndefined()
    expect(schema.safeParse(values(russian72)).error?.issues).toBeUndefined()
  })

  it.each(passwordCases)("$name refuses a password over 72 bytes", ({ schema, values, field }) => {
    for (const password of [ascii72 + "x", russian72 + "ж", czech73]) {
      const issues = schema.safeParse(values(password)).error?.issues ?? []
      expect(issues.map((issue) => [issue.path.join("."), issue.message])).toEqual([
        [field, "auth:validation.passwordTooLong"],
      ])
    }
  })
})

// The server stores a password only with at least 8 characters, an upper-case
// letter, a lower-case letter and a digit, of any script (models.ValidatePassword
// with unicode.IsUpper, IsLower and IsDigit). Every form that sets a password
// refuses what the server would, with one message for the first rule broken.
describe("password rule", () => {
  const fieldIssues = (
    { schema, values, field }: PasswordCase,
    password: string
  ): [string, string][] =>
    (schema.safeParse(values(password)).error?.issues ?? [])
      .filter((issue) => issue.path.join(".") === field)
      .map((issue) => [issue.path.join("."), issue.message])

  it.each(passwordCases)("$name accepts letters and digits of any script", (c) => {
    for (const password of [
      "Password1",
      "Пароль12",
      "ŽluťoučkýKůň7",
      "Παράδειγμα٣",
      "Password１",
      // Eight code points, though String.length counts eleven.
      "Aa1🙂🙂🙂🙂🙂",
    ]) {
      expect(fieldIssues(c, password), password).toEqual([])
    }
  })

  it.each(passwordCases)("$name names the missing class", (c) => {
    const cases: [string, string][] = [
      ["password1", "auth:validation.passwordNoUppercase"],
      ["пароль12", "auth:validation.passwordNoUppercase"],
      // A title-case letter is not upper-case, for the server either.
      ["ǅungla12", "auth:validation.passwordNoUppercase"],
      ["PASSWORD1", "auth:validation.passwordNoLowercase"],
      ["ПАРОЛЬ12", "auth:validation.passwordNoLowercase"],
      ["Password", "auth:validation.passwordNoDigit"],
      // A superscript or a Roman numeral is a number, not a digit.
      ["Password²Ⅻ", "auth:validation.passwordNoDigit"],
    ]
    for (const [password, message] of cases) {
      expect(fieldIssues(c, password), password).toEqual([[c.field, message]])
    }
  })

  it.each(passwordCases)("$name counts the minimum in characters", (c) => {
    // Five code points, seven UTF-16 units.
    expect(fieldIssues(c, "Aa1🙂🙂")[0]).toEqual([c.field, "auth:validation.passwordMinLength"])
  })

  it.each(passwordCases)("$name shows the length rule before the classes", (c) => {
    expect(fieldIssues(c, "x")[0]).toEqual([c.field, "auth:validation.passwordMinLength"])
  })

  it("sign-up says an empty password is required, and nothing else", () => {
    const sign = passwordCases[0]
    expect(fieldIssues(sign, "")).toEqual([["password", "auth:validation.passwordRequired"]])
  })
})
