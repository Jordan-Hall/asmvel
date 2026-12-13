# Asmvel

A Laravel-shaped web framework written in **x86-64 assembly** (GNU `as`, Intel syntax, Linux) — **zero Go**, modular git-backed packages, compiled native `artisan` CLI, full RFC 9110/9112 HTTP/1.1 compliance, native OpenSSL 3 TLS 1.2/1.3, multi-database drivers (SQLite, pure-asm MySQL 8.4 & PostgreSQL, Redis), AOT-compiled Blade templates, JSON-RPC 2.0, and HTTP/2 (`h2c`) gRPC + Protobuf.

## Repository layout

Framework packages, tooling, demo app, and benchmarks are cleanly separated:

```
packages/               17 modular x86-64 assembly packages (~37k lines total)
  pal/                    cross-platform PAL (linux-x86_64/aarch64/riscv64, macos-x86_64/arm64, windows-x86_64, embedded)
  core/                   arena, strings, JSON, env, filesystem, TCP, RSA-OAEP, asmvel.inc macros
  crypto/                 SHA-256 (SHA-NI), AES-256-CBC/HMAC (AES-NI), Argon2id, bcrypt, PBKDF2
  tls/                    native OpenSSL 3 TLS 1.2/1.3 HTTPS server (serve:tls) & SMTPS/STARTTLS client
  http/                   RFC 9110/9112 HTTP/1.1 parser, http_date, gzip, static, router, epoll server, foundation
  database/               SQLite, pure-asm MySQL 8.4 & PostgreSQL (SCRAM-SHA-256), Eloquent ORM, migrations
  redis/                  pure-asm Redis RESP2 client
  view/                   Blade template engine + ahead-of-time compiled view runtime
  auth/                   sessions (DB/Redis), CSRF, Breeze auth, remember-me, gates
  validation/             37 Laravel validation rules with custom rules and localization
  cache/                  database & Redis cache store, RateLimiter, ThrottleRequests
  queue/                  database & Redis job queues, retries, failed jobs, scheduler
  events/                 sync and queued (ShouldQueue) event dispatcher
  mail/                   MIME email builder + log / SMTP / SMTPS / STARTTLS transport
  lang/                   JSON and nested namespace localization (__(), locale middleware)
  rpc/                    JSON-RPC 2.0, Protobuf v3 wire codec, RFC 7541 HPACK/Huffman, HTTP/2 (h2c) gRPC
  console/                application CLI entry point and built-in console commands
tools/
  artisan/                compiled native x86-64 CLI & git-backed package manager (6 modular .s files)
  blade_compiler.py       ahead-of-time Blade -> x86-64 machine code compiler (view:cache)
examples/demo/          full Breeze-style web & API demo app + 287 end-to-end tests
benchmarks/
  chirper/                1:1 port of Laravel's 2026 Chirper benchmark (MySQL 8.4)
  realistic/              full-stack CRUD (GET/POST/PUT/DELETE) + file uploads + JSON-RPC 2.0 + HTTP/2 gRPC
  http-arena/             full HttpArena implementation (official ./scripts/validate.sh: 95/95 pass)
  scripts/                public k6 workloads, 10s-window scorer (analyze_k6.py), nginx edge config
docs/                     GitHub Pages / Cloudflare Pages documentation website & live package registry (`registry/index.json`)
.github/workflows/        automated GitHub Pages deployment (`pages.yml`)
```

## Quick start

Requirements: Linux x86-64, `as`, `gcc` (linker only), `make`, `libsqlite3`, `libz`, and `libssl`/`libcrypto` (for `tls` package). **Zero Go required.**

