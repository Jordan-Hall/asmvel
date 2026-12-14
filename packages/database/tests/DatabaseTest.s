# ============================================================================
#  packages/database/tests/DatabaseTest.s
#  Unit tests for asmvel/database (driver detection, savepoints, native CTE +
#  JSON1 json_extract, and av_db_raw_json direct JSON streaming)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Database", "av_db_driver, nested savepoints, CTE/JSON1 & db_raw_json work cleanly", test_pkg_db_sqlite
test_fn test_pkg_db_sqlite
    call av_db_driver
    assert_eq rax, 0, "default DB driver must be SQLite (0)"

    cstr rdi, "CREATE TABLE IF NOT EXISTS _unit_kv (k TEXT PRIMARY KEY, meta TEXT NOT NULL)"
    call av_db_exec
    assert_eq rax, 0, "CREATE TABLE must succeed"

    # Test nested savepoint + rollback + release
    db_savepoint "sp_outer"
    cstr rdi, "INSERT OR REPLACE INTO _unit_kv (k, meta) VALUES ('a', '{\"role\":\"admin\",\"score\":99}')"
    call av_db_exec
    db_savepoint "sp_inner"
    cstr rdi, "INSERT OR REPLACE INTO _unit_kv (k, meta) VALUES ('temp', '{\"role\":\"guest\"}')"
    call av_db_exec
    db_rollback_to "sp_inner"
    db_release "sp_outer"

    # Stream native SQLite CTE + JSON1 json_extract straight to JSON via db_raw_json!
    call av_out_reset
    db_raw_json "WITH ranked AS (SELECT k, json_extract(meta, '$.role') AS role, json_extract(meta, '$.score') AS score FROM _unit_kv) SELECT k, role, score FROM ranked"
    assert_eq rax, 1, "CTE + savepoint rollback must leave exactly 1 committed row"

    lea r12, [rip + av_out_buf]
    mov r13, [rip + av_out_len]
    assert_contains r12, r13, "\"role\":\"admin\"", "JSON1 json_extract must project admin role"
    assert_contains r12, r13, "\"score\":99", "JSON1 json_extract must project numeric score 99"

    cstr rdi, "DROP TABLE IF EXISTS _unit_kv"
    call av_db_exec
end_fn
