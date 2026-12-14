# ============================================================================
#  packages/surreal/tests/SurrealTest.s
#  Pure-assembly unit tests for asmvel/surreal (RPC v2, Record IDs, Graph
#  RELATE, Vector KNN HNSW/MTREE, BM25 FTS, Namespace/Auth state)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Surreal", "av_surreal_thing formats SurrealDB record IDs cleanly", test_pkg_surreal_thing
test_fn test_pkg_surreal_thing
    cstr rdi, "person"
    cstr rsi, "alice"
    call av_surreal_thing
    assert_str_eq rax, rdx, "person:alice", "av_surreal_thing must emit table:id"
end_fn

test_case "Package/Surreal", "av_surreal_rpc_build emits valid SurrealDB JSON-RPC 2.0 envelopes", test_pkg_surreal_rpc
test_fn test_pkg_surreal_rpc
    cstr rdi, "patch"
    cstr rsi, "[\"users:alice\",[{\"op\":\"replace\",\"path\":\"/role\",\"value\":\"admin\"}]]"
    call av_surreal_rpc_build
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "\"method\":\"patch\"", "RPC envelope must contain method"
    assert_contains r12, r13, "\"users:alice\"", "RPC envelope must contain target record"
    assert_contains r12, r13, "\"op\":\"replace\"", "RPC envelope must contain RFC 6902 patch op"
end_fn

test_case "Package/Surreal", "Graph RELATE, Vector HNSW KNN & BM25 FTS builders emit exact SurrealQL", test_pkg_surreal_graph_vector
test_fn test_pkg_surreal_graph_vector
    # 1) Graph RELATE
    cstr rdi, "person:alice"
    cstr rsi, "follows"
    cstr rdx, "person:bob"
    cstr rcx, "{\"since\":2026}"
    call av_surreal_relate_sql
    assert_str_eq rax, rdx, "RELATE person:alice->follows->person:bob CONTENT {\"since\":2026};", "Graph RELATE SQL must match exact SurrealQL syntax"

    # 2) Vector KNN search (HNSW/MTREE)
    cstr rdi, "docs"
    cstr rsi, "embedding"
    cstr rdx, "[0.1,0.9,0.2]"
    mov ecx, 5
    cstr r8, "cosine"
    call av_surreal_vector_sql
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "vector::distance::cosine(embedding, [0.1,0.9,0.2])", "Vector query must compute cosine distance"
    assert_contains r12, r13, "<|5,cosine|>", "Vector query must use SurrealDB KNN operator"

    # 3) BM25 Full-Text Search
    cstr rdi, "articles"
    cstr rsi, "body"
    cstr rdx, "assembly"
    call av_surreal_fts_sql
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "search::score(1)", "FTS query must include BM25 score"
    assert_contains r12, r13, "@1@ 'assembly'", "FTS query must use SurrealDB @@ operator"

    # 4) Namespace & auth token setters + dynamic multi-connection registry (no .env!)
    surreal_use "prod", "analytics"
    cstr rdi, "eyJhbGciOiJIUzI1NiJ9.test"
    call av_surreal_authenticate
    assert_eq rax, 0, "av_surreal_authenticate must return 0"
    call av_surreal_invalidate
    assert_eq rax, 0, "av_surreal_invalidate must return 0"

    surreal_register "tenant_eu", "https://eu.surreal.cloud:443", "acme_eu", "prod", "tok_eu"
    assert_eq rax, 0, "surreal_register tenant_eu must succeed"
    surreal_register "tenant_us", "http://127.0.0.1:8000", "acme_us", "prod", "tok_us"
    assert_eq rax, 0, "surreal_register tenant_us must succeed"
    surreal_use_conn "tenant_eu"
    assert_eq rax, 0, "surreal_use_conn tenant_eu must succeed"
    surreal_use_conn "tenant_us"
    assert_eq rax, 0, "surreal_use_conn tenant_us must succeed"
    cstr rdi, "nonexistent_conn"
    call av_surreal_use_conn
    assert_eq rax, -1, "unknown SurrealDB connection must return -1"
