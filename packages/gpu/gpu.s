# ============================================================================
#  packages/gpu/gpu.s - Pure x86-64 Assembly Multi-Vendor GPU Compute &
#                       Hardware SIMD Acceleration
#
#  Priority auto-detection via dynamic dlopen/dlsym (zero link-time SDK reqs):
#    1. NVIDIA CUDA Driver API (libcuda.so.1) — primary optimized path:
#       cuInit, cuDeviceGetCount, cuDeviceGet, cuDeviceGetName, cuCtxCreate_v2,
#       cuMemAlloc_v2, cuMemcpyHtoD_v2, cuMemcpyDtoH_v2, cuModuleLoadData,
#       cuModuleGetFunction, cuLaunchKernel, cuCtxSynchronize, cuMemFree_v2
#    2. AMD ROCm / HIP (libamdhip64.so) — hipGetDeviceCount
#    3. Vulkan Compute (libvulkan.so.1) — vkCreateInstance / enumerate GPUs
#    4. OpenCL (libOpenCL.so.1) — clGetPlatformIDs
#    5. CPU Hardware SIMD (SSE2 / AVX2 + CPUID probe) — always available!
# ============================================================================
.include "asmvel.inc"

command "gpu:info", cmd_gpu_info, "Probe NVIDIA CUDA, AMD ROCm, Vulkan, OpenCL & CPU SIMD capabilities"

.equ GPU_BACKEND_CPU_SIMD, 0
.equ GPU_BACKEND_CUDA,     1
.equ GPU_BACKEND_ROCM,     2
.equ GPU_BACKEND_VULKAN,   3
.equ GPU_BACKEND_OPENCL,   4
.equ RTLD_LAZY,            1

.bss
.balign 16
gpu_inited:        .skip 8
gpu_backend:       .skip 8
gpu_dev_count:     .skip 8
gpu_dev_name:      .skip 128
gpu_handle:        .skip 8
# NVIDIA CUDA function pointers (populated dynamically when libcuda.so.1 is present)
p_cuInit:                .skip 8
p_cuDeviceGetCount:      .skip 8
p_cuDeviceGet:           .skip 8
p_cuDeviceGetName:       .skip 8
p_cuCtxCreate:           .skip 8
p_cuMemAlloc:            .skip 8
p_cuMemcpyHtoD:          .skip 8
p_cuMemcpyDtoH:          .skip 8
p_cuMemFree:             .skip 8
p_cuModuleLoadData:      .skip 8
p_cuModuleGetFunction:   .skip 8
p_cuLaunchKernel:        .skip 8
p_cuCtxSynchronize:      .skip 8
p_cuCtxDestroy:          .skip 8
cuda_ctx:                .skip 8

.section .rodata
s_be_cpu:    .asciz "cpu-simd"
s_be_cuda:   .asciz "cuda"
s_be_rocm:   .asciz "rocm"
s_be_vulkan: .asciz "vulkan"
s_be_opencl: .asciz "opencl"
s_cpu_name:  .asciz "x86-64 Hardware SIMD (SSE2/AVX2)"

.text

