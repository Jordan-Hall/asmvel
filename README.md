# Asmvel

A Laravel-shaped web framework (`v0.1.0`) written in **pure x86-64 assembly** (GNU `as`, Intel syntax) — **zero Go**, modular git-backed packages (`20 packages`, ~39.1k lines), compiled native **`anvil`** CLI (`27 KiB`), SIMD SSE2 core, **full RFC 9110–9114 HTTP/1.1 + HTTP/2 (`h2`/`h2c`) + HTTP/3 over OpenSSL 3.5 QUIC**, **TLS 1.3-only Post-Quantum Hybrid (`X25519MLKEM768`)**, **`zstd` / `br` / `gzip`** content negotiation, **RFC 9457** Problem Details, **RFC 9530** `Repr-Digest`, multi-database drivers (SQLite, MySQL 8.4, PostgreSQL, Redis), **multi-disk storage + native AWS SigV4 S3/R2 client**, **Blade AOT views + Inertia.js v1/v2**, JSON-RPC 2.0, HTTP/2 gRPC, **AI-first Omarchy-style diagnostics**, and **4 installable Agent Skills**.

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
# Build native anvil CLI and demo app from source
make

cd examples/demo && cp .env.example .env
../../anvil key:generate         # writes APP_KEY=base64:... into .env
../../anvil view:cache           # compiles Blade templates AOT into x86-64 machine code
../../anvil migrate --seed       # demo login: test@example.com / password
../../anvil storage:link         # public/storage -> storage/app/public
../../anvil serve                # HTTP/1.1 + HTTP/2 (h2c) on :8000 (prefork + epoll)
../../anvil serve:tls            # TLS 1.3 PQ + HTTP/2 (h2) + co-hosted HTTP/3 (QUIC) on :8443
../../anvil serve:h3             # standalone HTTP/3 over QUIC (RFC 9114 + QPACK RFC 9204)
../../anvil ai:diagnose --json   # Omarchy-style scrubbed AI diagnostic bundle
../../anvil skill:install        # installs all 4 official Asmvel Agent Skills
../../anvil test                 # runs all 303 end-to-end & official spec checks
```

## Repository Layout

```
packages/               20 modular assembly packages (~39.1k lines total)
  pal/                    cross-platform PAL (linux-x86_64/aarch64/riscv64, macos-arm64/x86_64, windows-x86_64, embedded)
  core/                   SIMD SSE2 strings/search/JSON, arena, env, fs, TCP, RSA-OAEP, asmvel.inc ergonomic DSL
  crypto/                 SHA-256 (SHA-NI), AES-256-CBC/HMAC (AES-NI), Argon2id, bcrypt, PBKDF2
  tls/                    TLS 1.3-only PQ (X25519MLKEM768) HTTPS (serve:tls), HTTP/3 QUIC+QPACK (serve:h3), SMTPS/STARTTLS
  http/                   RFC 9110–9113 HTTP/1.1 & HTTP/2 (h2/h2c), HPACK, zstd/br/gzip, RFC 9457/9530/8297, epoll server
  database/               SQLite, pure-asm MySQL 8.4 & PostgreSQL (SCRAM-SHA-256), Eloquent ORM, migrations
  redis/                  pure-asm Redis RESP2 client
  view/                   Blade template engine + AOT compiled view runtime
  auth/                   sessions (DB/Redis), CSRF, Breeze auth, remember-me, gates
  validation/             37 Laravel validation rules + custom rules + localization
  cache/                  database & Redis cache store, RateLimiter, ThrottleRequests
  queue/                  database & Redis job queues, retries, failed jobs, scheduler
  events/                 sync and queued (ShouldQueue) event dispatcher
  mail/                   MIME email builder + log / SMTP / SMTPS / STARTTLS transport
  lang/                   JSON and nested namespace localization (__(), locale middleware)
  rpc/                    JSON-RPC 2.0, Protobuf v3 wire codec, HTTP/2 (h2c) gRPC server
  storage/                multi-disk storage (public/local/s3/memory) + native AWS SigV4 S3 / Cloudflare R2 / MinIO client
  inertia/                official Inertia.js v1/v2 server protocol (data-page, X-Inertia, 409, 303, partial reloads)
  ai/                     AI-first core: Omarchy-style scrubbed `ai:diagnose --json --send` & localhost `/_ai/context`
  console/                application CLI entry point and built-in console commands
