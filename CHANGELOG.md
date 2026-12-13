# Changelog

All notable changes to **Asmvel** are documented in this file using [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) and [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.2.0] - 2026-12-13

### Added
- **100% Pure Assembly Toolchain & Multi-Platform CLIs (Zero C, Zero Python):**
  - Replaced `tools/anvil/anvil_portable.c` with native pure-assembly `anvil` CLIs for all 6 OS/ISA targets (`linux-x86_64`, `linux-aarch64`, `linux-riscv64`, `macos-arm64`, `macos-x86_64`, `windows-x86_64`).
  - Rewrote AOT template compiler in pure x86-64 assembly (`tools/anvil/viewc.s`), deleting `tools/blade_compiler.py`.
  - Built native x86-64 self-documentation & registry generator (`tools/anvil/registry.s`, `anvil doc` / `anvil registry:build`).
  - Rewrote `anvil ai:diagnose --send` in pure x86-64 assembly over native TCP + OpenSSL 3.5 TLS 1.3.
- **Live Pure-Assembly HTTP/1.1 Runtimes Across All 7 Platforms:**
  - Added `packages/pal/targets/{linux-aarch64,linux-riscv64,macos-arm64,macos-x86_64,windows-x86_64,embedded}/runtime.s` with OS-level `TCP_NODELAY` & Darwin `SO_NOSIGPIPE` optimizations, all verified live in GitHub Actions CI.
  - Added multi-platform `Dockerfile` so macOS, Windows, and ARM64 hosts can also run the full 22-package stack + 303 tests identically.
- **Pure-Assembly GPU & Hardware Acceleration (`packages/gpu`):**
  - Dynamic multi-vendor GPU backend probing **NVIDIA CUDA Driver API** (with direct PTX kernel launch `av_gpu_cuda_launch_ptx`), **AMD ROCm/HIP**, **Vulkan Compute**, and **OpenCL**, plus built-in **SSE2/AVX2 SIMD** fallback and `anvil gpu:info`.
- **Pure-Assembly Testing Framework (`packages/testing`) & Public Official Standards Suites (`tests/specs/`):**
  - Added `test_case`, `test_fn`, assertions, and microsecond in-process E2E HTTP testing (`anvil test:unit` / `anvil test`).
  - Added visible official vector suites in `tests/specs/` (NIST FIPS 180-4 SHA-256, RFC 9106 Argon2d/i/id, OpenBSD bcrypt, RFC 8259 JSONTestSuite) wired into `make test-specs` and CI.
- **Cargo + `docs.rs` Package System & 22 Package READMEs:**
  - Direct GitHub imports (`anvil package:install github.com/owner/repo@v0.2.0`), `anvil package:search`, `anvil package:publish`, `anvil doc [pkg]`, and standalone `README.md` for all 22 packages.
- **Marketing Website, 15-Chapter Gold-Standard Docs & 10-Lesson Interactive Course:**
  - Redesigned marketing landing page (`docs/index.html`), 3-column 15-chapter docs with syntax highlighting & `⌘K` universal search (`docs/docs/`), 10-lesson interactive x86-64 Assembly & Asmvel course with live CPU Register Simulator & quizzes (`docs/learn/`), Cloudflare Pages config (`wrangler.toml`, `docs/_headers`), and responsive mobile nav.
- **Conventional Commits v1.0.0 Enforcement:**
  - Added zero-dependency `tools/hooks/commit-msg`, `.github/workflows/commitlint.yml`, `CONTRIBUTING.md`, and `CHANGELOG.md`.

### Changed
- Removed Laravel/Go brand framing across Asmvel's own docs, CLI, and package descriptions while preserving factual external benchmark comparisons.
- Expanded all 7 PAL backends with unified filesystem (`open`, `rename`, `sendfile`) and nanosecond monotonic clock primitives.

## [0.1.0] - 2026-12-13

### Added
- Initial public release: 20 modular pure x86-64 assembly packages, `anvil` CLI, HTTP/1.1 + HTTP/2 (`h2`/`h2c`) + HTTP/3 over OpenSSL 3.5 QUICv1 + QPACK, TLS 1.3-only Post-Quantum Hybrid (`X25519MLKEM768`), `zstd`/`br`/`gzip`, RFC 9457, RFC 9530, multi-database drivers (SQLite, MySQL 8.4, PostgreSQL, Redis), AWS SigV4 S3/R2 storage, Inertia.js v1/v2, AI diagnostics, 4 Agent Skills, 303 E2E tests, Official HttpArena 95/95, and 8-framework Chirper benchmark suite.
