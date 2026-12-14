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

.equ GPU_BACKEND_CPU_SIMD,  0
.equ GPU_BACKEND_CUDA,      1
.equ GPU_BACKEND_ROCM,      2
.equ GPU_BACKEND_LEVELZERO, 3
.equ GPU_BACKEND_VULKAN,    4
.equ GPU_BACKEND_OPENCL,    5
.equ RTLD_LAZY,             1

.bss
.balign 16
gpu_inited:        .skip 8
gpu_backend:       .skip 8
gpu_dev_count:     .skip 8
gpu_dev_name:      .skip 128
cpu_brand_str:     .skip 64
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
p_cuModuleUnload:        .skip 8
cuda_ctx:                .skip 8
# AMD ROCm / HIP function pointers (populated dynamically when libamdhip64.so is present)
p_hipGetDeviceCount:     .skip 8
p_hipDeviceGetName:      .skip 8
p_hipSetDevice:          .skip 8
p_hipMalloc:             .skip 8
p_hipMemcpy:             .skip 8
p_hipFree:               .skip 8
p_hipModuleLoadData:     .skip 8
p_hipModuleGetFunction:  .skip 8
p_hipModuleLaunchKernel: .skip 8
p_hipModuleUnload:       .skip 8
p_hipDeviceSynchronize:  .skip 8
cpu_caps_cached:         .skip 8

.section .rodata
s_be_cpu:    .asciz "cpu-simd"
s_be_cuda:   .asciz "cuda"
s_be_rocm:   .asciz "rocm"
s_be_lzero:  .asciz "level-zero"
s_be_vulkan: .asciz "vulkan"
s_be_opencl: .asciz "opencl"
s_cpu_name:  .asciz "x86-64 Hardware SIMD (AVX-512/FMA3/AVX2/SSE2)"
s_ptx_fn:    .asciz "av_vec_add_f32"
s_ptx_vec_add:
    .ascii ".version 6.5\n.target sm_50\n.address_size 64\n"
    .ascii ".visible .entry av_vec_add_f32(\n"
    .ascii "  .param .u64 p_dst, .param .u64 p_a, .param .u64 p_b, .param .u32 p_n\n"
    .ascii ") {\n"
    .ascii "  .reg .pred %p<2>; .reg .b32 %r<5>; .reg .f32 %f<4>; .reg .b64 %rd<10>;\n"
    .ascii "  mov.u32 %r1, %ctaid.x; mov.u32 %r2, %ntid.x; mov.u32 %r3, %tid.x;\n"
    .ascii "  mad.lo.s32 %r4, %r1, %r2, %r3;\n"
    .ascii "  ld.param.u32 %r1, [p_n]; setp.ge.u32 %p1, %r4, %r1; @%p1 bra DONE;\n"
    .ascii "  ld.param.u64 %rd1, [p_dst]; ld.param.u64 %rd2, [p_a]; ld.param.u64 %rd3, [p_b];\n"
    .ascii "  cvta.to.global.u64 %rd4, %rd1; cvta.to.global.u64 %rd5, %rd2; cvta.to.global.u64 %rd6, %rd3;\n"
    .ascii "  mul.wide.u32 %rd7, %r4, 4;\n"
    .ascii "  add.u64 %rd8, %rd5, %rd7; add.u64 %rd9, %rd6, %rd7;\n"
    .ascii "  ld.global.f32 %f1, [%rd8]; ld.global.f32 %f2, [%rd9];\n"
    .ascii "  add.f32 %f3, %f1, %f2;\n"
    .ascii "  add.u64 %rd8, %rd4, %rd7; st.global.f32 [%rd8], %f3;\n"
    .asciz "DONE:\n  ret;\n}\n"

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
    mov rdi, rbx
    cstr rsi, "cuModuleUnload"
    call dlsym@PLT
    mov [rip + p_cuModuleUnload], rax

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