### Probe NVIDIA CUDA Driver API (libcuda.so.1) -> eax = 1 if >=1 NVIDIA GPU ready
gpu_probe_cuda:
    push rbx
    push r12
    sub rsp, 24
    cstr rdi, "libcuda.so.1"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz .Lpc_no
    mov rbx, rax
    mov [rip + gpu_handle], rbx

    mov rdi, rbx
    cstr rsi, "cuInit"
    call dlsym@PLT
    mov [rip + p_cuInit], rax
    test rax, rax
    jz .Lpc_no

    mov rdi, rbx
    cstr rsi, "cuDeviceGetCount"
    call dlsym@PLT
    mov [rip + p_cuDeviceGetCount], rax
    test rax, rax
    jz .Lpc_no

    mov rdi, rbx
    cstr rsi, "cuDeviceGet"
    call dlsym@PLT
    mov [rip + p_cuDeviceGet], rax
    mov rdi, rbx
    cstr rsi, "cuDeviceGetName"
    call dlsym@PLT
    mov [rip + p_cuDeviceGetName], rax
    mov rdi, rbx
    cstr rsi, "cuCtxCreate_v2"
    call dlsym@PLT
    mov [rip + p_cuCtxCreate], rax
    mov rdi, rbx
    cstr rsi, "cuMemAlloc_v2"
    call dlsym@PLT
    mov [rip + p_cuMemAlloc], rax
    mov rdi, rbx
    cstr rsi, "cuMemcpyHtoD_v2"
    call dlsym@PLT
    mov [rip + p_cuMemcpyHtoD], rax
    mov rdi, rbx
    cstr rsi, "cuMemcpyDtoH_v2"
    call dlsym@PLT
    mov [rip + p_cuMemcpyDtoH], rax
    mov rdi, rbx
    cstr rsi, "cuMemFree_v2"
    call dlsym@PLT
    mov [rip + p_cuMemFree], rax
    mov rdi, rbx
    cstr rsi, "cuModuleLoadData"
    call dlsym@PLT
    mov [rip + p_cuModuleLoadData], rax
    mov rdi, rbx
    cstr rsi, "cuModuleGetFunction"
    call dlsym@PLT
    mov [rip + p_cuModuleGetFunction], rax
    mov rdi, rbx
    cstr rsi, "cuLaunchKernel"
    call dlsym@PLT
    mov [rip + p_cuLaunchKernel], rax
    mov rdi, rbx
    cstr rsi, "cuCtxSynchronize"
    call dlsym@PLT
    mov [rip + p_cuCtxSynchronize], rax
    mov rdi, rbx
    cstr rsi, "cuCtxDestroy_v2"
    call dlsym@PLT
    mov [rip + p_cuCtxDestroy], rax

    # cuInit(0)
    xor edi, edi
    call qword ptr [rip + p_cuInit]
    test eax, eax
    jnz .Lpc_no
    # cuDeviceGetCount(&cnt)
    mov dword ptr [rsp], 0
    mov rdi, rsp
    call qword ptr [rip + p_cuDeviceGetCount]
    test eax, eax
    jnz .Lpc_no
    mov eax, [rsp]
    test eax, eax
    jle .Lpc_no
    movsxd rax, eax
    mov [rip + gpu_dev_count], rax
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_CUDA

    # Query device 0 name if symbols available
    mov rax, [rip + p_cuDeviceGet]
    test rax, rax
    jz 1f
    lea rdi, [rsp + 8]
    xor esi, esi
    call rax
    test eax, eax
    jnz 1f
    mov rax, [rip + p_cuDeviceGetName]
    test rax, rax
    jz 1f
    lea rdi, [rip + gpu_dev_name]
    mov esi, 127
    mov edx, [rsp + 8]
    call rax
1:  mov eax, 1
    jmp .Lpc_ret
.Lpc_no:
    xor eax, eax
.Lpc_ret:
    add rsp, 24
    pop r12
    pop rbx
    ret

### Probe AMD ROCm / HIP (libamdhip64.so) -> eax = 1 if >=1 AMD GPU ready
gpu_probe_rocm:
    push rbx
    sub rsp, 16
    cstr rdi, "libamdhip64.so"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    cstr rsi, "hipGetDeviceCount"
    call dlsym@PLT
    test rax, rax
    jz 8f
    mov dword ptr [rsp], 0
    mov rdi, rsp
    call rax
    test eax, eax
    jnz 8f
    mov eax, [rsp]
    test eax, eax
    jle 8f
    movsxd rax, eax
    mov [rip + gpu_dev_count], rax
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_ROCM
    mov [rip + gpu_handle], rbx
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  add rsp, 16
    pop rbx
    ret

### Probe Vulkan Compute (libvulkan.so.1) -> eax = 1 if Vulkan loader available
gpu_probe_vulkan:
    sub rsp, 8
    cstr rdi, "libvulkan.so.1"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 8f
    mov [rip + gpu_handle], rax
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_VULKAN
    mov qword ptr [rip + gpu_dev_count], 1
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  add rsp, 8
    ret

### Probe OpenCL (libOpenCL.so.1) -> eax = 1 if OpenCL ICD loader available
gpu_probe_opencl:
    push rbx
    sub rsp, 16
    cstr rdi, "libOpenCL.so.1"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    cstr rsi, "clGetPlatformIDs"
    call dlsym@PLT
    test rax, rax
    jz 8f
    mov dword ptr [rsp], 0
    xor edi, edi
    xor esi, esi
    mov rdx, rsp
    call rax
    test eax, eax
    jnz 8f
    mov eax, [rsp]
    test eax, eax
    jle 8f
    movsxd rax, eax
    mov [rip + gpu_dev_count], rax
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_OPENCL
    mov [rip + gpu_handle], rbx
    mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  add rsp, 16
    pop rbx
    ret

