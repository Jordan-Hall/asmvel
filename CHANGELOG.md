# Changelog

All notable changes to **Asmvel** are documented in this file using [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) and [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.0.0](https://github.com/Jordan-Hall/asmvel/compare/v0.8.0...v1.0.0) (2026-12-14)


### Features

* **http:** add zero-copy sendfile, SERVER_ENGINE=io_uring, Server-Timing and anvil build --debug ([2f28109](https://github.com/Jordan-Hall/asmvel/commit/2f281091b9c2d7036d0f3c7d851fe6189e96df55))
* **telemetry:** add Tier-1 ARM64 drain, OTLP DB/Surreal spans, Wasm HTTP playground and starters ([baef1ff](https://github.com/Jordan-Hall/asmvel/commit/baef1ffd61737a2c5bd045cf84c93734c43274cf))
* **tls:** add frozen v1.0 ABI gate, anvil check MEM007/MEM008, TLS SIGHUP reload and SNI ([696d8e3](https://github.com/Jordan-Hall/asmvel/commit/696d8e3ac3dfde86ef12df50736b1628218d1324))
* **v1:** add graceful SIGTERM drain, HTTP/JSON fuzz gate, enhanced doctor & IDE quick-fixes ([3827f19](https://github.com/Jordan-Hall/asmvel/commit/3827f190ba0057b9a11343864c049db2c19286b6))
* **v1:** finalize Asmvel v1.0.0 production release, frozen ABI and full docs ([8534fdd](https://github.com/Jordan-Hall/asmvel/commit/8534fdd597245cb2b7ea3062e5c94c9992aa0037))


### Performance Improvements

* **database:** add zero-alloc MySQL query, prepared statement caches and benchmark fixes ([8732c9c](https://github.com/Jordan-Hall/asmvel/commit/8732c9c78750036cab8b92f56526fce6e92b37ee))

## [0.8.0](https://github.com/Jordan-Hall/asmvel/compare/v0.7.0...v0.8.0) (2026-12-14)


### Features

* **benchmarks:** gate all 3 suites with host spec, good/bad verdicts & fix site.js hydration ([03996d9](https://github.com/Jordan-Hall/asmvel/commit/03996d9f40c984f05a62e2f242480930b26cc986))
* **benchmarks:** run all 8 frameworks (incl. Laravel PHP, Django & Rails) on same machine ([83e70dd](https://github.com/Jordan-Hall/asmvel/commit/83e70dd3c6be33778c79649b6b6d1012f0eb76b0))


### Bug Fixes

* **benchmarks:** build http-arena on trixie OpenSSL 3.5, 4-core MySQL & pages artifact v4 ([7095648](https://github.com/Jordan-Hall/asmvel/commit/70956482395b4d83b20fdc4e524a42892279e378))
* **benchmarks:** fix Go/Rust/Rocket DB URLs, binary copy & signed BIGINT for all 8 frameworks ([ea8add9](https://github.com/Jordan-Hall/asmvel/commit/ea8add98c362efde896f9b820d4be49d043dc037))
* **benchmarks:** strip -- [@down](https://github.com/down) section when seeding MySQL 8.4 in CI benchmarks ([2cb2d85](https://github.com/Jordan-Hall/asmvel/commit/2cb2d85ab03b67ee52ecdb85c6fb5a10716fa7fb))
* **benchmarks:** strip Accept-Encoding in nginx proxy for true edge gzip ([51816b9](https://github.com/Jordan-Hall/asmvel/commit/51816b9cec37182d06ff83ecbe6c4f97e75b4835))


### Performance Improvements

* **runtime:** add vDSO clock, libdeflate gzip, O(1) router, zero-copy MySQL & io_uring ([239eba5](https://github.com/Jordan-Hall/asmvel/commit/239eba5f170ec443f190edcb78e644d7524beaad))


### CI/CD & Benchmarks

* **benchmarks:** add pre-release perf regression gate & auto-cascade release pipeline ([4069b2b](https://github.com/Jordan-Hall/asmvel/commit/4069b2bf185a4bfd0bfb7e56fae91020707bd582))
* **benchmarks:** gate all PRs, update results only inside Release Please PR & sync VERSION ([33f9fce](https://github.com/Jordan-Hall/asmvel/commit/33f9fcedfaf24f66c77518425be4d9403c605c56))
* **benchmarks:** refresh Release Please PR comment & results on every master base update ([63bc6a4](https://github.com/Jordan-Hall/asmvel/commit/63bc6a4744ad47fdfaf0a8e7ea923201e5c1e264))

## [0.7.0](https://github.com/Jordan-Hall/asmvel/compare/v0.6.0...v0.7.0) (2026-12-14)


### Features

* **anvil:** add pure-assembly static memory, leak & ABI checker (anvil check) ([8fd1fb0](https://github.com/Jordan-Hall/asmvel/commit/8fd1fb014e58a5de242fe45b51e8d8d6a2272daa))
* **ide:** add hardware arena guards, anvil check --json/MEM006/ABI002 & LSP/IDE plugins ([f2a41bc](https://github.com/Jordan-Hall/asmvel/commit/f2a41bc5db99b0b123f8452be8b8d53483e8d493))
* **surreal:** full SurrealDB v3/v4 CBOR v2 & live CI benchmark stats on all pages ([03b2643](https://github.com/Jordan-Hall/asmvel/commit/03b2643a24bc22ae34749743c4f9a4b84d411211))
* **telemetry:** add OpenTelemetry OTLP/W3C/Prometheus & auto CPU/GPU scaling ([991e0b3](https://github.com/Jordan-Hall/asmvel/commit/991e0b37fa90dbbaf44af38a69aaf701c6fd17eb))


### Bug Fixes

* **benchmarks:** seed exact chirper migrations, chmod k6 out dir & rebase before push ([fcf8dc4](https://github.com/Jordan-Hall/asmvel/commit/fcf8dc4c4af170ccb84992a90d86cb84482dfdc1))
* **safety:** harden 40 strcpy calls, http3 FD close, http-arena pool & strict CI audit ([fed0517](https://github.com/Jordan-Hall/asmvel/commit/fed0517ee0f77306b57cfb52152a66ecaf5dda67))


### CI/CD & Benchmarks

* **ide:** package downloadable VS Code VSIX, Neovim & Zed IDE plugins in CI & releases ([b2ca48b](https://github.com/Jordan-Hall/asmvel/commit/b2ca48b8792a11bedd70a7682806dbaf8e5efd38))
* **release:** add release-please, multi-framework release benchmarks & overhaul README ([760377d](https://github.com/Jordan-Hall/asmvel/commit/760377dc3aee8af43dc2fb2c152d53a226cebcb0))

## [0.6.0] - 2026-12-14

### Added
- **Multi-Architecture Production HTTP/1.1 Servers (`pal-linux-aarch64`, `pal-macos-arm64`, `pal-windows-x86_64`):**
  - Upgraded ARM64 Linux, Apple Silicon macOS, and Windows x64 into multi-route production servers featuring `SO_REUSEPORT`, prefork `APP_WORKERS` worker pools, security headers, full JSON CRUD (`/api/items` `GET`/`POST 201`/`PUT`/`DELETE`), Bearer Auth guard (`/api/secure` `401`/`200`), CORS preflight, RFC 9457 `404`, `/up`, and `/metrics` — all live-tested in GitHub Actions CI.
- **Dynamic Multi-Tenant / Multi-Connection Database, SurrealDB & Storage Registries + Multi-File Uploads (Zero `.env` Lock-In):**
  - Added `av_db_register`, `av_db_use`, `av_db_use_dsn`, `av_db_current` (`db_register`, `db_use`, `db_use_dynamic` macros) supporting up to 32 simultaneous named SQLite/MySQL 8.4/PostgreSQL connections with O(1) cached SQLite handles for multi-tenant SaaS.
  - Added `av_surreal_register` & `av_surreal_use_conn` (`surreal_register`, `surreal_use_conn` macros) for dynamic multi-cluster / multi-namespace SurrealDB v2 routing.
  - Added `av_storage_register_disk`, `av_storage_disk_s3_config`, `av_storage_use_disk` (`storage_register_disk`, `storage_use_disk` macros) supporting multiple isolated local, memory, AWS S3, and Cloudflare R2 buckets at runtime without `.env`.
  - Added `av_file_count` & `av_file_at` (`file_count`, `file_at` macros) for multi-file multipart uploads in a single request.
- **Standalone x86-64 Assembly → WebAssembly 1.0 Compiler & Browser Sandbox (`docs/playground/`):**
  - Built zero-dependency `asm2wasm.js` + standalone `/playground/` IDE compiling arbitrary Intel-syntax x86-64 Linux assembly (`.text`/`.rodata`/`.data`/`.bss`, 16 GPRs + sub-registers, memory addressing, loops, `call`/`ret`, stack, and real Linux syscalls `SYS_read`/`write`/`open`/`brk`/`getpid`/`uname`/`clock_gettime`/`getrandom`/`exit`) directly into verified `.wasm` 1.0 binaries with one-click `.wasm` download, offline single-file `.html` export, and shareable URLs.
- **Developer Experience CLI Commands (`tools/anvil/scaffold.s`):**
  - Added `anvil new <name>` (full project scaffolder with working routes, controller, and passing unit tests), `anvil dev` (live hot-reload watch server), and `anvil doctor` (toolchain & cross-assembler diagnostics).
- **100% Honest Synced Benchmarks & Updated 4-Database Docs (`docs/`):**
  - Synced `docs/index.html` benchmark charts 1:1 with exact measured `k6` & `ls -lh` data (`8,328.8` / `5,016.6` / `3,706.2` / `2,040.2` RPS; `109 KiB` Chirper, `126 KiB` HttpArena, `150 KiB` Realistic, `244 KiB` 23-pkg Demo).
  - Updated docs chapters & package guides for all 4 databases (SQLite, MySQL 8.4, PostgreSQL, SurrealDB v2), multi-tenant DB/Storage/Surreal, multi-file uploads, `anvil new`/`dev`/`doctor`, and all 14 `pal-<target>` packages.

## [0.5.0] - 2026-12-14

### Added
- **Real x86-64 Assembly → WebAssembly 1.0 Binary Compiler & Browser Studio (`docs/learn/x86-engine.js`, `docs/learn/index.html`):**
  - Compiles live-edited Intel-syntax x86-64 assembly (`mov`, `add`, `sub`, `imul`, `xor`, `cmp`, `jmp`/`jcc`, `push`/`pop`, `call`/`ret`, `.rodata`/`.bss`, Linux `SYS_write`/`SYS_exit` syscalls) directly into spec-compliant standalone `.wasm` 1.0 binaries verified by `WebAssembly.validate()` and executed natively via `WebAssembly.instantiate()`.
  - Added downloadable `.wasm` export, live WAT disassembly preview, Unkernel-inspired `asmvel-vm` virtual Linux shell, 64 KiB linear RAM hex inspector, real `objdump -d`, live Asmvel HTTP route tester, and 6 auto-graded browser challenges.
- **14 Pure-Assembly Targets — From 8-Bit Arduino Uno to IBM Mainframes & WebAssembly (`packages/pal/targets/`):**
  - Added **8-bit AVR (`avr`)** for Arduino Uno / ATmega328P (direct UART0 + Flash PROGMEM `LPM` HTTP responder in `< 600 B` Flash and `32 B` SRAM!), **32-bit ARM Cortex-M0+ Thumb-2 (`cortex-m`)** for Raspberry Pi Pico / STM32 (`64 B` SRAM), **32-bit RISC-V RV32IMAC (`riscv32`)** for ESP32-C3 / CH32V003 (`64 B` SRAM), and **Pure WebAssembly (`wasm32`)** (`pal.wat` + `runtime.wat` live-tested in CI).
  - Added `--defsym AV_TINY=1` ultra-small static SRAM profile shrinking full core + HTTP + router down to **7,808 bytes (7.6 KiB)** static SRAM!
- **Complete 22/22 Package Pure-Assembly Unit Tests (`47 passed, 0 failed`):**
  - Added self-contained pure-assembly unit tests across every single framework package (`packages/*/tests/*Test.s`).
  - Fixed `anvil test:unit` to work cleanly from any directory (`def_pkgs` + automatic `testing` package resolution + automatic SQLite parent directory creation in `av_db`).
- **Studio Visual Trilogy & 60fps Animations (`docs/`):**
  - Unified obsidian + anodized-titanium brand identity across all 6 pages with matching studio renders (`hero-silicon.jpg`, `gpu-compute.jpg`, `cpu-learn.jpg`, `og-card.png`), scroll-triggered reveals, live streaming terminal playback, and mobile-first responsive layouts.

## [0.4.0] - 2026-12-14

### Added
- **Full AMD ROCm/HIP, Intel Level Zero & AMD/Intel FMA3/AVX-512 Support (`packages/gpu`):**
  - Expanded AMD ROCm/HIP runtime (`libamdhip64.so` / `.so.6` / `.so.5` & Windows `amdhip64.dll`) with full dynamic resolution of `hipDeviceGetName`, `hipSetDevice`, `hipMalloc`, `hipMemcpy`, `hipFree`, `hipModuleLoadData`, `hipModuleGetFunction`, `hipModuleLaunchKernel`, `hipModuleUnload`, and `hipDeviceSynchronize`.
  - Exported `av_gpu_rocm_launch_hsaco` (native AMD GCN/RDNA/CDNA compute kernel launch) and `av_gpu_rocm_memcpy_roundtrip` (live AMD VRAM HtoD/DtoH self-test in `anvil gpu:info`).
  - Added Intel oneAPI Level Zero (`libze_loader.so.1`) backend probe for Intel Arc & Xe GPUs.
  - Added exact AMD/Intel CPU model brand detection (`av_cpu_brand_string` via CPUID `0x80000002..0x80000004`), **FMA3 (`vfmadd231ps`)** 8-wide fused multiply-add dot-product fast path, and OS-verified **AVX-512F** capability detection.
- **Complete Website & Design System Redesign (`docs/`):**
  - Crafted a forged-metal editorial design system in `docs/assets/site.css` with crisp light & obsidian dark themes, 1px specular rims, frosted-glass navigation, and machined code bezels.
  - Rebuilt the marketing landing page (`docs/index.html`) with an interactive 4-tab live code workbench & telemetry strip, interactive benchmark switcher, live 10-CPU / 7-GPU hardware matrix, and interactive Assembly course spotlight.

## [0.3.0] - 2026-12-14

### Added
- **Live NVIDIA CUDA PTX 6.5 GPU Execution & 256-Bit AVX2 SIMD (`packages/gpu`):**
  - Embedded PTX 6.5 kernel `av_vec_add_f32` (`av_gpu_cuda_vec_add_f32`) allocating VRAM via `cuMemAlloc_v2`, copying HtoD/DtoH, executing on physical NVIDIA GPUs (verified live on NVIDIA RTX 2000 Ada), and cleanly freeing VRAM.
  - Added 256-bit **AVX2** (`vmovups`/`vaddps`/`vmulps`/`vzeroupper`) auto-dispatch guarded by CPUID + OSXSAVE + `xgetbv` in `av_gpu_vec_add_f32` and `av_gpu_dot_f32`, plus live `CUDA PTX Test: PASS` in `anvil gpu:info`.
  - Added Apple Metal GPU probe (`_av_pal_gpu_probe`) on `macos-arm64` and NVIDIA CUDA / DirectX 12 probe (`av_pal_gpu_probe`) on `windows-x86_64`.
- **All-CPU Pure-Assembly PAL & HTTP/1.1 Keep-Alive Runtimes (10 CPU/OS Targets):**
  - Added pure-assembly PALs and HTTP/1.1 Keep-Alive runtimes for **ARMv7 32-bit (`linux-armhf`)**, **IBM POWER (`linux-ppc64le`)**, and **IBM zSystems mainframe (`linux-s390x`)**, all compiled and live-tested under QEMU in CI.
  - Upgraded `linux-aarch64`, `linux-riscv64`, `macos-arm64`, `macos-x86_64`, and `windows-x86_64` runtimes with HTTP/1.1 persistent Keep-Alive loops, `GET /metrics`, `POST /api/echo`, and `OPTIONS` CORS preflight.
- **Cargo-Style Lockfile (`anvil.lock`) & Testing Ergonomics (`packages/testing`):**
  - Added `anvil package:lock` generating deterministic `anvil.lock` pinning git HEAD commit SHA and resolved package sources.
  - Added `anvil make:test <Name>` scaffold generator and `test_put_json`, `test_patch_json`, `test_delete_json`, `assert_json_has` macros.
- **Expanded Official Standards Conformance Suite (`tests/specs/`, 60/60 passing):**
  - Expanded `tests/specs/vectors/rfc8259_json.txt` to 48 official NST JSONTestSuite accept/reject vectors plus live RFC 9110/9112 Keep-Alive & HEAD, RFC 9113 HTTP/2 `h2c` + HPACK, RFC 9457 Problem Details, and Inertia.js v2 wire checks.
- **Developer-Friendly Docs & Hosted Package Registry:**
  - Rewrote all 22 `packages/*/README.md` files and all 22 dedicated package guides in `docs/docs/pkg-guides.js` around plain-English explanations and real, copy-pasteable DSL examples.
  - Upgraded `/packages/` Markdown renderer with GFM tables, syntax-highlighted code blocks, Copy buttons, and direct links to full package guides.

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