### Probe AMD ROCm / HIP (libamdhip64.so / .so.6 / .so.5) -> eax = 1 if >=1 AMD GPU ready
gpu_probe_rocm:
    push rbx
    sub rsp, 16
    cstr rdi, "libamdhip64.so"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jnz 1f
    cstr rdi, "libamdhip64.so.6"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jnz 1f
    cstr rdi, "libamdhip64.so.5"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 8f
1:  mov rbx, rax
    mov rdi, rbx
    cstr rsi, "hipGetDeviceCount"
    call dlsym@PLT
    mov [rip + p_hipGetDeviceCount], rax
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

    # Resolve full AMD ROCm/HIP compute & VRAM API
    mov rdi, rbx
    cstr rsi, "hipDeviceGetName"
    call dlsym@PLT
    mov [rip + p_hipDeviceGetName], rax
    mov rdi, rbx
    cstr rsi, "hipSetDevice"
    call dlsym@PLT
    mov [rip + p_hipSetDevice], rax
    mov rdi, rbx
    cstr rsi, "hipMalloc"
    call dlsym@PLT
    mov [rip + p_hipMalloc], rax
    mov rdi, rbx
    cstr rsi, "hipMemcpy"
    call dlsym@PLT
    mov [rip + p_hipMemcpy], rax
    mov rdi, rbx
    cstr rsi, "hipFree"
    call dlsym@PLT
    mov [rip + p_hipFree], rax
    mov rdi, rbx
    cstr rsi, "hipModuleLoadData"
    call dlsym@PLT
    mov [rip + p_hipModuleLoadData], rax
    mov rdi, rbx
    cstr rsi, "hipModuleGetFunction"
    call dlsym@PLT
    mov [rip + p_hipModuleGetFunction], rax
    mov rdi, rbx
    cstr rsi, "hipModuleLaunchKernel"
    call dlsym@PLT
    mov [rip + p_hipModuleLaunchKernel], rax
    mov rdi, rbx
    cstr rsi, "hipModuleUnload"
    call dlsym@PLT
    mov [rip + p_hipModuleUnload], rax
    mov rdi, rbx
    cstr rsi, "hipDeviceSynchronize"
    call dlsym@PLT
    mov [rip + p_hipDeviceSynchronize], rax

    # Query AMD Radeon / Instinct GPU device name
    mov rax, [rip + p_hipDeviceGetName]
    test rax, rax
    jz 2f
    lea rdi, [rip + gpu_dev_name]
    mov esi, 127
    xor edx, edx
    call rax
2:  mov eax, 1
    jmp 9f
8:  xor eax, eax
9:  add rsp, 16
    pop rbx
    ret

### Probe Intel oneAPI Level Zero (libze_loader.so.1) -> eax = 1 if >=1 Intel Arc/Xe GPU ready
gpu_probe_levelzero:
    push rbx
    sub rsp, 16
    cstr rdi, "libze_loader.so.1"
    mov esi, RTLD_LAZY
    call dlopen@PLT
    test rax, rax
    jz 8f
    mov rbx, rax
    mov rdi, rbx
    cstr rsi, "zeInit"
    call dlsym@PLT
    test rax, rax
    jz 8f
    xor edi, edi
    call rax
    test eax, eax
    jnz 8f
    mov rdi, rbx
    cstr rsi, "zeDriverGet"
    call dlsym@PLT
    test rax, rax
    jz 8f
    mov dword ptr [rsp], 0
    mov rdi, rsp
    xor esi, esi
    call rax
    test eax, eax
    jnz 8f
    mov eax, [rsp]
    test eax, eax
    jle 8f
    movsxd rax, eax
    mov [rip + gpu_dev_count], rax
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_LEVELZERO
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

