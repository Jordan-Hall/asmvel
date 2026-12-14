# `asmvel/pal`

Platform Abstraction Layer — lets your Asmvel app run natively across **10 CPU & OS targets** (x86-64, ARM64, RISC-V 64, ARMv7 32-bit, IBM POWER, IBM zSystems, macOS, Windows, and bare-metal Embedded `<64 KiB` SRAM).

## Install

Included automatically in every Asmvel project:

```bash
anvil package:add pal
```

## See All Supported Platforms

```bash
anvil target:list
```

| Target | CPU Architecture | OS / I/O Engine |
|---|---|---|
| `linux-x86_64` | Intel / AMD x86-64 (AVX2/SSE2) | Linux `epoll` + raw syscalls |
| `linux-aarch64` | ARM64 (AWS Graviton, Raspberry Pi 4/5) | Linux `epoll` + `svc #0` |
| `linux-riscv64` | RISC-V 64 (RV64GC) | Linux `epoll` + `ecall` |
| `linux-armhf` | ARMv7 32-bit (Raspberry Pi Zero/2/3) | Linux `svc #0` |
| `linux-ppc64le` | IBM POWER9 / Power10 | Linux `sc` syscalls |
| `linux-s390x` | IBM zSystems / LinuxONE | Linux `svc 0` (big-endian) |
| `macos-arm64` | Apple Silicon (M1/M2/M3/M4) | macOS `kqueue` + Metal GPU probe |
| `macos-x86_64` | Intel Mac | macOS `kqueue` |
| `windows-x86_64` | Windows 10/11 / Server | Winsock2 `WSAPoll` + CUDA/DX12 probe |
| `embedded` | Generic MCU / bare-metal | Freestanding weak HAL (`<64 KiB` / `<8 KiB` `AV_TINY=1` SRAM) |
| `wasm32` | WebAssembly 1.0 (Browser / WASI / Edge) | Pure `.wat` linear-RAM HTTP runtime |
| `cortex-m` | 32-bit ARM Cortex-M0+ / M4 (Pico, STM32) | Pure Thumb-2 SysTick + UART MMIO (`64 B` SRAM) |
| `riscv32` | 32-bit RISC-V RV32IMAC (ESP32-C3, CH32V003) | Pure RV32 `rdcycle` + UART MMIO (`64 B` SRAM) |
| `avr` | 8-bit AVR RISC (Arduino Uno / ATmega328P) | Direct UART0 + PROGMEM `LPM` (`32 B` SRAM, `<600 B` Flash!) |

## Quick Start: Measure Elapsed Time & Generate Secure Random Bytes

```asm
.include "asmvel.inc"

action_fn measure_work
    call av_pal_clock_ns             # rax = current monotonic nanoseconds
    mov r12, rax

    # Generate 32 cryptographically secure random bytes (OS CSPRNG)
    sub rsp, 32
    mov rdi, rsp
    mov esi, 32
    call av_pal_random
    add rsp, 32

    call av_pal_clock_ns
    sub rax, r12                     # rax = elapsed nanoseconds
end_fn
```

## Building for Another Platform

```bash
ASMVEL_TARGET=linux-aarch64 anvil build
ASMVEL_TARGET=macos-arm64   anvil build
ASMVEL_TARGET=windows-x86_64 anvil build
```