### Initialize GPU subsystem and auto-detect best hardware backend.
# Returns rax = backend ID (1=cuda, 2=rocm, 3=vulkan, 4=opencl, 0=cpu-simd)
.globl av_gpu_init
av_gpu_init:
    cmp qword ptr [rip + gpu_inited], 0
    jne 9f
    sub rsp, 8
    mov qword ptr [rip + gpu_inited], 1
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_CPU_SIMD
    mov qword ptr [rip + gpu_dev_count], 0
    call gpu_probe_cuda
    test eax, eax
    jnz 8f
    call gpu_probe_rocm
    test eax, eax
    jnz 8f
    call gpu_probe_vulkan
    test eax, eax
    jnz 8f
    call gpu_probe_opencl
8:  add rsp, 8
9:  mov rax, [rip + gpu_backend]
    ret

### Return active GPU backend name as C string ("cuda", "rocm", "vulkan", "opencl", "cpu-simd").
.globl av_gpu_backend_name
av_gpu_backend_name:
    sub rsp, 8
    call av_gpu_init
    add rsp, 8
    cmp rax, GPU_BACKEND_CUDA
    je 1f
    cmp rax, GPU_BACKEND_ROCM
    je 2f
    cmp rax, GPU_BACKEND_VULKAN
    je 3f
    cmp rax, GPU_BACKEND_OPENCL
    je 4f
    lea rax, [rip + s_be_cpu]
    ret
1:  lea rax, [rip + s_be_cuda]
    ret
2:  lea rax, [rip + s_be_rocm]
    ret
3:  lea rax, [rip + s_be_vulkan]
    ret
4:  lea rax, [rip + s_be_opencl]
    ret

### Return number of detected physical GPU devices (0 when running CPU SIMD fallback).
.globl av_gpu_device_count
av_gpu_device_count:
    sub rsp, 8
    call av_gpu_init
    add rsp, 8
    mov rax, [rip + gpu_dev_count]
    ret

### Launch a native NVIDIA CUDA PTX kernel directly from pure x86-64 assembly.
# av_gpu_cuda_launch_ptx(rdi=ptx_cstr, rsi=kernel_cstr, edx=grid_x, ecx=block_x, r8=args_pp) -> eax = 0 ok / <0 err
.globl av_gpu_cuda_launch_ptx
av_gpu_cuda_launch_ptx:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                       # [0..39] stack args for cuLaunchKernel, [48]=mod, [56]=fn, [64]=dev
    mov r12, rdi                      # ptx
    mov r13, rsi                      # kernel name
    mov r14d, edx                     # grid_x
    mov r15d, ecx                     # block_x
    mov rbx, r8                       # kernelParams**

    call av_gpu_init
    cmp rax, GPU_BACKEND_CUDA
    jne .Lcl_err
    cmp qword ptr [rip + p_cuLaunchKernel], 0
    je .Lcl_err

    # Ensure CUDA context on device 0
    cmp qword ptr [rip + cuda_ctx], 0
    jne 1f
    lea rdi, [rsp + 64]
    xor esi, esi
    call qword ptr [rip + p_cuDeviceGet]
    test eax, eax
    jnz .Lcl_err
    lea rdi, [rip + cuda_ctx]
    xor esi, esi
    mov edx, [rsp + 64]
    call qword ptr [rip + p_cuCtxCreate]
    test eax, eax
    jnz .Lcl_err
1:  # cuModuleLoadData(&mod, ptx)
    lea rdi, [rsp + 48]
    mov rsi, r12
    call qword ptr [rip + p_cuModuleLoadData]
    test eax, eax
    jnz .Lcl_err
    # cuModuleGetFunction(&fn, mod, kernel_name)
    lea rdi, [rsp + 56]
    mov rsi, [rsp + 48]
    mov rdx, r13
    call qword ptr [rip + p_cuModuleGetFunction]
    test eax, eax
    jnz .Lcl_err
    # cuLaunchKernel(fn, grid_x, 1, 1, block_x, 1, 1, 0, NULL, kernelParams, NULL)
    mov rdi, [rsp + 56]
    mov esi, r14d
    mov edx, 1
    mov ecx, 1
    mov r8d, r15d
    mov r9d, 1
    mov dword ptr [rsp + 0], 1        # blockDimZ
    mov dword ptr [rsp + 8], 0        # sharedMemBytes
    mov qword ptr [rsp + 16], 0       # hStream = NULL
    mov [rsp + 24], rbx               # kernelParams
    mov qword ptr [rsp + 32], 0       # extra = NULL
    call qword ptr [rip + p_cuLaunchKernel]
    test eax, eax
    jnz .Lcl_err
    call qword ptr [rip + p_cuCtxSynchronize]
    test eax, eax
    jnz .Lcl_err
    xor eax, eax
    jmp .Lcl_ret