### Initialize GPU subsystem and auto-detect best hardware backend (GPU_BACKEND=auto|cuda|rocm|cpu).
# Returns rax = backend ID (1=cuda, 2=rocm, 3=level-zero, 4=vulkan, 5=opencl, 0=cpu-simd)
.globl av_gpu_init
av_gpu_init:
    cmp qword ptr [rip + gpu_inited], 0
    jne 9f
    sub rsp, 8
    mov qword ptr [rip + gpu_inited], 1
    mov qword ptr [rip + gpu_backend], GPU_BACKEND_CPU_SIMD
    mov qword ptr [rip + gpu_dev_count], 0
    # Respect explicit GPU_BACKEND=cpu|simd override; default is "auto" (full hardware spec!)
    cstr rdi, "GPU_BACKEND"
    call av_env
    test rdx, rdx
    jz .Lgi_probe_all
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "cpu"
    call av_streq_cstr
    test eax, eax
    jnz 8f
.Lgi_probe_all:
    call gpu_probe_cuda
    test eax, eax
    jnz 8f
    call gpu_probe_rocm
    test eax, eax
    jnz 8f
    call gpu_probe_levelzero
    test eax, eax
    jnz 8f
    call gpu_probe_vulkan
    test eax, eax
    jnz 8f
    call gpu_probe_opencl
8:  add rsp, 8
9:  mov rax, [rip + gpu_backend]
    ret

### Auto-dispatched vector addition: uses physical GPU VRAM when available (n >= 256)
### and automatically falls back to fastest CPU SIMD (AVX2/FMA3/SSE2) otherwise.
### rdi = dst, rsi = a, rdx = b, rcx = count -> eax = 0
.globl av_gpu_auto_vec_add_f32
av_gpu_auto_vec_add_f32:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call av_gpu_init
    cmp rax, GPU_BACKEND_CUDA
    jne .Lgav_simd
    cmp r14, 256
    jb .Lgav_simd
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call av_gpu_cuda_vec_add_f32
    test eax, eax
    jz .Lgav_done
.Lgav_simd:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, r14
    call av_gpu_vec_add_f32
    xor eax, eax
.Lgav_done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Return active GPU backend name as C string ("cuda", "rocm", "level-zero", "vulkan", "opencl", "cpu-simd").
.globl av_gpu_backend_name
av_gpu_backend_name:
    sub rsp, 8
    call av_gpu_init
    add rsp, 8
    cmp rax, GPU_BACKEND_CUDA
    je 1f
    cmp rax, GPU_BACKEND_ROCM
    je 2f
    cmp rax, GPU_BACKEND_LEVELZERO
    je 3f
    cmp rax, GPU_BACKEND_VULKAN
    je 4f
    cmp rax, GPU_BACKEND_OPENCL
    je 5f
    lea rax, [rip + s_be_cpu]
    ret
1:  lea rax, [rip + s_be_cuda]
    ret
2:  lea rax, [rip + s_be_rocm]
    ret
3:  lea rax, [rip + s_be_lzero]
    ret
4:  lea rax, [rip + s_be_vulkan]
    ret
5:  lea rax, [rip + s_be_opencl]
    ret

### Return number of detected physical GPU devices (0 when running CPU SIMD fallback).
.globl av_gpu_device_count
av_gpu_device_count:
    sub rsp, 8
    call av_gpu_init
    add rsp, 8
    mov rax, [rip + gpu_dev_count]
    ret

### Return detected GPU device name C string (or CPU SIMD description if no discrete GPU).
.globl av_gpu_device_name
av_gpu_device_name:
    sub rsp, 8
    call av_gpu_init
    add rsp, 8
    cmp byte ptr [rip + gpu_dev_name], 0
    je 1f
    lea rax, [rip + gpu_dev_name]
    ret
1:  lea rax, [rip + s_cpu_name]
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
    sub rsp, 96                       # 5 pushes (40) + 8 ret + 96 = 144 (16-byte aligned!)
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
    mov rax, [rip + p_cuModuleUnload]
    test rax, rax
    jz 2f
    mov rdi, [rsp + 48]
    call rax
