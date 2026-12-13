# Asmvel Chirper Benchmark (Laravel 2026 Comparison)

A 1:1 implementation of the official [laravel/laravel-framework-benchmarking-2026](https://github.com/laravel/laravel-framework-benchmarking-2026) Chirper JSON API benchmark, built with Asmvel's modular x86-64 assembly framework (`packages = core crypto http database console`).

## Endpoints & Schema

- **MySQL 8.4** tables: `authors` (10 rows) and `chirps` (200 rows)
- `GET /up` — database-independent health check (`200 OK`)
- `GET /api/v1/chirps` — `Chirp::with('author')->latest('id')->paginate(50)` using batched `IN (...)` eager loading (zero N+1 queries)
- `GET /api/v1/chirps/{chirp}` — single chirp with eager-loaded `author`

## Head-to-Head Results (1 vCPU / 4 GiB Docker, Dedicated MySQL 8.4, k6)

All three frameworks were built from their official 2026 benchmark codebases and tested on the same Linux x86-64 host with identical container limits (`--cpus=1 --memory=4g`), dedicated `mysql:8.4`, and the exact `k6` traffic mix (50% latest feed, 20% next page, 10% previous page, 20% chirp detail; 10-second zero-failure peak window scoring).

| Framework | Peak Zero-Fail RPS | Peak p50 / p95 / p99 | Steady 50 RPS p50 / p95 / p99 | Peak RAM | Stripped Binary | Clean Build |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **Asmvel (edge gzip)** | **8,328.8 RPS** | **2.16 / 8.92 / 16.50 ms** | **2.33 / 3.05 / 3.79 ms** | **16.8 MiB** | **100 KiB** | **0.10 s** |
| **Asmvel (native gzip, no proxy)** | **5,016.6+ RPS** *(78% CPU)* | **3.15 / 29.28 / 42.75 ms** | **1.88 / 3.31 / 4.43 ms** | **11.8 MiB** | **100 KiB** | **0.10 s** |
| **Laravel Rust 0.1.0** | 3,706.2 RPS *(98.7% CPU)* | 2.17 / 18.75 / 42.31 ms | 3.49 / 4.74 / 5.34 ms | 161.9 MiB | 32.1 MiB | 92.2 s |
| **Laravel Go 0.1.1** | 2,040.2 RPS *(102.4% CPU)* | 637.3 / 1,564 / 2,103 ms | 3.39 / 5.97 / 10.55 ms | 171.7 MiB | 31.7 MiB | 10.3 s |

> Neither Laravel Go nor Laravel Rust compresses responses natively (Laravel Cloud relies on edge gzip). Putting the exact same `nginx` gzip reverse proxy (`gzip_comp_level 1`) in front of all three apps keeps 1-vCPU application work identical; Asmvel is also shown standalone with its built-in RFC 1952 `libz` gzip and zero proxy.

## Running Locally

```sh
# From the repository root:
make chirper

# Or standalone via git-backed packages:
cd benchmarks/chirper
../../artisan package:sync
../../artisan build
DB_CONNECTION=mysql DB_HOST=127.0.0.1 DB_DATABASE=chirper DB_USERNAME=root DB_PASSWORD=secretpass \
  ./build/app migrate
DB_CONNECTION=mysql DB_HOST=127.0.0.1 DB_DATABASE=chirper DB_USERNAME=root DB_PASSWORD=secretpass \
  ./build/app serve
```
