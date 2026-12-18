#!/usr/bin/env node
// browser-smoke.mjs — GENUINE browser launch test for the compiled Wesnoth app.
//
// What it does (only):
//   1. Serves the REAL generated build output (wesnoth.html, or wesnoth.js +
//      wesnoth.wasm) over a local HTTP server (COOP/COEP headers set).
//   2. Loads it in headless Chromium via Playwright.
//   3. Requires: the .wasm module served OK, no fatal page errors, and the
//      GENUINE Wesnoth main menu reached — confirmed by OCR of a screenshot
//      of the running app (tesseract). A screenshot alone, a version string,
//      or file existence is NEVER a pass.
//   4. Saves screenshot + full browser console/pageerror log + a machine
//      result (out/browser-smoke-result.json). Exit 0=PASS, 1=FAIL, 3=BLOCKED.
//
// Known precise blocker this test is built to surface: the current
// 50-configure.sh link does NOT preload/mount the original game data (no
// --preload-file, no IDBFS population), and 00-fetch-sources.sh only downloads
// the SourceForge zips into o-data/ (never unpacked). Until that port-layer
// data-mounting step exists, the engine starts but cannot load campaigns/
// units/menu data — this test will FAIL with that reason (zero data requests
// observed). That is the honest M1 finding, not a test bug. See README.md
// "Browser smoke test" and docs/SPEC.md §4.
//
// Env: BUILD_DIR (default $WORKDIR/build-wasm), WORKDIR, OUTDIR,
//      DATA_DIR (unpacked data dir to serve at /data/ if present; default
//      $WORKDIR/o-data/unpacked), BROWSER_SMOKE_TIMEOUT_MS (default 240000).

// ---------- pure helpers (exported for unit tests; no I/O, no node imports) ----------

export const MENU_KEYWORDS = [
  "battle for wesnoth",
  "single player",
  "single-player",
  "multiplayer",
  "load game",
  "campaigns",
  "editor",
  "preferences",
];

export function findArtifacts(entryNames) {
  // entryNames: relative paths (forward slashes) found under BUILD_DIR.
  const has = (name) => entryNames.some((e) => e === name || e.endsWith("/" + name));
  const pick = (name) => entryNames.find((e) => e === name || e.endsWith("/" + name)) || null;
  return {
    html: pick("wesnoth.html"),
    js: pick("wesnoth.js"),
    wasm: pick("wesnoth.wasm"),
    libCommon: pick("libwesnoth-common.a"),
    hasJs: has("wesnoth.js"),
    hasWasm: has("wesnoth.wasm"),
  };
}

export function menuDetected(ocrText, minHits = 2) {
  const text = String(ocrText || "").toLowerCase();
  const hits = MENU_KEYWORDS.filter((k) => text.includes(k));
  return { detected: hits.length >= minHits, hits };
}

export function isDataRequest(urlPath) {
  const p = String(urlPath || "");
  return (
    p.includes("/data/") ||
    p.endsWith(".data") ||
    p.endsWith(".memfs") ||
    p.includes("preload")
  );
}

export function classifyOutcome(s) {
  // s: {artifactPresent, playwrightOk, wasmLoaded, menu, ocrAvailable, fatalErrors[], dataSignal}
  if (!s.artifactPresent) {
    return {
      status: "BLOCKED", exitCode: 3,
      reason: "no wesnoth.wasm/js in BUILD_DIR — engine not linked yet (see 60-build-targets log). Nothing to launch; no pass claimed.",
    };
  }
  if (!s.playwrightOk) {
    return {
      status: "BLOCKED", exitCode: 3,
      reason: "playwright not installed — run: npm install && npx playwright install --with-deps chromium",
    };
  }
  if (s.menu && s.menu.detected && s.wasmLoaded && !(s.fatalErrors && s.fatalErrors.length)) {
    return { status: "PASS", exitCode: 0, reason: "wasm loaded, no fatal errors, genuine main menu OCR-confirmed on screenshot of running app." };
  }
  let reason;
  if (!s.wasmLoaded) {
    reason = "wesnoth.wasm did not load over HTTP (see console log).";
  } else if (!s.ocrAvailable) {
    reason = "main menu could not be OCR-verified (tesseract not available) — inspect out/browser-smoke.png manually; fail-closed until verified.";
  } else if (!s.dataSignal) {
    reason = "main menu not reached AND no game-data requests observed. Precise blocker: current link (50-configure.sh) does not preload/mount original game data (no --preload-file / IDBFS staging) and o-data/ holds un-unpacked zips; data mounting is an open M1 port item.";
  } else {
    reason = "main menu not reached within timeout (see screenshot + console log).";
  }
  if (s.fatalErrors && s.fatalErrors.length) {
    reason += ` Fatal page errors: ${s.fatalErrors.slice(0, 3).join(" | ")}`;
  }
  return { status: "FAIL", exitCode: 1, reason };
}

