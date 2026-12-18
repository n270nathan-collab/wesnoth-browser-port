# Wesnoth 1.19.29 → WebAssembly, Milestone-1 build package

Compiles the **original, unmodified** Wesnoth engine (commit `0e0c7174`, tag 1.19.29,
GPL-2.0-or-later) to WebAssembly in reproducible stages. First genuine engine
artifact: the `wesnoth-common` static library (T2). No mocks, no gameplay
replacement — a failed stage with its log **is** the milestone data.

## Repo layout (this package IS the repo root)

Push the **contents** of this package (or of the zip) to your repo root, so it holds:

```
VERSIONS.lock   scripts/        run-all.sh        build.sh
Dockerfile      data.sha256     README.md         docs/         package.json
CHANGELOG.md    TEST_RESULTS.md   .gitignore
.github/workflows/wesnoth-wasm-m1.yml   (ready — nothing to move)
```

`scripts/browser-smoke.mjs` (Playwright browser gate), `scripts/build_report.py`
(single-object JSON report builder), `package.json` (pins Playwright for the
smoke test only — no game code), `CHANGELOG.md`, `TEST_RESULTS.md`.

`o-src/` (pristine upstream), `work/`, `out/` are created at build time and are
**never committed**. `docs/` carries the project context (overview, blueprint
SPEC, build-host background).

## Install A — git (exact)

```bash
git clone https://github.com/n270nathan-collab/wesnoth-browser-port.git
cd wesnoth-browser-port
unzip /path/to/wesnoth-browser-port-m1.zip
# The archive has NO enclosing folder: files land directly here. Verify:
ls VERSIONS.lock scripts run-all.sh .github/workflows/wesnoth-wasm-m1.yml  # all four must exist
git add -A && git commit -m "M1 build package" && git push
```
If you already have files in the repo root, back them up first (`git status` must
be clean before you unzip, or unzip into an empty directory and copy over).

Verify on github.com: repo root shows `VERSIONS.lock`, `scripts/`, `run-all.sh`,
and `.github/workflows/wesnoth-wasm-m1.yml`.

## Install B — website only (no git)

1. Unzip the package on your computer (no enclosing folder inside — the files
   are the package root).
2. Open the repo page → **Add file → Upload files** → drag in `VERSIONS.lock`,
   `run-all.sh`, `build.sh`, `Dockerfile`, `data.sha256`, `README.md`, the
   `scripts/` folder, the `docs/` folder, and the `.github` folder → **Commit**
   (uploading the folder preserves `.github/workflows/wesnoth-wasm-m1.yml`).

## Actions setup (exact)

1. Repo page → **Actions** tab → enable workflows if prompted →
   click **"Wesnoth WASM M1"** → **Run workflow** (right side).
2. Choose a **machine preset** (see table below), keep the default stages for a
   full run, or type a shorter stage list for diagnostics:
   - T0 probe: `00-fetch-sources 10-ports`
   - T1 deps: add `20-sdl-helpers 30-boost 40-pango-stack`
   - T2 first engine artifact: add `50-configure 60-build-targets` and set
     **build_targets** to `wesnoth-common`
   - T3: same stages, **build_targets** `wesnoth-client wesnoth-widgets`
   - T4 + smoke: same stages, **build_targets** `wesnoth`, add `70-smoke`
3. **Artifacts** (bottom of the finished run): `m1-logs` always (stage logs +
   `build-report.json`), `m1-wasm` on success.

## Which runner do I need? (do you pay?)

**Pricing ≠ hardware.** Public-repo standard runners are free *and small*
(~14 GB SSD, 16 GB RAM, 4 vCPU). Larger GitHub-hosted runners are paid *and
still platform-capped at 360 minutes (6 h) per job*. A self-hosted runner is
your own machine: no per-minute cost, no 6 h cap — but it must actually meet
the spec below. The workflow's guard step checks this **before** apt, emsdk,
or any download, and fails in seconds with the exact mismatch.

