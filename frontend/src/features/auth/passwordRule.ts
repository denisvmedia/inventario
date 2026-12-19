import { getServerErrorCode } from "@/lib/server-error"

// The codes of the server's password rule (models.ValidatePassword). Sign-up,
// password reset, and change or set password refuse a new password with a
// 400 whose JSON:API error carries one of them; the form shows its message
// under the password field. The rule itself stays on the server: the client
// checks only the length, and never the list of common passwords.
const PASSWORD_RULE_MESSAGES: Readonly<Record<string, string>> = {
  validation_password_too_short: "auth:validation.passwordMinLength",
  validation_password_too_long: "auth:validation.passwordTooLong",
  validation_password_common: "auth:validation.passwordCommon",
  validation_password_personal: "auth:validation.passwordPersonal",
  validation_password_pattern: "auth:validation.passwordPattern",
}

// passwordRuleMessage returns the i18n key of the field message for a server
// refusal of a new password, or null when err is something else. The key is
// in the shape zod messages have, so FieldError translates it.
export function passwordRuleMessage(err: unknown): string | null {
  const code = getServerErrorCode(err)
  if (!code) return null
  return PASSWORD_RULE_MESSAGES[code] ?? null
}
