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

test_case "Package/Database", "multi-tenant db_register & db_use isolate multiple SQLite DBs without .env", test_pkg_db_multitenant
test_fn test_pkg_db_multitenant
    # Register two completely separate tenant databases dynamically at runtime (zero .env!)
    db_register "tenant_alpha", "sqlite", "/tmp/asmvel_tenant_alpha.sqlite"
    assert_eq rax, 0, "db_register tenant_alpha must succeed"
    db_register "tenant_beta", "sqlite", "/tmp/asmvel_tenant_beta.sqlite"
    assert_eq rax, 0, "db_register tenant_beta must succeed"

    # Write into tenant_alpha
    db_use "tenant_alpha"
    assert_eq rax, 0, "db_use tenant_alpha must succeed"
    cstr rdi, "CREATE TABLE IF NOT EXISTS orgs (name TEXT); DELETE FROM orgs; INSERT INTO orgs VALUES ('Alpha Corp')"
    call av_db_exec
    assert_eq rax, 0, "tenant_alpha insert must succeed"

    # Switch to tenant_beta and write different data
    db_use "tenant_beta"
    assert_eq rax, 0, "db_use tenant_beta must succeed"
    cstr rdi, "CREATE TABLE IF NOT EXISTS orgs (name TEXT); DELETE FROM orgs; INSERT INTO orgs VALUES ('Beta Labs')"
    call av_db_exec
    assert_eq rax, 0, "tenant_beta insert must succeed"

    # Verify tenant_alpha still returns ONLY Alpha Corp (cached handle O(1) swap!)
    db_use "tenant_alpha"
    call av_out_reset
    db_raw_json "SELECT name FROM orgs"
    assert_eq rax, 1, "tenant_alpha must have exactly 1 row"
    lea r12, [rip + av_out_buf]
    mov r13, [rip + av_out_len]
    assert_contains r12, r13, "Alpha Corp", "tenant_alpha must isolate Alpha Corp"

    # Verify tenant_beta returns ONLY Beta Labs
    db_use "tenant_beta"
    call av_out_reset
    db_raw_json "SELECT name FROM orgs"
    assert_eq rax, 1, "tenant_beta must have exactly 1 row"
    lea r12, [rip + av_out_buf]
    mov r13, [rip + av_out_len]
    assert_contains r12, r13, "Beta Labs", "tenant_beta must isolate Beta Labs"

    # Restore default connection cleanly
    db_use "default"
    assert_eq rax, 0, "db_use default must succeed"
end_fn

test_case "Package/Database", "MySQL & PostgreSQL prepared statement caches reset & expose hit counters cleanly", test_pkg_db_stmt_caches
test_fn test_pkg_db_stmt_caches
    call av_mysql_stmt_cache_reset
    call av_mysql_stmt_cache_hits
    assert_eq rax, 0, "MySQL prepared statement cache hits must start at 0"
    call av_pgsql_stmt_cache_reset
    call av_pgsql_stmt_cache_hits
    assert_eq rax, 0, "PostgreSQL named statement cache hits must start at 0"
end_fn
