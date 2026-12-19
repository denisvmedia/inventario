import { describe, expect, it } from "vitest"
import type { z } from "zod"

import {
  changePasswordSchema,
  forgotPasswordSchema,
  loginSchema,
  PASSWORD_MAX_CHARS,
  registerSchema,
  resetPasswordSchema,
  setPasswordSchema,
} from "@/features/auth/schemas"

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

// Every form that sets a password applies the server's rule: 8 to 256
// characters, counted as code points.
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

describe("password length limit", () => {
  // 256 code points, 512 bytes: far past what bcrypt alone would read.
  const russian256 = "ж".repeat(256)

  it("counts the limit in characters", () => {
    expect(PASSWORD_MAX_CHARS).toBe(256)
  })

  it.each(passwordCases)("$name accepts a password of 256 characters", ({ schema, values }) => {
    expect(schema.safeParse(values(russian256)).error?.issues).toBeUndefined()
  })

  it.each(passwordCases)(
    "$name refuses a password over 256 characters",
    ({ schema, values, field }) => {
      const issues = schema.safeParse(values(russian256 + "ж")).error?.issues ?? []
      expect(issues.map((issue) => [issue.path.join("."), issue.message])).toEqual([
        [field, "auth:validation.passwordTooLong"],
      ])
    }
  )
})

// The server takes a password of 8 to 256 characters with no character class
// required (models.ValidatePassword). Every form that sets a password checks
// that length and nothing more; the server's refusal of a common, personal or
// patterned password shows under the field.
describe("password rule", () => {
  const fieldIssues = (
    { schema, values, field }: PasswordCase,
    password: string
  ): [string, string][] =>
    (schema.safeParse(values(password)).error?.issues ?? [])
      .filter((issue) => issue.path.join(".") === field)
      .map((issue) => [issue.path.join("."), issue.message])

  it.each(passwordCases)("$name accepts any characters of any script", (c) => {
    for (const password of [
      "password",
      "12345678",
      "PASSWORD",
      "пароль без заглавных",
      "žluťoučký kůň",
      "Παράδειγμα",
      // Eight code points, though String.length counts eleven.
      "Aa1🙂🙂🙂🙂🙂",
    ]) {
      expect(fieldIssues(c, password), password).toEqual([])
    }
  })

  it.each(passwordCases)("$name counts the minimum in characters", (c) => {
    // Five code points, seven UTF-16 units.
    expect(fieldIssues(c, "Aa1🙂🙂")[0]).toEqual([c.field, "auth:validation.passwordMinLength"])
  })

  it("sign-up says an empty password is required, and nothing else", () => {
    const sign = passwordCases[0]
    expect(fieldIssues(sign, "")).toEqual([["password", "auth:validation.passwordRequired"]])
  })
})
