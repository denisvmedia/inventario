import { describe, expect, it } from "vitest"

import { passwordRuleMessage } from "@/features/auth/passwordRule"
import { HttpError } from "@/lib/http"
import { passwordRuleRefusal } from "@/test/handlers/auth"

const refusal = (code: string) =>
  new HttpError("refused", 400, "/register", passwordRuleRefusal("password", code))

describe("passwordRuleMessage", () => {
  it.each([
    ["validation_password_too_short", "auth:validation.passwordMinLength"],
    ["validation_password_too_long", "auth:validation.passwordTooLong"],
    ["validation_password_common", "auth:validation.passwordCommon"],
    ["validation_password_personal", "auth:validation.passwordPersonal"],
    ["validation_password_pattern", "auth:validation.passwordPattern"],
  ])("maps %s to its field message", (code, key) => {
    expect(passwordRuleMessage(refusal(code))).toBe(key)
  })

  it("leaves other errors to the form's banner", () => {
    expect(passwordRuleMessage(refusal("group.last_member"))).toBeNull()
    expect(
      passwordRuleMessage(new HttpError("closed", 400, "/register", "Registration is closed"))
    ).toBeNull()
    expect(passwordRuleMessage(new Error("network"))).toBeNull()
  })
})