tools/
  anvil/                  native 27 KiB x86-64 assembly CLI + portable cross-platform bootstrap (`anvil_portable.c`)
  blade_compiler.py       ahead-of-time Blade -> x86-64 machine code compiler (`anvil view:cache`)
skills/                   4 installable AI coding agent skills (`asmvel`, `asmvel-debug`, `asmvel-packages`, `asmvel-rpc`)
examples/demo/            full Breeze-style web & API demo app + 303 end-to-end & official spec tests
benchmarks/
  chirper/                Asmvel + all 7 official Laravel 2026 blog frameworks under `implementations/` (Rust, Go, PHP, Rocket, Beego, Django, Rails)
  realistic/              full-stack CRUD (GET/POST/PUT/DELETE) + 4 KiB uploads + JSON-RPC 2.0 + HTTP/2 gRPC
  http-arena/             full HttpArena implementation (official `./scripts/validate.sh asmvel`: 95 passed, 0 failed)
  scripts/                public k6 workloads, 10s-window scorer (`analyze_k6.py`), nginx edge config
docs/                     GitHub Pages docs website, live `registry/index.json`, `install.sh`, `install.ps1`
.github/workflows/        Multi-OS/ISA CI (`ci.yml`), Release binaries (`release.yml`), GitHub Pages (`pages.yml`)
```

## Public Benchmarks (`benchmarks/`)

See [benchmarks/README.md](benchmarks/README.md) and https://jordan-hall.github.io/asmvel/#benchmarks for full tables, methodology, and side-by-side source code for all 8 Chirper frameworks.

| Benchmark (1 vCPU / 4 GiB, k6, Zero Cheating) | Asmvel Result | Footprint / Validation |
| --- | ---: | --- |
| **Laravel 2026 Chirper** (MySQL 8.4, edge gzip) | **8,328.8 RPS** *(2.25× Rust, 4.08× Go)* | **109 KiB** binary · **16.8 MiB** RAM · **0.10 s** clean build |
| **Laravel 2026 Chirper** (MySQL 8.4, native gzip) | **5,016.6+ RPS** *(78% CPU)* | **109 KiB** binary · **11.8 MiB** RAM · **1.88 ms** steady p50 |
| **Realistic Full-Stack** (CRUD + 4 KiB Uploads + JSON-RPC) | **5,887.5 RPS** *(0.94 ms p50)* | **150 KiB** binary · **11.6 MiB** RAM · 100% checks |
| **Realistic HTTP/2 gRPC** (MySQL `JOIN` + Protobuf) | **7,823.8 RPS** *(0.23 ms p50)* | **150 KiB** binary · **35.3 MiB** RAM · 100% checks |
| **Official HttpArena** (`./scripts/validate.sh asmvel`) | **78,415 RPS** `baseline11` / **57,502 RPS** `json` | **95/95 pass** (`validate-json.py` **24/24**, TLS 1.3, PostgreSQL) |

## Cross-Platform PAL, Embedded & Multi-OS CI/CD

| Target | ABI / Format | I/O Engine | Status |
| --- | --- | --- | --- |
| `linux-x86_64` | ELF64 / SysV | `epoll` + Linux syscalls | Full runtime (**303/303 tests**) |
| `linux-aarch64` | ELF64 / AAPCS64 | `epoll` + `svc #0` | PAL assembled + native `anvil` built in CI |
| `linux-riscv64` | ELF64 / LP64D | `epoll` + `ecall` | PAL assembled + native `anvil` built in CI |
| `macos-arm64` | Mach-O / AAPCS64 | `kqueue` + `libSystem` | PAL assembled + native `anvil` built in CI |
| `macos-x86_64` | Mach-O / SysV | `kqueue` + `libSystem` | PAL assembled + native `anvil` built in CI |
| `windows-x86_64` | PE-COFF / Win64 | `WSAPoll` + Winsock2 + BCrypt | PAL assembled + native `anvil.exe` built in CI |
| `embedded` | Freestanding | lwIP / Zephyr / FreeRTOS weak HAL | **59.5 KiB** static SRAM (`AV_EMBEDDED=1`, verified in CI) |
