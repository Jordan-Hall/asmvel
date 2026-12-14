# ============================================================================
#  packages/validation/tests/ValidationTest.s
#  Unit tests for asmvel/validation (numeric parsing & rule primitives)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Validation", "av_is_numeric accepts valid signed decimals and rejects non-numbers", test_pkg_validation_numeric
test_fn test_pkg_validation_numeric
    strlit rdi, rsi, "-42.5"
    call av_is_numeric
    assert_eq rax, 1, "-42.5 must pass av_is_numeric"

    strlit rdi, rsi, "12345"
    call av_is_numeric
    assert_eq rax, 1, "12345 must pass av_is_numeric"

    strlit rdi, rsi, "12abc"
    call av_is_numeric
    assert_eq rax, 0, "12abc must fail av_is_numeric"

    strlit rdi, rsi, ""
    call av_is_numeric
    assert_eq rax, 0, "empty string must fail av_is_numeric"
end_fn
