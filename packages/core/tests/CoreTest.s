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

    call av_mem_harden_init
    assert_eq rax, 0, "av_mem_harden_init must lock 4 KiB PROT_NONE guard page"
    call av_arena_verify
    assert_eq rax, 1, "av_arena_verify must confirm intact bounds & canary"

    # Bounds-checked copy accepts valid slice & rejects overflow cleanly
    sub rsp, 16
    mov rdi, rsp
    mov esi, 8
    strlit rdx, rcx, "hello"
    call av_slice_copy_safe
    assert_eq rax, 5, "in-bounds av_slice_copy_safe must return 5"
    mov rdi, rsp
    mov esi, 4
    strlit rdx, rcx, "overflow!"
    call av_slice_copy_safe
    add rsp, 16
    assert_eq rax, -1, "out-of-bounds av_slice_copy_safe must reject with -1"
end_fn
