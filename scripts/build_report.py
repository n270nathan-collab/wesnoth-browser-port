#!/usr/bin/env python3
"""build_report.py — assemble out/build-report.json as ONE valid JSON object.

Usage:
  build_report.py <stub.json|-> <out.json> <build_dir> [browser_result.json] [extra.json]

  stub    : object written by lib.sh record_versions() (missing/"-" -> {})
  build_dir: walked for *.wasm, wesnoth.js/.html, libwesnoth-*.a -> {"artifacts": {relpath: bytes}}
  browser_result.json: merged verbatim under "browser_smoke" (missing file -> explicit NOT_RUN object)
  extra.json: optional small object merged under "node_probe" (70-smoke linkage probe; never a gate)

Exit 1 on malformed stub/browser/extra JSON or non-object top level.
The caller (70-smoke.sh) MUST then validate the output with a real parser:
  python3 -m json.tool out/build-report.json
No JSON is ever assembled by string concatenation (the old stub-tail bug).
"""
import json
import os
import sys


def load_obj(path, label):
    if path in (None, "-", ""):
        return {}
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except FileNotFoundError:
        print(f"build_report: {label} not found at {path} (using empty object)", file=sys.stderr)
        return {}
    except json.JSONDecodeError as exc:
        print(f"build_report: FATAL malformed {label} {path}: {exc}", file=sys.stderr)
        sys.exit(1)
    if not isinstance(data, dict):
        print(f"build_report: FATAL {label} {path} is not a JSON object", file=sys.stderr)
        sys.exit(1)
    return data


def inventory(build_dir):
    out = {}
    if not build_dir or not os.path.isdir(build_dir):
        return out
    for root, _dirs, files in os.walk(build_dir):
        for name in files:
            if (
                name.endswith(".wasm")
                or name in ("wesnoth.js", "wesnoth.html")
                or (name.startswith("libwesnoth-") and name.endswith(".a"))
            ):
                full = os.path.join(root, name)
                out[os.path.relpath(full, build_dir)] = os.path.getsize(full)
    return dict(sorted(out.items()))


def main(argv):
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    stub_path, out_path, build_dir = argv[0], argv[1], argv[2]
    browser_path = argv[3] if len(argv) > 3 else None
    extra_path = argv[4] if len(argv) > 4 else None

    report = load_obj(stub_path, "build-report stub")
    report["artifacts"] = inventory(build_dir)
    for rel, size in report["artifacts"].items():
        if os.path.basename(rel) == "libwesnoth-common.a":
            report["libwesnoth_common"] = {"path": rel, "bytes": size}
            break

    if browser_path:
        if os.path.isfile(browser_path):
            report["browser_smoke"] = load_obj(browser_path, "browser-smoke result")
        else:
            report["browser_smoke"] = {
                "status": "NOT_RUN",
                "reason": f"browser-smoke produced no result file at {browser_path}",
            }
    if extra_path and os.path.isfile(extra_path):
        report["node_probe"] = load_obj(extra_path, "node probe")

    with open(out_path, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2)
        fh.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
