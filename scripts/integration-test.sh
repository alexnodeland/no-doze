#!/bin/bash
# integration-test.sh — prove the environmental assumptions NoDoze is built on.
#
# Every other test in this repo runs against fakes. They prove the planner's
# *intent* exhaustively and its *effect* not at all: nothing else here ever runs
# /usr/bin/caffeinate, so nothing else checks that the argv is accepted, that the
# power assertions are really held, or that `-w <pid>` really releases them when
# the watched process dies — which is the whole of NoDoze's crash-safety promise
# (ADR 0001).
#
# This runs the real binary and reads real assertions out of `pmset -g assertions`,
# scoped to the pid we spawned, so other caffeinate processes on the machine (or a
# CI runner's own) cannot influence the result.
#
# The argv shapes below are the ones the pure builder emits; they are pinned on the
# Swift side by CaffeinateArgumentsTests. If you change CaffeinateArguments.swift,
# change both.
#
# Usage: ./scripts/integration-test.sh        (also: `just integration`)

set -euo pipefail

DISPLAY_ASSERTION="PreventUserIdleDisplaySleep"
SYSTEM_ASSERTION="PreventUserIdleSystemSleep"

PASS=0
FAIL=0
STRAYS=()

cleanup() {
    for pid in "${STRAYS[@]:-}"; do
        [ -n "${pid}" ] && kill -9 "${pid}" 2>/dev/null || true
    done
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

# The assertion lines owned by a specific pid, or empty if it holds none.
assertions_for() {
    pmset -g assertions | grep "pid $1(caffeinate)" || true
}

# Poll until the pid holds at least one assertion, or the deadline passes.
await_assertions() {
    local pid=$1 deadline=$((SECONDS + 5))
    while [ "${SECONDS}" -lt "${deadline}" ]; do
        if [ -n "$(assertions_for "${pid}")" ]; then return 0; fi
        sleep 0.2
    done
    return 1
}

# Poll until the pid is gone, or the deadline passes.
await_exit() {
    local pid=$1 deadline=$((SECONDS + $2))
    while [ "${SECONDS}" -lt "${deadline}" ]; do
        if ! kill -0 "${pid}" 2>/dev/null; then return 0; fi
        sleep 0.2
    done
    return 1
}

# Spawn a stand-in for NoDoze itself, and a caffeinate watching it.
# Echoes "<watched pid> <caffeinate pid>".
#
# Both children get their stdio detached: read via `$(...)` inherits this
# function's stdout, and a backgrounded child holding that pipe open would make
# the command substitution block until the child exits.
spawn_pair() {
    /bin/sleep 120 >/dev/null 2>&1 &
    local watched=$!
    /usr/bin/caffeinate "$@" -w "${watched}" >/dev/null 2>&1 &
    local caf=$!
    STRAYS+=("${watched}" "${caf}")
    echo "${watched} ${caf}"
}

echo "🧪 NoDoze integration tests (real caffeinate, real power assertions)"
echo ""

# ─── 1. The default argv holds both assertions ────────────────────────────────
echo "Default flags '-d -i' (the argv for a fully-awake session)"
read -r WATCHED CAF <<<"$(spawn_pair -d -i -t 60)"
if await_assertions "${CAF}"; then
    HELD="$(assertions_for "${CAF}")"
    check "$(grep -q "${DISPLAY_ASSERTION}" <<<"${HELD}" && echo true || echo false)" \
        "holds ${DISPLAY_ASSERTION} (from -d)"
    check "$(grep -q "${SYSTEM_ASSERTION}" <<<"${HELD}" && echo true || echo false)" \
        "holds ${SYSTEM_ASSERTION} (from -i)"
else
    bad "caffeinate never took an assertion — the argv may have been rejected"
    bad "(skipping the assertion-content checks)"
fi

# ─── 2. `-w <pid>` is the crash-safety backstop (ADR 0001) ────────────────────
# SIGKILL, not SIGTERM: this simulates NoDoze being force-quit or crashing, the
# exact case where a naive wrapper leaves an assertion held until reboot.
echo ""
echo "Crash safety: SIGKILL the watched process"
kill -9 "${WATCHED}" 2>/dev/null || true
if await_exit "${CAF}" 5; then
    ok "caffeinate exited on its own within 5s"
    sleep 0.5
    check "$([ -z "$(assertions_for "${CAF}")" ] && echo true || echo false)" \
        "no assertion is left behind — a force-quit cannot orphan one"
else
    bad "caffeinate outlived the process it was watching — assertions can be orphaned"
    bad "(skipping the leftover-assertion check)"
fi

# ─── 3. Dropping -d lets the display sleep while the system stays awake ───────
echo ""
echo "Allow-display-sleep flags '-i' only"
read -r WATCHED2 CAF2 <<<"$(spawn_pair -i -t 60)"
if await_assertions "${CAF2}"; then
    HELD2="$(assertions_for "${CAF2}")"
    check "$(grep -q "${SYSTEM_ASSERTION}" <<<"${HELD2}" && echo true || echo false)" \
        "still holds ${SYSTEM_ASSERTION}"
    check "$(grep -q "${DISPLAY_ASSERTION}" <<<"${HELD2}" && echo false || echo true)" \
        "does NOT hold ${DISPLAY_ASSERTION} — the display may sleep as promised"
else
    bad "caffeinate never took an assertion for '-i'"
    bad "(skipping the flag-content checks)"
fi
kill -9 "${WATCHED2}" 2>/dev/null || true
await_exit "${CAF2}" 5 || kill -9 "${CAF2}" 2>/dev/null || true

# ─── 4. `-t` releases on its own ──────────────────────────────────────────────
echo ""
echo "Timeout '-t 2' releases without intervention"
read -r WATCHED3 CAF3 <<<"$(spawn_pair -d -i -t 2)"
if await_assertions "${CAF3}"; then
    if await_exit "${CAF3}" 8; then
        ok "caffeinate exited when -t elapsed"
        sleep 0.5
        check "$([ -z "$(assertions_for "${CAF3}")" ] && echo true || echo false)" \
            "the assertion is released at timeout"
    else
        bad "caffeinate outlived its own -t timeout"
        bad "(skipping the released-assertion check)"
    fi
else
    bad "caffeinate never took an assertion for '-t 2'"
    bad "(skipping the timeout checks)"
fi
kill -9 "${WATCHED3}" 2>/dev/null || true

echo ""
if [ "${FAIL}" -gt 0 ]; then
    echo "❌ INTEGRATION TESTS FAILED: ${FAIL} failed, ${PASS} passed"
    exit 1
fi
echo "✅ INTEGRATION TESTS PASSED: ${PASS} checks against the real caffeinate"
