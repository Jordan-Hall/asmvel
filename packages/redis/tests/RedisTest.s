# ============================================================================
#  packages/redis/tests/RedisTest.s
#  Unit tests for asmvel/redis (key prefixing & namespace isolation)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Redis", "av_redis_key namespaces keys with prefix cleanly in arena", test_pkg_redis_key
test_fn test_pkg_redis_key
    strlit rdi, rsi, "session:42"
    cstr rdx, "cache:"
    call av_redis_key
    assert_ne rax, 0, "av_redis_key must return non-null slice"
    assert_contains rax, rdx, "cache:session:42", "av_redis_key must contain subprefix and key"
end_fn
