# CHANGELOG — Wesnoth Browser Port M1 build package

## Correction pass 3 — 2026-12-17 (JSON report, runner tiers, genuine browser gate)

1. **Fixed invalid JSON report generation (`70-smoke`).**
   Old code removed the stub's first line and appended after its closing
   brace (`Extra data` — reproduced). Now `scripts/build_report.py` parses the
   stub as an object and emits ONE JSON object (stub fields + artifact
   inventory + browser result + node probe), and `70-smoke.sh` validates the
   output with `python3 -m json.tool`, failing the stage on invalid JSON or a
   malformed stub.
2. **Fixed runner/disk mismatch with a LIGHT tier.**
   Standard GitHub-hosted runners (~14 GB SSD) cannot meet the old 60 GB
   "diagnostic" spec. New tiers in `scripts/lib.sh`: LIGHT (T0 only,
   10 GB/8 GB/2 — fits standard hosted), DIAGNOSTIC (T1/T2, 60 GB/16 GB/4 —
   large/self-hosted only), FULL (T3/T4/ALL, 150 GB/32 GB/8 — unchanged,
   never weakened). The workflow guard fails fast *before* installs/downloads
   when preset and stages disagree. Hosted timeout is now 360 min (platform
   cap); self-hosted keeps 1440.
3. **Genuine browser smoke test replaces the node-version check.**
   `scripts/browser-smoke.mjs` serves the real build output over HTTP, loads
   it in headless Chromium (Playwright, pinned in `package.json`), requires
   the wasm to load with no fatal errors, and OCR-confirms (`tesseract`) the
   genuine main menu on a screenshot of the running app. Screenshot, console
   log, and result JSON are saved/uploaded. Precise expected blocker named by
   the test: game data is not yet preloaded/mounted by the link.
4. Preserved from earlier passes: quoted `VERSIONS.lock` descriptions,
   workflow `test -f run-all.sh`, chmod-before-execute, flat ZIP layout,
   Docker `/work` volume + `./out` bind mount, T2/T3/T4 stage split.

See `TEST_RESULTS.md` for what was actually executed vs blocked in the
agent environment (no bash/Docker/toolchain there — stated, not hidden).
