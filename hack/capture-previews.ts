// capture-previews.ts — render previews/light.png and previews/dark.png for themes.
//
// It starts the Gameplane dashboard in mock mode (no cluster), applies each
// theme the way an installed theme is applied (tokens plus theme.css), and
// takes one 1280x800 screenshot of the dashboard per mode.
//
// Needs a Gameplane checkout with `npm ci` done in its web/ folder; Playwright
// and its browser come from there.
//
// Usage:
//   node hack/capture-previews.ts --web ../Gameplane/web            # every theme
//   node hack/capture-previews.ts --web ../Gameplane/web nord dracula
//   node hack/capture-previews.ts --web ../Gameplane/web --browser /path/to/chromium
//
// --browser uses that Chromium instead of the one Playwright downloaded.
//
// Node 22.18 or newer runs this file directly (type stripping).
//
// theme.yaml is read with a small line reader, not a YAML parser: write the
// tokens one per line, as `gp-module theme init` does.

import { spawn, type ChildProcess } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, readFileSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const PORT = 5199;
const BASE = `http://localhost:${PORT}`;
const VIEWPORT = { width: 1280, height: 800 };
const MAX_BYTES = 512 * 1024;
const MODES = ["light", "dark"] as const;
type Mode = (typeof MODES)[number];
type Tokens = Record<string, string>;

interface Theme {
  name: string;
  version: string;
  tokens: Partial<Record<Mode, Tokens>>;
  css: string | null;
}

function fail(message: string): never {
  console.error(message);
  process.exit(1);
}

function parseArgs(argv: string[]): { web: string; browser: string | undefined; names: string[] } {
  let web = resolve(ROOT, "..", "Gameplane", "web");
  let browser: string | undefined;
  const names: string[] = [];
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === "--web") {
      const value = argv[i + 1];
      if (!value) fail("--web needs a path");
      web = resolve(value);
      i += 1;
    } else if (arg === "--browser") {
      const value = argv[i + 1];
      if (!value) fail("--browser needs a path");
      browser = resolve(value);
      i += 1;
    } else if (arg.startsWith("-")) {
      fail(`unknown flag: ${arg}`);
    } else {
      names.push(arg.replace(/\/$/, ""));
    }
  }
  return { web, browser, names };
}

function themeNames(): string[] {
  return readdirSync(ROOT)
    .filter((entry) => existsSync(join(ROOT, entry, "theme.yaml")))
    .sort();
}

