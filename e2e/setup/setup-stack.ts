import { spawn, spawnSync, ChildProcess } from "child_process";
import axios from "axios";
import { resolve, dirname } from "path";
import { fileURLToPath } from "url";
import { BACKEND_URL, BASE_URL, USE_PREBUILT } from "./urls.js";
import { startOAuthStub, stopOAuthStub } from "./oauth-stub-server.js";

// Sleep utility
const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// Process management
let backendProcess: ChildProcess | null = null;
let frontendProcess: ChildProcess | null = null;

// Path resolution for ES modules
const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const projectRoot = resolve(__dirname, "../..");
const frontendRoot = resolve(projectRoot, "frontend");
const backendRoot = resolve(projectRoot, "go");

// The short hash of the checked-out commit, or undefined outside a git checkout.
function checkoutCommit(): string | undefined {
  const git = spawnSync("git", ["rev-parse", "--short", "HEAD"], { cwd: projectRoot, encoding: "utf8" });
  const commit = git.status === 0 ? git.stdout.trim() : "";
  return /^[0-9a-f]{7,40}$/.test(commit) ? commit : undefined;
}

/**
 * Start the backend server
 */
/**
 * When OAUTH_STUB_ENABLED=true, start the OAuth stub server first and
 * return the env-var bundle that points the BE at it, for both providers.
 * The vars are merged into the BE spawn env below so the bootstrap layer
 * registers each provider with the stub-server URLs.
 *
 * Returns an empty object when the stub is disabled, so the spread in
 * the backend's env block is a no-op.
 */
async function maybeStartOAuthStub(): Promise<Record<string, string>> {
  if (process.env.OAUTH_STUB_ENABLED !== "true") {
    return {};
  }
  const stubURL = await startOAuthStub();
  return {
    INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_ID:
      process.env.INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_ID ?? "stub-client-id",
    INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_SECRET:
      process.env.INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_SECRET ??
      "stub-client-secret",
    // Pin the redirect base at the FE-facing URL (Vite on :5173 in dev
    // mode; backend on :3333 when USE_PREBUILT=true) so the BE's final
    // 302 to "/" lands on the same origin the browser started at. This
    // matters because the FE auth cookie / localStorage are scoped per
    // origin — bouncing across :5173 → :3333 mid-flow would drop the
    // session state on the floor.
    INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL:
      process.env.INVENTARIO_RUN_OAUTH_REDIRECT_BASE_URL ?? BASE_URL,
    // 32-byte fixed key so the BE doesn't generate a random one and
    // print it; the test never needs to verify states across restarts.
    INVENTARIO_RUN_OAUTH_STATE_KEY:
      process.env.INVENTARIO_RUN_OAUTH_STATE_KEY ??
      "e2e-stub-oauth-state-key-32-bytes!",
    INVENTARIO_RUN_OAUTH_GOOGLE_AUTH_URL_OVERRIDE: `${stubURL}/authorize`,
    INVENTARIO_RUN_OAUTH_GOOGLE_TOKEN_URL_OVERRIDE: `${stubURL}/token`,
    INVENTARIO_RUN_OAUTH_GOOGLE_USERINFO_URL_OVERRIDE: `${stubURL}/userinfo`,
    // GitHub's leg (#1929). Four overrides rather than three: the profile
    // and the verified address come from separate endpoints. The bootstrap
    // layer refuses a partial set, so these move together or not at all.
    INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_ID:
      process.env.INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_ID ??
      "stub-github-client-id",
    INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_SECRET:
      process.env.INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_SECRET ??
      "stub-github-client-secret",
    INVENTARIO_RUN_OAUTH_GITHUB_AUTH_URL_OVERRIDE: `${stubURL}/gh/authorize`,
    INVENTARIO_RUN_OAUTH_GITHUB_TOKEN_URL_OVERRIDE: `${stubURL}/gh/token`,
    INVENTARIO_RUN_OAUTH_GITHUB_USER_URL_OVERRIDE: `${stubURL}/gh/user`,
    INVENTARIO_RUN_OAUTH_GITHUB_USER_EMAILS_URL_OVERRIDE: `${stubURL}/gh/user/emails`,
    // OpenID Connect leg (#2786). No override: the provider reads its
    // endpoints from the stub's discovery document, as it would from a
    // real Authelia or Keycloak. Locally the backend and the browser both
    // reach the stub at the same address, so no back channel is needed.
    INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL:
      process.env.INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL ?? `${stubURL}/oidc`,
    INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID:
      process.env.INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID ?? "stub-oidc-client-id",
    INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET:
      process.env.INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET ??
      "stub-oidc-client-secret",
    INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME:
      process.env.INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME ?? "Stub SSO",
    // A first sign-in through a provider creates the account only when the
    // tenant's registration mode allows it (#2788). The memory tenant is
    // closed by default; the CI lane runs Postgres in open mode, so match it.
    INVENTARIO_RUN_MEMORY_TENANT_REGISTRATION_MODE:
      process.env.INVENTARIO_RUN_MEMORY_TENANT_REGISTRATION_MODE ?? "open",
    // Test-only tenant override (#1851). When the OAuth stub is up the
    // cross-tenant Playwright spec needs to drive callbacks against a
    // second tenant without provisioning per-tenant DNS or a multi-
    // host fixture. Enabling this flag lets the BE honor the
    // X-Inventario-Test-Tenant header for tenant resolution. The
    // companion INVENTARIO_SEED_ALLOW_CREATE_TENANT lets the same
    // spec mint the second tenant via /api/v1/seed. Both are
    // server-side gates that production deployments leave OFF.
    INVENTARIO_RUN_TEST_TENANT_HEADER_ENABLED: "true",
    INVENTARIO_SEED_ALLOW_CREATE_TENANT: "true",
  };
}

