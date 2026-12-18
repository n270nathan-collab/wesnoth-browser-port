# SPEC — Authentic Wesnoth-in-Browser (Option B) · Blueprint v0.2 (M1 in progress)

> Living document. Updated at every milestone. Status tags: DONE / IN PROGRESS / BLOCKED / TODO.

## 0. Non-negotiable rules

1. The engine is upstream Wesnoth @ `0e0c7174`, unmodified in `o-src/`. All adaptations live in `port/` with a recorded diff.
2. No reimplemented rules, combat, AI, WML/Lua, units, maps, or assets. A missing feature is reported, never faked.
3. No milestone is claimed without a running-engine screenshot + checksums + test log.

## 1. Pins (reproduce everything from these)

| Item | Pin |
|---|---|
| Upstream | `github.com/wesnoth/wesnoth` @ `0e0c7174265d120d09455adfbcc4b0fd62a80433`, tag `1.19.29`, submodules `src/modules/lua`, `src/modules/mariadbpp` |
| Reference binary | F-Droid `org.wesnoth.Wesnoth` v1.19.29 vc `1192900002` (arm64, NDK r26d, Boost 1.88, SDL3) |
| Core data | `.../wesnoth-1.19.29/android-data/master.zip` 452.6 MB, sha256 `ad27af69…7c5bd` |
| Music | `.../android-music/music.zip` 164.3 MB (v1.19.18) |
| Patch | `.../android-data/patch.zip` 376.9 kB, sha256 `899f64f9…2b887` |
| Data manifest | `manifest.txt`: `packages=patch,core,music`, pins above (full text in project scratch archive) |
| Tree scale | 29,562 files / 1.1 GB; engine 1,317 C++ files / 10 MB; `data/` 23,243 files / 554 MB; `po/` 480 MB |

## 2. Architecture B (approved)

- **External runtime host** (static HTTPS, CORS `*`, COOP/COEP set): `wesnoth.wasm` + JS shell + repacked data chunks + version file. Serves range requests; client caches into OPFS/IndexedDB.
- **Perchance launcher** (this generator): status/version check → launch → fullscreen engine iframe → save import/export → honest failure states. Never renders fake gameplay.
- **Data pipeline:** SF zips → verify sha256 → unpack → repack into ~64 MB content chunks + index (`data-<ver>.json`: chunk URLs, sizes, sha256) → client downloads once, caches, verifies. Delta: reuse upstream `patch.zip` mechanism where possible.
- **Saves:** engine prefs dir mounted on IDBFS/OPFS → byte-identical to desktop saves. Import/export = upload/download of the real save files. Compatibility tested against desktop 1.19.29 saves (M5 gate).

## 3. Dependency portability matrix (surveyed 2026-12-10 against Emscripten `main`, `tools/ports/` = 27 ports)

| Dep (engine needs) | Emscripten port? | Strategy (no gameplay changes) | Status |
|---|---|---|---|
| SDL3 | ✅ `sdl3.py` (3.4.2, incl. `-mt` variant) | use port | TODO (build host) |
| SDL3_ttf | ✅ exists | not needed (engine uses Pango) | — |
| **SDL3_image** | ❌ (only sdl2_image) | build upstream SDL3_image release manually with `USE_SDL=3` + libpng port | BLOCKED on host |
| **SDL3_mixer** | ❌ (only sdl2_mixer) | build upstream SDL3_mixer manually + vorbis/ogg ports | BLOCKED on host |
| freetype, harfbuzz, libpng, ogg, vorbis, zlib, bzip2, sqlite3, icu | ✅ all present | use ports (icu unblocks Boost.Locale in principle) | TODO (host) |
| Boost compiled libs (filesystem, locale, regex, iostreams, program_options, thread, random, coroutine, graph) | ❌ headers-only port only | build Boost 1.88 for wasm on host; **Boost.Context/Coroutine asm has no wasm target — expected patch/rework point** | BLOCKED on host |
| **Pango + PangoCairo + Cairo + Fontconfig + glib + expat + fribidi + pixman** | ❌ all absent | **vcpkg route (evidence-based, 2026-12-10):** vcpkg ships all these ports + a `wasm32-emscripten` community triplet chainloading Emscripten.cmake; `ports/fontconfig/fix-wasm-shared-memory-atomics.patch` proves the stack has been built for wasm before. Build order + pins in `src/build/` (`40-pango-stack.sh`, baseline `073bab57`). Fallback text-path work ONLY with approval, rendering-only | IN PROGRESS (unbuilt — needs host) |
| **libcurl** | ❌ | Fetch/XHR shim in `port/` (http paths: add-ons manager, version check; MP netcode later) | TODO (host) |
| **OpenSSL** | ❌ | BoringSSL/mbedTLS build or TLS-stub with documented limits (MP first affected, SP unaffected) | TODO (host) |
| Lua 5.4 | ❌ (trivial C, builds clean) | use bundled submodule (default `ENABLE_SYSTEM_LUA=OFF`) | TODO (host) |
| gettext, dbus notifications, readline | ❌ / N-A | disable NLS-init only if forced (document); dbus off; readline desktop-only anyway | TODO (host) |
| Threads | needs COOP/COEP | **single-threaded first** (`-sUSE_PTHREADS=0`); threads only if production serves COOP/COEP (preview has them; production TBD) | DECIDED |
| Rendering | WebGL2 ✅ measured | SDL3 default (software + GL paths); `preserveDrawingBuffer` only for test captures | TODO |

## 4. Milestones & gates (M1 only authorized so far)

