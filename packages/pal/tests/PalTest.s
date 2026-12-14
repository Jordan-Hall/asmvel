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

.weak av_iouring_available
.weak av_iouring_init
.weak av_iouring_close

test_case "Package/PAL", "Linux io_uring runtime probe returns 0 or 1 cleanly without crashing", test_pkg_pal_iouring_probe
test_fn test_pkg_pal_iouring_probe
    mov rax, [rip + av_iouring_available@GOTPCREL]
    test rax, rax
    jz 9f
    call rax
    mov r12, rax
    cmp r12, 1
    setbe bl
    movzx rbx, bl
    assert_eq rbx, 1, "av_iouring_available must return 0 or 1"
    test r12, r12
    jz 9f
    mov edi, 16
    call av_iouring_init
    test rax, rax
    js 9f
    call av_iouring_close
9:
end_fn
