# TEST_RESULTS — M1 correction pass 3 (2026-12-17)

Status categories (exact): **PASS** = actually executed and passed ·
**FAIL** = actually executed and failed · **NOT RUN** = not executed ·
**BLOCKED** = could not be executed (stated dependency/resource limitation).
Emulated/static checks are never labelled PASS.

Environment note: the agent environment has **no bash binary, no Node, no
Docker, and no C++ toolchain** (probed: no `process`/`child_process` in the JS
worker). Genuine executions below used real CPython 3.12.1 (Pyodide WASM),
a real YAML parser, the real shipped JS module, and zip.js CRC verification.
Everything requiring bash/Docker/a compiler/browser is BLOCKED here and is
gated for the first real run (workflow syntax step, Dockerfile gate, runner
guard step). Upstream engine pin unchanged:
`0e0c7174265d120d09455adfbcc4b0fd62a80433`.

| # | Test | Procedure (command/tool) | Result |
|---|---|---|---|
| 1 | JSON builder — valid report | Executed shipped `scripts/build_report.py` under CPython 3.12.1 (Pyodide): stub (lib.sh `record_versions` shape) + fake build dir (`wesnoth.wasm` 1234 B, `wesnoth.js`, `sub/libwesnoth-common.a` 999 B) + browser/extra JSON | **PASS** — exit 0; output parses as one object; artifacts `{sub/libwesnoth-common.a:999, sub/wesnoth.js:5, wesnoth.wasm:1234}`; `libwesnoth_common` recorded; all 9 stub fields preserved; browser + node_probe merged |
| 2 | JSON builder — malformed stub rejected | Same execution with old-bug-shaped stub (`{...}` closed, then appended `"artifacts"` section) | **PASS** (rejection demonstrated) — builder exit 1: `FATAL malformed build-report stub ... Extra data: line 2 column 3` |
| 3 | Original bug reproduction | Rebuilt the pre-fix assembly string in CPython and `json.loads` it | **PASS** (bug confirmed) — `JSONDecodeError: Extra data: line 4 column 2` |
| 4 | `python3 -m json.tool` on valid report | `json.tool.main()` in CPython on the row-1 output | **PASS** — exit 0, formatted JSON emitted |
| 5 | `python3 -m json.tool` on malformed file | `json.tool.main()` in CPython on `{"a": 1} garbage` | **PASS** (rejection demonstrated) — raises `JSONDecodeError` (CLI exits nonzero); mirrors `70-smoke.sh` fail path |
| 6 | `70-smoke.sh` bash wrapper (malformed ⇒ stage fails) | Would run the shipped bash under a real shell | **NOT RUN** — no bash in agent env. Wrapper logic: builder nonzero under `set -e` aborts the stage; `json.tool` check is explicit. Runs genuinely on first host/runner execution |
| 7 | Workflow YAML parse | Parsed shipped workflow (3-line workspace header stripped, as in ZIP) with `yaml@2.8.1` | **PASS** — parses; 10 steps |
| 8 | Workflow semantics | JS assertions over the parsed YAML: timeout split 360-hosted/1440-self-hosted (no bare 1440); guard step (preflight_kind+preflight) before apt-install and before run; syntax gate chmod→`bash -n`+`node --check`+`py_compile`; layout `test -f run-all.sh`; apt includes `tesseract-ocr`; Playwright step conditional on 70-smoke with `--with-deps`; run step chmod→`./run-all.sh`; uploads include browser evidence; diagnostic maps to `ubuntu-latest` | **PASS** — 13/13 assertions |
| 9 | `browser-smoke.mjs` parse + pure logic | Imported the shipped module in a JS worker (real ESM parse; `main()` correctly not run) and asserted `findArtifacts`, `menuDetected` (≥2 hits), `isDataRequest`, `classifyOutcome` (PASS needs wasm+menu+no fatal; BLOCKED exit 3 no-artifact/no-playwright; FAIL names the data-mount blocker) | **PASS** — all assertions |
| 10 | `bash -n` on all 11 shell scripts | `for f in run-all.sh build.sh scripts/*.sh; do bash -n "$f"; done` | **BLOCKED** — no bash binary in agent env. Embedded gates: workflow "Shell syntax gate" step and Dockerfile `RUN … bash -n …` fail the run/image on any error. Run locally to verify: paste the command above (expect 11× OK) |
| 11 | Source `VERSIONS.lock` | `bash -c 'source VERSIONS.lock'` | **BLOCKED** — no bash. Informational only (not counted): JS assignment parse shows 26 assignments, 0 malformed, `DATA_MASTER_DESC="master.zip 452.6 MB"` / `DATA_MUSIC_DESC="music.zip 164.3 MB"` quoted. Verify on a real shell: `bash -c 'source VERSIONS.lock && echo $DATA_MASTER_DESC'` |
| 12 | Source `scripts/lib.sh` | `bash -c 'source scripts/lib.sh'` | **BLOCKED** — no bash (same embedded gates as row 10) |
| 13 | Stage-selection functions (6 cases) | Execute `preflight_kind` for T0/T1/T2/T3/T4/ALL in bash | **BLOCKED** — no bash. Informational JS mirror (not counted): T0→LIGHT, T1→DIAGNOSTIC, T2→DIAGNOSTIC, T3→FULL, T4→FULL, ALL→FULL (6/6). The workflow guard step executes the real functions on the runner before any install |
| 14 | ZIP integrity + flat layout + required files | Rebuilt archive with zip.js; reopened the delivered `wesnoth-browser-port-m1.zip`, CRC-verified every entry, listed entries, checked no enclosing folder / duplicate nested project dir, byte-compared shipped workflow vs workspace (minus header) | **PASS** — see final report for archive byte size (entry count stable across rebuilds) |
| 15 | Docker image build | `docker build` / `./build.sh` | **BLOCKED** — no Docker in agent env; not tested by inspection-as-execution. Dockerfile retains volume model + adds real `bash -n`/`node --check`/`py_compile` gate |
| 16 | Browser launch of the real app | `node scripts/browser-smoke.mjs` against a compiled `wesnoth.wasm` | **BLOCKED** — no compiled artifact exists yet and no Chromium/Playwright in agent env. Expected first-run result: FAIL naming the data-mounting blocker (link does not preload/mount game data) |
| 17 | Engine compilation (`libwesnoth-common.a` → `wesnoth.wasm`) | T2/T4 stages on a real Linux+Emscripten host | **BLOCKED** — no toolchain/host in agent env. No artifact claimed |
| 18 | `node --check scripts/browser-smoke.mjs` (standalone) | as named | **NOT RUN** — no Node binary here; row 9 is the executed ESM-parse evidence. Gate embedded in workflow + Dockerfile |

## Next concrete actions (in order)

1. On any Linux shell: run rows 10–13 commands and paste results back
   (converts BLOCKED → PASS/FAIL cheaply, before any big download).
2. Push to `github.com/n270nathan-collab/wesnoth-browser-port` and run the
   workflow: `diagnostic-ubuntu` + T0 stages only (LIGHT probe). Expect the
   guard to pass and `t0_hello.wasm` to link.
3. For T1/T2 use a machine meeting DIAGNOSTIC (60 GB/16 GB) — self-hosted
   preferred. First genuine engine artifact to verify: `libwesnoth-common.a`
   (path/size/`nm` symbols from `60-build-targets` log).
4. For T4 use FULL (150 GB/32 GB/8 cores, self-hosted). Expect
   `browser-smoke-result.json` FAIL with the data-mounting diagnosis until
   the port-layer data-staging step is designed — that log + screenshot is
   the M1 deliverable for that run, not a pass.
