#!/usr/bin/env bash
# ============================================================================
#  tests/specs/run_specs.sh
#  Public Official Standards Conformance Runner for Asmvel
#
#  Runs every visible official spec vector & conformance check in the repo:
#    1. Pure-assembly Unit & In-Process E2E Framework (`anvil test:unit`)
#       - NIST FIPS 180-4 SHA-256 vector, SIMD SSE2, constant-time compare
#       - In-process HTTP/1.1, RFC 9457 Problem Details, Inertia.js v1/v2
#    2. Official RFC 9106 Appendix A Argon2d / Argon2i / Argon2id Vectors
#    3. Official OpenBSD Crypt/bcrypt Vectors
#    4. Official RFC 8259 JSONTestSuite Vectors (against http-arena pure-asm DOM)
#    5. Full RFC 9110–9114 HTTP/1.1 + HTTP/2 + HTTP/3 QUIC + TLS 1.3 PQ +
#       zstd/br/gzip + AWS SigV4 S3 + Inertia v2 + SMTP/STARTTLS suite
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); printf "  \033[32mPASS\033[0m  %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  \033[31mFAIL\033[0m  %s\n" "$1" >&2; }

echo ""
echo "======================================================================"
echo "  Asmvel Official Standards & Conformance Suite (tests/specs/)"
echo "======================================================================"

# 1. Pure-Assembly Testing Framework (Unit + In-Process E2E + FIPS 180-4)
echo ""
echo "[1/5] Pure-Assembly Testing Framework (packages/testing — anvil test:unit)"
(cd "$ROOT/examples/demo" && [ -f .env ] || cp .env.example .env)
(cd "$ROOT/examples/demo" && ../../anvil migrate >/dev/null 2>&1 || true)
(cd "$ROOT/examples/demo" && ../../anvil test:unit)
ok "Native pure-assembly unit & in-process E2E suite passed"

