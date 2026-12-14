# ============================================================================
#  packages/gpu/tests/GpuTest.s
#  Unit tests for asmvel/gpu (CPU brand, SIMD caps, FMA3/AVX2/SSE2 vector add)
# ============================================================================
.include "asmvel.inc"

.section .rodata
.balign 16
pkg_gpu_a: .float 1.5, 2.5, 3.5, 4.5
pkg_gpu_b: .float 0.5, 1.5, 2.5, 3.5

.bss
.balign 16
pkg_gpu_out: .skip 16

.text
test_case "Package/GPU", "CPU brand string, SIMD flags, and av_gpu_vec_add_f32 compute exact floats", test_pkg_gpu_simd
test_fn test_pkg_gpu_simd
    call av_cpu_brand_string
    mov rdi, rax
    call av_strlen
    assert_ne rax, 0, "av_cpu_brand_string must return non-empty CPU model"

    call av_cpu_simd_caps
    and rax, 1
    assert_eq rax, 1, "x86-64 CPU must report SSE2 capability"

    lea rdi, [rip + pkg_gpu_out]
    lea rsi, [rip + pkg_gpu_a]
    lea rdx, [rip + pkg_gpu_b]
    mov ecx, 4
    call av_gpu_vec_add_f32

    mov eax, [rip + pkg_gpu_out]
    assert_eq rax, 0x40000000, "1.5f + 0.5f must equal 2.0f"
    mov eax, [rip + pkg_gpu_out + 12]
    assert_eq rax, 0x41000000, "4.5f + 3.5f must equal 8.0f"
end_fn
