/**
 * The sign-up form on phone widths (#3290) and its success screens in every
 * locale (#3291).
 *
 * The success copy tests register through the real server where they can
 * (the e2e stacks run in open registration mode). The approval outcome and
 * the verification page need a server state the browser cannot reach, so
 * those answers are stubbed with the bodies go/apiserver/registration.go
 * writes.
 */
import { test, expect, type Locator, type Page } from "@playwright/test";

const LANGUAGES = ["en", "cs", "ru"] as const;
type Language = (typeof LANGUAGES)[number];

// The copy each locale shows, from frontend/src/i18n/locales/<lng>/auth.json.
const COPY: Record<
  Language,
  {
    checkEmail: string;
    verificationBody: string;
    approvalTitle: string;
    approvalBody: string;
    verifiedTitle: string;
    verifiedBody: string;
    alreadyVerifiedTitle: string;
    alreadyVerifiedBody: string;
    signIn: string;
    consentLinks: [string, string];
  }
> = {
  en: {
    checkEmail: "Check your email",
    verificationBody:
      "Your account has been created. Open the link we emailed you to verify your address, then sign in.",
    approvalTitle: "Waiting for approval",
    approvalBody:
      "Your account has been created. You can sign in once an administrator approves it.",
    verifiedTitle: "Email verified!",
    verifiedBody:
      "Your email address is confirmed and your account is active. Sign in to start using Inventario.",
    alreadyVerifiedTitle: "Email already verified",
    alreadyVerifiedBody:
      "This address was confirmed earlier. Sign in to continue.",
    signIn: "Sign in",
    consentLinks: ["Terms of Service", "Privacy Policy"],
  },
  cs: {
    checkEmail: "Zkontrolujte svůj e-mail",
    verificationBody:
      "Účet byl vytvořen. Otevřete odkaz, který jsme vám poslali e-mailem, ověřte svou adresu a pak se přihlaste.",
    approvalTitle: "Čeká na schválení",
    approvalBody:
      "Účet byl vytvořen. Přihlásit se budete moci, až ho schválí správce.",
    verifiedTitle: "E-mail ověřen!",
    verifiedBody:
      "Vaše e-mailová adresa je potvrzena a účet je aktivní. Přihlaste se a začněte Inventario používat.",
    alreadyVerifiedTitle: "E-mail už je ověřen",
    alreadyVerifiedBody:
      "Tato adresa už byla potvrzena dříve. Pro pokračování se přihlaste.",
    signIn: "Přihlásit se",
    consentLinks: ["podmínkami služby", "zásadami ochrany osobních údajů"],
  },
  ru: {
    checkEmail: "Проверьте почту",
    verificationBody:
      "Учётная запись создана. Откройте ссылку из нашего письма, чтобы подтвердить адрес, а затем войдите.",
    approvalTitle: "Ожидает одобрения",
    approvalBody:
      "Учётная запись создана. Войти можно будет после того, как её одобрит администратор.",
    verifiedTitle: "Почта подтверждена!",
    verifiedBody:
      "Ваш адрес электронной почты подтверждён, учётная запись активна. Войдите, чтобы начать работу с Inventario.",
    alreadyVerifiedTitle: "Почта уже подтверждена",
    alreadyVerifiedBody:
      "Этот адрес уже был подтверждён ранее. Войдите, чтобы продолжить.",
    signIn: "Войти",
    consentLinks: ["Условия использования", "Политику конфиденциальности"],
  },
};

// The English messages the server sends next to each status. None of them
// may reach a cs or ru screen.
const SERVER_MESSAGES = {
  verification_required:
    "Registration successful. Please check your email to verify your account.",
  approval_required:
    "Registration successful. Your account is pending administrator approval.",
  verified: "Email verified successfully. You can now log in.",
  already_verified: "Email already verified. You can log in now.",
} as const;

async function useLanguage(page: Page, language: Language) {
  await page.addInitScript((lng) => {
    localStorage.setItem("inventario-language", lng);
  }, language);
}

function freshEmail(tag: string) {
  return `e2e-${tag}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}@example.com`;
}

