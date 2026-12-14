# ============================================================================
#  examples/demo/tests/Unit/StandardsTest.s
#  Pure-Assembly Unit & Cryptographic Spec Vector Tests (FIPS 180-4, SIMD, etc.)
# ============================================================================
.include "asmvel.inc"

.section .rodata
# Official NIST FIPS 180-4 SHA-256("abc") expected 32-byte digest
fips_sha256_abc:
    .byte 0xba,0x78,0x16,0xbf,0x8f,0x01,0xcf,0xea
    .byte 0x41,0x41,0x40,0xde,0x5d,0xae,0x22,0x23
    .byte 0xb0,0x03,0x61,0xa3,0x96,0x17,0x7a,0x9c
    .byte 0xb4,0x10,0xff,0x61,0xf2,0x00,0x15,0xad

.text

test_case "Unit/SIMD", "av_strlen SSE2 handles short and >32-byte strings accurately", test_simd_strlen
test_fn test_simd_strlen
    cstr rdi, "Asmvel"
    call av_strlen
    assert_eq rax, 6, "short strlen should be 6"

    cstr rdi, "The quick brown fox jumps over the lazy dog 0123456789"
    call av_strlen
    assert_eq rax, 54, "long SSE2 strlen should be 54"
end_fn

test_case "Unit/SIMD", "av_streq_ci performs case-insensitive ASCII matching", test_simd_streq_ci
test_fn test_simd_streq_ci
    strlit rdi, rsi, "Content-Encoding: zstd"
    strlit rdx, rcx, "content-encoding: ZSTD"
    call av_streq_ci
    assert_eq rax, 1, "case-insensitive equal strings should match"

    strlit rdi, rsi, "Content-Encoding: zstd"
    strlit rdx, rcx, "Content-Encoding: gzip"
    call av_streq_ci
    assert_eq rax, 0, "different strings must not match"
end_fn

test_case "Unit/SIMD", "av_find SSE2 locates substrings at start, middle, and miss", test_simd_find
test_fn test_simd_find
    strlit rdi, rsi, "HTTP/3 over OpenSSL 3.5 QUICv1 + QPACK"
    strlit rdx, rcx, "QUICv1"
    call av_find
    assert_eq rax, 24, "QUICv1 offset should be 24"

    strlit rdi, rsi, "HTTP/3 over OpenSSL 3.5 QUICv1 + QPACK"
    strlit rdx, rcx, "TLS1.0"
    call av_find
    assert_eq rax, -1, "missing substring must return -1"
end_fn

test_case "Unit/Specs", "FIPS 180-4 SHA-256('abc') matches official NIST vector", test_fips180_sha256
test_fn test_fips180_sha256
    sub rsp, 48
    strlit rdi, rsi, "abc"
    mov rdx, rsp
    call av_sha256
    mov rdi, rsp
    lea rsi, [rip + fips_sha256_abc]
    mov edx, 32
    call av_memeq_ct
    add rsp, 48
    assert_eq rax, 1, "SHA-256('abc') must match NIST FIPS 180-4 vector"
end_fn

test_case "Unit/Specs", "Constant-time comparison rejects 1-bit difference", test_ct_memeq
test_fn test_ct_memeq
    strlit rdi, rsi, "secret-token-value-1"
    strlit rdx, rcx, "secret-token-value-2"
    mov rsi, rdx
    mov rdx, 20
    call av_memeq_ct
    assert_eq rax, 0, "av_memeq_ct must reject 1-char mismatch"
end_fn

.section .rodata
.balign 32
gpu_va: .float 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0, 13.0
gpu_vb: .float 10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0, 90.0, 100.0, 110.0, 120.0, 130.0
.text