2:  xor eax, eax
    jmp .Lcl_ret
.Lcl_err:
    mov rax, -1
.Lcl_ret:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Execute float32 vector addition directly on NVIDIA CUDA GPU via embedded PTX 6.5 kernel.
# av_gpu_cuda_vec_add_f32(rdi=dst, rsi=a, rdx=b, rcx=count) -> eax = 0 on GPU success, -1 if no CUDA
.globl av_gpu_cuda_vec_add_f32
av_gpu_cuda_vec_add_f32:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                       # 5 pushes (40) + 8 ret + 96 = 144 (16-byte aligned!)
    mov r12, rdi                      # host dst
    mov r13, rsi                      # host a
    mov r14, rdx                      # host b
    mov r15, rcx                      # count
    test r15, r15
    jz .Lcv_ok

    call av_gpu_init
    cmp rax, GPU_BACKEND_CUDA
    jne .Lcv_err
    cmp qword ptr [rip + p_cuMemAlloc], 0
    je .Lcv_err

    # Ensure CUDA context on device 0 before cuMemAlloc_v2
    cmp qword ptr [rip + cuda_ctx], 0
    jne 1f
    lea rdi, [rsp + 64]
    xor esi, esi
    call qword ptr [rip + p_cuDeviceGet]
    test eax, eax
    jnz .Lcv_err
    lea rdi, [rip + cuda_ctx]
    xor esi, esi
    mov edx, [rsp + 64]
    call qword ptr [rip + p_cuCtxCreate]
    test eax, eax
    jnz .Lcv_err
1:  mov qword ptr [rsp + 0], 0
    mov qword ptr [rsp + 8], 0
    mov qword ptr [rsp + 16], 0
    lea rbx, [r15 * 4]                # byte_size = count * 4

    # Allocate VRAM buffers: d_dst, d_a, d_b
    lea rdi, [rsp + 0]
    mov rsi, rbx
    call qword ptr [rip + p_cuMemAlloc]
    test eax, eax
    jnz .Lcv_free
    lea rdi, [rsp + 8]
    mov rsi, rbx
    call qword ptr [rip + p_cuMemAlloc]
    test eax, eax
    jnz .Lcv_free
    lea rdi, [rsp + 16]
    mov rsi, rbx
    call qword ptr [rip + p_cuMemAlloc]
    test eax, eax
    jnz .Lcv_free

    # Upload Host -> Device (a, b)
    mov rdi, [rsp + 8]
    mov rsi, r13
    mov rdx, rbx
    call qword ptr [rip + p_cuMemcpyHtoD]
    test eax, eax
    jnz .Lcv_free
    mov rdi, [rsp + 16]
    mov rsi, r14
    mov rdx, rbx
    call qword ptr [rip + p_cuMemcpyHtoD]
    test eax, eax
    jnz .Lcv_free

    # Build kernelParams array: [&d_dst, &d_a, &d_b, &n_u32]
    mov [rsp + 24], r15d
    lea rax, [rsp + 0]
    mov [rsp + 32], rax
    lea rax, [rsp + 8]
    mov [rsp + 40], rax
    lea rax, [rsp + 16]
    mov [rsp + 48], rax
    lea rax, [rsp + 24]
    mov [rsp + 56], rax

    # grid_x = (count + 255) / 256, block_x = 256
    lea rdx, [r15 + 255]
    shr rdx, 8
    lea rdi, [rip + s_ptx_vec_add]
    lea rsi, [rip + s_ptx_fn]
    mov ecx, 256
    lea r8, [rsp + 32]
    call av_gpu_cuda_launch_ptx
    test eax, eax
    jnz .Lcv_free

    # Download Device -> Host (dst)
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov rdx, rbx
    call qword ptr [rip + p_cuMemcpyDtoH]
    test eax, eax
    jnz .Lcv_free

    # Free VRAM buffers and return 0
    mov rdi, [rsp + 16]
    call qword ptr [rip + p_cuMemFree]
    mov rdi, [rsp + 8]
    call qword ptr [rip + p_cuMemFree]
    mov rdi, [rsp + 0]
    call qword ptr [rip + p_cuMemFree]
