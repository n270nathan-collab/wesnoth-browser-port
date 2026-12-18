# BUILD HOST — what Milestone 1 compilation requires (and the ready-to-run package)

**Update 2026-12-10:** the full reproducible package now exists at `src/build/`
(README + `VERSIONS.lock` + Dockerfile + `build.sh`/`run-all.sh` + 8 staged
scripts + GitHub workflow at `github/wesnoth-wasm-m1.yml`). The spec below is
the background; the package is the execution.

M1 (compile Wesnoth 1.19.29 → WebAssembly) cannot run in the Perchance chat environment (no C++ toolchain, no containers, no 100 GB disk). It needs one real machine. Any machine meeting this spec works — a local workstation, a cloud VM, or CI.

**Runner correction (2026-12-17):** a *standard* GitHub-hosted runner (~14 GB SSD, 16 GB RAM, 4 vCPU; free minutes for public repos) does **not** meet the FULL spec below, and does not fit the DIAGNOSTIC tier (60 GB) either. It fits only the new LIGHT tier (T0 probe: 10 GB / 8 GB / 2 cores). Larger GitHub-hosted runners are paid and are platform-capped at 360 minutes/job regardless of any `timeout-minutes` value. FULL builds belong on a self-hosted runner (your machine meeting the spec: 150 GB / 32 GB / 8+ cores, 1440-min timeout). The workflow guard (`preflight_kind` in `scripts/lib.sh`) fails fast before any download when preset and stages disagree. See the package `README.md` runner table.

## Minimum spec

- Linux x86_64 (Ubuntu 22.04+ / Debian 12+), 8+ vCPU, 32 GB RAM (16 GB + big swap is survivable), 150 GB free disk, 50+ Mbps network.
- No root required except for `apt-get`; Docker optional but recommended for reproducibility.

## Software

1. Emscripten SDK (emsdk) current `main` or ≥4.x: `emsdk install latest && emsdk activate latest`. Verify: `emcc --version`, and that `-sUSE_SDL=3` fetches the SDL3 port.
2. CMake ≥3.21, Ninja, Python 3.10+, git (+LFS not needed), `pkg-config`, standard build tools.
3. ccache (highly recommended — second builds become minutes).

## Inputs (exact pins from SPEC.md §1)

```bash
git clone --recurse-submodules https://github.com/wesnoth/wesnoth.git o-src
cd o-src && git checkout 0e0c7174265d120d09455adfbcc4b0fd62a80433 \
  && git submodule update --init --recursive && git status --short  # must be clean
```

Game data (verify sha256 against SPEC.md §1 before use):

```bash
mkdir -p o-data && cd o-data
# master.zip (core 452.6 MB), music.zip (164.3 MB), patch.zip — SourceForge android-data + android-music paths
sha256sum -c ../port/data.sha256
```

## Build order on the host (first pass, single-threaded)

1. `emcc` sanity: `emcc -sUSE_SDL=3 -sUSE_FREETYPE=1 -sUSE_HARFBUZZ=1 -sUSE_VORBIS=1 -sUSE_OGG=1 -sUSE_ZLIB=1 hello_sdl.c -o hello.html`, serve + screenshot.
2. Ports first: SDL3_image (upstream release tarball, `-sUSE_SDL=3`), SDL3_mixer (+ogg/vorbis ports), ICU port, Boost 1.88 compiled libs (expect Boost.Context/Coroutine to fail — record exact errors, that is M1 data), Pango/Cairo stack attempt (record exact failures).
3. Engine configure with Emscripten toolchain file; `ENABLE_SERVER=OFF ENABLE_CAMPAIGN_SERVER=OFF ENABLE_TESTS=OFF ENABLE_NLS=<as feasible>`; expect curl/OpenSSL failures → implement `port/` Fetch shim + TLS decision, document.
4. Link `wesnoth.wasm`; then the **genuine browser gate** (`scripts/browser-smoke.mjs` via `70-smoke`): serve the build output over local HTTP, load it in headless Chromium (Playwright), require wasm load + no fatal errors + the genuine main menu OCR-confirmed (`tesseract`) on a screenshot of the running app. `node wesnoth.js --version` is recorded as linkage data only — never a pass. **Precise known blocker:** the current link does not preload/mount game data and `o-data/` holds un-unpacked zips, so menu data cannot load until a port-layer data-staging step is added; the test FAILs with that reason (zero data requests) — that failure is the M1 finding, not a pass. Deliverables: `out/browser-smoke.png`, `out/browser-console.log`, `out/browser-smoke-result.json`, and `out/build-report.json` (built by `scripts/build_report.py`, validated with `python3 -m json.tool`).
5. Deliver back: `wesnoth.wasm/.js`, full build log, `port/` diffs, M1 report (SPEC.md §4 gate).

## Time expectation (honest)

- Ports + first configure: days. Full engine link + boot fixes: weeks. Pango/Cairo wall: unknown — it is the item most likely to dominate M1.
- Report failures with logs, not workarounds that change gameplay. A failed dep with a precise error log IS milestone progress.
