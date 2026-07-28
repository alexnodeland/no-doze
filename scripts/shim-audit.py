#!/usr/bin/env python3
"""shim-audit.py — keep the I/O shims from quietly regrowing logic.

The 100% coverage gate is only honest if the excluded files contain no decisions
(ADR 0006, ADR 0012). Every ADR that leans on that calls it "the shim-audit rule",
and until now the rule was prose: nothing checked it, and PowerObserver had drifted
into doing real arithmetic and edge-case handling that belonged in the covered core.

Prose does not survive contact with a deadline, so this counts branch points in each
excluded shim and holds them to a recorded budget. It is deliberately a budget and
not a ban: a shim legitimately needs a `guard let` to unwrap a system API, and a
`do/catch` around a throwing call. What it must not do is accumulate them. When this
fails, the fix is almost never to raise the number — it is to lift the decision into
a pure, covered file, the way BatterySnapshot.fromPowerSource and UpdatePlan were.

SwiftUI views and the composition root are exempt: a view body is branchy by nature,
and its branches are presentation, not policy.

Usage:
    python3 scripts/shim-audit.py [--update]

    --update rewrites the budgets below to the measured values. Use it when you have
    deliberately restructured a shim, and expect the diff to be reviewed.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path
from typing import NoReturn

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Sources"

# Max branch points permitted per shim. Lower is better. Raising one is a claim
# that the new branch is mechanism rather than a decision, and that claim belongs
# in the diff — so record the reason next to the number.
BUDGETS = {
    "AppMonitor.swift": 1,
    "CaffeinateEngine.swift": 4,
    "DisplayMonitor.swift": 3,
    "HotkeyManager.swift": 4,
    "LoginItem.swift": 1,
    "Notifier.swift": 0,
    "PowerObserver.swift": 3,
    "ReleaseChecker.swift": 0,
    "SignatureFetcher.swift": 2,
    "SystemServices.swift": 0,
    # 4 → 5 (2026-07-28): the streaming SHA-256 read loop for update verification.
    # The decisions it serves — which digests are acceptable, and what a mismatch
    # means — were lifted to UpdatePlan.expectedSHA256 / requireMatchingSHA256; what
    # remains here is "read the file in chunks", which is mechanism.
    "UpdateInstaller.swift": 5,
}

# Files where branching is presentation or wiring, not policy.
EXEMPT = {
    "NoDozeApp.swift",
    "AppViewModel.swift",
    "PopoverView.swift",
    "SettingsView.swift",
    "MenuBarLabelView.swift",
}

# Constructs that represent a decision the code is making.
#
# Each keyword carries a negative lookahead for a following colon, because Swift
# argument labels are spelled like keywords — `isValidSignature(sig, for: message)`
# is a function call, not a loop. Counting those inflated SignatureFetcher and would
# have pushed a budget up for a construct that does not branch at all.
BRANCH_PATTERNS = [
    r"\bif\b(?!\s*:)",
    r"\bguard\b(?!\s*:)",
    r"\bswitch\b(?!\s*:)",
    r"\bcatch\b(?!\s*:)",
    r"\bwhile\b(?!\s*:)",
    r"\bfor\b(?!\s*:)",
    r"\?\?",
]
BRANCH_RE = re.compile("|".join(BRANCH_PATTERNS))


def fail(msg: str) -> NoReturn:
    print(f"❌ SHIM AUDIT FAILED: {msg}")
    sys.exit(1)


def strip_noise(source: str) -> str:
    """Remove comments and string literals so their contents cannot be miscounted."""
    source = re.sub(r"/\*.*?\*/", " ", source, flags=re.DOTALL)
    source = re.sub(r"//[^\n]*", " ", source)
    source = re.sub(r'"""(?:.|\n)*?"""', '""', source)
    source = re.sub(r'"(?:\\.|[^"\\])*"', '""', source)
    return source


def count_branches(path: Path) -> int:
    return len(BRANCH_RE.findall(strip_noise(path.read_text(encoding="utf-8"))))


def main() -> None:
    update = "--update" in sys.argv[1:]

    missing = [name for name in BUDGETS if not (SOURCES / name).exists()]
    if missing:
        fail(f"budgeted shim(s) no longer in Sources/: {', '.join(sorted(missing))} — remove them from BUDGETS")

    measured = {name: count_branches(SOURCES / name) for name in sorted(BUDGETS)}

    if update:
        text = Path(__file__).read_text(encoding="utf-8")
        for name, count in measured.items():
            text = re.sub(rf'("{re.escape(name)}": )\d+', rf"\g<1>{count}", text)
        Path(__file__).write_text(text, encoding="utf-8")
        print("✅ budgets updated — review the diff")
        return

    over = []
    for name, count in measured.items():
        budget = BUDGETS[name]
        mark = "✅" if count <= budget else "❌"
        slack = "" if count == budget else f"  ({budget - count:+d} vs budget)"
        print(f"  {mark} {name:26} {count:2d} branch points, budget {budget:2d}{slack}")
        if count > budget:
            over.append(f"{name} ({count} > {budget})")

    print()
    if over:
        fail(
            f"{len(over)} shim(s) over budget: {', '.join(over)}.\n"
            "   Lift the decision into a pure, covered file rather than raising the budget."
        )
    print(f"✅ SHIM AUDIT PASSED: {len(measured)} shims within budget ({len(EXEMPT)} view/entry files exempt).")


if __name__ == "__main__":
    main()