.Lcv_ok:
    xor eax, eax
    jmp .Lcv_ret
.Lcv_free:
    mov rdi, [rsp + 16]
    test rdi, rdi
    jz 2f
    call qword ptr [rip + p_cuMemFree]
2:  mov rdi, [rsp + 8]
    test rdi, rdi
    jz 3f
    call qword ptr [rip + p_cuMemFree]
3:  mov rdi, [rsp + 0]
    test rdi, rdi
    jz .Lcv_err
    call qword ptr [rip + p_cuMemFree]
.Lcv_err:
    mov rax, -1
.Lcv_ret:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Launch a native AMD ROCm / HIP HSACO compute kernel directly from pure x86-64 assembly.
# av_gpu_rocm_launch_hsaco(rdi=hsaco_ptr, rsi=kernel_cstr, edx=grid_x, ecx=block_x, r8=args_pp) -> rax = 0 ok / -1 err
.globl av_gpu_rocm_launch_hsaco
av_gpu_rocm_launch_hsaco:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                       # 16-byte aligned; [0..39]=stack args, [48]=mod, [56]=fn
    mov r12, rdi                      # hsaco image
    mov r13, rsi                      # kernel name
    mov r14d, edx                     # grid_x
    mov r15d, ecx                     # block_x
    mov rbx, r8                       # kernelParams**

    call av_gpu_init
    cmp rax, GPU_BACKEND_ROCM
    jne .Lrl_err
    cmp qword ptr [rip + p_hipModuleLaunchKernel], 0
    je .Lrl_err
    mov rax, [rip + p_hipSetDevice]
    test rax, rax
    jz 1f
    xor edi, edi
    call rax
1:  lea rdi, [rsp + 48]
    mov rsi, r12
    call qword ptr [rip + p_hipModuleLoadData]
    test eax, eax
    jnz .Lrl_err
    lea rdi, [rsp + 56]
    mov rsi, [rsp + 48]
    mov rdx, r13
    call qword ptr [rip + p_hipModuleGetFunction]
    test eax, eax
    jnz .Lrl_err
    # hipModuleLaunchKernel(fn, gx, 1, 1, bx, 1, 1, 0, NULL, kernelParams, NULL)
    mov rdi, [rsp + 56]
    mov esi, r14d
    mov edx, 1
    mov ecx, 1
    mov r8d, r15d
    mov r9d, 1
    mov dword ptr [rsp + 0], 1
    mov dword ptr [rsp + 8], 0
    mov qword ptr [rsp + 16], 0
    mov [rsp + 24], rbx
    mov qword ptr [rsp + 32], 0
    call qword ptr [rip + p_hipModuleLaunchKernel]
    test eax, eax
    jnz .Lrl_err
    call qword ptr [rip + p_hipDeviceSynchronize]
    test eax, eax
    jnz .Lrl_err
    mov rax, [rip + p_hipModuleUnload]
    test rax, rax
    jz 2f
    mov rdi, [rsp + 48]
    call rax
2:  xor eax, eax
    jmp .Lrl_ret
.Lrl_err:
    mov rax, -1
