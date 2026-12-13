# Asmvel

An independent, full-stack web framework (`v0.1.0`) written in **100% pure assembly** — **zero C, zero Python** across the entire framework runtime and CLI toolchain. Built around modular Git-backed packages (`20 packages`, ~39.5k lines, each with its own `README.md` and self-generated API docs via `anvil doc`), a native **`anvil`** CLI (`47 KiB` pure x86-64 assembly + pure-assembly CLIs for ARM64, RISC-V 64, macOS, and Windows), a SIMD SSE2 core, **RFC 9110–9114 HTTP/1.1 + HTTP/2 (`h2`/`h2c`) + HTTP/3 over OpenSSL 3.5 QUIC**, **TLS 1.3-only Post-Quantum Hybrid (`X25519MLKEM768`)**, **`zstd` / `br` / `gzip`** content negotiation, **RFC 9457** Problem Details, **RFC 9530** `Repr-Digest`, pure-assembly multi-database drivers (SQLite, MySQL 8.4, PostgreSQL, Redis), **multi-disk storage + native AWS SigV4 S3/R2 client**, **AOT machine-code templates + Inertia.js v1/v2**, JSON-RPC 2.0, HTTP/2 gRPC, **AI-first diagnostics**, and **4 installable Agent Skills**.

**Docs, Benchmarks & Live Package Registry:** https://jordan-hall.github.io/asmvel/

## Install (`anvil` CLI — No Git Clone Required)

```sh
# Linux (x86-64, ARM64, RISC-V) & macOS (Apple Silicon, Intel)
curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh

# Windows (PowerShell)
irm https://jordan-hall.github.io/asmvel/install.ps1 | iex

# Embedded (<64 KiB static SRAM)
curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh -s -- --target=embedded
```

## Quick Start

```sh
# Build native pure-assembly anvil CLI and demo app from source
make

cd examples/demo && cp .env.example .env
../../anvil key:generate         # writes APP_KEY=base64:... into .env
../../anvil view:cache           # compiles templates AOT into x86-64 machine code (native)
../../anvil migrate --seed       # demo login: test@example.com / password
../../anvil storage:link         # public/storage -> storage/app/public
../../anvil serve                # HTTP/1.1 + HTTP/2 (h2c) on :8000 (prefork + epoll)
../../anvil serve:tls            # TLS 1.3 PQ + HTTP/2 (h2) + co-hosted HTTP/3 (QUIC) on :8443
../../anvil serve:h3             # standalone HTTP/3 over QUIC (RFC 9114 + QPACK RFC 9204)
../../anvil ai:diagnose --json   # secret-scrubbed AI diagnostic bundle (--send uses native TLS 1.3)
../../anvil doc core             # view package README & self-generated API documentation
../../anvil skill:install        # installs all 4 official Asmvel Agent Skills
../../anvil test                 # runs all 303 end-to-end & official spec checks
```

## Direct GitHub Packages & Self-Documenting Code

Install any third-party assembly package directly from GitHub with optional tag pinning:

```sh
anvil package:install github.com/owner/repo@v0.1.0
```

Or declare it straight in `asmvel.packages` — `anvil build` auto-fetches into `.asmvel/pkg/` and resolves transitive dependencies and shared libraries:

```ini
packages = pal core http database github.com/owner/repo@v0.1.0
```

Write `###` doc-comments above `.globl` symbols or `.macro` definitions and add a `README.md` in your package, then run `anvil doc` (native pure x86-64 assembly) to rebuild the `docs.rs`-style registry JSON index.

## Repository Layout

