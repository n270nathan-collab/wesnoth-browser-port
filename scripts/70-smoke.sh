#!/usr/bin/env bash
# 70-smoke.sh — GENUINE browser launch gate + engine artifact inventory + ONE valid JSON report.
# PASS requires ALL of: headless Chromium loads the real generated app over HTTP,
# wesnoth.wasm loads, no fatal page errors, and the genuine Wesnoth main menu is
# reached (OCR-confirmed on a screenshot of the running original app).
# `node wesnoth.js --version` is recorded as linkage DATA only — never a pass.
# File existence alone is never a pass either.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="70-smoke"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "genuine browser smoke (Playwright/Chromium) + validated JSON report"

# shellcheck disable=SC1091
source "$WORKDIR/emsdk/ems.env" 2>/dev/null || true
BLD="$WORKDIR/build-wasm"
WASM="$(find "$BLD" -name 'wesnoth.wasm' | head -1)"
[[ -n "$WASM" ]] || fail "no wesnoth.wasm found (run 60-build-targets first) — nothing to launch, no pass claimed"
run_logged "$STAGE" ls -la "$BLD"/wesnoth.*

command -v python3 >/dev/null 2>&1 || fail "python3 is required (report builder + json.tool validation) but not on PATH"
command -v node >/dev/null 2>&1 || fail "node is required for the browser smoke test but not on PATH"

# --- informational linkage probe (DATA only; explicitly NOT the gate) ---
JS="${WASM%.wasm}.js"
NODE_PROBE_LOG="$LOGDIR/$STAGE-node-probe.log"
node_probe_status=0
if [[ -f "$JS" ]]; then
  log "linkage probe (not a pass): node $JS --version"
  timeout 60 node "$JS" --version >"$NODE_PROBE_LOG" 2>&1 || node_probe_status=$?
else
  node_probe_status=3
  echo "no wesnoth.js beside wasm (pure-wasm link?) — node probe not run" >"$NODE_PROBE_LOG"
fi
log "node --version probe exit=$node_probe_status (recorded in report as node_probe; gate is the browser test below)"
python3 -c 'import json,sys; json.dump({"exit":int(sys.argv[1]),"log":"out/logs/70-smoke-node-probe.log","note":"linkage data only; NOT a smoke pass"}, open(sys.argv[2],"w"))' \
  "$node_probe_status" "$OUTDIR/node-probe.json"

# --- browser-test prerequisites (install real Playwright; never fake it) ---
if [[ ! -d "$REPO_ROOT/node_modules/playwright" ]]; then
  log "playwright not installed — running: npm install (root package.json) + playwright install chromium"
  ( cd "$REPO_ROOT" && npm install --no-audit --no-fund ) \
    || fail "npm install failed — cannot run genuine browser test (see log above)"
  ( cd "$REPO_ROOT" && npx playwright install chromium ) \
    || fail "playwright chromium download failed — install on a networked host (CI workflow uses --with-deps)"
fi
command -v tesseract >/dev/null 2>&1 \
  || log "WARNING: tesseract not on PATH — menu OCR will be unavailable and the browser test will fail closed (install tesseract-ocr)"

# --- genuine browser launch gate (status captured so the report is still written) ---
browser_status=0
log "running genuine browser smoke: node scripts/browser-smoke.mjs (Chromium via Playwright)"
BUILD_DIR="$BLD" DATA_DIR="${WESNOTH_DATA_DIR:-$WORKDIR/o-data/unpacked}" \
  run_logged "$STAGE" node "$SCRIPT_DIR/browser-smoke.mjs" || browser_status=$?
log "browser smoke exit=$browser_status (0=PASS 1=FAIL 3=BLOCKED; detail: out/browser-smoke-result.json, out/browser-smoke.png, out/browser-console.log)"

# --- ONE valid JSON report (python builder; no string concatenation) + real-parser validation ---
run_logged "$STAGE" python3 "$SCRIPT_DIR/build_report.py" \
  "$OUTDIR/build-report-stub.json" "$OUTDIR/build-report.json" "$BLD" \
  "$OUTDIR/browser-smoke-result.json" "$OUTDIR/node-probe.json"
run_logged "$STAGE" python3 -m json.tool "$OUTDIR/build-report.json" >/dev/null
log "build-report.json validated with python3 -m json.tool"
run_logged "$STAGE" cat "$OUTDIR/build-report.json"

if [[ "$browser_status" != "0" ]]; then
  fail "browser smoke did NOT pass (exit $browser_status) — report written and JSON-validated above; see out/browser-smoke-result.json + out/browser-smoke.png + out/browser-console.log. No M1 pass claimed."
fi

stage_done "$STAGE"
log "M1 browser smoke PASS: genuine Wesnoth main menu reached in headless Chromium. Evidence: out/browser-smoke.png + out/browser-console.log + out/build-report.json."
