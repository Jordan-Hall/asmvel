# `asmvel/gpu`

Run math and compute workloads on **NVIDIA GPUs (CUDA PTX)**, **AMD GPUs (ROCm/HIP)**, **Vulkan**, **OpenCL**, or **CPU AVX2/SSE2 SIMD** — with automatic hardware detection and zero SDK required at build time.

## Install

```bash
anvil package:add gpu
```

## Check Your Machine's CPU, GPU & SIMD Hardware

```bash
anvil gpu:info
```

Example output:

```text
  CPU Model      : 13th Gen Intel(R) Core(TM) i7-13850HX  (or AMD Ryzen / EPYC)
  Active Backend : cuda                                   (or rocm / level-zero / vulkan / opencl / cpu-simd)
  GPU Device     : NVIDIA RTX 2000 Ada Generation Laptop GPU
  CPU SIMD Caps  : SSE2 AES-NI AVX2 FMA3 SHA-NI           (plus AVX-512F on AMD Zen 4/5 & Intel Xeon)
  CUDA PTX Test  : PASS (av_vec_add_f32 executed on NVIDIA GPU)
```

## Supported GPU & CPU Backends

- **NVIDIA GPUs (CUDA PTX):** `av_gpu_cuda_vec_add_f32`, `av_gpu_cuda_launch_ptx` via `libcuda.so.1` / `nvcuda.dll`
- **AMD GPUs (ROCm / HIP HSACO):** `av_gpu_rocm_launch_hsaco`, `av_gpu_rocm_memcpy_roundtrip` via `libamdhip64.so` / `amdhip64.dll`
- **Intel Arc / Xe GPUs:** oneAPI Level Zero (`libze_loader.so.1`)
- **Cross-Vendor & Desktop PAL:** Vulkan Compute, OpenCL, Apple Silicon Metal (`macos-arm64`), Windows DirectX 12 / DirectML (`windows-x86_64`)
- **AMD & Intel CPUs:** Automatic hardware dispatch for **FMA3 (`vfmadd231ps`)**, **AVX2 (256-bit)**, **AVX-512F**, **SHA-NI**, **AES-NI**, and **SSE2**

## Quick Start: Fast Vector Math (GPU or FMA3/AVX2/SSE2)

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