```sh
# 1. Build the native x86-64 artisan CLI and demo app
make

# 2. Run the demo app
cd examples/demo
cp .env.example .env
../../artisan key:generate         # writes APP_KEY=base64:... into .env
../../artisan view:cache           # compiles all Blade templates AOT into x86-64 machine code
../../artisan migrate --seed       # demo login: test@example.com / password
../../artisan storage:link         # public/storage -> storage/app/public (uploads)
../../artisan serve                # http://127.0.0.1:8000 (prefork + epoll)
../../artisan serve:tls            # https://127.0.0.1:8443 (native OpenSSL 3, zero Go)
../../artisan test                 # 287 end-to-end, RFC 9110/9112, TLS & git package checks
```

### Standalone apps & git-backed package management

Each application declares only the framework packages it needs in `asmvel.packages`:

```ini
framework_git = https://github.com/Jordan-Hall/asmvel.git
packages = core crypto http database console
```

```sh
./artisan package:sync              # clones/pulls framework packages via git into .asmvel/framework/
./artisan package:list              # lists active packages, versions, and shared library deps
./artisan package:install <git-url> # installs a third-party assembly package under packages/
./artisan package:add <name>        # enables a package in asmvel.packages
./artisan package:remove <name>     # disables a package in asmvel.packages
./artisan package:new <name>        # scaffolds a new package under packages/<name>
```

## Ergonomic Assembly DSL

`packages/core/asmvel.inc` provides high-level macros with automatic 16-byte SysV stack alignment, nested `route_group` support, and chainable Eloquent query builders:

```asm
# routes/api.s (nested route groups up to 6 levels deep)
route_group "/api"
    route_group "/v1"
        route "GET",    "/chirps",         ChirpController_index, name="chirps.index"
        route "GET",    "/chirps/{chirp}", ChirpController_show,  name="chirps.show"
    end_group
end_group

# app/Models/Chirp.s
model Chirp, "chirps", fillable="text,author_id", per_page=50
belongs_to Chirp, "author", Author, "author_id"

# app/Http/Controllers/ChirpController.s (zero boilerplate prologue/epilogue)
controller_fn ChirpController_index
    respond_json
    query           Chirp
    mov             rbx, rax
    q_with          rbx, "author"          # batched IN (...) eager load (zero N+1)
    q_order_by      rbx, "id", 1
    q_paginate_json rbx, 50
end_fn
```

## Benchmarks

### 1. Official Laravel 2026 Chirper Benchmark (`Asmvel` vs `Laravel Rust` vs `Laravel Go`)