export async function startBackend(): Promise<void> {
  console.log("Starting backend server...");
  console.log(`Working directory: ${projectRoot}`);

  // Check if main.go exists
  try {
    const { existsSync } = await import("fs");
    if (!existsSync(`${backendRoot}/main.go`)) {
      console.error(`Error: main.go not found in ${backendRoot}`);
      throw new Error(`main.go not found in ${backendRoot}`);
    }
    console.log(`Found main.go in ${backendRoot}`);
  } catch (error) {
    console.error("Error checking for main.go:", error);
    throw error;
  }

  // create uploads directory if it doesn't exist
  try {
    const { mkdir } = await import("fs/promises");
    await mkdir(`${projectRoot}/uploads`, { recursive: true });
    console.log(`Created uploads directory in ${projectRoot}`);
  } catch (error) {
    console.error("Error creating uploads directory:", error);
    throw error;
  }

  // Build frontend for embedding
  console.log("Building frontend for embedding...");
  try {
    const { execSync } = await import("child_process");
    execSync("npm install", { cwd: frontendRoot });
    execSync("npm run build", { cwd: frontendRoot });
    console.log("Frontend built successfully");
  } catch (error) {
    console.error("Error building frontend:", error);
    throw error;
  }

  console.log("Downloading go modules");
  try {
    const { execSync } = await import("child_process");
    execSync("go mod download", { cwd: backendRoot });
    console.log("Downloaded go modules");
  } catch (error) {
    console.error("Error downloading go modules:", error);
    throw error;
  }

  // Optionally start the OAuth stub server before the BE so the override
  // env vars are baked into the spawn env. The stub is a no-op when
  // OAUTH_STUB_ENABLED!=='true', so callers that don't exercise OAuth
  // (the default) see no behaviour change.
  const oauthStubEnv = await maybeStartOAuthStub();

  // CI builds the image with the commit stamped in (the COMMIT build arg),
  // and the shell then shows the commit badge. Stamp the checkout's commit
  // into this binary too, so a local run renders the pages CI renders.
  const goArgs = ["run", "-tags", "with_frontend"];
  const commit = checkoutCommit();
  if (commit) {
    goArgs.push("-ldflags", `-X go.5x5.cz/inventario/internal/version.Commit=${commit}`);
  }
  goArgs.push("./cmd/inventario/...", "run");
  console.log(`Executing: go ${goArgs.join(" ")}`);
  backendProcess = spawn(
    "go",
    goArgs,
    {
      cwd: backendRoot,
      stdio: ["ignore", "pipe", "pipe"],
      env: {
        ...process.env,
        ...oauthStubEnv,
        PATH: process.env.PATH,
        // E2E runs are intentionally high-throughput and parallelized.
        // Keep auth/global rate limiting disabled unless explicitly overridden.
        INVENTARIO_RUN_AUTH_RATE_LIMIT_DISABLED:
          process.env.INVENTARIO_RUN_AUTH_RATE_LIMIT_DISABLED ?? "true",
        INVENTARIO_RUN_GLOBAL_RATE_LIMIT_DISABLED:
          process.env.INVENTARIO_RUN_GLOBAL_RATE_LIMIT_DISABLED ?? "true",
        // The shared admin user piles up many groups across parallel test
        // workers (#1388 caps a real user at 3); set 0 to disable the
        // per-user membership cap for the duration of the e2e run.
        INVENTARIO_RUN_MAX_GROUP_MEMBERSHIPS_PER_USER:
          process.env.INVENTARIO_RUN_MAX_GROUP_MEMBERSHIPS_PER_USER ?? "0",
        // Memory-mode `seedMemoryDBDefaultTenant` defaults to slug
        // "default", but the seed code only provisions the orphan test
        // user when tenant.Slug == "test-org" (the postgres CI lane gets
        // that slug from the bootstrap migration). Pin the slug to
        // test-org so the no-group-redirect specs find their fixture.
        INVENTARIO_RUN_MEMORY_TENANT_SLUG:
          process.env.INVENTARIO_RUN_MEMORY_TENANT_SLUG ?? "test-org",
        INVENTARIO_RUN_MEMORY_TENANT_NAME:
          process.env.INVENTARIO_RUN_MEMORY_TENANT_NAME ?? "Test Organization",
        // Feedback (#1387) needs a destination address or the handler
        // 503s. The stub email provider doesn't actually deliver anything;
        // this value just satisfies the "configured?" check so the e2e
        // flow can exercise the happy path.
        INVENTARIO_RUN_SUPPORT_EMAIL:
          process.env.INVENTARIO_RUN_SUPPORT_EMAIL ?? "support@e2e.test",
        // The deterministic mock AI provider, as in docker-compose.e2e.yaml:
        // batch intake (#2810) scans on the server, so its spec needs a
        // provider the browser cannot stand in for. No key, no spend, no
        // hourly limit.
        INVENTARIO_RUN_AI_VISION_PROVIDER:
          process.env.INVENTARIO_RUN_AI_VISION_PROVIDER ?? "mock",
        INVENTARIO_RUN_AI_VISION_RATE_LIMIT_PER_HOUR:
          process.env.INVENTARIO_RUN_AI_VISION_RATE_LIMIT_PER_HOUR ?? "0",
        // Opt the seed into the system-admin fixture (sysadmin@test-org.com)
        // so the admin-section e2e suite (#1758) can authenticate as a
        // platform admin. OFF by default in the binary — the /api/v1/seed
        // endpoint is unauthenticated, so this must never be set in a real
        // deployment.
        INVENTARIO_SEED_SYSTEM_ADMIN_FIXTURE:
          process.env.INVENTARIO_SEED_SYSTEM_ADMIN_FIXTURE ?? "true",
        // Opt the seed into the back-office operator fixtures
        // (operator@backoffice.test / support@backoffice.test) so the
        // admin-section e2e suite (#2100) can sign in to the back-office
        // plane. OFF by default in the binary — these are password-only
        // platform operators with MFA disabled, and /api/v1/seed is
        // unauthenticated, so this must never be set in a real deployment.
        INVENTARIO_SEED_BACKOFFICE_FIXTURE:
          process.env.INVENTARIO_SEED_BACKOFFICE_FIXTURE ?? "true",
        // Mount the public POST /api/v1/seed route (#2039) so seedDatabase()
        // below can reach it. The endpoint is OFF by default in the binary —
        // it runs a privileged, RLS-bypassing operation — and must never be
        // enabled in a real deployment; here it backs the e2e fixture seed.
        INVENTARIO_RUN_ENABLE_SEED_ENDPOINT:
          process.env.INVENTARIO_RUN_ENABLE_SEED_ENDPOINT ?? "true",
        // Currency-migration surface defaults on in the binary now
        // (Config.FeatureCurrencyMigration env-default since #1612). Pass
        // an explicit override through only if the operator wants to flip
        // the kill-switch off for a one-off run.
        ...(process.env.INVENTARIO_RUN_FEATURE_CURRENCY_MIGRATION !== undefined
          ? {
              INVENTARIO_RUN_FEATURE_CURRENCY_MIGRATION:
                process.env.INVENTARIO_RUN_FEATURE_CURRENCY_MIGRATION,
            }
          : {}),
      },
    },
  );

  // Handle process output
  backendProcess.stdout?.on("data", (data) => {
    console.log(`Backend: ${data.toString().trim()}`);
  });

  backendProcess.stderr?.on("data", (data) => {
    console.error(`Backend error: ${data.toString().trim()}`);
  });

  backendProcess.on("error", (error) => {
    console.error(`Failed to start backend: ${error.message}`);
    throw error;
  });

  backendProcess.on("exit", (code, signal) => {
    if (code !== null) {
      console.log(`Backend process exited with code ${code}`);
    } else if (signal !== null) {
      console.log(`Backend process killed with signal ${signal}`);
    }
  });

  // Wait for backend to be ready
  await waitForBackend();
  console.log("Backend server is ready");
}

