# Asmvel Realistic Full-Stack Benchmark (CRUD + Uploads + JSON-RPC 2.0 + HTTP/2 gRPC)

A realistic multi-protocol Laravel-style backend built in modular x86-64 assembly (`packages = core crypto http database validation rpc console`), backed by **MySQL 8.4**, measuring every major workload a production web application handles:

- **`GET /api/v1/posts`** — paginated JSON feed (`per_page=20`) with batched `IN (...)` eager-loaded `author`
- **`GET /api/v1/posts/{id}`** — single post JSON with eager-loaded `author`
- **`POST /api/v1/posts`** — JSON validation (`title:required|string|max:255;body:required|string|max:10000`) + MySQL `INSERT` (`201 Created`)
- **`PUT /api/v1/posts/{id}`** — JSON validation + MySQL `UPDATE` (`200 OK`)
- **`DELETE /api/v1/posts/{id}`** — MySQL `DELETE` (`204 No Content`)
- **`POST /api/v1/uploads`** — real 4 KiB `multipart/form-data` binary file upload + SHA-NI SHA-256 digest + disk write (`201 Created`)
- **`POST /rpc`** — JSON-RPC 2.0 (`posts.get`, `posts.ping`) backed by MySQL 8.4
- **`serve:grpc` (`:50051`)** — native RFC 9113 HTTP/2 (`h2c`) + RFC 7541 HPACK/Huffman + Protobuf v3 gRPC (`realistic.PostService/GetPost` MySQL `JOIN authors`), verified and benchmarked with `k6/net/grpc`

## Results (1 vCPU / 4 GiB Docker, Dedicated MySQL 8.4, k6)

| Workload (1 vCPU / 4 GiB) | Peak Zero-Fail RPS | Peak p50 / p95 / p99 | Total Requests / Checks | Failures | Peak RAM | Peak CPU | Stripped Binary |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Full-Stack REST CRUD + 4 KiB Uploads + JSON-RPC 2.0** | **5,887.5 RPS** | **0.94 / 3.50 / 5.75 ms** | 237,890 / 237,890 (100%) | **0** | **11.6 MiB** | 77.0% | **141 KiB** |
| **Native HTTP/2 (`h2c`) gRPC + Protobuf (MySQL JOIN)** | **7,823.8 RPS** *(ramped to 10k/s)* | **0.23 / 0.51 / 0.92 ms** | 229,150 RPCs / 458,300 checks (100%) | **0** | **35.3 MiB** | 86.1% | **141 KiB** |

### Traffic mix (Full-Stack HTTP)
- 35% `GET /api/v1/posts` (paginated JSON + eager-loaded author)
- 20% `GET /api/v1/posts/{id}` (single resource + eager-loaded author)
- 15% Full `POST -> PUT -> DELETE` validated MySQL write lifecycle (3 HTTP requests per iteration)
- 15% `POST /api/v1/uploads` (4 KiB binary multipart upload + SHA-256 + disk write)
- 15% `POST /rpc` (JSON-RPC 2.0 `posts.get` querying MySQL)
