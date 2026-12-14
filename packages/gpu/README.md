# `asmvel/gpu`

Run math and compute workloads on **NVIDIA GPUs (CUDA PTX)**, **AMD GPUs (ROCm/HIP)**, **Vulkan**, **OpenCL**, or **CPU AVX2/SSE2 SIMD** — with automatic hardware detection and zero SDK required at build time.

## Install

```bash
anvil package:add gpu
```

## Check Your Machine's GPU & SIMD Hardware

```bash
anvil gpu:info
```

Example output on a machine with an NVIDIA GPU:

```text
  Active Backend : cuda
  Device         : NVIDIA RTX 2000 Ada Generation Laptop GPU
  CPU SIMD Caps  : SSE2 AES-NI AVX2 SHA-NI
  CUDA PTX Test  : PASS (av_vec_add_f32 executed on GPU)
```

## Quick Start: Fast Vector Math (GPU or AVX2/SSE2)

Call `av_gpu_vec_add_f32` (uses 256-bit AVX2 / 128-bit SSE2 automatically) or `av_gpu_cuda_vec_add_f32` (executes directly on your NVIDIA GPU via embedded PTX 6.5):

```asm
.include "asmvel.inc"

.section .rodata
.balign 32
vec_a: .float 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0
vec_b: .float 10.0, 20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0

.text
action_fn run_vector_math
    sub rsp, 32

    # 1) Fast CPU AVX2/SSE2 vector addition: dst[i] = a[i] + b[i]
    mov rdi, rsp
    lea rsi, [rip + vec_a]
    lea rdx, [rip + vec_b]
    mov ecx, 8
    call av_gpu_vec_add_f32

    # 2) Or execute directly on NVIDIA GPU VRAM via CUDA PTX:
    mov rdi, rsp
    lea rsi, [rip + vec_a]
    lea rdx, [rip + vec_b]
    mov ecx, 8
    call av_gpu_cuda_vec_add_f32     # returns 0 on NVIDIA GPU, -1 if no CUDA

    add rsp, 32
end_fn
```

## Launching Your Own Custom CUDA PTX Kernel

```asm
lea rdi, [rip + my_ptx_source]       # PTX string
cstr rsi, "my_kernel_name"           # kernel entry symbol
mov edx, 64                          # grid_x blocks
mov ecx, 256                         # threads per block
lea r8,  [rsp + 16]                  # array of argument pointers
call av_gpu_cuda_launch_ptx
```