async function fillForm(
  page: Page,
  name: string,
  email: string,
  password: string,
) {
  await page.getByTestId("name").fill(name);
  await page.getByTestId("email").fill(email);
  await page.getByTestId("password").fill(password);
}

// Every element must sit between the left and right edges of the visual
// viewport. The form is taller than a phone screen, so only the horizontal
// edges are checked; the page scrolls vertically by design.
async function expectInsideWidth(elements: Locator) {
  await expect
    .poll(() =>
      elements.evaluateAll((nodes) => {
        const viewport = window.visualViewport!;
        return nodes
          .filter((node) => {
            const { left, right } = node.getBoundingClientRect();
            return (
              left < viewport.offsetLeft - 1 ||
              right > viewport.offsetLeft + viewport.width + 1
            );
          })
          .map((node) => node.outerHTML.slice(0, 120));
      }),
    )
    .toEqual([]);
}

test.describe("Sign-up form on phone widths (#3290)", () => {
  for (const language of LANGUAGES) {
    // Up to 200% text, the largest size a phone's text setting commonly
    // gives.
    for (const scale of [1, 1.5, 2]) {
      test(`${language} at ${scale * 100}% text fits 320 to 390 px`, async ({
        page,
      }) => {
        await useLanguage(page, language);
        // Refuse the sign-up the way a server with closed registration
        // does, so its error shows without depending on the server's mode.
        await page.route("**/api/v1/register", (route) =>
          route.fulfill({
            status: 403,
            contentType: "text/plain",
            body: "Registrations are currently closed",
          }),
        );
        const form = page.locator("form.register-form-content");
        const terms = page.getByTestId("terms");
        const label = page.locator('label[for="register-terms"]');
        const links = label.getByRole("link");
        const reveal = form.locator("#register-password ~ button");
        // Radix keeps a hidden native checkbox next to its button; it is not
        // a control the user sees.
        const controls = form
          .locator('input:not([aria-hidden="true"]), button')
          .or(links)
          .or(page.getByRole("heading", { level: 1 }));

        for (const width of [360, 320, 390]) {
          await page.setViewportSize({ width, height: 740 });
          await page.goto("/register");
          await expect(page.getByTestId("register-page")).toBeVisible();
          if (scale !== 1) {
            // A phone's larger text setting scales the root font size, and
            // every rem-based size with it.
            await page.addStyleTag({
              content: `html { font-size: ${scale * 100}% }`,
            });
          }

          await expect(links).toHaveCount(2);
          await fillForm(page, "N".repeat(101), "someone@example.com", "x");
          // Submitting with the terms unticked, a name over 100 characters
          // and a short password shows three field errors.
          await page.getByTestId("register-button").click();
          await expect(page.getByTestId("terms-error")).toBeVisible();
          await expect(page.getByTestId("name-error")).toBeVisible();
          await expect(page.getByTestId("password-error")).toBeVisible();
          await expectInsideWidth(controls.or(page.locator(".error-message")));

          // Neither link is shortened, and every line box of the consent
          // text, wrapped links included, stays on screen.
          await expect(links).toHaveText(COPY[language].consentLinks);
          await expectInsideWidth(label.locator("*").or(label));

          // The checkbox still ticks and the reveal button shows the
          // password. The keyboard test below reaches each link.
          await terms.click();
          await expect(terms).toHaveAttribute("data-state", "checked");
          await reveal.click();
          await expect(page.getByTestId("password")).toHaveAttribute(
            "type",
            "text",
          );

          await page.getByTestId("name").fill("Someone");
          await page.getByTestId("password").fill("Correct-Horse-Battery-9");
          await page.getByTestId("register-button").click();
          await expect(page.getByTestId("server-error")).toBeVisible();
          await expectInsideWidth(
            controls.or(page.getByTestId("server-error")),
          );
          expect(
            await page.evaluate(() => document.documentElement.scrollWidth),
          ).toBeLessThanOrEqual(width);
        }
      });
    }
  }

  test("the consent links are separate keyboard stops after the checkbox", async ({
    page,
    browserName,
  }) => {
    // WebKit on macOS skips links on Tab unless the system setting asks
    // for them; Option+Tab is its link-inclusive Tab.
    const tab =
      browserName === "webkit" && process.platform === "darwin"
        ? "Alt+Tab"
        : "Tab";
    await useLanguage(page, "ru");
    await page.setViewportSize({ width: 360, height: 740 });
    await page.goto("/register");
    const links = page.locator('label[for="register-terms"]').getByRole("link");
    await page.getByTestId("terms").focus();
    await page.keyboard.press(tab);
    await expect(links.nth(0)).toBeFocused();
    await expect(links.nth(0)).toHaveAttribute("href", "/terms");
    await page.keyboard.press(tab);
    await expect(links.nth(1)).toBeFocused();
    await expect(links.nth(1)).toHaveAttribute("href", "/privacy");
    await page.keyboard.press("Shift+" + tab);
    await page.keyboard.press("Shift+" + tab);
    await expect(page.getByTestId("terms")).toBeFocused();
    await page.keyboard.press("Space");
    await expect(page.getByTestId("terms")).toHaveAttribute(
      "data-state",
      "checked",
    );
  });
});