/**
 * Wait for the backend to be available
 */
async function waitForBackend(
  maxRetries = 60,
  retryInterval = 1000,
): Promise<void> {
  let retries = 0;

  console.log(`Waiting for backend to be available at ${BACKEND_URL}`);

  while (retries < maxRetries) {
    try {
      console.log(
        `Attempt ${retries + 1}/${maxRetries} to connect to backend...`,
      );
      const response = await axios.get(BACKEND_URL, { timeout: 5000 });
      if (response.status === 200) {
        console.log("Successfully connected to backend!");
        return;
      }
      console.log(`Received status ${response.status}, waiting for 200...`);
    } catch (error) {
      if (axios.isAxiosError(error)) {
        console.log(`Connection attempt failed: ${error.message}`);
      } else {
        console.log(`Unknown error: ${error}`);
      }

      // Retry after delay
      console.log(`Waiting ${retryInterval}ms before next attempt...`);
      await sleep(retryInterval);
      retries++;

      if (retries === maxRetries) {
        throw new Error(
          "Backend server failed to start within the expected time",
        );
      }
    }
  }
}

/**
 * Seed the database with test data
 */
export async function seedDatabase(): Promise<void> {
  console.log("Seeding database...");

  // Give the backend a moment to fully initialize
  await sleep(500);

  try {
    // Seed the database (endpoint is public for e2e testing)
    const response = await axios.post(`${BACKEND_URL}/api/v1/seed`);

    if (response.status === 200) {
      console.log("Database seeded successfully");
    } else {
      throw new Error(`Failed to seed database: ${response.statusText}`);
    }
  } catch (error) {
    console.error("Error seeding database:", error);
    throw error;
  }
}