// ---------- main (invoked only as a script; node imports are dynamic so this
// module can be parse/unit-tested in non-Node JS runtimes) ----------

async function main() {
  const proc = globalThis.process || {};
  const env = proc.env || {};
  const args = proc.argv || [];
  const timeoutMs = Number(env.BROWSER_SMOKE_TIMEOUT_MS || 240000);
  const workdir = env.WORKDIR || process.cwd();
  const outdir = env.OUTDIR || path_join(workdir, "out");
  const buildDir = env.BUILD_DIR || path_join(workdir, "work", "build-wasm");
  const dataDir = env.DATA_DIR || path_join(workdir, "work", "o-data", "unpacked");

  const fs = await import("node:fs");
  const fsp = await import("node:fs/promises");
  const http = await import("node:http");
  const os = await import("node:os");
  const pathMod = await import("node:path");
  const urlMod = await import("node:url");
  const cp = await import("node:child_process");
  const util = await import("node:util");
  const execFileP = util.promisify(cp.execFile);
  void os; void urlMod;

  const result = {
    status: "BLOCKED", reason: "initializing", exitCode: 3,
    buildDir, dataDir: null, url: null, wasmLoaded: false,
    wasmResponses: [], dataRequests: [], fatalErrors: [],
    menu: { detected: false, hits: [], ocrAvailable: false },
    artifacts: null, screenshot: null, consoleLog: null, durationMs: 0,
  };
  const started = Date.now();
  const consolePath = path_join(outdir, "browser-console.log");
  const shotPath = path_join(outdir, "browser-smoke.png");
  const resultPath = path_join(outdir, "browser-smoke-result.json");
  await fsp.mkdir(outdir, { recursive: true });
  const clog = async (line) => {
    try { await fsp.appendFile(consolePath, line + "\n"); } catch { /* best effort */ }
    console.log("[browser-smoke] " + line);
  };
  const finish = async (outcome) => {
    result.status = outcome.status;
    result.reason = outcome.reason;
    result.exitCode = outcome.exitCode;
    result.durationMs = Date.now() - started;
    result.screenshot = fs.existsSync(shotPath) ? shotPath : null;
    result.consoleLog = fs.existsSync(consolePath) ? consolePath : null;
    try { await fsp.writeFile(resultPath, JSON.stringify(result, null, 2) + "\n"); } catch { /* ignore */ }
    console.log(`[browser-smoke] ${outcome.status}: ${outcome.reason}`);
    return outcome.exitCode;
  };

  function path_join(...parts) {
    // tiny join without node:path at module scope (pathMod bound in main scope)
    return parts.join("/").replace(/\/{2,}/g, "/");
  }
  void pathMod;

  // --- artifacts ---
  let entries = [];
  try {
    entries = await fsp.readdir(buildDir, { recursive: true });
  } catch {
    return finish(classifyOutcome({ artifactPresent: false, playwrightOk: false }));
  }
  const flat = entries.map((e) => String(e).replaceAll("\\", "/"));
  const artifacts = findArtifacts(flat);
  result.artifacts = artifacts;
  await clog(`BUILD_DIR=${buildDir} artifacts=${JSON.stringify(artifacts)}`);
  if (!artifacts.wasm || (!artifacts.html && !artifacts.js)) {
    return finish(classifyOutcome({ artifactPresent: false, playwrightOk: true }));
  }

  // --- playwright (real browser; missing dep = BLOCKED, never faked) ---
  let chromium;
  try {
    ({ chromium } = await import("playwright"));
  } catch (e) {
    await clog(`playwright import failed: ${e && e.message}`);
    return finish(classifyOutcome({ artifactPresent: true, playwrightOk: false }));
  }

  // --- HTTP server: real build output (+ unpacked data at /data/ if present) ---
  const dataDirExists = fs.existsSync(dataDir) && fs.statSync(dataDir).isDirectory();
  result.dataDir = dataDirExists ? dataDir : null;
  await clog(`dataDir=${dataDirExists ? dataDir : "ABSENT (" + dataDir + ") — serving build output only"}`);
  const MIME = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".json": "application/json", ".png": "image/png", ".css": "text/css" };
  const server = http.createServer(async (req, res) => {
    try {
      const u = new URL(req.url, "http://127.0.0.1");
      let rel = decodeURIComponent(u.pathname).replace(/^\/+/, "");
      let root = buildDir;
      if (rel.startsWith("data/")) {
        rel = rel.slice(5);
        root = dataDir;
        result.dataRequests.push(u.pathname);
      }
      if (rel === "__boot__") {
        const jsRel = artifacts.js;
        res.writeHead(200, { "Content-Type": "text/html", "Cross-Origin-Opener-Policy": "same-origin", "Cross-Origin-Embedder-Policy": "require-corp" });
        res.end(`<!doctype html><title>Wesnoth (engine boot harness)</title><canvas id="canvas" width="1280" height="800"></canvas><script src="/${jsRel}"></script>`);
        return;
      }
      if (rel === "" && artifacts.html) rel = artifacts.html;
      const file = path_join(root, rel);
      if (!file.startsWith(root) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
        res.writeHead(404); res.end("not found: " + rel); return;
      }
      const ext = "." + (rel.split(".").pop() || "");
      res.writeHead(200, {
        "Content-Type": MIME[ext] || "application/octet-stream",
        "Cross-Origin-Opener-Policy": "same-origin",
        "Cross-Origin-Embedder-Policy": "require-corp",
        "Cross-Origin-Resource-Policy": "same-origin",
      });
      fs.createReadStream(file).pipe(res);
    } catch (e) {
      res.writeHead(500); res.end(String(e));
    }
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const port = server.address().port;
  const pagePath = artifacts.html ? artifacts.html : "__boot__";
  const url = `http://127.0.0.1:${port}/${pagePath}`;
  result.url = url;
  await clog(`serving ${url}`);

  let browser;
  try {
    browser = await chromium.launch({ headless: true, args: ["--no-sandbox", "--enable-unsafe-swiftshader"] });
    const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
    page.on("console", (m) => { clog(`console.${m.type()}: ${m.text()}`); });
    page.on("pageerror", (err) => {
      const t = String((err && err.message) || err);
      result.fatalErrors.push(t);
      clog(`pageerror: ${t}`);
    });
    page.on("requestfailed", (r) => clog(`requestfailed: ${r.url()} ${(r.failure() || {}).errorText || ""}`));
    page.on("response", (r) => {
      const p = new URL(r.url()).pathname;
      if (p.endsWith(".wasm")) {
        result.wasmResponses.push({ path: p, status: r.status() });
        if (r.status() === 200) result.wasmLoaded = true;
      }
      if (isDataRequest(p) && !result.dataRequests.includes(p)) result.dataRequests.push(p);
      if (r.status() >= 400) clog(`http ${r.status()}: ${p}`);
    });

    await page.goto(url, { waitUntil: "load", timeout: 60000 });
    await clog("page loaded; polling for genuine main menu (OCR on screenshot)...");

    const deadline = Date.now() + timeoutMs;
    let lastOcr = null;
    while (Date.now() < deadline) {
      await page.waitForTimeout(5000);
      try { await page.screenshot({ path: shotPath }); } catch { /* page may be gone */ }
      try {
        const { stdout } = await execFileP("tesseract", [shotPath, "stdout", "--psm", "6"], { timeout: 30000 });
        lastOcr = stdout;
        result.menu.ocrAvailable = true;
        const md = menuDetected(stdout);
        result.menu.hits = md.hits;
        result.menu.detected = md.detected;
        if (md.detected) break;
      } catch (e) {
        result.menu.ocrAvailable = false;
        if (e && e.code === "ENOENT") {
          await clog("tesseract not found on PATH — menu OCR unavailable (fail-closed)");
          break;
        }
        await clog(`ocr attempt failed: ${e && e.message}`);
      }
      if (result.fatalErrors.length >= 3) break;
    }
    void lastOcr;
    try { await page.screenshot({ path: shotPath }); } catch { /* ignore */ }
    const outcome = classifyOutcome({
      artifactPresent: true,
      playwrightOk: true,
      wasmLoaded: result.wasmLoaded,
      menu: result.menu,
      ocrAvailable: result.menu.ocrAvailable,
      fatalErrors: result.fatalErrors,
      dataSignal: result.dataRequests.length > 0,
    });
    await browser.close();
    server.close();
    return finish(outcome);
  } catch (e) {
    await clog(`browser run failed: ${e && e.stack || e}`);
    try { if (browser) await browser.close(); } catch { /* ignore */ }
    try { server.close(); } catch { /* ignore */ }
    return finish({
      status: "FAIL", exitCode: 1,
      reason: `browser run crashed before menu verdict: ${String(e && e.message || e).slice(0, 300)}`,
    });
  }
}

const isMain =
  typeof globalThis.process !== "undefined" &&
  Array.isArray(globalThis.process.argv) &&
  globalThis.process.argv[1] &&
  import.meta.url.endsWith(globalThis.process.argv[1].replaceAll("\\", "/").split("/").pop());

if (isMain) {
  main().then(
    (code) => globalThis.process.exit(code),
    (err) => { console.error(err); globalThis.process.exit(1); }
  );
}