| Job | Preflight tier | Disk / RAM / cores | Runner that can satisfy it |
|---|---|---|---|
| T0 probe (env sanity) | `LIGHT` | 10 GB / 8 GB / 2 | `diagnostic-ubuntu` (standard hosted, free for public repos) ✅ |
| T1 deps, T2 first engine lib | `DIAGNOSTIC` | 60 GB / 16 GB / 4 | ❌ standard hosted (~14 GB cannot fit) → `self-hosted-builder`, or paid `large-github-runner` |
| **Full build T3/T4/ALL** | `FULL` | **150 GB / 32 GB / 8** | **`self-hosted-builder` (recommended)**; paid large hosted *may* meet the spec but the 360-min cap can kill a long link |

How to get a self-hosted builder (free, your hardware): repo **Settings →
Actions → Runners → New self-hosted runner → Linux**, run the 3 shown commands
on your 64-bit Linux box (`download`, `config.sh --url … --token …`, `run.sh`),
then pick preset `self-hosted-builder`. Never commit the runner token.

Timeouts in the workflow follow the same rule: hosted presets get
`timeout-minutes: 360` (the platform maximum — writing 1440 would not extend
a hosted job), `self-hosted-builder` gets 1440. A timeout value is never proof
a hosted runner can run that long.

The tier is chosen automatically from stages+targets (`preflight_kind` in
`scripts/lib.sh`) and printed in the log. Explicit `NEED_DISK_GB` /
`NEED_RAM_GB` / `NEED_CORES` env vars override it — the log marks that as
`explicit-override`, so a downgrade is always visible, never silent. Full-build
requirements are **never** lowered to make a small runner pass.

## Docker path (same stages, your machine)

```bash
chmod +x build.sh            # zip files lose the exec bit; one time only
./build.sh                # full build; results in out/ + out/logs/
./build.sh --stage T2     # STOPS after wesnoth-common is verified (T3/T4 need --stage T3/T4)
./build.sh --stage T3     # client + widgets only (configure reused via markers)
./build.sh --stage T4     # link + smoke
./build.sh --shell        # debug shell in the pinned toolchain
```

**Persistence / resume (Docker).** Two mounts, created automatically:
- named volume `wesnoth-m1-work` → `/work` — the whole working tree (`o-src`,
  `o-data`, `build-wasm`, `prefix`, emsdk, vcpkg). Survives container exit, so
  `./build.sh --stage T2`, exit, then `./build.sh --stage T3` resumes in a new
  container with all files intact;
- bind mount `./out` → `/out` — logs, resume markers, reports on your host.

Verify resume yourself: after T2, `docker volume inspect wesnoth-m1-work` and
`ls out/markers/` (per-stage `.done` files + per-target `60-<target>.done`);
the T3 run logs `already done (marker present), skipping` for 00–50 and builds
only the new targets. To start over: `docker volume rm wesnoth-m1-work` (and
`rm -rf out/` for markers).
`out/` is bind-mounted, never baked into the image. If `docker build` gets slow,
move a previous `out/` aside first (context includes it).

## Browser smoke test — the actual M1 gate (70-smoke)

`70-smoke` does **not** pass on `node wesnoth.js --version` (that probe is
recorded in the report as `node_probe` linkage data only). The gate is a real
browser launch, implemented in `scripts/browser-smoke.mjs`:

1. Serves the generated build output (`wesnoth.html`, else `wesnoth.js` +
   `wesnoth.wasm`) over local HTTP with COOP/COEP headers; serves an unpacked
   data dir at `/data/` if one exists (`$WORKDIR/o-data/unpacked`).
2. Loads it in headless Chromium (Playwright; root `package.json` pins the
   version). WASM must load HTTP 200; console/pageerrors are captured whole.
3. Polls a screenshot of the **running original app** and OCRs it
   (`tesseract`, ≥2 genuine main-menu strings). No OCR ⇒ fail-closed.
4. PASS only if: wasm loaded + no fatal errors + menu OCR-confirmed.
   Evidence in `out/`: `browser-smoke.png`, `browser-console.log`,
   `browser-smoke-result.json`; all uploaded with `m1-logs`.