/**
 * Seed a named tenant via the public seed endpoint. Used by the OAuth
 * cross-tenant spec (#1851) to provision a second tenant without
 * touching the back-office admin surface or shelling out to the CLI.
 *
 * Relies on INVENTARIO_SEED_ALLOW_CREATE_TENANT=true on the BE so the
 * seed handler will create the row when the slug is unknown. The OAuth
 * stub env bundle sets that flag whenever OAUTH_STUB_ENABLED=true.
 */
export async function seedTenant(tenantSlug: string): Promise<void> {
  console.log(`Seeding tenant '${tenantSlug}'...`);
  const response = await axios.post(
    `${BACKEND_URL}/api/v1/seed`,
    { tenant_slug: tenantSlug },
    { headers: { "Content-Type": "application/json" } },
  );
  if (response.status !== 200) {
    throw new Error(
      `Failed to seed tenant '${tenantSlug}': ${response.statusText}`,
    );
  }
  console.log(`Tenant '${tenantSlug}' seeded`);
}

/**
 * Start the frontend server
 */
export async function startFrontend(): Promise<void> {
  console.log("Starting frontend server...");
  console.log(`Frontend directory: ${frontendRoot}`);

  // Check if package.json exists in frontend directory
  try {
    const { existsSync } = await import("fs");
    if (!existsSync(`${frontendRoot}/package.json`)) {
      console.error(`Error: package.json not found in ${frontendRoot}`);
      throw new Error(`package.json not found in ${frontendRoot}`);
    }
    console.log(`Found package.json in ${frontendRoot}`);
  } catch (error) {
    console.error("Error checking for package.json:", error);
    throw error;
  }

  console.log("Executing: npm run dev");
  frontendProcess = spawn("npm", ["run", "dev"], {
    cwd: frontendRoot,
    stdio: "pipe",
    shell: true,
    // No query devtools: their corner button is not in the production build
    // CI tests, and it covers the commit badge and anything else down there.
    env: { ...process.env, VITE_QUERY_DEVTOOLS: "off" },
  });

  // Handle process output
  frontendProcess.stdout?.on("data", (data) => {
    console.log(`Frontend: ${data.toString().trim()}`);
  });

  frontendProcess.stderr?.on("data", (data) => {
    console.error(`Frontend error: ${data.toString().trim()}`);
  });

  frontendProcess.on("error", (error) => {
    console.error(`Failed to start frontend: ${error.message}`);
    throw error;
  });

  frontendProcess.on("exit", (code, signal) => {
    if (code !== null) {
      console.log(`Frontend process exited with code ${code}`);
    } else if (signal !== null) {
      console.log(`Frontend process killed with signal ${signal}`);
    }
  });

  // Wait for frontend to be ready
  await waitForFrontend();
  console.log("Frontend server is ready");
}

