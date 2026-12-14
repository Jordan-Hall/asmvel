<div align="center">

# Asmvel

**Build at bare metal. Ship like a framework.**

A full-stack web framework written in **100% pure assembly** — **zero C, zero Python** across the runtime and CLI toolchain.  
Expressive DSL macros, **4 databases (SQLite, MySQL 8.4, PostgreSQL, SurrealDB v2/v3/v4)** with zero `.env` lock-in, **HTTP/1.1 + HTTP/2 + HTTP/3 QUIC**, **NVIDIA CUDA & AMD ROCm**, **14 installable CPU/MCU/Wasm target packages**, and a **109 KiB** dead-stripped native binary.

[![Cross-Platform CI](https://github.com/Jordan-Hall/asmvel/actions/workflows/ci.yml/badge.svg)](https://github.com/Jordan-Hall/asmvel/actions/workflows/ci.yml)
[![Release Please](https://github.com/Jordan-Hall/asmvel/actions/workflows/release-please.yml/badge.svg)](https://github.com/Jordan-Hall/asmvel/actions/workflows/release-please.yml)
[![Release Benchmarks](https://github.com/Jordan-Hall/asmvel/actions/workflows/benchmarks.yml/badge.svg)](https://github.com/Jordan-Hall/asmvel/actions/workflows/benchmarks.yml)
[![Conventional Commits](https://github.com/Jordan-Hall/asmvel/actions/workflows/commitlint.yml/badge.svg)](https://www.conventionalcommits.org/en/v1.0.0/)
[![GitHub Pages](https://github.com/Jordan-Hall/asmvel/actions/workflows/pages.yml/badge.svg)](https://jordan-hall.github.io/asmvel/)
[![Release](https://img.shields.io/github/v/release/Jordan-Hall/asmvel?color=ff3b2f)](https://github.com/Jordan-Hall/asmvel/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

[Website](https://jordan-hall.github.io/asmvel/) &middot;
[Documentation](https://jordan-hall.github.io/asmvel/docs/) &middot;
[Wasm Playground](https://jordan-hall.github.io/asmvel/playground/) &middot;
[10-Lesson Course](https://jordan-hall.github.io/asmvel/learn/) &middot;
[Benchmarks](https://jordan-hall.github.io/asmvel/benchmarks/) &middot;
[Package Registry](https://jordan-hall.github.io/asmvel/packages/) &middot;
[AI &amp; Skills](https://jordan-hall.github.io/asmvel/skills/)

</div>

---

## Why Asmvel?

| Metric | Asmvel (`v1.0.0`) | What It Means |
| :--- | :--- | :--- |
| **Zero-Fail MySQL 8.4 API** | **CI-Automated on Every Release** | Head-to-head Docker + MySQL 8.4 + `k6` vs Rust, Go, PHP, Ruby &amp; Python |
| **Official HttpArena** | **95 / 95** `validate.sh` &amp; **24 / 24** `validate-json.py` | Zero-copy `SYS_sendfile`, `libdeflate`, O(1) FNV-1a router, SSE2 HTTP parser |
| **Stripped Native Binary** | **~112 KiB** Chirper / **~250 KiB** Full 24-Pkg Demo | **290×** smaller than Rust release builds; **~0.10 s** clean build |
| **Peak Resident Memory** | **~5–10 MiB** under peak load | Per-request bump arena with `PROT_NONE` guard page — zero GC pauses |
| **Hardware Targets** | **14 `pal-<target>` packages (Tier 1/2/3)** + **7 GPU/SIMD backends** | Linux x86-64/ARM64/RISC-V/Power/s390x, macOS, Windows, Wasm32 &amp; 8-bit Arduino |
| **Standards &amp; Security Gates** | **60 / 60 native asm tests** · **303 / 303 E2E** · **318 / 318 RFC 8259** | Frozen v1.0 ABI (174 macros, 557 `av_*` symbols) + 5-wave HTTP/JSON fuzz gate |

---

## Install &amp; 30-Second Quick Start

Install the standalone pure-assembly `anvil` CLI — no Git clone required:

```sh
# Linux (x86-64, ARM64, RISC-V 64) & macOS (Apple Silicon, Intel)
curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh

# Windows (PowerShell)
irm https://jordan-hall.github.io/asmvel/install.ps1 | iex

# Embedded (<64 KiB static SRAM)
curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh -s -- --target=embedded
```

Scaffold a full project with routes, a controller, and passing pure-assembly unit tests, then start the live hot-reload server:

```sh
anvil doctor                     # verify as, ld, SQLite, OpenSSL, codecs & lockfile
anvil new my-saas --starter=api  # starters: api, fullstack, inertia, grpc, surreal
cd my-saas
anvil check --strict             # static stack, leak, SQLi & ABI checker (MEM001-MEM008)
anvil build --debug              # DWARF debug info (-g) + symbols for gdb/lldb
anvil test:unit                  # 60 passed, 0 failed in <250 ms
anvil dev                        # watches .s & .av.html files and hot-reloads on :8000
```

Or build from source and run the full 23-package demo app:

```sh
git clone --recurse-submodules https://github.com/Jordan-Hall/asmvel.git
cd asmvel && make
cd examples/demo && cp .env.example .env
../../anvil key:generate && ../../anvil migrate --seed && ../../anvil serve
```

---

## Expressive Assembly DSL

You never call `malloc`/`free` in controllers — every request runs in a fast bump arena that resets in one instruction when the response finishes.

### 1. JSON API + Declarative Validation

```asm
.include "asmvel.inc"

route "POST", "/api/users", UserController_store, "users.store"

controller_fn UserController_store
    validate "name:required|string|max:100;email:required|email"
    test eax, eax
    jz .Ldone

    json_input "name"                    # reads JSON, form-urlencoded, multipart, or query
    mov r12, rax
    mov r13, rdx

    respond_status 201
    respond_json
    json_obj
        json_field_str "created", r12, r13
        json_field_lit "runtime", "Asmvel"
    json_end
.Ldone:
end_fn
```

### 2. All 4 Databases + Multi-Tenant SaaS (Zero `.env` Lock-In)

Switch between **SQLite** (WAL, nested savepoints, CTEs, JSON1, FTS5), **MySQL 8.4** (pure-asm wire v10, FULLTEXT), **PostgreSQL** (SCRAM-SHA-256, JSONB, `pgvector`), and **SurrealDB v2 / v3 / v4** (CBOR v2 strict Tags 8/12/14, GraphQL, `DEFINE API`, Client Transactions, Graph `RELATE`, HNSW Vector KNN, BM25 FTS, Live Queries, and v4 native Postgres/MySQL wire) dynamically at runtime — no single `.env` limitation:

```asm
# Register up to 32 simultaneous SQL databases at runtime (no .env required!)
db_register "primary",   "pgsql",  "postgres://app:secret@pg-primary:5432/saas"
db_register "replica",   "mysql",  "mysql://reader:secret@my-read1:3306/analytics"
db_register "tenant_42", "sqlite", "storage/tenants/42.sqlite"

controller_fn TenantAnalytics_show
    db_use "tenant_42"                   # O(1) cached sqlite3* handle swap
    respond_json
    db_raw_json "WITH s AS (SELECT id, json_extract(meta,'$.plan') AS plan FROM orgs) SELECT * FROM s"
end_fn

# Native SurrealDB v2 multi-cluster SDK (Document, Graph, Vector HNSW, BM25, Live)
surreal_register "eu_graph", "https://eu.surreal.cloud:443", "acme_eu", "prod", "eyJ..."
surreal_use_conn "eu_graph"
surreal_relate        "person:alice", "follows", "person:bob", "{\"since\":2026}"
surreal_vector_search "docs", "embedding", "[0.1,0.9,0.2]", 5, "cosine"
surreal_fts           "articles", "body", "assembly"
```

### 3. Multi-File Uploads &amp; Dynamic Multi-Disk S3 / Cloudflare R2

```asm
# Register isolated local, memory, AWS S3 & Cloudflare R2 disks per tenant (no .env!)
storage_register_disk "invoices",  "local", "storage/tenants/acme/invoices"
storage_register_disk "tenant_r2", "s3",    "acme-media-bucket"

controller_fn UploadController_store
    file_count "attachments"             # loop over multiple files in one multipart request
    mov r12, rax
    xor r13d, r13d
.Lnext:
    cmp r13, r12
    jae .Ldone
    file_at "attachments", r13           # rax = PART_* (PART_DATA, PART_FILENAME, PART_CTYPE)
    inc r13
    jmp .Lnext
.Ldone:
    respond_status 201
end_fn
```

### 4. Auto CPU &amp; GPU Scaling + OpenTelemetry (OTel v1.3)

`SERVER_WORKERS=auto` / `APP_WORKERS=auto` automatically scales worker pools to 100% of available server CPU cores (Linux x86-64/ARM64, macOS Apple Silicon), `GPU_BACKEND=auto` picks the fastest GPU/SIMD compute backend, and `asmvel/telemetry` adds **W3C Trace Context (`traceparent`)**, **OTLP/HTTP JSON (`/v1/traces`, `/v1/metrics`, `/v1/logs`)**, and **Prometheus `/metrics`**:

```asm
action_fn compute_embeddings
    gpu_auto_vec_add r12, r13, r14, 4096 # auto GPU VRAM (CUDA/ROCm) or AVX-512/FMA3/AVX2/SSE2
    otel_span_begin "embeddings.batch"
    otel_counter_inc
    otel_log "INFO", "Batch complete"
    otel_span_end
end_fn
```

### 5. Native Pure-Assembly Unit &amp; In-Process HTTP Tests

```asm
test_case "Feature/Users", "POST /api/users creates record", test_store
test_fn test_store
    test_header "Authorization", "Bearer demo-token"
    test_post_json "/api/users", "{\"name\":\"Alice\"}"
    assert_status 201
    assert_ctype "application/json"
    assert_json_has "created"
    assert_body_contains "Alice"
end_fn
```

---

## Public Multi-Framework Benchmarks (CI-Automated on Every Release)

Every release automatically triggers [`.github/workflows/benchmarks.yml`](.github/workflows/benchmarks.yml) (`benchmarks/scripts/run_ci_benchmarks.sh`) to run **Asmvel** head-to-head against the reference Chirper implementations in [`benchmarks/chirper/implementations/`](benchmarks/chirper/implementations/) (`laravel-rust`, `laravel-go`, `rocket`, `beego-go`, `laravel-php`, `rails`, `django-drf`) on identical `--cpus=1 --memory=4g` Docker containers with `mysql:8.4` and `grafana/k6`, publishing fresh machine-readable results to [`docs/benchmarks/results.json`](docs/benchmarks/results.json) (consumed live by the website).

See [benchmarks/README.md](benchmarks/README.md) and **https://jordan-hall.github.io/asmvel/benchmarks/** for full tables, methodology, and side-by-side source code for all 8 frameworks.

### 1. Chirper MySQL 8.4 Ramp (`1 vCPU / 4 GiB`, Same-Host Docker, 0 HTTP Failures)

<!-- BENCH_CHIRPER_START -->
| Framework | Peak Zero-Fail RPS | vs Go | p50 | p95 | Peak RAM | Clean Build | Stripped Binary |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Asmvel v1.0.0 (native gzip)** | **3,069.3 RPS** | **14.73×** | **90.35 ms** | **211.76 ms** | **12.2 MiB** | **11.53 s** | **116 KiB** |
| **Asmvel v1.0.0 (edge gzip)** | **2,631.3 RPS** | **12.63×** | **156.41 ms** | **365.15 ms** | **8.7 MiB** | **11.53 s** | **116 KiB** |
| Rails 8.1 (Ruby) | 208.4 RPS | 1.00× | 2135.73 ms | 4,345.78 ms | 252.4 MiB | 0.0 s | — |
<!-- BENCH_CHIRPER_END -->

### 2. Realistic Full-Stack &amp; Official HttpArena (`1 vCPU / 4 GiB`, 100% Checks Passed)

| Suite | Workload | Throughput | p50 / p95 | Peak RAM | Binary |
| :--- | :--- | ---: | ---: | ---: | ---: |
| **Realistic Full-Stack** | REST CRUD (`GET/POST/PUT/DELETE`) + 4 KiB Uploads + JSON-RPC 2.0 | **5,887.5 RPS** | 0.94 / 3.50 ms | **11.6 MiB** | **150 KiB** |
| **Realistic HTTP/2 gRPC** | Native `h2c` + HPACK + Protobuf v3 (`MySQL JOIN`) | **7,823.8 RPS** | 0.23 / 0.51 ms | **35.3 MiB** | **150 KiB** |
| **Official HttpArena** | `baseline11` (**95/95** `./scripts/validate.sh`) | **78,415 RPS** | 0.30 / 1.35 ms | **4.86 MiB** | **126 KiB** |
| **Official HttpArena** | `json` (RFC 8259 DOM + `k` reorder, **24/24** `validate-json.py`) | **57,502 RPS** | 0.38 / 1.98 ms | **4.86 MiB** | **126 KiB** |

---

## 14 Installable Target Packages (`pal-<target>`) &amp; Small Profiles

Every build links **only** its active target package via `anvil build --target=<t> [--profile=tiny|embedded]` so binaries stay tiny across servers, desktops, browsers, and 8-bit microcontrollers:

| Capability Tier | Target Packages | What Ships &amp; CI Verification |
| :--- | :--- | :--- |
| **Tier 1 — Production Linux Servers** | `pal-linux-x86_64`, `pal-linux-aarch64` | Full 24-pkg runtime: HTTP/1.1–3 QUIC, PQ TLS 1.3 (SIGHUP reload + SNI), zero-copy `sendfile`, optional `io_uring`, MySQL/PgSQL prepared caches, 4 DBs, OTLP DB spans, CUDA/ROCm, graceful `SIGTERM` drain |
| **Tier 2 — Desktop, Edge &amp; RISC-V** | `pal-macos-arm64`, `pal-macos-x86_64`, `pal-windows-x86_64`, `pal-linux-riscv64`, `pal-wasm32` | Production multi-route HTTP/1.1 keep-alive servers (`SO_REUSEPORT`, CRUD, Bearer Auth, CORS, `/metrics`) &amp; 853 B pure `.wat` Wasm32 — **live-tested every CI push** |
| **Tier 3 — Mainframes, 32-Bit &amp; MCUs** | `pal-linux-armhf`, `pal-linux-ppc64le`, `pal-linux-s390x`, `pal-embedded`, `pal-cortex-m`, `pal-riscv32`, `pal-avr` | Live QEMU Linux targets + **7.6 KiB** `AV_TINY=1` / **59.8 KiB** `AV_EMBEDDED=1` static SRAM, **442 B** Cortex-M0+, **437 B** RV32IMAC, **428 B** Arduino Uno Flash (**32 B** SRAM!) |

---

## Standalone x86-64 → WebAssembly Playground &amp; 10-Lesson Course

- **Standalone x86-64 → WebAssembly 1.0 Sandbox** ([`docs/playground/`](docs/playground/) · **https://jordan-hall.github.io/asmvel/playground/**): Write arbitrary Intel-syntax x86-64 Linux assembly with real Linux syscalls (`SYS_read`, `SYS_write`, `SYS_open`, `SYS_brk`, `SYS_getpid`, `SYS_uname`, `SYS_clock_gettime`, `SYS_getrandom`, `SYS_exit`) and compile it directly into a verified `.wasm` 1.0 binary in your browser. Includes zero-dependency [`asm2wasm.js`](docs/playground/asm2wasm.js), `.wasm` download, single-file offline `.html` export, and shareable URLs.
- **Interactive 10-Lesson Assembly Course** ([`docs/learn/`](docs/learn/) · **https://jordan-hall.github.io/asmvel/learn/**): Visual 64-bit register inspector, sub-register bit slices, virtual Linux kernel shell, 64 KiB RAM hex dump, live HTTP route tester, and 6 auto-graded challenges.

---

## Modular Packages (37 Official + Community PR Registry)

Declare only the packages your app needs in `asmvel.packages`, or install directly from GitHub:

```sh
anvil package:add surreal
anvil package:install github.com/owner/repo@v1.0.0
anvil package:lock               # deterministic anvil.lock pinned to commit SHA
anvil doc surreal                # view self-generated docs.rs API docs in terminal
```

- **24 Core Framework Packages:** `pal`, `core`, `crypto`, `tls`, `http`, `database`, `surreal`, `redis`, `view`, `auth`, `validation`, `cache`, `queue`, `events`, `mail`, `lang`, `rpc`, `storage`, `inertia`, `telemetry`, `gpu`, `ai`, `testing`, `console`.
- **14 Target PAL Packages:** `pal-linux-x86_64`, `pal-linux-aarch64`, `pal-linux-riscv64`, `pal-linux-armhf`, `pal-linux-ppc64le`, `pal-linux-s390x`, `pal-macos-arm64`, `pal-macos-x86_64`, `pal-windows-x86_64`, `pal-wasm32`, `pal-embedded`, `pal-cortex-m`, `pal-riscv32`, `pal-avr`.
- **Submit Your Own Package:** Add an entry to [`docs/registry/community.json`](docs/registry/community.json) and open a PR using the [Package Submission PR Template](.github/PULL_REQUEST_TEMPLATE/submit_package.md) — CI validates the schema automatically and publishes your package on **https://jordan-hall.github.io/asmvel/packages/**.

---

## IDE Plugins, Language Server &amp; Memory Safety Tooling (`ide/`, `anvil check`)

Asmvel provides **zero-new-syntax** static + runtime memory &amp; ABI defense (honestly framed: raw assembly cannot have a universal formal borrow-checker proof like Rust, so Asmvel combines a strict static verifier with hardware runtime guards to catch real crashes &amp; leaks early):

- **Static Verifier (`anvil check [--strict] [--json]`):** Catches unbalanced stack frames (`MEM001`), raw `malloc` leaks (`MEM002`), unclosed FDs/sockets (`MEM003`), unsafe C copies (`MEM004`), unchecked nullable `[rax]` dereferences (`MEM005`), stack-pointer escapes / use-after-return (`MEM006`), missing `pop` before `ret` in raw functions (`MEM007`), SQL `%s` injection patterns (`MEM008`), callee-saved register clobbers (`ABI001`), 16-byte stack misalignment before `call` (`ABI002`), and unclosed DSL blocks (`DSL001`).
- **Hardware Runtime Arena Hardening (`packages/core`):** 4 KiB `mprotect(PROT_NONE)` trailing guard page (`av_mem_harden_init`), overflow-proof `av_alloc`, 64-bit tail canary checked on every reset (`av_arena_verify`), and bounds-checked `av_slice_copy_safe`.
- **IDE Plugins &amp; Universal LSP ([`ide/`](ide/)):** Download ready-to-install **`asmvel-vscode-<ver>.vsix`** (VS Code / Cursor / Windsurf / VSCodium: `code --install-extension asmvel-vscode-*.vsix`), **`asmvel-neovim-lsp-<ver>.tar.gz`**, and **`asmvel-zed-<ver>.tar.gz`** directly from [GitHub Releases](https://github.com/Jordan-Hall/asmvel/releases/latest) or the CI `ide-plugins` artifact. All plugins bundle offline hover docs + autocomplete for 851+ symbols, live inline `anvil check --json` squiggles, and 1-click Quick-Fix Code Actions (`MEM002`/`MEM004`/`MEM005`).

---

## AI-First Diagnostics &amp; Coding Agent Skills

```sh
anvil ai:diagnose                # secret-scrubbed system, route & crash diagnostic report
anvil ai:diagnose --json         # structured JSON for coding agents
anvil ai:diagnose --send         # stream scrubbed diagnostics to OpenAI, Anthropic, or Ollama
anvil skill:install .agents/skills  # install all 4 official Asmvel skills for Claude/Codex/Cursor
```

---

## Official Upstream Standards Suites (`tests/specs/`)

Run `make test-specs` to verify every upstream standards submodule locally:

- [`nst/JSONTestSuite`](tests/specs/submodules/JSONTestSuite) — **318 / 318** RFC 8259 vectors (`95/95 y_*`, `188/188 n_*`, `35/35 i_*`)
- [`P-H-C/phc-winner-argon2`](tests/specs/submodules/argon2) — **3 / 3** RFC 9106 Argon2d / Argon2i / Argon2id KATs
- [`http2jp/hpack-test-case`](tests/specs/submodules/hpack-test-case) — RFC 7541 HPACK + Huffman wire decoding live over HTTP/2 (`h2c`)
- **OpenBSD bcrypt** vectors, **NIST FIPS 180-4** SHA-256, **IETF RFC 4231** HMAC-SHA256, **RFC 9110–9114**, **RFC 9457** Problem Details, and **Inertia.js v2** wire checks.

---

## Automated Releases &amp; Contributing

Asmvel uses **[Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/)** (enforced by [`commitlint.yml`](.github/workflows/commitlint.yml) and `tools/hooks/commit-msg`) paired with **[Release Please](.github/workflows/release-please.yml)**:

1. Merging `feat(...)`, `fix(...)`, or `perf(...)` commits into `master` automatically opens/updates a Release Please PR bumping [`VERSION`](VERSION) and [`CHANGELOG.md`](CHANGELOG.md).
2. Merging the Release Please PR publishes a GitHub Release, which automatically triggers:
   - [`release.yml`](.github/workflows/release.yml) — builds and attaches native `anvil` binaries for all 6 desktop/server platforms + `SHA256SUMS.txt`.
   - [`benchmarks.yml`](.github/workflows/benchmarks.yml) — runs the multi-framework Docker + MySQL 8.4 + `k6` benchmark suite and updates [`docs/benchmarks/results.json`](docs/benchmarks/results.json).
   - [`pages.yml`](.github/workflows/pages.yml) — deploys the updated docs, registry, playground, and benchmark charts to GitHub Pages.

See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md). Licensed under the **MIT License**.
