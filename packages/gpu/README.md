# `asmvel/gpu`

Zero-dependency pure-assembly **GPU Compute & Hardware Acceleration** package (`packages/gpu`) with dynamic driver loading (`dlopen`/`dlsym`)—no GPU SDK headers required at compile time, automatic fallback to hardware **SSE2/AVX2 SIMD** on CPU-only machines.

## Install

```bash
anvil package:add gpu
```

## Supported GPU Backends (Auto-Detected in Priority Order)

| Priority | Backend | Runtime Library | Acceleration & Optimization |
|---|---|---|---|
| **1 (Primary)** | **NVIDIA CUDA Driver API** | `libcuda.so.1` | Direct PTX kernel loading (`cuModuleLoadData`), device memory (`cuMemAlloc_v2`), async host/device copies, `cuLaunchKernel` on RTX / A100 / H100 / L40S GPUs |
| **2** | **AMD ROCm / HIP** | `libamdhip64.so` | Radeon / Instinct GPU detection, `hipMalloc` / `hipMemcpy` |
| **3** | **Vulkan Compute** | `libvulkan.so.1` | Cross-vendor GPU compute (NVIDIA, AMD, Intel Arc, Apple MoltenVK) |
| **4** | **OpenCL** | `libOpenCL.so.1` | Universal cross-vendor GPU / accelerator compute |
| **5 (Always Ready)** | **CPU SIMD (SSE2 / AVX2)** | Built-in x86-64 | Vectorized 4-wide/8-wide `float32` SIMD (`addps` / `mulps`) + `cpuid` feature probe |

## CLI & Exported Symbols

```bash
anvil gpu:info     # Probe NVIDIA CUDA, AMD ROCm, Vulkan, OpenCL & CPU SIMD (AVX2/SSE2/SHA-NI/AES-NI)
```

- `av_gpu_init()` -> detects best backend (`1=cuda`, `2=rocm`, `3=vulkan`, `4=opencl`, `0=cpu-simd`)
- `av_gpu_backend_name()` -> C string (`"cuda"`, `"rocm"`, `"vulkan"`, `"opencl"`, `"cpu-simd"`)
- `av_gpu_device_count()` -> detected GPU count
- `av_gpu_cuda_launch_ptx(ptx_cstr, kernel_cstr, grid_x, block_x, args_pp)` -> launch native PTX kernel on NVIDIA GPU
- `av_gpu_vec_add_f32(dst, a, b, n)` — SSE2 4-wide vectorized `dst[i] = a[i] + b[i]`
- `av_gpu_dot_f32(a, b, n)` — SSE2 4-wide vectorized dot product returned in `xmm0`