/**
 * Wait for the frontend to be available
 */
async function waitForFrontend(
  maxRetries = 120,
  retryInterval = 1000,
): Promise<void> {
  let retries = 0;

  console.log(`Waiting for frontend to be available at ${BASE_URL}`);

  while (retries < maxRetries) {
    try {
      console.log(
        `Attempt ${retries + 1}/${maxRetries} to connect to frontend...`,
      );
      const response = await axios.get(BASE_URL, { timeout: 5000 });
      if (response.status === 200) {
        console.log("Successfully connected to frontend!");
        return;
      }
      console.log(`Received status ${response.status}, waiting for 200...`);
    } catch (error) {
      if (axios.isAxiosError(error)) {
        console.log(`Connection attempt failed: ${error.message}`);
      } else {
        console.log(`Unknown error: ${error}`);
      }

      // Retry after delay
      console.log(`Waiting ${retryInterval}ms before next attempt...`);
      await sleep(retryInterval);
      retries++;

      if (retries === maxRetries) {
        throw new Error(
          "Frontend server failed to start within the expected time",
        );
      }
    }
  }
}

/**
 * Start the entire stack (backend + frontend)
 */
export async function startStack(): Promise<void> {
  if (USE_PREBUILT) {
    // Seeding is done inside the inventario-init-data container (SEED_DATABASE=true).
    // Re-posting /api/v1/seed here would duplicate non-idempotent fixtures.
    console.log(
      `USE_PREBUILT=true — waiting for pre-started stack at ${BASE_URL}`,
    );
    await waitForBackend();
    await waitForFrontend();
    return;
  }

  try {
    await startBackend();
    await seedDatabase();
    await startFrontend();
  } catch (error) {
    await stopStack();
    throw error;
  }
}

/**
 * Stop all running processes
 */
export async function stopStack(): Promise<void> {
  if (USE_PREBUILT) {
    // Stack is externally managed (docker-compose down is the caller's job).
    return;
  }

  console.log("Stopping all services...");

  if (backendProcess) {
    backendProcess.kill("SIGTERM");
    backendProcess = null;
  }

  if (frontendProcess) {
    frontendProcess.kill("SIGTERM");
    frontendProcess = null;
  }

  // Stop the OAuth stub server if it's up. Safe to call when disabled.
  try {
    await stopOAuthStub();
  } catch (err) {
    console.warn("Failed to stop OAuth stub:", err);
  }

  console.log("All services stopped");
}

// Handle unexpected shutdowns
process.on("exit", () => {
  stopStack();
});

process.on("SIGINT", () => {
  stopStack();
  process.exit(0);
});

process.on("SIGTERM", () => {
  stopStack();
  process.exit(0);
});

process.on("uncaughtException", (error) => {
  console.error("Uncaught exception:", error);
  stopStack();
  process.exit(1);
});
