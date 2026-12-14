# ============================================================================
#  packages/database/tests/DatabaseTest.s
#  Unit tests for asmvel/database (driver detection & SQL round-trip)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Database", "av_db_driver detects SQLite default and executes SQL DDL/DML cleanly", test_pkg_db_sqlite
test_fn test_pkg_db_sqlite
    call av_db_driver
    assert_eq rax, 0, "default DB driver must be SQLite (0)"

    cstr rdi, "CREATE TABLE IF NOT EXISTS _unit_kv (k TEXT PRIMARY KEY, v TEXT NOT NULL)"
    call av_db_exec
    assert_eq rax, 0, "CREATE TABLE must succeed"

    cstr rdi, "INSERT OR REPLACE INTO _unit_kv (k, v) VALUES ('hello', 'asmvel')"
    call av_db_exec
    assert_eq rax, 0, "INSERT must succeed"

    cstr rdi, "DROP TABLE IF EXISTS _unit_kv"
    call av_db_exec
    assert_eq rax, 0, "DROP TABLE cleanup must succeed"
end_fn
