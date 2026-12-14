# ============================================================================
#  packages/cache/tests/CacheTest.s
#  Unit tests for asmvel/cache (put, get, forget lifecycle)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Cache", "av_cache_put, av_cache_get, and av_cache_forget round-trip values", test_pkg_cache_crud
test_fn test_pkg_cache_crud
    # Ensure cache table exists on fresh SQLite databases
    cstr rdi, "CREATE TABLE IF NOT EXISTS cache (key TEXT PRIMARY KEY, value TEXT NOT NULL, expiration INTEGER NOT NULL)"
    call av_db_exec

    # Store a value with 60s TTL
    strlit rdi, rsi, "unit:cache:greeting"
    strlit rdx, rcx, "hello-from-cache"
    mov r8d, 60
    call av_cache_put

    # Read it back
    strlit rdi, rsi, "unit:cache:greeting"
    call av_cache_get
    assert_str_eq rax, rdx, "hello-from-cache", "av_cache_get must return stored value"

    # Forget it and verify miss
    strlit rdi, rsi, "unit:cache:greeting"
    call av_cache_forget

    strlit rdi, rsi, "unit:cache:greeting"
    call av_cache_get
    assert_eq rax, 0, "av_cache_get must return 0 after av_cache_forget"
end_fn
