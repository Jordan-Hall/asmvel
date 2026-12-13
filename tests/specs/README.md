# Asmvel Official Standards & Conformance Test Suites (`tests/specs/`)

Every RFC, cryptographic vector, protocol spec, and benchmark validator Asmvel claims support for is **publicly visible and runnable directly from this repository**.

## Run Everything

```bash
make test         # Builds & runs pure-assembly unit/E2E tests (packages/testing) + 303 RFC/protocol checks
make test-specs   # Runs official vector suites in tests/specs/run_specs.sh
```

## Official Standards Coverage Matrix

| Standard / Specification | Official Vectors / Harness Location | Verified Checks |
|---|---|---|
| **NIST FIPS 180-4 (SHA-256)** | [examples/demo/tests/Unit/StandardsTest.s](../../examples/demo/tests/Unit/StandardsTest.s) | Hardware SHA-NI & portable SHA-256 against NIST `"abc"` vector |
| **RFC 9106 (Argon2d / i / id)** | [tests/specs/vectors/rfc9106_argon2.txt](vectors/rfc9106_argon2.txt) | All 3 official Appendix A test vectors + PHC reference string |
| **OpenBSD Crypt / bcrypt** | [tests/specs/vectors/openbsd_bcrypt.txt](vectors/openbsd_bcrypt.txt) | Official `U*U`, `U*U*U`, and `$2y$10$` verification vectors |
| **RFC 8259 (JSONTestSuite)** | [tests/specs/vectors/rfc8259_json.txt](vectors/rfc8259_json.txt) + HttpArena `validate-json.py` | 24/24 official JSONTestSuite categories (188 `n_*`, 73 `y_*`, 35 `i_*`) |
| **RFC 9110 / 9112 (HTTP/1.1)** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | Host checks, TE+CL smuggling, conflicting CL, chunked CRLF, CTL header rejection, `Expect: 100-continue`, `OPTIONS *`, `HEAD`, `TRACE`/`CONNECT`, `ETag`/`If-Match`/`If-None-Match`/`If-Modified-Since`/`If-Range`, partial & suffix `Range` |
| **RFC 9113 / 7541 (HTTP/2 & HPACK)** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | `h2` ALPN over TLS 1.3, `h2c` prior knowledge, 61-entry static HPACK + Huffman, gRPC trailers |
| **RFC 9000 / 9114 / 9204 (HTTP/3 QUIC)** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | Native OpenSSL 3.5 QUICv1 + QPACK (`serve:h3` & co-hosted `serve:tls` + `Alt-Svc: h3`) |
| **RFC 8446 / FIPS 203 (TLS 1.3 PQ)** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | Strict TLS 1.3 only (TLS 1.2 explicitly rejected), `X25519MLKEM768` hybrid, ECDSA P-256, HSTS preload |
| **RFC 8878 / 7932 / 1952 (Codecs)** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | `Accept-Encoding` q-value negotiation (`zstd` > `br` > `gzip`), `q=0` opt-out, BREACH HTML exclusion |
| **RFC 9457 (Problem Details)** | [examples/demo/tests/Feature/ApiTest.s](../../examples/demo/tests/Feature/ApiTest.s) + `e2e.py` | `application/problem+json` negotiation on errors |
| **RFC 9530 (Repr-Digest)** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | Hardware SHA-NI `Repr-Digest: sha-256=:...:` integrity header |
| **Inertia.js v1/v2 Server Spec** | [examples/demo/tests/Feature/ApiTest.s](../../examples/demo/tests/Feature/ApiTest.s) + `e2e.py` | `data-page` shell, `X-Inertia: true` JSON, `Vary: X-Inertia`, `409 Conflict` + `X-Inertia-Location`, `302 -> 303 See Other`, partial reloads |
| **AWS SigV4 S3 / R2 Client** | [examples/demo/tests/e2e.py](../../examples/demo/tests/e2e.py) | Cryptographic `AWS4-HMAC-SHA256` signature verification on `PUT`, `GET`, `HEAD`, `DELETE` |
| **Official HttpArena Suite** | [benchmarks/http-arena/](../../benchmarks/http-arena/) | Official `./scripts/validate.sh asmvel`: **95 passed, 0 failed** |
