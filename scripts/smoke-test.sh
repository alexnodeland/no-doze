#!/bin/bash
# smoke-test.sh — drive the built app end to end.
#
# `scripts/integration-test.sh` proves the environment behaves as ADR 0001 assumes.
# This proves *NoDoze* does: it launches the real bundle, drives it through the
# nodoze:// URL scheme, and checks that a caffeinate child is actually spawned,
# owned by NoDoze (`-w <NoDoze's pid>`), and released on stop.
#
# It is NOT part of `just check`, and deliberately so. It needs a GUI session to
# launch an LSUIElement app, so it is unreliable on a headless or freshly-booted
# CI runner — and a flaky gate is worse than an honest manual one. Run it before
# cutting a release, or after touching the composition root, URL handling, or the
# engine shim.
#
# Usage: ./scripts/smoke-test.sh        (also: `just smoke`)

set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP="${PROJECT_DIR}/build/NoDoze.app"
# Match on the full build path, never a bare "NoDoze.app": the developer very
# likely has an installed copy in /Applications, and this must not drive or kill it.
APP_EXEC="${APP}/Contents/MacOS/NoDoze"
PASS=0
FAIL=0
APP_PID=""

cleanup() {
    if [ -n "${APP_PID}" ]; then
        kill "${APP_PID}" 2>/dev/null || true
    fi
}
trap cleanup EXIT

ok() {
    PASS=$((PASS + 1))
    echo "  ✅ $1"
}

bad() {
    FAIL=$((FAIL + 1))
    echo "  ❌ $1"
}

check() {
    if [ "$1" = true ]; then ok "$2"; else bad "$2"; fi
}

# The caffeinate children NoDoze owns — identified by `-w <NoDoze pid>`, so another
# caffeinate on the machine is never mistaken for ours.
nodoze_children() {
    pgrep -f "caffeinate .*-w ${APP_PID}" 2>/dev/null || true
}

await() {
    local deadline=$((SECONDS + $2))
    while [ "${SECONDS}" -lt "${deadline}" ]; do
        if eval "$1"; then return 0; fi
        sleep 0.3
    done
    return 1
}

if [ ! -d "${APP}" ]; then
    echo "❌ ${APP} not found — run 'just build' first."
    exit 1
fi

echo "💨 NoDoze smoke test (the real app, driven over nodoze://)"
echo ""

# Send a URL to the build copy *specifically*. A bare `open nodoze://...` is routed
# by bundle id, and every NoDoze bundle shares one — so on a machine with an
# installed copy, macOS will happily launch that one to service the URL and the
# result cannot be attributed. `open -a <bundle path>` names the target.
drive() {
    open -a "${APP}" "$1"
}

# Launch a fresh instance and find its pid.
open -n "${APP}"
if await '[ -n "$(pgrep -n -f "${APP_EXEC}")" ]' 10; then
    APP_PID="$(pgrep -n -f "${APP_EXEC}")"
    ok "launched (pid ${APP_PID})"
else
    bad "the app never appeared in the process list"
    echo ""
    echo "❌ SMOKE TEST FAILED: could not launch ${APP}"
    exit 1
fi
sleep 2  # let the scene come up and register the URL handler

echo ""
echo "nodoze://start?minutes=5"
drive "nodoze://start?minutes=5"
if await '[ -n "$(nodoze_children)" ]' 10; then
    ok "NoDoze spawned a caffeinate child watching its own pid"
    CHILD="$(nodoze_children | head -1)"
    ASSERTIONS="$(pmset -g assertions | grep "pid ${CHILD}(caffeinate)" || true)"
    check "$([ -n "${ASSERTIONS}" ] && echo true || echo false)" "the child holds real power assertions"
else
    bad "no caffeinate child appeared — the URL scheme or the engine is broken"
    bad "(skipping the assertion check)"
fi

echo ""
echo "nodoze://stop"
drive "nodoze://stop"
if await '[ -z "$(nodoze_children)" ]' 10; then
    ok "the child was released on stop"
else
    bad "a caffeinate child outlived the stop"
fi

echo ""
echo "Quitting NoDoze"
kill "${APP_PID}" 2>/dev/null || true
if await '! kill -0 "${APP_PID}" 2>/dev/null' 10; then
    ok "the app exited"
    sleep 2
    check "$([ -z "$(pgrep -f "caffeinate .*-w ${APP_PID}")" ] && echo true || echo false)" \
        "no orphaned caffeinate survives the app"
else
    bad "the app did not exit"
    bad "(skipping the orphan check)"
fi
APP_PID=""

echo ""
if [ "${FAIL}" -gt 0 ]; then
    echo "❌ SMOKE TEST FAILED: ${FAIL} failed, ${PASS} passed"
    exit 1
fi
echo "✅ SMOKE TEST PASSED: ${PASS} checks against the running app"
