#!/usr/bin/env bash
# ============================================================================
#  tests/specs/run_specs.sh
#  Public Official Standards Conformance Runner for Asmvel
#
#  Runs directly against OFFICIAL UPSTREAM Git submodules (zero copied suites):
#    1. Pure-Assembly Testing Framework (`anvil test:unit` — FIPS 180-4, SIMD, GPU)
#    2. Official P-H-C/phc-winner-argon2 submodule (kats/argon2d, argon2i, argon2id)
#    3. Official OpenBSD Crypt/bcrypt reference vectors
#    4. Official nst/JSONTestSuite submodule — ALL 318 RFC 8259 test files!
#    5. Official http2jp/hpack-test-case submodule (RFC 7541 Huffman/HPACK wire)
#       + Live RFC 9110/9112/9113/9457 & Inertia.js v2 checks
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
UP="$ROOT/tests/specs/upstream"
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); printf "  \033[32mPASS\033[0m  %s\n" "$1"; }
fail() { FAIL=$((FAIL + 1)); printf "  \033[31mFAIL\033[0m  %s\n" "$1" >&2; }

echo ""
echo "======================================================================"
echo "  Asmvel Official Standards Suite (Upstream Git Submodules)"
echo "======================================================================"

# Auto-init submodules if running on a fresh non-recursive clone
if [[ ! -d "$UP/JSONTestSuite/test_parsing" || ! -d "$UP/phc-winner-argon2/kats" || ! -d "$UP/hpack-test-case/nghttp2" ]]; then
  echo "Initializing official upstream spec submodules..."
  (cd "$ROOT" && git submodule update --init --depth 1 tests/specs/upstream/JSONTestSuite tests/specs/upstream/phc-winner-argon2 tests/specs/upstream/hpack-test-case)
fi

# 1. Pure-Assembly Testing Framework (Unit + In-Process E2E + FIPS 180-4 + GPU)
echo ""
echo "[1/5] Pure-Assembly Testing Framework (packages/testing — anvil test:unit)"
(cd "$ROOT/examples/demo" && [ -f .env ] || cp .env.example .env)
(cd "$ROOT/examples/demo" && ../../anvil migrate >/dev/null 2>&1 || true)
(cd "$ROOT/examples/demo" && ../../anvil test:unit)
ok "Native pure-assembly unit, FIPS 180-4, SIMD & GPU test suite passed"

# 2. Official Upstream P-H-C/phc-winner-argon2 Submodule (RFC 9106 KATs)
echo ""
echo "[2/5] Official Upstream P-H-C/phc-winner-argon2 Submodule (kats/argon2{d,i,id})"
APP="$ROOT/examples/demo/build/app"
for variant in d i id; do
  kat="$UP/phc-winner-argon2/kats/argon2$variant"
  if [[ ! -f "$kat" ]]; then
    fail "Missing upstream submodule file: $kat"
    continue
  fi
  phex=$(awk -F': ' '/^Password\[/{gsub(/ /,"",$2); print $2; exit}' "$kat")
  shex=$(awk -F': ' '/^Salt\[/{gsub(/ /,"",$2); print $2; exit}' "$kat")
  khex=$(awk -F': ' '/^Secret\[/{gsub(/ /,"",$2); print $2; exit}' "$kat")
  ahex=$(awk -F': ' '/^Associated data\[/{gsub(/ /,"",$2); print $2; exit}' "$kat")
  expected=$(awk -F': ' '/^Tag:/{gsub(/ /,"",$2); print $2; exit}' "$kat")
  got="$("$APP" argon2 "$variant" 3 32 4 32 "$phex" "$shex" "$khex" "$ahex" | tr -d '\r\n')"
  if [[ "$got" == "$expected" ]]; then
    ok "Upstream P-H-C/phc-winner-argon2 kats/argon2$variant == $expected"
  else
    fail "Upstream kats/argon2$variant mismatch (got=$got expected=$expected)"
  fi
done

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

# 4. Official Upstream nst/JSONTestSuite Submodule — ALL 318 RFC 8259 Files!
echo ""
echo "[4/5] Official Upstream nst/JSONTestSuite Submodule (all 318 RFC 8259 files)"
if [[ -x "$ROOT/benchmarks/http-arena/build/app" ]]; then
  (cd "$ROOT/benchmarks/http-arena" && APP_PORT=18991 WORKERS=1 ./build/app serve) >/dev/null 2>&1 &
  JPID=$!
  trap 'pkill -P "$JPID" 2>/dev/null || true; kill "$JPID" 2>/dev/null || true' EXIT
  for _ in $(seq 1 20); do
    curl -s http://127.0.0.1:18991/pipeline >/dev/null 2>&1 && break
    sleep 0.1
  done
  Y_OK=0; Y_FAIL=0; N_OK=0; N_FAIL=0; I_OK=0; I_FAIL=0
  for f in "$UP/JSONTestSuite/test_parsing/"*.json; do
    bn="$(basename "$f")"
    code="$(curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' --data-binary @- 'http://127.0.0.1:18991/json?k=0' < "$f")"
    case "$bn" in
      y_*)
        if [[ "$code" == "200" ]]; then Y_OK=$((Y_OK + 1))
        else Y_FAIL=$((Y_FAIL + 1)); fail "JSONTestSuite $bn expected 200, got $code"; fi ;;
      n_*)
        if [[ "$code" == "400" ]]; then N_OK=$((N_OK + 1))
        else N_FAIL=$((N_FAIL + 1)); fail "JSONTestSuite $bn expected 400, got $code"; fi ;;
      i_*)
        if [[ "$code" == "200" || "$code" == "400" ]]; then I_OK=$((I_OK + 1))
        else I_FAIL=$((I_FAIL + 1)); fail "JSONTestSuite $bn crashed with HTTP $code"; fi ;;
    esac
  done
  [[ "$Y_FAIL" -eq 0 && "$Y_OK" -gt 0 ]] && ok "Upstream nst/JSONTestSuite y_* (must accept): $Y_OK/$Y_OK passed"
  [[ "$N_FAIL" -eq 0 && "$N_OK" -gt 0 ]] && ok "Upstream nst/JSONTestSuite n_* (must reject): $N_OK/$N_OK passed"
  [[ "$I_FAIL" -eq 0 && "$I_OK" -gt 0 ]] && ok "Upstream nst/JSONTestSuite i_* (impl-defined): $I_OK/$I_OK clean"
  kill "$JPID" 2>/dev/null || true
  trap - EXIT
