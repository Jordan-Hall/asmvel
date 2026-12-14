# ============================================================================
#  packages/testing/tests/TestingTest.s
#  Self-tests for asmvel/testing assertion macros
# ============================================================================
.include "asmvel.inc"

test_case "Package/Testing", "assert_eq, assert_ne, assert_str_eq, and assert_contains pass accurately", test_pkg_testing_assertions
test_fn test_pkg_testing_assertions
    mov rax, 42
    assert_eq rax, 42, "42 must equal 42"
    assert_ne rax, 99, "42 must not equal 99"
    strlit r12, r13, "asmvel-pure-assembly"
    assert_str_eq r12, r13, "asmvel-pure-assembly", "exact string match must pass"
    assert_contains r12, r13, "pure-assembly", "substring match must pass"
end_fn
