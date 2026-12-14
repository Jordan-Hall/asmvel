# `asmvel/surreal`

Full, 100% pure-assembly **SurrealDB v2 SDK** for Asmvel — zero C, zero external SDKs. Connects over HTTP/1.1 or HTTPS (TLS 1.3 via `asmvel/tls`) and supports every SurrealDB capability:

- **Full CRUD & Document Ops:** `select`, `create`, `insert`, `update`, `merge`, `patch` (RFC 6902 JSON Patch), `upsert`, `delete`
- **Full SurrealQL & Transactions:** `query`, `BEGIN/COMMIT/CANCEL TRANSACTION`, `DEFINE TABLE/FIELD/INDEX/EVENT/ACCESS`, session variables (`let` / `unset`)
- **Graph Database:** `av_surreal_relate` (`RELATE in->edge->out CONTENT {...}`) and `av_surreal_traverse` (`SELECT ->follows->person.name FROM person:alice`)
- **Vector Search (AI / Embeddings):** `av_surreal_vector_search` (`HNSW` / `MTREE` `<|K,COSINE|>` / `EUCLIDEAN` / `DOT`)
- **Full-Text Search (BM25):** `av_surreal_fts` (`WHERE col @@ 'query'`)
- **Live Queries:** `av_surreal_live` (`LIVE SELECT * FROM table`) & `av_surreal_kill` (`KILL <uuid>`)
- **Auth & Namespaces:** `use(ns, db)`, `signin`, `signup`, `authenticate(jwt)`, `invalidate`, `info`, `version`, `health`

## Install & Configure

```bash
anvil package:add surreal
```

Add to `.env`:

```ini
SURREAL_URL=http://127.0.0.1:8000
SURREAL_NS=app
SURREAL_DB=main
SURREAL_USER=root
SURREAL_PASS=root
```

## Quick Start with Ergonomic Macros

```asm
.include "asmvel.inc"

controller_fn GraphController_index
    surreal_use    "app", "main"
    surreal_create "person:alice", "{\"name\":\"Alice\",\"role\":\"engineer\"}"
    surreal_relate "person:alice", "follows", "person:bob", "{\"since\":2026}"
    surreal_vector_search "docs", "embedding", "[0.12,0.88,0.41]", 5, "cosine"

    # rax = JSON response ptr, rdx = len
    mov r12, rax
    mov r13, rdx
    respond_json
    mov rdi, r12
    mov rsi, r13
    call av_out
end_fn
```