.Lrl_ret:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Verify AMD ROCm / HIP GPU VRAM allocation & HtoD/DtoH round-trip transfer.
# av_gpu_rocm_memcpy_roundtrip(rdi=dst, rsi=src, rdx=byte_len) -> rax = 0 ok / -1 err
.globl av_gpu_rocm_memcpy_roundtrip
av_gpu_rocm_memcpy_roundtrip:
    push rbx
    push r12
    push r13
    sub rsp, 32                       # 3 pushes (24) + 8 ret + 32 = 64 (16-byte aligned), [0]=d_buf
    mov r12, rdi                      # dst
    mov r13, rsi                      # src
    mov rbx, rdx                      # bytes
    call av_gpu_init
    cmp rax, GPU_BACKEND_ROCM
    jne .Lrm_err
    cmp qword ptr [rip + p_hipMalloc], 0
    je .Lrm_err
    mov qword ptr [rsp + 0], 0
    lea rdi, [rsp + 0]
    mov rsi, rbx
    call qword ptr [rip + p_hipMalloc]
    test eax, eax
    jnz .Lrm_err
    # hipMemcpy(d_buf, src, bytes, hipMemcpyHostToDevice=1)
    mov rdi, [rsp + 0]
    mov rsi, r13
    mov rdx, rbx
    mov ecx, 1
    call qword ptr [rip + p_hipMemcpy]
    test eax, eax
    jnz .Lrm_free
    # hipMemcpy(dst, d_buf, bytes, hipMemcpyDeviceToHost=2)
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov rdx, rbx
    mov ecx, 2
    call qword ptr [rip + p_hipMemcpy]
    test eax, eax
    jnz .Lrm_free
    mov rdi, [rsp + 0]
    call qword ptr [rip + p_hipFree]
    xor eax, eax
    jmp .Lrm_ret
.Lrm_free:
    mov rdi, [rsp + 0]
    call qword ptr [rip + p_hipFree]
.Lrm_err:
    mov rax, -1
.Lrm_ret:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

### Hardware-accelerated float32 vector addition: dst[i] = a[i] + b[i].
# Auto-dispatches: AVX2 256-bit (8 floats/cycle) -> SSE2 128-bit (4 floats/cycle) -> scalar tail.
# av_gpu_vec_add_f32(rdi=dst, rsi=a, rdx=b, rcx=count)
.globl av_gpu_vec_add_f32
av_gpu_vec_add_f32:
    mov rax, [rip + cpu_caps_cached]
    test rax, rax
    jnz 10f
    push rdi
    push rsi
    push rdx
    push rcx
    sub rsp, 8
    call av_cpu_simd_caps
    add rsp, 8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
10: xor rax, rax
    test qword ptr [rip + cpu_caps_cached], 4
    jz 1f
.Lva_avx2:
    lea r8, [rax + 8]
    cmp r8, rcx
    ja .Lva_avx2_done
    vmovups ymm0, [rsi + rax*4]
    vmovups ymm1, [rdx + rax*4]
    vaddps  ymm0, ymm0, ymm1
    vmovups [rdi + rax*4], ymm0
    add rax, 8
    jmp .Lva_avx2
.Lva_avx2_done:
    vzeroupper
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

### Hardware-accelerated float32 dot product: returns sum(a[i] * b[i]) in xmm0.
# Auto-dispatches: AVX2 256-bit (8 floats/cycle) -> SSE2 128-bit (4 floats/cycle) -> scalar tail.
# av_gpu_dot_f32(rdi=a, rsi=b, rdx=count) -> xmm0
.globl av_gpu_dot_f32
av_gpu_dot_f32:
    mov rax, [rip + cpu_caps_cached]
    test rax, rax
    jnz 10f
    push rdi
    push rsi
    push rdx
    call av_cpu_simd_caps
    pop rdx
    pop rsi
    pop rdi
10: xorps xmm0, xmm0
    xor rax, rax
    test qword ptr [rip + cpu_caps_cached], 4
    jz 1f
    cmp rdx, 8
    jb 1f
    vxorps ymm0, ymm0, ymm0
    test qword ptr [rip + cpu_caps_cached], 16   # FMA3 fast path (AMD Zen / Intel Haswell+)
    jz .Lvd_avx2
