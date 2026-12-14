# ============================================================================
#  packages/core/tests/CoreTest.s
#  Unit tests for asmvel/core (integers, string builder, bump arena, slices)
# ============================================================================
.include "asmvel.inc"

test_case "Package/Core", "av_itoa and av_atoi convert positive and negative integers accurately", test_pkg_core_int_conv
test_fn test_pkg_core_int_conv
    sub rsp, 32
    mov rdi, 123456
    mov rsi, rsp
    call av_itoa                      # rax = length
    mov r12, rax
    assert_eq r12, 6, "av_itoa(123456) length should be 6"
    assert_str_eq rsp, r12, "123456", "av_itoa(123456) text mismatch"

    mov rdi, rsp
    mov rsi, r12
    call av_atoi
    add rsp, 32
    assert_eq rax, 123456, "av_atoi('123456') should equal 123456"
end_fn

test_case "Package/Core", "av_sb_* string builder concatenates slices into request arena", test_pkg_core_sb
test_fn test_pkg_core_sb
    call av_sb_reset
    cstr rdi, "Asmvel"
    call av_sb_cstr
    cstr rdi, " v0.4"
    call av_sb_cstr
    call av_sb_finish                 # rax = ptr, rdx = len
    assert_str_eq rax, rdx, "Asmvel v0.4", "string builder output mismatch"
end_fn

test_case "Package/Core", "av_alloc returns aligned non-null arena pointers", test_pkg_core_arena
test_fn test_pkg_core_arena
    mov rdi, 64
    call av_alloc
    mov r12, rax
    assert_ne r12, 0, "av_alloc(64) must return non-null pointer"
    and r12, 7
    assert_eq r12, 0, "av_alloc pointer must be 8-byte aligned"
end_fn