end_fn

test_case "Package/Surreal", "SurrealDB v3/v4 CBOR v2 codec, strict v4 Tags (8/12/14 vs 0/9/13), GraphQL & DEFINE API", test_pkg_surreal_v3_v4
test_fn test_pkg_surreal_v3_v4
    # 1) Protocol version negotiation (v2 / v3 / v4)
    surreal_protocol 4
    assert_eq rax, 0, "surreal_protocol 4 must succeed"
    call av_surreal_protocol_version
    assert_eq rax, 4, "active SurrealDB protocol must be v4"

    # 2) SurrealDB v4 CBOR v2 Datetime (Tag 12 = 0xCC) & strict tag validation
    sub rsp, 128
    mov rdi, rsp
    mov rsi, 1797200000
    mov edx, 500000000
    call av_cbor2_write_datetime_v4
    assert_true rax, "av_cbor2_write_datetime_v4 must emit non-empty CBOR v2 bytes"
    movzx ecx, byte ptr [rsp]
    assert_eq rcx, 0xCC, "SurrealDB v4 Datetime must start with CBOR Tag 12 (0xCC)"
    mov rdi, rsp
    mov rsi, rax
    call av_cbor2_validate_v4_tags
    assert_eq rax, 1, "SurrealDB v4 Tag 12 datetime must pass strict v4 tag validator"

    # 3) SurrealDB v4 CBOR v2 Duration (Tag 14 = 0xCE)
    mov rdi, rsp
    mov rsi, 3600
    xor edx, edx
    call av_cbor2_write_duration_v4
    movzx ecx, byte ptr [rsp]
    assert_eq rcx, 0xCE, "SurrealDB v4 Duration must start with CBOR Tag 14 (0xCE)"
    mov rdi, rsp
    mov rsi, rax
    call av_cbor2_validate_v4_tags
    assert_eq rax, 1, "SurrealDB v4 Tag 14 duration must pass strict v4 tag validator"

    # 4) Reject deprecated v2/v3 CBOR Tags 0 (0xC0), 9 (0xC9), 13 (0xCD) in v4!
    mov byte ptr [rsp], 0xC0          # deprecated Tag 0
    mov rdi, rsp
    mov esi, 1
    call av_cbor2_validate_v4_tags
    assert_eq rax, 0, "SurrealDB v4 validator must REJECT deprecated Tag 0"
    mov byte ptr [rsp], 0xCD          # deprecated Tag 13
    mov rdi, rsp
    mov esi, 1
    call av_cbor2_validate_v4_tags
    assert_eq rax, 0, "SurrealDB v4 validator must REJECT deprecated Tag 13"

    # 5) RecordId Tag 8 (0xC8) & CBOR v2 binary RPC envelope
    mov rdi, rsp
    cstr rsi, "person"
    cstr rdx, "alice"
    call av_cbor2_write_thing_v4
    movzx ecx, byte ptr [rsp]
    assert_eq rcx, 0xC8, "SurrealDB RecordId must start with CBOR Tag 8 (0xC8)"

    mov rdi, rsp
    mov esi, 1
    cstr rdx, "begin"
    call av_cbor2_build_rpc
    movzx ecx, byte ptr [rsp]
    assert_eq rcx, 0xA2, "CBOR v2 RPC envelope must be a 2-key map (0xA2)"
    add rsp, 128

    # 6) SurrealDB v3/v4 GraphQL payload & DEFINE API route builder
    cstr rdi, "{ posts { id title } }"
    cstr rsi, "{\"limit\":10}"
    call av_surreal_graphql_body
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "\"query\":\"{ posts { id title } }\"", "GraphQL body must contain query"
    assert_contains r12, r13, "\"variables\":{\"limit\":10}", "GraphQL body must contain variables"

    surreal_use "acme", "prod"
    cstr rdi, "/v1/orders"
    call av_surreal_api_path
    assert_str_eq rax, rdx, "/api/acme/prod/v1/orders", "DEFINE API path must resolve /api/<ns>/<db>/<endpoint>"
end_fn