Measured head-to-head on the same Linux x86-64 host using the exact [laravel/laravel-framework-benchmarking-2026](https://github.com/laravel/laravel-framework-benchmarking-2026) Chirper app, dedicated `mysql:8.4` (10 authors, 200 chirps), identical `1 vCPU / 4 GiB` app container limits, and `k6` (50% latest feed, 20% next page, 10% previous page, 20% detail; scored by best zero-failure 10-second window):

| Framework (1 vCPU / 4 GiB) | Peak Zero-Fail RPS | Peak p50 / p95 / p99 | Steady 50 RPS p50 / p95 / p99 | Peak RAM | Stripped Binary | Clean Build | Incremental (`+GET /foo`) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Asmvel (edge gzip)** | **8,328.8 RPS** | **2.16 / 8.92 / 16.50 ms** | **2.33 / 3.05 / 3.79 ms** | **16.8 MiB** | **100 KiB** | **0.10 s** | **23 ms** |
| **Asmvel (native gzip, no proxy)** | **5,016.6+ RPS** *(78% CPU)* | **3.15 / 29.28 / 42.75 ms** | **1.88 / 3.31 / 4.43 ms** | **11.8 MiB** | **100 KiB** | **0.10 s** | **23 ms** |
| **Laravel Rust 0.1.0** | 3,706.2 RPS *(98.7% CPU)* | 2.17 / 18.75 / 42.31 ms | 3.49 / 4.74 / 5.34 ms | 161.9 MiB | 32.1 MiB | 92.2 s | — |
| **Laravel Go 0.1.1** | 2,040.2 RPS *(102.4% CPU)* | 637.3 / 1,564 / 2,103 ms | 3.39 / 5.97 / 10.55 ms | 171.7 MiB | 31.7 MiB | 10.3 s | — |

See [benchmarks/chirper/README.md](benchmarks/chirper/README.md) for reproduction commands.

### 2. Realistic Full-Stack Benchmark (CRUD + File Uploads + JSON-RPC 2.0 + HTTP/2 gRPC)

Measured on `1 vCPU / 4 GiB` against dedicated `mysql:8.4` (`benchmarks/realistic/`):

| Workload (Asmvel, 1 vCPU / 4 GiB) | Peak Zero-Fail RPS | Peak p50 / p95 / p99 | Checks Passed | Failures | Peak RAM | Stripped Binary |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **REST CRUD (`GET`/`POST`/`PUT`/`DELETE`) + 4 KiB Uploads + JSON-RPC 2.0** | **5,887.5 RPS** | **0.94 / 3.50 / 5.75 ms** | 237,890 / 237,890 (100%) | **0** | **11.6 MiB** | **141 KiB** |
| **Native HTTP/2 (`h2c`) gRPC + Protobuf (MySQL JOIN)** | **7,823.8 RPS** *(ramped to 10k/s)* | **0.23 / 0.51 / 0.92 ms** | 458,300 / 458,300 (100%) | **0** | **35.3 MiB** | **141 KiB** |

### 3. HttpArena Benchmark (`benchmarks/http-arena/`)

Full OpenAPI 2.0 + `benchmark.proto` implementation with zero cheating — validated directly by HttpArena's **official `./scripts/validate.sh asmvel`** (**95 passed, 0 failed**, including `validate-json.py` **24/24**, TLS 1.3 `TLS_AES_256_GCM_SHA384`, live PostgreSQL `async-db`, live disk-following `static-tls`, and `8gbit` echo). See [benchmarks/README.md](benchmarks/README.md) for the complete public benchmark breakdown and `k6` scripts.

## Documentation Website & Package Registry (`docs/`)

Static documentation site and searchable package registry built for **GitHub Pages** (auto-deployed via [`.github/workflows/pages.yml`](.github/workflows/pages.yml)) and **Cloudflare Pages** (root directory: `docs`):
- [`docs/index.html`](docs/index.html) — docs, Assembly DSL guide, interactive Package Registry browser, public benchmarks, and PAL targets
- [`docs/registry/index.json`](docs/registry/index.json) — machine-readable JSON catalog of all 17 modular packages (`./artisan package:add <name>`)

## Feature map

| Laravel | Asmvel |
|---|---|
| Routing & nested groups | `route`, `route_group` (nested up to 6 levels), `api_resource`; linker section table; `route:list` |
| HTTP/1.1 compliance | Full RFC 9110 & RFC 9112: `Host`, `Date` (IMF-fixdate), `Allow` on `405`/`OPTIONS`, `OPTIONS *`, `HEAD`, `Expect: 100-continue`/`417`, `TE+CL` smuggling defense, CTL header rejection, comma-separated `Content-Length`, chunked CRLF + trailers, `414`, `505`, `TRACE`/`CONNECT`, `If-Match`/`If-Unmodified-Since` (`412`), `If-None-Match` (multi/weak/`*`)/`If-Modified-Since` (3 HTTP-date formats, `304`), `If-Range`, `Range` (`start-end`, `start-`, `-suffix`, `206`/`416`), native RFC 1952 `gzip` + `Vary: Accept-Encoding` + `q=0` |
| Server runtime | Prefork + Linux `epoll` (`EPOLLEXCLUSIVE`, `SO_REUSEPORT`, 1024 keep-alive conns/worker, single `writev`, `SERVER_WORKERS`) + native OpenSSL 3 TLS 1.2/1.3 (`serve:tls`) |
| Databases & Redis | SQLite (WAL), pure-asm MySQL 8.4 (`caching_sha2_password` + RSA-OAEP-SHA1), pure-asm PostgreSQL (SCRAM-SHA-256), pure-asm Redis RESP2 (`CACHE_DRIVER`, `SESSION_DRIVER`, `QUEUE_CONNECTION`) |
| Blade & AOT compilation | Full Blade syntax + ahead-of-time x86-64 compilation (`artisan view:cache` / `view:clear`, bypass with `VIEW_CACHE=false`) |
| Eloquent ORM | Chainable query builder macros, batched `IN (...)` eager loading (`belongs_to` / `has_many`, zero N+1), Laravel `LengthAwarePaginator`, timestamps, soft deletes, `$fillable`/`$hidden`, transactions |
| Validation | 37 Laravel rules (`required`, `email`, `unique`, `exists`, `confirmed`, `min`, `max`, `image`, `mimes`, `current_password`, `nullable`, `sometimes`, `bail`, etc.) + custom `validation_rule` |
| Breeze auth & Sanctum | Login throttling, registration, signed email verification, split `forgot-password` & `reset-password` throttles, profile + avatar upload, remember-me (400-day hashed cookie), `Authorization: Bearer` tokens, gates |
| Encryption & Hashing | Argon2id (default, RFC 9106 verified), Argon2i, bcrypt (`$2y$`), PBKDF2, Laravel-compatible AES-256-CBC + HMAC-SHA256 (`Crypt`), signed URLs |
| Queues, Events, Scheduler | DB & Redis queues (`--queue=`, retries, backoff, `failed_jobs`), sync & `ShouldQueue` events, cron scheduler |
| Mail | MIME, quoted-printable HTML, RFC 2047 headers; `log`, `smtp`, native OpenSSL `smtps` & `starttls` (`MAIL_ENCRYPTION`) |
| RPC & gRPC | Native JSON-RPC 2.0 (`rpc_method`), Protobuf v3 wire codec, RFC 7541 HPACK/Huffman decoder, RFC 9113 HTTP/2 (`h2c`) gRPC server (`grpc_method`, `serve:grpc`) |
| Localization | `lang/<locale>.json` and nested `lang/<locale>/<namespace>.json`, `__()`, locale middleware |
| Generators (nested paths) | `make:controller`, `make:middleware`, `make:model`, `make:migration`, `make:view`, `make:job`, `make:event`, `make:listener`, `make:mail`, `make:command`, `make:seeder` — all support nested folders (e.g. `Admin/UserController`) |

## Platform & Cross-Platform Targets (`packages/pal/`)

Run `./artisan target:list` to inspect supported OS/ISA Platform Abstraction Layer targets (`ASMVEL_TARGET=<triple>`):

| Target | ABI / Format | I/O Engine | Status |
| --- | --- | --- | --- |
| `linux-x86_64` | ELF64 / SysV | `epoll` + Linux syscalls | Full runtime (287/287 tests) |
| `linux-aarch64` | ELF64 / AAPCS64 | `epoll` + `svc #0` | PAL backend ready |
| `linux-riscv64` | ELF64 / LP64D | `epoll` + `ecall` | PAL backend ready |
| `macos-x86_64` | Mach-O / SysV | `kqueue` + `libSystem` | PAL backend ready |
| `macos-arm64` | Mach-O / AAPCS64 | `kqueue` + `libSystem` | PAL backend ready |
| `windows-x86_64` | PE-COFF / Win64 | `WSAPoll` + Winsock2 + BCrypt | PAL backend ready |
| `embedded` | Freestanding | lwIP / Zephyr / FreeRTOS weak HAL | PAL + `AV_EMBEDDED=1` (**60.2 KiB** total static SRAM for core + HTTP/1.1 + PAL) |

The full 37k-line framework currently targets Linux x86-64 natively; `packages/pal/` isolates OS/ISA primitives and static RAM sizing so ports to Windows, macOS, ARM64/RISC-V Linux, and embedded MCUs plug cleanly into `artisan`.