test.describe("Sign-up success screens in every locale (#3291)", () => {
  for (const language of LANGUAGES) {
    test(`${language}: registering through the server shows the next step`, async ({
      page,
    }) => {
      await useLanguage(page, language);
      await page.goto("/register");
      const answer = page.waitForResponse("**/api/v1/register");
      await fillForm(
        page,
        "Locale Check",
        freshEmail(`reg-${language}`),
        "Correct-Horse-Battery-9",
      );
      await page.getByTestId("terms").click();
      await page.getByTestId("register-button").click();
      const response = await answer;
      expect(response.status()).toBe(200);
      expect(await response.json()).toEqual({
        message: SERVER_MESSAGES.verification_required,
        status: "verification_required",
      });

      const success = page.getByTestId("register-success");
      await expect(success.getByRole("heading", { level: 1 })).toHaveText(
        COPY[language].checkEmail,
      );
      await expect(page.getByTestId("register-success-body")).toHaveText(
        COPY[language].verificationBody,
      );
      if (language !== "en")
        await expect(success).not.toContainText(
          SERVER_MESSAGES.verification_required,
        );
    });

    test(`${language}: pending approval stays distinct`, async ({ page }) => {
      await useLanguage(page, language);
      await page.route("**/api/v1/register", (route) =>
        route.fulfill({
          status: 200,
          contentType: "application/json",
          body: JSON.stringify({
            message: SERVER_MESSAGES.approval_required,
            status: "approval_required",
          }),
        }),
      );
      await page.goto("/register");
      await fillForm(
        page,
        "Approval Check",
        freshEmail(`appr-${language}`),
        "Correct-Horse-Battery-9",
      );
      await page.getByTestId("terms").click();
      await page.getByTestId("register-button").click();

      const success = page.getByTestId("register-success");
      await expect(success.getByRole("heading", { level: 1 })).toHaveText(
        COPY[language].approvalTitle,
      );
      await expect(page.getByTestId("register-success-body")).toHaveText(
        COPY[language].approvalBody,
      );
      await expect(success).not.toContainText(COPY[language].checkEmail);
    });

    for (const status of ["verified", "already_verified"] as const) {
      test(`${language}: ${status} verification leads to sign-in`, async ({
        page,
      }) => {
        await useLanguage(page, language);
        await page.route("**/api/v1/verify-email?*", (route) =>
          route.fulfill({
            status: 200,
            contentType: "application/json",
            body: JSON.stringify({ message: SERVER_MESSAGES[status], status }),
          }),
        );
        await page.goto("/verify-email?token=e2e-token");

        const copy = COPY[language];
        const success = page.getByTestId("verify-success");
        await expect(success.getByRole("heading", { level: 1 })).toHaveText(
          status === "verified"
            ? copy.verifiedTitle
            : copy.alreadyVerifiedTitle,
        );
        await expect(success).toContainText(
          status === "verified" ? copy.verifiedBody : copy.alreadyVerifiedBody,
        );
        if (language !== "en")
          await expect(success).not.toContainText(SERVER_MESSAGES[status]);

        await success.getByRole("link", { name: copy.signIn }).click();
        await expect(page).toHaveURL(/\/login$/);
        await expect(page.getByTestId("login-button")).toBeVisible();
      });
    }
  }
});