function readTheme(name: string): Theme {
  const dir = join(ROOT, name);
  const lines = readFileSync(join(dir, "theme.yaml"), "utf8").split("\n");
  const tokens: Partial<Record<Mode, Tokens>> = {};
  let version = "";
  let inTokens = false;
  let mode: Mode | null = null;
  for (const line of lines) {
    const top = /^([A-Za-z]+):\s*(.*)$/.exec(line);
    if (top) {
      inTokens = top[1] === "tokens";
      mode = null;
      if (top[1] === "version") version = top[2].replace(/^["']|["']$/g, "");
      continue;
    }
    if (!inTokens) continue;
    const modeLine = /^ {2}(light|dark):\s*$/.exec(line);
    if (modeLine) {
      mode = modeLine[1] as Mode;
      tokens[mode] = {};
      continue;
    }
    const token = /^ {4}([a-z-]+):\s*["']?(#[0-9a-f]{6})["']?\s*$/.exec(line);
    if (token && mode) tokens[mode]![token[1]] = token[2];
  }
  if (!version) fail(`${name}: no version in theme.yaml`);
  if (!tokens.light && !tokens.dark) fail(`${name}: no tokens read from theme.yaml`);
  const cssPath = join(dir, "theme.css");
  const css = existsSync(cssPath) ? readFileSync(cssPath, "utf8") : "";
  return { name, version, tokens, css: css.trim() ? css : null };
}

async function waitForServer(server: ChildProcess): Promise<void> {
  const deadline = Date.now() + 90_000;
  while (Date.now() < deadline) {
    if (server.exitCode !== null) fail(`the dashboard dev server exited with code ${server.exitCode}`);
    try {
      const res = await fetch(BASE);
      if (res.ok) return;
    } catch {
      // not listening yet
    }
    await new Promise((done) => setTimeout(done, 500));
  }
  fail("the dashboard dev server did not start within 90 seconds");
}

async function main(): Promise<void> {
  const { web, browser: browserPath, names } = parseArgs(process.argv.slice(2));
  if (!existsSync(join(web, "node_modules", "playwright"))) {
    fail(`${web} has no node_modules/playwright: pass --web <Gameplane>/web and run npm ci there first`);
  }
  const wanted = names.length > 0 ? names : themeNames();
  const themes = wanted.map(readTheme);

  const { chromium } = createRequire(join(web, "package.json"))("playwright") as typeof import("playwright");

  const server = spawn("npx", ["vite", "--mode", "mock", "--port", String(PORT), "--strictPort"], {
    cwd: web,
    stdio: "ignore",
    detached: true,
  });
  const stopServer = (): void => {
    if (server.pid !== undefined && server.exitCode === null) {
      try {
        process.kill(-server.pid);
      } catch {
        // already gone
      }
    }
  };
  process.on("exit", stopServer);
  // The server is detached, so a signal to this process does not reach it.
  process.on("SIGINT", () => {
    stopServer();
    process.exit(130);
  });
  process.on("SIGTERM", () => {
    stopServer();
    process.exit(143);
  });

  let failed = false;
  try {
    await waitForServer(server);
    const browser = await chromium.launch(browserPath ? { executablePath: browserPath } : {});
    try {
      for (const theme of themes) {
        for (const mode of MODES) {
          if (!theme.tokens[mode]) continue;
          const prefs = {
            themeType: "installed",
            presetId: "pink",
            appearanceMode: mode,
            customColors: null,
            customCssEnabled: false,
            customCss: null,
            installedThemeId: 1,
            installedTheme: { tokens: theme.tokens, css: theme.css, version: theme.version },
          };
          const context = await browser.newContext({
            viewport: VIEWPORT,
            deviceScaleFactor: 1,
            colorScheme: mode,
            timezoneId: "UTC",
            reducedMotion: "reduce",
          });
          await context.addInitScript(() => {
            window.localStorage.setItem("gameplane-e2e-dataset", "screenshots");
          });
          const page = await context.newPage();
          await page.goto(`${BASE}/`);
          await page.getByRole("main").first().waitFor({ timeout: 30_000 });
          await page.waitForLoadState("networkidle");
          // The dev server serves the dashboard's own modules, so this is the
          // same function the dashboard calls for an installed theme.
          await page.evaluate(async (stored) => {
            const lib = (await import(/* @vite-ignore */ "/src/lib/useThemePreferences.ts" as string)) as {
              applyThemePreferences: (prefs: unknown) => void;
            };
            lib.applyThemePreferences(stored);
          }, prefs);
          await page.waitForSelector('html[data-theme-type="installed"]', { state: "attached", timeout: 10_000 });
          await page.waitForTimeout(500);
          const out = join(ROOT, theme.name, "previews", `${mode}.png`);
          mkdirSync(dirname(out), { recursive: true });
          await page.screenshot({ path: out, type: "png", fullPage: false });
          await context.close();
          const size = statSync(out).size;
          const tooBig = size > MAX_BYTES;
          if (tooBig) failed = true;
          console.log(`${theme.name}/previews/${mode}.png ${Math.round(size / 1024)} KiB${tooBig ? " (over the 512 KiB limit)" : ""}`);
        }
      }
    } finally {
      await browser.close();
    }
  } finally {
    stopServer();
  }
  if (failed) process.exit(1);
}

await main();
