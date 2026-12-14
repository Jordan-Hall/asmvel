# ============================================================================
#  packages/auth/tests/AuthTest.s
#  Unit tests for asmvel/auth (Gate policy registry & authorization)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Auth", "av_gate_count returns registered gate count cleanly", test_pkg_auth_gates
test_fn test_pkg_auth_gates
    call av_gate_count
    # Valid non-negative count (0 in standalone package mode, >=1 in apps with gates)
    cmp rax, 0
    setge al
    movzx eax, al
    assert_eq rax, 1, "av_gate_count must return non-negative count"
end_fn