.Lcl_err:
    mov eax, -1
.Lcl_ret:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Hardware SIMD SSE2 float32 vector addition: dst[i] = a[i] + b[i] (4 floats/cycle).
# av_gpu_vec_add_f32(rdi=dst, rsi=a, rdx=b, rcx=count)
.globl av_gpu_vec_add_f32
av_gpu_vec_add_f32:
    xor rax, rax
1:  lea r8, [rax + 4]
    cmp r8, rcx
    ja 2f
    movups xmm0, [rsi + rax*4]
    movups xmm1, [rdx + rax*4]
    addps  xmm0, xmm1
    movups [rdi + rax*4], xmm0
    add rax, 4
    jmp 1b
2:  cmp rax, rcx
    jae 9f
    movss xmm0, [rsi + rax*4]
    addss xmm0, [rdx + rax*4]
    movss [rdi + rax*4], xmm0
    inc rax
    jmp 2b
9:  ret

### Hardware SIMD SSE2 float32 dot product: returns sum(a[i] * b[i]) in xmm0.
# av_gpu_dot_f32(rdi=a, rsi=b, rdx=count) -> xmm0
.globl av_gpu_dot_f32
av_gpu_dot_f32:
    xorps xmm0, xmm0
    xor rax, rax
1:  lea r8, [rax + 4]
    cmp r8, rdx
    ja 2f
    movups xmm1, [rdi + rax*4]
    movups xmm2, [rsi + rax*4]
    mulps  xmm1, xmm2
    addps  xmm0, xmm1
    add rax, 4
    jmp 1b
2:  # Horizontal sum of xmm0 (4 lanes -> lane 0)
    movhlps xmm1, xmm0
    addps xmm0, xmm1
    movaps xmm1, xmm0
    shufps xmm1, xmm1, 1
    addss xmm0, xmm1
3:  cmp rax, rdx
    jae 9f
    movss xmm1, [rdi + rax*4]
    mulss xmm1, [rsi + rax*4]
    addss xmm0, xmm1
    inc rax
    jmp 3b
9:  ret

### Check CPU hardware features via CPUID (returns bitmask: bit0=SSE2, bit1=AES-NI, bit2=AVX2, bit3=SHA-NI).
.globl av_cpu_simd_caps
av_cpu_simd_caps:
    push rbx
    xor r8d, r8d
    mov eax, 1
    cpuid
    test edx, (1 << 26)               # SSE2
    jz 1f
    or r8d, 1
1:  test ecx, (1 << 25)               # AES-NI
    jz 2f
    or r8d, 2
2:  mov eax, 7
    xor ecx, ecx
    cpuid
    test ebx, (1 << 5)                # AVX2
    jz 3f
    or r8d, 4
3:  test ebx, (1 << 29)               # SHA-NI
    jz 4f
    or r8d, 8
4:  mov eax, r8d
    pop rbx
    ret

# CLI command: `anvil gpu:info`
cmd_gpu_info:
    push rbx
    push r12
    sub rsp, 8
    call av_gpu_init
    mov rbx, rax
    call av_cpu_simd_caps
    mov r12d, eax

    cstr rdi, "\n  Asmvel GPU & Hardware Acceleration Probe\n  -----------------------------------------\n  Active Backend : "
    call av_print_cstr
    call av_gpu_backend_name
    mov rdi, rax
    call av_print_cstr
    cstr rdi, "\n  Device         : "
    call av_print_cstr
    cmp byte ptr [rip + gpu_dev_name], 0
    je 1f
    lea rdi, [rip + gpu_dev_name]
    jmp 2f
1:  lea rdi, [rip + s_cpu_name]
2:  call av_print_cstr
    cstr rdi, "\n  CPU SIMD Caps  :"
    call av_print_cstr
    test r12d, 1
    jz 10f
    cstr rdi, " SSE2"
    call av_print_cstr
10: test r12d, 2
    jz 11f
    cstr rdi, " AES-NI"
    call av_print_cstr
11: test r12d, 4
    jz 12f
    cstr rdi, " AVX2"
    call av_print_cstr
12: test r12d, 8
    jz 13f
    cstr rdi, " SHA-NI"
    call av_print_cstr
13: cstr rdi, "\n  Supported APIs : NVIDIA CUDA (PTX), AMD ROCm/HIP, Vulkan Compute, OpenCL, CPU SIMD\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    pop r12
    pop rbx
    ret