- **M1 — compile + boot** (IN PROGRESS, BLOCKED on compute): full engine links to wasm; loads real `data/`; reaches genuine main menu in a real browser. **Gate (corrected 2026-12-17):** `scripts/browser-smoke.mjs` (Playwright/Chromium over local HTTP) must show wasm loaded + no fatal errors + genuine main menu OCR-confirmed on `out/browser-smoke.png`, with `out/browser-console.log` + `out/browser-smoke-result.json` + JSON-validated `out/build-report.json` (`scripts/build_report.py`, `python3 -m json.tool`). `node wesnoth.js --version` is linkage data only, never a pass. **Precise open blocker:** the link does not yet preload/mount game data (no `--preload-file`/IDBFS staging; `o-data/` zips un-unpacked) — the browser test is built to FAIL with exactly that diagnosis. **Compute needed: Linux + emsdk + 150 GB/32 GB/8 cores (FULL tier) + hours — unavailable in chat; see `docs/BUILD_HOST.md`. Standard GitHub-hosted runners (~14 GB) fit only the T0 LIGHT probe (10 GB/8 GB/2).**
- M2 — menu→scenario render, input; M3 — move/attack vs AI; M4 — recruit/upkeep/village/AI turn/save-load; M5 — campaign play + desktop-save compat; M6 — touch/perf; M7 — MP probe; M8 — matrix sign-off. Single-player first. Each ends with: files changed, revision, build+test log, proof, issues, next proposal.

## 5. Launcher contract (binding when built)

States: `checking` (animated) → `ready` | `updating` (progress + bytes) | `error` (reason, retry, offline note) → `running` (fullscreen iframe, resizable) → `saves` (list/import/export real files). Must show: engine version, data version + sha match, host URL. Must never show gameplay without the engine. Attribution + license screen included.

## 6. Risks (top)

1. Pango/Cairo wall (may force largest `port/` diff). 2. Boost.Context coroutines. 3. 617 MB first-download UX (resume + chunk verify). 4. COOP/COEP in production (else no threads — acceptable: SP first). 5. Dev-branch snapshot churn (frozen at tag; rebase is explicit decision). 6. Mobile Safari RAM/WebGL limits (degraded-mode documented, desktop first).

## 7. Prior art (surveyed, not used as code)

- `wangyenshu/wesnoth-in-browser` (2026-03): runs Debian Wesnoth under v86 x86 emulation. Genuine engine, but boots a whole Linux userspace (slow, heavy) — proves browser execution possible, not our path.
- `dagnelies/wesnoth_online`: a remake — excluded by project rules.
- `ancestral/Wesnoth-Bestiary`, `FallenPhoenix/wesnoth-Macro_Browser`: data browsers, not engines.

## 8. Report log

- Phase 1 (2026-12-10): APK forensics + feasibility → Option B approved. Evidence: project scratch archive (APK listing, decoded manifest, dex strings, ELF NEEDED, F-Droid yml, SF manifest+sizes, GitHub pins, tree stats, live platform tests).
- M1 interim (2026-12-10): ports matrix + tree scale + prior art done; compile blocked on build host. Next: provision host per `docs/BUILD_HOST.md`, run M1 build.
- Build package (2026-12-10): reproducible M1 environment delivered in `src/build/` (Actions workflow, Dockerfile, 8 staged scripts, `VERSIONS.lock`, `data.sha256`, README + troubleshooting). Pango/Cairo route: vcpkg `wasm32-emscripten`. First engine target: `wesnoth-common` (T2). No upstream modified; no launcher built.
- Build package correction (2026-12-11, user review): repo-root zip layout, workflow at `.github/workflows/`, runner presets with cost table, stage-aware preflight, enforced T2/T3/T4 split, Dockerfile CMD fix, pins re-verified.
- Build package correction 2 (2026-12-11, final pass): fixed real `lib.sh` extra-`fi` + fragile `is_engine_build` patterns (gate logic re-verified by emulation matrix); flat zip (no enclosing dir, workflow at `.github/`); Dockerfile `chmod +x` + in-image `bash -n` gate; `/work` in named volume `wesnoth-m1-work` (resume verified by design, user-run acceptance test documented); `bash -n` gate step in workflow; `SKIP_DATA`/stage-aware preflight kept. Real bash/Docker unavailable in this environment — stated, not claimed. No compilation demonstrated; M1 still open.
- Build package correction 3 (2026-12-17): (1) `70-smoke` JSON report rebuilt properly — `scripts/build_report.py` emits ONE object (stub fields + artifact inventory + browser result) and the stage validates with `python3 -m json.tool`, failing on malformed JSON (old stub-tail `Extra data` bug reproduced then fixed; builder executed under real CPython 3.12 via Pyodide: valid exit 0, malformed stub exit 1). (2) Runner/disk mismatch fixed by a LIGHT tier (T0: 10 GB/8 GB/2, fits standard hosted ~14 GB/16 GB/4) while DIAGNOSTIC (60/16/4) and FULL (150/32/8, unchanged) tiers stand; workflow guard fails fast pre-download on preset/stage mismatch; hosted timeout 360 vs self-hosted 1440. (3) Genuine Playwright browser gate (`scripts/browser-smoke.mjs`: HTTP serve, Chromium, wasm check, tesseract-OCR main-menu check, screenshot+console evidence, fail-closed) replacing the node-version "smoke"; precise expected blocker = game-data mounting not yet implemented in the link. Docker/bash/engine-compile/browser-launch NOT RUN in the agent env (no bash/docker/toolchain — probed), gated in workflow+Dockerfile; see `TEST_RESULTS.md` in the package. M1 still open; no compilation claimed.
