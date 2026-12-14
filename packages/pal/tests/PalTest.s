# ============================================================================
#  packages/pal/tests/PalTest.s
#  Unit tests for asmvel/pal (monotonic clock & OS cryptographic randomness)
# ============================================================================
.include "asmvel.inc"

test_case "Package/PAL", "av_pal_clock_ns is monotonic and av_pal_random fills entropy bytes", test_pkg_pal_clock_and_rng
test_fn test_pkg_pal_clock_and_rng
    call av_pal_clock_ns
    mov r12, rax
    assert_ne r12, 0, "av_pal_clock_ns must return non-zero timestamp"

    call av_pal_clock_ns
    cmp rax, r12
    setae bl
    movzx rbx, bl
    assert_eq rbx, 1, "second av_pal_clock_ns reading must be >= first"

    sub rsp, 32
    mov qword ptr [rsp + 0], 0
    mov qword ptr [rsp + 8], 0
    mov rdi, rsp
    mov esi, 16
    call av_pal_random
    mov r13, [rsp + 0]
    or  r13, [rsp + 8]
    add rsp, 32
    assert_ne r13, 0, "16 random OS CSPRNG bytes should not all be zero"
end_fn