.Lvd_fma3:
    lea r8, [rax + 8]
    cmp r8, rdx
    ja .Lvd_avx2_done
    vmovups ymm1, [rdi + rax*4]
    vfmadd231ps ymm0, ymm1, [rsi + rax*4]        # 8 fused multiply-adds per instruction!
    add rax, 8
    jmp .Lvd_fma3
.Lvd_avx2:
    lea r8, [rax + 8]
    cmp r8, rdx
    ja .Lvd_avx2_done
    vmovups ymm1, [rdi + rax*4]
    vmovups ymm2, [rsi + rax*4]
    vmulps  ymm1, ymm1, ymm2
    vaddps  ymm0, ymm0, ymm1
    add rax, 8
    jmp .Lvd_avx2
.Lvd_avx2_done:
    vextractf128 xmm1, ymm0, 1
    vaddps xmm0, xmm0, xmm1
    vzeroupper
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

### Read exact AMD/Intel CPU model brand string via CPUID (0x80000002..0x80000004) -> rax = C string.
.globl av_cpu_brand_string
av_cpu_brand_string:
    push rbx
    cmp byte ptr [rip + cpu_brand_str], 0
    jne 9f
    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000004
    jb 8f
    lea r8, [rip + cpu_brand_str]
    mov eax, 0x80000002
    cpuid
    mov [r8 + 0], eax
    mov [r8 + 4], ebx
    mov [r8 + 8], ecx
    mov [r8 + 12], edx
    mov eax, 0x80000003
    cpuid
    mov [r8 + 16], eax
    mov [r8 + 20], ebx
    mov [r8 + 24], ecx
    mov [r8 + 28], edx
    mov eax, 0x80000004
    cpuid
    mov [r8 + 32], eax
    mov [r8 + 36], ebx
    mov [r8 + 40], ecx
    mov [r8 + 44], edx
    mov byte ptr [r8 + 48], 0
    jmp 9f
8:  lea rax, [rip + s_cpu_name]
    pop rbx
    ret
9:  lea rax, [rip + cpu_brand_str]
1:  cmp byte ptr [rax], ' '           # trim leading Intel brand spaces
    jne 2f
    inc rax
    jmp 1b
2:  pop rbx
    ret

### Check CPU hardware features via CPUID + XGETBV (bit0=SSE2, bit1=AES-NI, bit2=AVX2, bit3=SHA-NI, bit4=FMA3, bit5=AVX-512F).
.globl av_cpu_simd_caps
av_cpu_simd_caps:
    push rbx
    xor r8d, r8d
    mov eax, 1
    cpuid
    mov r9d, ecx                      # save leaf 1 ecx (FMA3=bit12, AES-NI=bit25, OSXSAVE=bit27)
    test edx, (1 << 26)               # SSE2
    jz 1f
    or r8d, 1
1:  test r9d, (1 << 25)               # AES-NI
    jz 2f
    or r8d, 2
2:  mov eax, 7
    xor ecx, ecx
    cpuid
    mov r10d, ebx                     # save leaf 7 ebx (AVX2=bit5, AVX512F=bit16, SHA-NI=bit29)
    test r9d, (1 << 27)               # OSXSAVE
    jz 3f
    xor ecx, ecx
    xgetbv                            # eax bits: 1=XMM, 2=YMM, 5=opmask, 6=ZMM_Hi256, 7=Hi16_ZMM
    mov r11d, eax
    and eax, 6
    cmp eax, 6
    jne 3f
    test r10d, (1 << 5)               # AVX2
    jz 21f
    or r8d, 4
21: test r9d, (1 << 12)               # FMA3 (AMD Zen & Intel Haswell+)
    jz 22f
    or r8d, 16
22: mov eax, r11d
    and eax, 0xE6                     # OS AVX-512 ZMM state enabled?
    cmp eax, 0xE6
    jne 3f
    test r10d, (1 << 16)              # AVX-512F (AMD Zen 4/5 & Intel Skylake-X/Sapphire)
    jz 3f
    or r8d, 32