5. The final `out/build-report.json` is built by `scripts/build_report.py`
   (one JSON object, stub fields + artifact inventory + browser result) and
   validated with `python3 -m json.tool`; invalid JSON fails the stage.

**Known precise blocker (expected on the first real T4 run):** the current
link (`50-configure.sh`) does not preload/mount the original game data and
`00-fetch-sources.sh` only downloads the zips to `o-data/` (never unpacked),
so the engine cannot reach the menu data yet. The test then FAILs with
"no game-data requests observed" — that is the honest M1 finding that defines
the next port-layer step (data staging/mounting), not a test failure to hide.
To run it manually on a built tree:

```bash
npm install && npx playwright install --with-deps chromium   # once
WORKDIR=$PWD/work OUTDIR=$PWD/out BUILD_DIR=$PWD/work/build-wasm \
  node scripts/browser-smoke.mjs   # exit 0=PASS 1=FAIL 3=BLOCKED
```

## What success / failure looks like

| Target | Genuine? | Gate |
|---|---|---|
| T0 `t0_hello.wasm` | env sanity | SDL3 window links under emcc |
| T1 ports + Boost + Pango | deps | static libs present in `work/prefix`, vcpkg triplet populated |
| T2 `libwesnoth-common.a` | **first real engine artifact** | file exists, `nm` lists engine symbols (checked by 70/smoke inventory later) |
| T3 `libwesnoth-client.a`, `libwesnoth-widgets.a` | engine | both present |
| T4 `wesnoth.wasm` + browser smoke | engine | **Pass only if** headless Chromium loads the real app and the genuine main menu is OCR-confirmed on a screenshot (see above). Current expected blocker: game-data mounting (open port item) |

Highest-risk order: Boost.Context/Coroutine (no wasm backend) → Pango/Cairo via
vcpkg (meson+glib cross) → SDL3_image/mixer manual builds → curl/OpenSSL (post-M1).

## Troubleshooting (first aid)

- `preflight ... need ...G` / guard `kind=...`: the machine/preset is too small
  for what you requested — T0 LIGHT fits standard hosted; T1/T2 need 60 GB
  (large/self-hosted); FULL needs 150 GB/32 GB/8 cores (self-hosted recommended).
  The guard fails *before* downloads by design.
- Browser test `BLOCKED ... playwright not installed`: run
  `npm install && npx playwright install --with-deps chromium` (CI does this
  automatically when 70-smoke is in the stage list; Docker: 70-smoke auto-runs
  `npm install` + `playwright install chromium`).
- Browser test FAIL "menu could not be OCR-verified": install `tesseract-ocr`;
  until then inspect `out/browser-smoke.png` yourself — the test fails closed.
- Browser test FAIL "no game-data requests observed": the known data-mounting
  blocker above. Report it; do not add placeholder data.
- `build_report` / `json.tool` failure: malformed stub or report — the stage
  fails deliberately. Preserve `out/logs/70-smoke.log` and report it.
- `o-src is dirty`: you (or something) touched the checkout — the scripts abort
  deliberately. Re-clone or `git checkout .` inside `work/o-src`.
- `vcpkg` Pango failure: open `out/logs/40-pango-stack.log`, copy the last 60
  lines + `out/build-report.json`. Host-tool (meson/glib) vs target failures are
  in separate log sections by design.
- `Boost.Context` asm errors: expected possibility — full log, stop, report.
- `curl: sourceforge 302`: `curl -Lf --retry` handles mirrors; corporate proxies
  may interfere — set `WESNOTH_DATA_DIR` to a local copy is NOT yet supported;
  re-run (completed stages resume via markers).
- Public repo note: nothing here is secret — pins, logs, and SourceForge URLs
  are public by design. Never commit a self-hosted-runner token (the
  `config.sh --token` value is shown once; it lives only on your machine).

## Reproducibility contract

- `o-src/` is never modified (clean-tree assertions before/after configure).
- `VERSIONS.lock` pins everything; each run stamps versions into
  `out/build-report.json`. Change one pin per report line.