```
packages/               20 modular pure-assembly packages (each with package.conf + README.md)
  pal/                    cross-platform PAL (linux-x86_64/aarch64/riscv64, macos-arm64/x86_64, windows-x86_64, embedded)
  core/                   SIMD SSE2 strings/search/JSON, arena, env, fs, TCP, RSA-OAEP, asmvel.inc ergonomic DSL
  crypto/                 SHA-256 (SHA-NI), AES-256-CBC/HMAC (AES-NI), Argon2id, bcrypt, PBKDF2
  tls/                    TLS 1.3-only PQ (X25519MLKEM768) HTTPS (serve:tls), HTTP/3 QUIC+QPACK (serve:h3), SMTPS/STARTTLS
  http/                   RFC 9110–9113 HTTP/1.1 & HTTP/2 (h2/h2c), HPACK, zstd/br/gzip, RFC 9457/9530/8297, epoll server
  database/               SQLite, pure-asm MySQL 8.4 & PostgreSQL (SCRAM-SHA-256), Asmvel ORM, migrations
  redis/                  pure-asm Redis RESP2 client
  view/                   Asmvel Templates + AOT compiled view runtime
  auth/                   sessions (DB/Redis), CSRF, auth flows, remember-me, authorization gates
  validation/             37 declarative validation rules + custom rules + localization
  cache/                  database & Redis cache store, RateLimiter, ThrottleRequests
  queue/                  database & Redis job queues, retries, failed jobs, scheduler
  events/                 sync and queued (ShouldQueue) event dispatcher
  mail/                   MIME email builder + log / SMTP / SMTPS / STARTTLS transport
  lang/                   JSON and nested namespace localization (__(), locale middleware)
  rpc/                    JSON-RPC 2.0, Protobuf v3 wire codec, HTTP/2 (h2c) gRPC server
  storage/                multi-disk storage (public/local/s3/memory) + native AWS SigV4 S3 / Cloudflare R2 / MinIO client
  inertia/                official Inertia.js v1/v2 server protocol (data-page, X-Inertia, 409, 303, partial reloads)
  ai/                     AI-first core: pure-assembly scrubbed `ai:diagnose --json --send` & localhost `/_ai/context`
  console/                application CLI entry point and built-in console commands
tools/
  anvil/                  100% pure-assembly CLI: x86-64 (build, packages, AOT viewc, doc/registry) + targets/{linux-aarch64,linux-riscv64,macos-arm64,macos-x86_64,windows-x86_64}/anvil.s
skills/                   4 installable AI coding agent skills (`asmvel`, `asmvel-debug`, `asmvel-packages`, `asmvel-rpc`)
examples/demo/            full-stack web & API demo app + 303 end-to-end & official spec tests
benchmarks/
  chirper/                Asmvel + 7 external framework comparison apps under `implementations/` (Rust, Go, PHP, Rocket, Beego, Django, Rails)
  realistic/              full-stack CRUD (GET/POST/PUT/DELETE) + 4 KiB uploads + JSON-RPC 2.0 + HTTP/2 gRPC
  http-arena/             full HttpArena implementation (official `./scripts/validate.sh asmvel`: 95 passed, 0 failed)
  scripts/                public k6 workloads, 10s-window scorer, nginx edge config
docs/                     Multi-page website (GitHub Pages & Cloudflare Pages ready), live `registry/index.json` + `registry/docs/*.json`, `install.sh`, `install.ps1`
.github/workflows/        Multi-OS/ISA CI (`ci.yml`), Release binaries (`release.yml`), GitHub Pages (`pages.yml`)
```

## Public Benchmarks (`benchmarks/`)

See [benchmarks/README.md](benchmarks/README.md) and https://jordan-hall.github.io/asmvel/benchmarks/ for full tables, methodology, and side-by-side source code for all 8 Chirper frameworks.

| Benchmark (1 vCPU / 4 GiB, k6, Zero Cheating) | Asmvel Result | Footprint / Validation |
| --- | ---: | --- |
| **Chirper 2026** (MySQL 8.4, edge gzip) | **8,328.8 RPS** *(2.25× Rust, 4.08× Go)* | **109 KiB** binary · **16.8 MiB** RAM · **0.10 s** clean build |
| **Chirper 2026** (MySQL 8.4, native gzip) | **5,016.6+ RPS** *(78% CPU)* | **109 KiB** binary · **11.8 MiB** RAM · **1.88 ms** steady p50 |
| **Realistic Full-Stack** (CRUD + 4 KiB Uploads + JSON-RPC) | **5,887.5 RPS** *(0.94 ms p50)* | **150 KiB** binary · **11.6 MiB** RAM · 100% checks |
| **Realistic HTTP/2 gRPC** (MySQL `JOIN` + Protobuf) | **7,823.8 RPS** *(0.23 ms p50)* | **150 KiB** binary · **35.3 MiB** RAM · 100% checks |
| **Official HttpArena** (`./scripts/validate.sh asmvel`) | **78,415 RPS** `baseline11` / **57,502 RPS** `json` | **95/95 pass** (`validate-json.py` **24/24**, TLS 1.3, PostgreSQL) |

## Cross-Platform PAL, Embedded & Multi-OS CI/CD

| Target | ABI / Format | I/O Engine | Status |
| --- | --- | --- | --- |
| `linux-x86_64` | ELF64 / SysV | `epoll` + `sendfile` + Linux syscalls | Full 20-package runtime (**303/303 tests**) + pure-asm `anvil` |
| `linux-aarch64` | ELF64 / AAPCS64 | `epoll` + `sendfile` + `svc #0` | Pure-ARM64 HTTP runtime + `anvil` verified LIVE in CI (QEMU) |
| `linux-riscv64` | ELF64 / LP64D | `epoll` + `sendfile` + `ecall` | Pure-RISC-V HTTP runtime + `anvil` verified LIVE in CI (QEMU) |
| `macos-arm64` | Mach-O / AAPCS64 | `kqueue` + `libSystem` | Pure-ARM64 HTTP runtime + `anvil` verified LIVE on `macos-latest` |
| `macos-x86_64` | Mach-O / SysV | `kqueue` + `libSystem` | Pure-x86-64 HTTP runtime + `anvil` verified on `macos-latest` |
| `windows-x86_64` | PE-COFF / Win64 | `WSAPoll` + Winsock2 + Win32 + BCrypt | Pure-Win64 HTTP runtime + `anvil.exe` verified LIVE on `windows-latest` |
| `embedded` | Freestanding | lwIP / Zephyr / FreeRTOS weak HAL | Pure freestanding HTTP runtime + **59.5 KiB** SRAM (`AV_EMBEDDED=1`) |
