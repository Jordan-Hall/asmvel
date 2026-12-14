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