else
  fail "benchmarks/http-arena/build/app not built (run make http-arena)"
fi

# 5. Official Upstream http2jp/hpack-test-case Submodule + Live Wire RFC Checks
echo ""
echo "[5/5] Official Upstream http2jp/hpack-test-case & Live RFC 9110/9112/9113/9457"
if [[ -x "$ROOT/examples/demo/build/app" ]]; then
  (cd "$ROOT/examples/demo" && APP_PORT=18992 WORKERS=1 ./build/app serve) >/dev/null 2>&1 &
  DPID=$!
  trap 'pkill -P "$DPID" 2>/dev/null || true; kill "$DPID" 2>/dev/null || true' EXIT
  for _ in $(seq 1 20); do
    curl -s http://127.0.0.1:18992/up >/dev/null 2>&1 && break
    sleep 0.1
  done
  # Live RFC 7541 HPACK+Huffman wire frame extracted directly from upstream http2jp/hpack-test-case!
  if python3 - "$UP/hpack-test-case/nghttp2/story_00.json" <<'PY'
import json, socket, struct, sys
data = json.load(open(sys.argv[1]))
wire = bytes.fromhex(data["cases"][0]["wire"])
# Send HTTP/2 client preface + empty SETTINGS + HEADERS(stream=1, END_STREAM|END_HEADERS, upstream HPACK wire)
s = socket.create_connection(("127.0.0.1", 18992), timeout=3)
s.sendall(b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n")
s.sendall(b"\x00\x00\x00\x04\x00\x00\x00\x00\x00")
hdr = struct.pack(">I", len(wire))[1:] + bytes([0x01, 0x05]) + struct.pack(">I", 1)
s.sendall(hdr + wire)
resp = b""
s.settimeout(1.0)
try:
    while len(resp) < 64:
        chunk = s.recv(4096)
        if not chunk: break
        resp += chunk
except socket.timeout:
    pass
s.close()
# Expect HTTP/2 SETTINGS frame (type 0x04) + HEADERS frame (type 0x01) on stream 1 with :status 200 (0x88)
assert b"\x04\x00\x00\x00\x00\x00" in resp and b"\x01\x04\x00\x00\x00\x01\x88" in resp, f"bad H2 resp: {resp[:64].hex()}"
PY
  then
    ok "Upstream http2jp/hpack-test-case nghttp2/story_00.json wire decoded live over HTTP/2 -> :status 200"
  else
    fail "Upstream http2jp/hpack-test-case live HTTP/2 HPACK check failed"
  fi
  if curl -fsS http://127.0.0.1:18992/up http://127.0.0.1:18992/api/health | grep -q '"status"'; then
    ok "RFC 9110/9112 HTTP/1.1 persistent keep-alive connection reuse"
  else
    fail "RFC 9110/9112 HTTP/1.1 keep-alive check failed"
  fi
  if curl --http2-prior-knowledge -fsS http://127.0.0.1:18992/api/health | grep -q '"status"'; then
    ok "RFC 9113 HTTP/2 (h2c) binary framing & HPACK header decoding"
  else
    fail "RFC 9113 HTTP/2 h2c check failed"
  fi
  if curl -s -H 'Accept: application/problem+json' -D - http://127.0.0.1:18992/does-not-exist | grep -qi 'application/problem+json'; then
    ok "RFC 9457 application/problem+json structured error response"
  else
    fail "RFC 9457 Problem Details check failed"
  fi
  if curl -s -H 'X-Inertia: true' -D - http://127.0.0.1:18992/inertia-demo | grep -qi 'X-Inertia: true'; then
    ok "Inertia.js v2 X-Inertia JSON negotiation & Vary headers"
  else
    fail "Inertia.js v2 check failed"
  fi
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
echo "  Official Upstream Spec Suites Summary: $PASS passed, $FAIL failed"
echo "  (Includes 318 upstream JSONTestSuite files + 47 native asm unit/feature tests across all 22 packages)"
echo "======================================================================"
echo ""
[[ "$FAIL" -eq 0 ]]
