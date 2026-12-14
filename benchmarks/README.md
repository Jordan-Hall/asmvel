# Asmvel Public Benchmarks (2026)

Transparent, reproducible benchmarks comparing **Asmvel** (modular x86-64 Linux assembly, zero Go) against **Laravel Rust 0.1.0** and **Laravel Go 0.1.1**, structured following the [Laravel Rust Benchmark (2026)](https://laravel.com/blog/laravel-rust-benchmark) methodology, plus a realistic full-stack CRUD/Uploads/RPC/gRPC suite and a full [HttpArena](https://http-arena.com/) implementation.

Every harness script, `k6` workload, 10-second-window scorer, Dockerfile, and database migration is published right here under [`benchmarks/`](./) so any language or framework can run the exact same tests.

```
benchmarks/
├── chirper/       1:1 port of laravel/laravel-framework-benchmarking-2026 (MySQL 8.4)
├── realistic/     Full-stack REST CRUD (GET/POST/PUT/DELETE) + 4 KiB uploads + JSON-RPC 2.0 + HTTP/2 gRPC
├── http-arena/    Full HttpArena OpenAPI 2.0 implementation (passes official validate-json.py 24/24)
└── scripts/       Public k6 workloads, 10-second window scorer (analyze_k6.py), and nginx edge config
```

---

## Test Environment & Rules

- **Host:** Linux x86-64 (28 CPU cores, 62 GiB RAM), Docker Engine
- **App Container Limit:** `--cpus=1 --memory=4g` (matching Laravel Cloud's `pro.m-1vcpu-4gb` 1 vCPU / 4 GiB replica)
- **Database:** Dedicated `mysql:8.4` container (`--cpus=4 --memory=4g`, `--max-connections=500`, `--innodb-buffer-pool-size=512M`, `--skip-log-bin`)
- **Edge Compression:** Neither Laravel Go nor Laravel Rust gzips natively (Laravel Cloud relies on edge gzip). For apples-to-apples comparison, all three apps were run behind the exact same `nginx` gzip reverse proxy (`benchmarks/scripts/nginx.conf`, `--cpus=4`). Asmvel was additionally measured **standalone with native RFC 1952 `libz` gzip and zero proxy**.
- **Load Generator:** `grafana/k6:latest` (`--cpus=6 --memory=4g`), scoring non-overlapping 10-second windows with linear interpolation at `(n - 1) × p / 100` via [`scripts/analyze_k6.py`](scripts/analyze_k6.py).
- **No Cheating:** Real HTTP/1.1 parsing, real MySQL 8.4 wire protocol queries, batched ORM eager loading (`IN (...)`), fresh per-request JSON serialization, and strict RFC 8259 / RFC 9110 / RFC 9112 compliance.

---

## 1. Official Laravel 2026 Chirper Benchmark (`Asmvel` vs `Laravel Rust` vs `Laravel Go`)

Same Chirper MySQL 8.4 dataset (**10 authors, 200 chirps**) and exact `k6` traffic mix (**50%** `GET /api/v1/chirps`, **20%** next page, **10%** previous page, **20%** `GET /api/v1/chirps/{id}` with 80/20 hot-ID skew).

### Peak Throughput (Ramp to Saturation, Best Zero-Failure 10s Window)

<!-- BENCH_CHIRPER_START -->
| Framework (1 vCPU / 4 GiB) | Peak Zero-Fail RPS | vs Laravel Go | Peak p50 | Peak p95 | Peak p99 | Peak RAM | Peak CPU | HTTP Failures |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Asmvel (edge gzip)** | **8,328.8 RPS** | **4.08×** | **2.16 ms** | **8.92 ms** | **16.50 ms** | **16.8 MiB** | 88.9% | **0** |
| **Asmvel (native gzip, no proxy)** | **5,016.6+ RPS** *(cap 6k)* | **2.46×** | **3.15 ms** | **29.28 ms** | **42.75 ms** | **11.8 MiB** | 78.0% | **0** |
| **Laravel Rust 0.1.0** | 3,706.2 RPS | 1.82× | 2.17 ms | 18.75 ms | 42.31 ms | 161.9 MiB | 98.7% | 0 |
| **Laravel Go 0.1.1** | 2,040.2 RPS | 1.00× | 637.32 ms | 1,563.79 ms | 2,102.56 ms | 171.7 MiB | 102.4% | 0 |
<!-- BENCH_CHIRPER_END -->

### Steady Load (50 RPS, 30s)

| Framework (1 vCPU / 4 GiB) | Delivered RPS | p50 | p95 | p99 | Peak RAM | Peak CPU | Failures |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Asmvel (native gzip, no proxy)** | 50.1 | **1.88 ms** | 3.31 ms | 4.43 ms | 9.8 MiB | 2.8% | 0 |
| **Asmvel (edge gzip)** | 50.0 | **2.33 ms** | **3.05 ms** | **3.79 ms** | **7.7 MiB** | **2.4%** | 0 |
| **Laravel Rust 0.1.0** | 50.0 | 3.49 ms | 4.74 ms | 5.34 ms | 9.4 MiB | 6.1% | 0 |
| **Laravel Go 0.1.1** | 50.1 | 3.39 ms | 5.97 ms | 10.55 ms | 11.7 MiB | 6.6% | 0 |

### Build Times & Artifact Footprint

| Metric | Asmvel | Laravel Go 0.1.1 | Laravel Rust 0.1.0 |
| --- | ---: | ---: | ---: |
| **Clean release build** | **0.10 s** (96.9 ms) | 10.3 s | 92.2 s |
| **Incremental build (`+GET /foo`)** | **23.2 ms** | — | — |
| **Stripped binary size** | **109 KiB** (Chirper; 150 KiB Realistic; 126 KiB HttpArena; 244 KiB 23-pkg Demo) | 31.7 MiB (32,411,808 B) | 32.1 MiB (32,834,328 B) |
| **Peak RAM under load** | **16.8 MiB** | 171.7 MiB | 161.9 MiB |

---

## 2. Realistic Full-Stack Benchmark (GET / POST / PUT / DELETE + File Uploads + JSON-RPC 2.0 + HTTP/2 gRPC)

A real write-heavy, multi-protocol application backed by **MySQL 8.4** on `1 vCPU / 4 GiB`:
- **HTTP mix (`scripts/k6-realistic.js`):** 35% `GET /api/v1/posts` (paginated + eager-loaded author), 20% `GET /api/v1/posts/{id}`, 15% full `POST -> PUT -> DELETE` validated MySQL write lifecycle, 15% `POST /api/v1/uploads` (4 KiB binary `multipart/form-data` + SHA-NI SHA-256 + disk write), 15% `POST /rpc` (JSON-RPC 2.0).
- **gRPC (`scripts/k6-grpc.js`):** Native RFC 9113 HTTP/2 (`h2c`) + RFC 7541 HPACK/Huffman + Protobuf v3 (`realistic.PostService/GetPost` executing a real MySQL `JOIN authors`).

| Workload (Asmvel, 1 vCPU / 4 GiB) | Peak Zero-Fail RPS | Peak p50 / p95 / p99 | Total Checks Passed | Failures | Peak RAM | Peak CPU | Stripped Binary |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Full-Stack REST CRUD + Uploads + JSON-RPC 2.0** | **5,887.5 RPS** | **0.94 / 3.50 / 5.75 ms** | 237,890 / 237,890 (100%) | **0** | **11.6 MiB** | 77.0% | **150 KiB** |
| **Native HTTP/2 (`h2c`) gRPC + Protobuf (MySQL JOIN)** | **7,823.8 RPS** *(ramped to 10k/s)* | **0.23 / 0.51 / 0.92 ms** | 458,300 / 458,300 (100%) | **0** | **35.3 MiB** | 86.1% | **150 KiB** |

---

## 3. HttpArena Benchmark (`benchmarks/http-arena/`)

Full implementation of [HttpArena](https://http-arena.com/) (`openapi.json` v2.0 + `benchmark.proto`), validated directly by HttpArena's **official `./scripts/validate.sh asmvel`** harness:
- **`=== Results: 95 passed, 0 failed ===`** across all 12 declared profiles (`baseline`, `async`, `latency-1m`, `latency-10k`, `limited-conn`, `uneven-con`, `json`, `json-comp`, `json-tls`, `8gbit`, `static-tls`, `async-db`), including native OpenSSL 3 TLS 1.3 (`TLS_AES_256_GCM_SHA384`), live PostgreSQL `async-db`, live disk-following `static-tls`, and `8gbit` Content-Length & chunked echo.
- Official **`scripts/validate-json.py`**: **24 / 24** suites passed (0 failed), including all **188 `JSONTestSuite n_*`** invalid documents rejected with `4xx`, all **73 `y_*`** valid documents round-tripped with recursive array reverse+rotate (`k`), **35 `i_*`** documents survived, 1 MiB bodies, 20,000-element arrays, `\u0000` NUL bytes, UTF-16 surrogate pairs, and emoji sequences.

*(Measured on `1 vCPU / 4 GiB` Docker container with `k6`, 100.00% check pass rate across every profile):*

| HttpArena Profile (Asmvel, 1 vCPU / 4 GiB) | Throughput | Median Latency | p95 Latency | Checks Passed | RAM |
| --- | ---: | ---: | ---: | ---: | ---: |
| **`baseline11`** (`GET /baseline11?a=123&b=456`) | **78,415 RPS** | **0.30 ms** | 1.35 ms | 786,357 / 786,357 (100%) | **4.86 MiB** |
| **`json`** (`POST /json?k=3`, strict RFC 8259 DOM + array reorder) | **57,502 RPS** | **0.38 ms** | 1.98 ms | 575,031 / 575,031 (100%) | **4.86 MiB** |
| **`echo-10k`** (`POST /echo`, 10 KiB binary verbatim) | **32,714 RPS** | **0.56 ms** | 3.55 ms | 328,117 / 328,117 (100%) | **4.86 MiB** |
| **`unary-grpc`** (`BenchmarkService/GetSum`, HTTP/2 `h2c` + Protobuf) | **18,308 RPS** | **0.29 ms** | 1.49 ms | 183,090 / 183,090 (100%) | **11.71 MiB** |
| **`json-comp`** (`GET /json/50?m=3`, fresh JSON + native gzip) | **5,853 RPS** | **2.19 ms** | 74.72 ms | 58,703 / 58,703 (100%) | **4.86 MiB** |
| **`static`** (`GET /static/analytics.js`, fresh disk read + native gzip) | **4,230 RPS** | **2.45 ms** | 84.98 ms | 42,622 / 42,622 (100%) | **4.86 MiB** |
