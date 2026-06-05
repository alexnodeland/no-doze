#!/usr/bin/env python3
"""coverage-gate.py — fail unless every in-coverage logic file is 100% covered.

Reads the JSON produced by `xcrun llvm-cov export ... -summary-only` and enforces
a hard 100.0% threshold on REGION, LINE, and FUNCTION coverage for every file in
the report. REGION is primary: line% can read 100% while a branch is unexercised.

Usage:
    python3 scripts/coverage-gate.py .build-tests/cov/cov.json
"""

import json
import sys
from typing import NoReturn

THRESHOLD = 100.0

# The logic files that carry executable coverage regions. Ports.swift is in the
# coverage dylib too but contains only declarations (no regions), so it does not
# appear in the report. This set is the manifest pin (ADR 0006): if a file is
# silently dropped from the dylib it goes missing here and the gate fails, rather
# than quietly shrinking the denominator. Keep in sync with test.sh's LOGIC_FILES.
REQUIRED_FILES = {
    "AwakeRoute.swift",
    "AwakeState.swift",
    "BatteryPolicy.swift",
    "CaffeinateArguments.swift",
    "Duration.swift",
    "DurationFormatter.swift",
    "Hotkey.swift",
    "LoginItemStatus.swift",
    "Preset.swift",
    "SessionController.swift",
    "Settings.swift",
    "TransitionPlanner.swift",
    "TriggerCoordinator.swift",
    "TriggerPolicy.swift",
    "UpdateCheck.swift",
    "UpdateSchedule.swift",
}


def fail(msg: str) -> NoReturn:
    print(f"❌ COVERAGE GATE FAILED: {msg}")
    sys.exit(1)


def main() -> None:
    if len(sys.argv) != 2:
        fail("usage: coverage-gate.py <cov.json>")
    path = sys.argv[1]

    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
    except FileNotFoundError:
        fail(f"coverage file not found: {path} (did test.sh --coverage run?)")
    except json.JSONDecodeError as exc:
        fail(f"coverage file is not valid JSON: {exc}")

    exports = data.get("data") or []
    if not exports:
        fail("coverage JSON has no `data` exports")

    files = exports[0].get("files") or []
    if not files:
        fail("coverage JSON lists zero files — the dylib/profile did not match any source")

    worst = []
    all_ok = True
    seen = set()
    for entry in files:
        name = entry.get("filename", "<unknown>")
        summary = entry.get("summary", {})
        regions = summary.get("regions", {}).get("percent", 0.0)
        lines = summary.get("lines", {}).get("percent", 0.0)
        functions = summary.get("functions", {}).get("percent", 0.0)

        ok = regions >= THRESHOLD and lines >= THRESHOLD and functions >= THRESHOLD
        short = name.split("/")[-1]
        seen.add(short)
        mark = "✅" if ok else "❌"
        print(f"  {mark} {short:30} region {regions:6.2f}%  line {lines:6.2f}%  func {functions:6.2f}%")
        if not ok:
            all_ok = False
            worst.append(short)

    print()
    missing = REQUIRED_FILES - seen
    if missing:
        fail(f"required logic file(s) absent from coverage report (silently dropped?): {', '.join(sorted(missing))}")
    if not all_ok:
        fail(f"{len(worst)} file(s) below {THRESHOLD:.0f}%: {', '.join(worst)}")
    print(f"✅ COVERAGE GATE PASSED: all {len(files)} logic files at {THRESHOLD:.0f}% region/line/function.")


if __name__ == "__main__":
    main()
