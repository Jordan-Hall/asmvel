# Asmvel HttpArena Benchmark

Full, non-cheating implementation of the [HttpArena](https://http-arena.com/) (`MDA2AV/HttpArena`) OpenAPI 2.0 specification and `benchmark.proto` gRPC service in modular x86-64 assembly (`packages = pal core crypto tls http database redis rpc console`).

## Implemented Endpoints (Zero Cheating)

- `GET /pipeline` — plain-text pipeline endpoint (`"ok"`)
- `GET /delay/{ms}` — real `SYS_nanosleep` delay + echo
- `GET /baseline11`, `POST /baseline11`, `GET /baseline2` — sums all integer query params (+ trimmed body integer on `POST`)
- `POST /json?k=<k>` — strict RFC 8259 recursive-descent dynamic JSON DOM parser (`app/Json/Dom.s`), UTF-8 & UTF-16 surrogate-pair validator, recursive array reverse + right-rotate by `k % len`, and exact RFC 8259 serializer (**passes official `scripts/validate-json.py` 24/24 including all 188 `JSONTestSuite n_*` rejections, 73 `y_*` round-trips, 35 `i_*` survival tests, 1 MiB payloads, and embedded `\u0000` NUL bytes**)
- `GET /json/{count}?m=<m>` — parses `/data/dataset.json` into structs and computes `total = price * quantity * m` dynamically per request with fresh JSON serialization + native RFC 1952 `gzip`
- `POST /echo` — verbatim binary echo (`application/octet-stream`)
- `GET /static/{filename}` — fresh disk read from `/data/static/` on every request + MIME detection + native `gzip`
- `GET /async-db?min=&max=&limit=` — live PostgreSQL query via Asmvel's pure-asm PostgreSQL wire driver
- `GET/POST/PUT /crud/items`, `GET /crud/items/{id}` — live PostgreSQL + Redis cache-aside (`X-Cache: HIT/MISS`)
- `GET/HEAD/OPTIONS/POST /spec`, `GET/POST /spec/headers`, `POST /parse` — HTTP/1.1 spec endpoints
- `POST /benchmark.BenchmarkService/GetSum` — native RFC 9113 HTTP/2 (`h2c`) gRPC + Protobuf v3 (`SumRequest{a,b}` -> `SumReply{result}`)

## Official HttpArena Harness Validation (`./scripts/validate.sh asmvel`)

Validated directly against the official `MDA2AV/HttpArena` harness (`./scripts/validate.sh asmvel`), covering **12 profiles** (`baseline`, `async`, `latency-1m`, `latency-10k`, `limited-conn`, `uneven-con`, `json`, `json-comp`, `json-tls`, `8gbit`, `static-tls`, `async-db`):

```
=== Results: 95 passed, 0 failed ===
- baseline & async: /pipeline, /baseline11 (GET/POST), /delay/{ms}
- json (scripts/validate-json.py): 24 passed, 0 failed
  - all 188 JSONTestSuite n_* invalid documents rejected with 4xx
  - all 73 JSONTestSuite y_* valid documents round-tripped with array reorder
  - all 35 JSONTestSuite i_* implementation-defined documents survived
- json-comp & json-tls: native RFC 1952 gzip + OpenSSL 3 TLS 1.3 (TLS_AES_256_GCM_SHA384)
- 8gbit: Content-Length & chunked byte-exact binary echo over TLS 1.3 (1B–100KB)
- static-tls: 20 files (13 compressed, 7 skipped) + live disk-replacement check
- async-db: live PostgreSQL container queries
- TLS verdict: pass
```

## 1-vCPU Docker Benchmark Results (`1 vCPU / 4 GiB`, `k6`, 100.00% checks passed)

| Profile | Throughput | Median | p95 | Checks Passed | RAM |
| --- | ---: | ---: | ---: | ---: | ---: |
| `baseline11` (`GET /baseline11?a=123&b=456`) | **78,415 RPS** | 0.30 ms | 1.35 ms | 786,357 / 786,357 | 4.86 MiB |
| `json` (`POST /json?k=3`, RFC 8259 DOM + array reorder) | **57,502 RPS** | 0.38 ms | 1.98 ms | 575,031 / 575,031 | 4.86 MiB |
| `echo-10k` (`POST /echo`, 10 KiB binary) | **32,714 RPS** | 0.56 ms | 3.55 ms | 328,117 / 328,117 | 4.86 MiB |
| `unary-grpc` (`BenchmarkService/GetSum`, HTTP/2 `h2c`) | **18,308 RPS** | 0.29 ms | 1.49 ms | 183,090 / 183,090 | 11.71 MiB |
| `json-comp` (`GET /json/50?m=3` + native gzip) | **5,853 RPS** | 2.19 ms | 74.72 ms | 58,703 / 58,703 | 4.86 MiB |
| `static` (`GET /static/analytics.js`, disk read + gzip) | **4,230 RPS** | 2.45 ms | 84.98 ms | 42,622 / 42,622 | 4.86 MiB |