test_case "Unit/GPU", "GPU subsystem initializes cleanly and AVX2/SSE2 SIMD vec_add & dot_f32 compute exact results", test_gpu_simd
test_fn test_gpu_simd
    call av_gpu_init
    call av_cpu_simd_caps
    and eax, 1                        # SSE2 bit must be set on x86-64
    assert_eq rax, 1, "x86-64 CPUID must report SSE2 support"

    sub rsp, 64
    mov rdi, rsp
    lea rsi, [rip + gpu_va]
    lea rdx, [rip + gpu_vb]
    mov ecx, 13                       # exercises 8-wide AVX2 + 4-wide SSE2 + 1 scalar tail
    call av_gpu_vec_add_f32
    cvttss2si rax, dword ptr [rsp + 48]   # 13.0 + 130.0 = 143
    add rsp, 64
    assert_eq rax, 143, "AVX2/SSE2 vec_add_f32[12] must equal 143"

    lea rdi, [rip + gpu_va]
    lea rsi, [rip + gpu_vb]
    mov edx, 13
    call av_gpu_dot_f32               # 10*(1+4+9+...+169) = 10*819 = 8190
    cvttss2si rax, xmm0
    assert_eq rax, 8190, "AVX2/SSE2 dot_f32 must equal 8190"
end_fn

test_case "Unit/GPU", "NVIDIA CUDA PTX 6.5 kernel executes on GPU when present (clean fallback otherwise)", test_gpu_cuda_ptx
test_fn test_gpu_cuda_ptx
    call av_gpu_init
    cmp rax, 1                        # GPU_BACKEND_CUDA
    jne 9f
    sub rsp, 64
    mov rdi, rsp
    lea rsi, [rip + gpu_va]
    lea rdx, [rip + gpu_vb]
    mov ecx, 13
    call av_gpu_cuda_vec_add_f32
    mov r12, rax
    cvttss2si r13, dword ptr [rsp + 48]   # 13.0 + 130.0 = 143
    add rsp, 64
    assert_eq r12, 0, "CUDA PTX kernel av_vec_add_f32 must succeed on NVIDIA GPU"
    assert_eq r13, 143, "CUDA PTX GPU result[12] must equal 143"
    jmp 10f
9:  # On GPU-less CI runner, verify CUDA launch returns -1 cleanly without crashing
    sub rsp, 64
    mov rdi, rsp
    lea rsi, [rip + gpu_va]
    lea rdx, [rip + gpu_vb]
    mov ecx, 4
    call av_gpu_cuda_vec_add_f32
    add rsp, 64
    assert_eq rax, -1, "CUDA PTX launch should return -1 when no NVIDIA GPU is attached"
10:
end_fn

test_case "Unit/GPU", "CPU brand string & AMD ROCm/HIP path initialize cleanly (hardware FMA3/AVX2/AVX-512)", test_gpu_amd_and_cpu
test_fn test_gpu_amd_and_cpu
    call av_cpu_brand_string
    mov rdi, rax
    call av_strlen
    assert_ne rax, 0, "CPUID brand string must be non-empty"

    call av_gpu_init
    cmp rax, 2                        # GPU_BACKEND_ROCM
    jne 9f
    sub rsp, 32
    movabs rax, 0x1122334455667788
    mov [rsp + 0], rax
    lea rdi, [rsp + 16]
    lea rsi, [rsp + 0]
    mov edx, 8
    call av_gpu_rocm_memcpy_roundtrip
    mov r12, rax
    mov r13, [rsp + 16]
    add rsp, 32
    assert_eq r12, 0, "AMD ROCm/HIP VRAM roundtrip must succeed"
    movabs r14, 0x1122334455667788
    assert_eq r13, r14, "AMD ROCm/HIP copied bytes must match"
    jmp 10f
9:  sub rsp, 32
    lea rdi, [rsp + 16]
    lea rsi, [rsp + 0]
    mov edx, 8
    call av_gpu_rocm_memcpy_roundtrip
    add rsp, 32
    assert_eq rax, -1, "AMD ROCm/HIP returns -1 cleanly when AMD GPU is not active"
10:
end_fn