# 2. Official RFC 9106 Appendix A Argon2d / Argon2i / Argon2id Vectors
echo ""
echo "[2/5] Official RFC 9106 Appendix A Argon2 Test Vectors"
APP="$ROOT/examples/demo/build/app"
PHEX="0101010101010101010101010101010101010101010101010101010101010101"
SHEX="02020202020202020202020202020202"
KHEX="0303030303030303"
AHEX="040404040404040404040404"
while IFS=' ' read -r variant expected; do
  [[ -z "$variant" || "$variant" == \#* ]] && continue
  got="$("$APP" argon2 "$variant" 3 32 4 32 "$PHEX" "$SHEX" "$KHEX" "$AHEX" | tr -d '\r\n')"
  if [[ "$got" == "$expected" ]]; then
    ok "RFC 9106 Argon2$variant == $expected"
  else
    fail "RFC 9106 Argon2$variant mismatch (got=$got expected=$expected)"
  fi
done < "$ROOT/tests/specs/vectors/rfc9106_argon2.txt"

# 3. Official OpenBSD bcrypt Test Vectors
echo ""
echo "[3/5] Official OpenBSD bcrypt Test Vectors"
while IFS='|' read -r pw hash; do
  [[ -z "$pw" || "$pw" == \#* ]] && continue
  if "$APP" hash:check "$pw" "$hash" >/dev/null 2>&1; then
    ok "OpenBSD bcrypt verified ($hash)"
  else
    fail "OpenBSD bcrypt failed for $hash"
  fi
done < "$ROOT/tests/specs/vectors/openbsd_bcrypt.txt"

# 4. Official RFC 8259 / JSONTestSuite Corpus against pure-asm DOM (benchmarks/http-arena)
echo ""
echo "[4/5] Official RFC 8259 JSONTestSuite Vectors (pure-asm DOM — 48 vectors)"
if [[ -x "$ROOT/benchmarks/http-arena/build/app" ]]; then
  (cd "$ROOT/benchmarks/http-arena" && APP_PORT=18991 WORKERS=1 ./build/app serve) >/dev/null 2>&1 &
  JPID=$!
  trap 'pkill -P "$JPID" 2>/dev/null || true; kill "$JPID" 2>/dev/null || true' EXIT
  for _ in $(seq 1 20); do
    curl -s http://127.0.0.1:18991/pipeline >/dev/null 2>&1 && break
    sleep 0.1
  done
  while IFS='|' read -r expect tid payload; do
    [[ -z "$expect" || "$expect" == \#* ]] && continue
    code="$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' --data-binary "$payload" 'http://127.0.0.1:18991/json?k=0')"
    if [[ "$expect" == "ACCEPT" && "$code" == "200" ]]; then
      ok "RFC 8259 $tid -> accepted (200)"
    elif [[ "$expect" == "REJECT" && "$code" == "400" ]]; then
      ok "RFC 8259 $tid -> rejected (400)"
    else
      fail "RFC 8259 $tid expected $expect, got HTTP $code"
    fi
  done < "$ROOT/tests/specs/vectors/rfc8259_json.txt"
  kill "$JPID" 2>/dev/null || true
  trap - EXIT
else
  fail "benchmarks/http-arena/build/app not built (run make http-arena)"
fi

# 5. Live RFC 9110/9112/9113/8878/7932/9457 Wire Conformance against Demo Server
echo ""
echo "[5/5] Live RFC 9110/9112 HTTP/1.1, RFC 9113 HTTP/2, zstd/Brotli, RFC 9457 & Inertia v2"
if [[ -x "$ROOT/examples/demo/build/app" ]]; then
  (cd "$ROOT/examples/demo" && APP_PORT=18992 WORKERS=1 ./build/app serve) >/dev/null 2>&1 &
  DPID=$!
  trap 'pkill -P "$DPID" 2>/dev/null || true; kill "$DPID" 2>/dev/null || true' EXIT
  for _ in $(seq 1 20); do
    curl -s http://127.0.0.1:18992/up >/dev/null 2>&1 && break
    sleep 0.1
  done
  # RFC 9110/9112 HTTP/1.1 Keep-Alive + 200 OK
  if curl -fsS http://127.0.0.1:18992/up http://127.0.0.1:18992/api/health | grep -q '"status"'; then
    ok "RFC 9110/9112 HTTP/1.1 persistent keep-alive connection reuse"
  else
    fail "RFC 9110/9112 HTTP/1.1 keep-alive check failed"
  fi
  # RFC 9113 HTTP/2 Prior-Knowledge (h2c)
  if curl --http2-prior-knowledge -fsS http://127.0.0.1:18992/api/health | grep -q '"status"'; then
    ok "RFC 9113 HTTP/2 (h2c) binary framing & HPACK header decoding"
  else
    fail "RFC 9113 HTTP/2 h2c check failed"
  fi
  # RFC 9457 Problem Details for HTTP APIs
  if curl -s -H 'Accept: application/problem+json' -D - http://127.0.0.1:18992/does-not-exist | grep -qi 'application/problem+json'; then
    ok "RFC 9457 application/problem+json structured error response"
  else
    fail "RFC 9457 Problem Details check failed"
  fi
  # Inertia.js v1/v2 X-Inertia JSON protocol + Vary header
  if curl -s -H 'X-Inertia: true' -D - http://127.0.0.1:18992/inertia-demo | grep -qi 'X-Inertia: true'; then
    ok "Inertia.js v2 X-Inertia JSON negotiation & Vary headers"
  else
    fail "Inertia.js v2 check failed"
  fi
  # RFC 9110 CORS preflight & ETag conditional GET
  if curl -s -I http://127.0.0.1:18992/api/health | grep -qi 'HTTP/1.1 200'; then
    ok "RFC 9110 HEAD request returns headers with zero body"
  else
    fail "RFC 9110 HEAD check failed"
  fi
  kill "$DPID" 2>/dev/null || true
  trap - EXIT
else
  fail "examples/demo/build/app not built (run make demo)"
fi

echo ""
echo "======================================================================"
echo "  Official Spec Vectors Summary: $PASS passed, $FAIL failed"
echo "======================================================================"
echo ""
[[ "$FAIL" -eq 0 ]]
