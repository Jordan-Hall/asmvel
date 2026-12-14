# Asmvel Official Standards Conformance Suites (`tests/specs/`)

Instead of copying and hand-maintaining test suites, Asmvel pins the **actual official upstream standards repositories** as Git submodules under `tests/specs/upstream/` and executes `make test-specs` directly against them in CI.

## Upstream Git Submodules

| Submodule Path | Upstream Repository | Standard Tested | Result |
|---|---|---|---|
| `tests/specs/upstream/JSONTestSuite` | [nst/JSONTestSuite](https://github.com/nst/JSONTestSuite) | **RFC 8259** JSON Parsing (all **318** files: 95 `y_*`, 188 `n_*`, 35 `i_*`) | **318 / 318 PASS** |
| `tests/specs/upstream/phc-winner-argon2` | [P-H-C/phc-winner-argon2](https://github.com/P-H-C/phc-winner-argon2) | **RFC 9106** Appendix A Known Answer Tests (`kats/argon2d`, `argon2i`, `argon2id`) | **3 / 3 PASS** |
| `tests/specs/upstream/hpack-test-case` | [http2jp/hpack-test-case](https://github.com/http2jp/hpack-test-case) | **RFC 7541** HTTP/2 HPACK + Huffman wire decoding (`nghttp2/story_00.json`) | **PASS** |

Additional checks run in the same `make test-specs` command:
- **NIST FIPS 180-4** SHA-256 vector, AVX2/FMA3/SSE2 SIMD, NVIDIA CUDA PTX & AMD ROCm/HIP checks via `anvil test:unit` (`packages/testing`).
- **OpenBSD bcrypt** reference vectors (`tests/specs/vectors/openbsd_bcrypt.txt`).
- **RFC 9110 / 9112 / 9113 / 9457 & Inertia.js v2** live wire conformance checks (plus the full 303-test E2E suite in `make test`).

## Running Locally

```bash
git submodule update --init --recursive
make test-specs
```

`run_specs.sh` also initializes the submodules automatically if they are not yet cloned.
