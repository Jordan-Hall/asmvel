# `asmvel/surreal` — Native Pure-Assembly SurrealDB v2, v3 & v4 SDK

Full-featured SurrealDB client in **100% pure x86-64 assembly** supporting **SurrealDB v2, v3, and v4** over HTTP/1.1 + OpenSSL 3.5 TLS 1.3, binary **CBOR v2** (`application/cbor`), **GraphQL**, **`DEFINE API`**, client-side transactions, and multi-tenant clusters (zero `.env` lock-in).

## Full Feature Matrix (v2 + v3 + v4)

| Feature | Versions | API / Macro |
| :--- | :--- | :--- |
| **CBOR v2 Binary Wire Codec** | v3, v4 | `av_cbor2_write_datetime_v4` (Tag 12), `av_cbor2_write_duration_v4` (Tag 14), `av_cbor2_write_thing_v4` (Tag 8), `av_cbor2_validate_v4_tags` (rejects deprecated Tags 0/9/13), `av_surreal_rpc_cbor2` |
| **GraphQL Queries &amp; Mutations** | v3, v4 | `surreal_graphql "{ posts { id title } }", "{\"limit\":10}"` (`POST /graphql`) |
| **Custom `DEFINE API` Endpoints** | v3, v4 | `surreal_api "GET", "/v1/orders"` (`/api/<ns>/<db>/<endpoint>`) |
| **Client-Side Interactive Transactions** | v3, v4 | `surreal_begin`, `surreal_commit r12`, `surreal_cancel r12` |
| **Startup Readiness &amp; Export/Import** | v2, v3, v4 | `surreal_ready` (`GET /ready`), `av_surreal_export`, `av_surreal_import` |
| **Document CRUD &amp; RFC 6902 Patch** | v2, v3, v4 | `surreal_select`, `surreal_create`, `surreal_insert`, `surreal_update`, `surreal_merge`, `surreal_patch`, `surreal_upsert`, `surreal_delete` |
| **Graph, Vector HNSW &amp; BM25 FTS** | v2, v3, v4 | `surreal_relate`, `surreal_traverse`, `surreal_vector_search`, `surreal_fts`, `surreal_live`, `surreal_kill` |
| **Multi-Tenant / Multi-Cluster** | v2, v3, v4 | `surreal_register`, `surreal_use_conn`, `surreal_protocol 4` (zero `.env` required) |
| **v4 Native Postgres &amp; MySQL Wire** | v4 | Works directly with `db_register "surreal_pg", "pgsql", "postgres://..."` or `"mysql"` |

## Quick Example

```asm
.include "asmvel.inc"

surreal_protocol 4
surreal_register "eu_prod", "https://eu.surreal.cloud:443", "acme", "prod", "eyJ..."
surreal_use_conn "eu_prod"

# v3/v4 GraphQL + DEFINE API + Client-Side Transactions + Graph + Vector KNN
surreal_ready
surreal_graphql "{ posts { id title } }", "{\"limit\":10}"
surreal_api     "GET", "/v1/custom-report"
surreal_begin
surreal_relate        "person:alice", "follows", "person:bob", "{\"since\":2026}"
surreal_vector_search "docs", "embedding", "[0.1,0.9,0.2]", 5, "cosine"
surreal_fts           "articles", "body", "assembly"
```