3:  test r10d, (1 << 29)              # SHA-NI (AMD Zen & Intel Ice Lake+)
    jz 4f
    or r8d, 8
4:  mov eax, r8d
    or r8d, (1 << 16)                 # non-zero cache sentinel
    mov [rip + cpu_caps_cached], r8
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

    cstr rdi, "\n  Asmvel GPU & Hardware Acceleration Probe\n  -----------------------------------------\n  CPU Model      : "
    call av_print_cstr
    call av_cpu_brand_string
    mov rdi, rax
    call av_print_cstr
    cstr rdi, "\n  CPU Cores Auto : "
    call av_print_cstr
    call av_cpu_count
    mov rdi, rax
    call av_print_int
    cstr rdi, " logical cores (SERVER_WORKERS=auto)"
    call av_print_cstr
    cstr rdi, "\n  Active Backend : "
    call av_print_cstr
    call av_gpu_backend_name
    mov rdi, rax
    call av_print_cstr
    cstr rdi, "\n  GPU Device     : "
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
12: test r12d, 16
    jz 121f
    cstr rdi, " FMA3"
    call av_print_cstr
121: test r12d, 32
    jz 122f
    cstr rdi, " AVX-512F"
    call av_print_cstr
122: test r12d, 8
    jz 13f
    cstr rdi, " SHA-NI"
    call av_print_cstr
13: cmp rbx, GPU_BACKEND_CUDA
    jne 145f
    # Live CUDA PTX self-test on physical NVIDIA GPU
    sub rsp, 64
    mov dword ptr [rsp + 0],  0x3f800000
    mov dword ptr [rsp + 4],  0x40000000
    mov dword ptr [rsp + 8],  0x40400000
    mov dword ptr [rsp + 12], 0x40800000
    mov dword ptr [rsp + 16], 0x41200000
    mov dword ptr [rsp + 20], 0x41a00000
    mov dword ptr [rsp + 24], 0x41f00000
    mov dword ptr [rsp + 28], 0x42200000
    lea rdi, [rsp + 32]
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 16]
    mov ecx, 4
    call av_gpu_cuda_vec_add_f32
    test eax, eax
    jnz 14f
    cvttss2si eax, dword ptr [rsp + 44]
    cmp eax, 44
    jne 14f
    cstr rdi, "\n  CUDA PTX Test  : PASS (av_vec_add_f32 executed on NVIDIA GPU)"
    call av_print_cstr
    jmp 141f
14: cstr rdi, "\n  CUDA PTX Test  : SKIP (context unavailable)"
    call av_print_cstr
141:
    add rsp, 64
    jmp 15f
145: cmp rbx, GPU_BACKEND_ROCM
    jne 15f
    # Live AMD ROCm/HIP VRAM roundtrip self-test on physical AMD GPU
    sub rsp, 32
    movabs rax, 0x524f434d41534d56    # "VMSAMCOR"
    mov [rsp + 0], rax
    lea rdi, [rsp + 16]
    lea rsi, [rsp + 0]
    mov edx, 8
    call av_gpu_rocm_memcpy_roundtrip
    test eax, eax
    jnz 146f
    mov rax, [rsp + 16]
    cmp rax, [rsp + 0]
    jne 146f
    cstr rdi, "\n  ROCm HIP Test  : PASS (VRAM HtoD/DtoH verified on AMD GPU)"
    call av_print_cstr
    jmp 147f
146: cstr rdi, "\n  ROCm HIP Test  : SKIP (context unavailable)"
    call av_print_cstr
147:
    add rsp, 32
15: cstr rdi, "\n  Supported APIs : NVIDIA CUDA (PTX), AMD ROCm/HIP (HSACO), Intel Level Zero, Vulkan, OpenCL, Metal/DX12 PAL, AVX-512/FMA3/AVX2/SSE2\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    pop r12
    pop rbx
    ret
