# The Battle for Wesnoth — Authentic Browser Port (Option B)

**Mission:** run the *original* Battle for Wesnoth 1.19.29 (real C++ engine, real data, real rules) in a browser. Perchance.org hosts the **launcher**; the compiled engine + game data live on external static hosting. **No clones, no remakes, no placeholder systems — ever.**

- Blueprint / full spec: [`src/SPEC.md`](SPEC.md)
- Build-host recipe (the machine that compiles the engine): [`src/docs/BUILD_HOST.md`](docs/BUILD_HOST.md)
- Milestone reports: `docs/M1_*.md` (M1 in progress)

## Version pin (everything reproduces from this)

| Item | Value |
|---|---|
| Game version | 1.19.29 (dev series toward 1.20) |
| Upstream revision | `0e0c7174265d120d09455adfbcc4b0fd62a80433` (== tag `1.19.29`) |
| Reference APK | `org.wesnoth.Wesnoth_1192900002` (F-Droid arm64 #2, NDK r26d) |
| Engine libs | SDL3 stack, Boost 1.88, Cairo/Pango, libcurl, OpenSSL, Vorbis |
| Game data | `master.zip` 452.6 MB + `music.zip` 164.3 MB + `patch.zip` 377 KB (≈617 MB, SourceForge `android-data`) |
| Source tree | 29,562 files / 1.1 GB; engine C++ is 1,317 files / 10 MB; `data/` 554 MB; submodules: `src/modules/lua`, `src/modules/mariadbpp` |

## Architecture (Option B)

```
Perchance.org (this generator)          External static hosting (CORS + COOP/COEP)
┌─────────────────────────┐             ┌──────────────────────────────────────┐
│ LAUNCHER (thin, honest) │  fetches    │ RUNTIME: wesnoth.wasm + JS shell     │
│ - version/status check  │ ──────────▶ │ DATA: repacked content chunks        │
│ - launch fullscreen     │  streams    │ SAVES: OPFS/IndexedDB (byte-identical│
│ - save import/export    │  cached     │   to desktopWesnoth format)           │
│ - honest error states   │             └──────────────────────────────────────┘
└─────────────────────────┘
```

The launcher **never simulates the game**. If the runtime is unreachable, it says so.

## Status

- **Phase 1 (investigation): DONE** — APK forensics, source pin, platform tests (WASM+SIMD, WebGL2, OPFS all ✅ in preview; SourceForge direct fetch blocked by CORS ❌).
- **M1 (engine → WebAssembly compile + boot): IN PROGRESS — blocked on compute.** Dependency/port survey complete (see SPEC.md §3; Emscripten has SDL3 but no SDL3_image/mixer, no Pango/Cairo, no curl/OpenSSL). The M1 gate is now a genuine Playwright/Chromium browser launch with OCR-confirmed main menu (`scripts/browser-smoke.mjs`); the precise expected blocker is game-data mounting in the link, which the test diagnoses. Runner tiers corrected 2026-12-17: standard GitHub-hosted fits only the T0 LIGHT probe; FULL needs 150 GB/32 GB/8 cores self-hosted. Actual compilation needs the Linux+Emscripten build host in `docs/BUILD_HOST.md` — this chat environment has no C++ toolchain and cannot compile 1,300 C++ files. No success claimed.
- Prior art surveyed: `wangyenshu/wesnoth-in-browser` runs Debian Wesnoth under the v86 x86 emulator (real engine, but a full OS emulated — minutes-long boot, not our path; documented in SPEC.md §7).

## Layout (planned; `port/`+`runtime/` appear with M1 build work)

- `o-src/` — pristine upstream checkout (read-only; never patched)
- `o-data/` — pinned SourceForge zips + sha256
- `port/` — Emscripten toolchain file, shims (curl→fetch…), each file records its upstream diff
- `runtime/` — built wasm/JS shell + data repack scripts (built artifacts, not hand-written game code)
- `launcher/` — the Perchance UI (this generator's `index.html`/`main.pjs` integration)
- `src/` — this file, `SPEC.md`, `docs/` (durable project knowledge that ships with the generator)

## Licenses & attribution

Wesnoth engine: **GPL-2.0-or-later** (github.com/wesnoth/wesnoth). Assets/music carry their own licenses (see upstream `copyrights.csv`; attribution screen is part of the launcher contract in SPEC.md §5). This port changes no license and relicenses nothing.
