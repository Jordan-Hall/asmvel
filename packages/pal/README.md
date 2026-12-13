# `asmvel/pal`

Cross-platform Platform Abstraction Layer (PAL) providing unified assembly primitives across **Linux (x86-64, ARM64, RISC-V 64)**, **macOS (Apple Silicon ARM64, Intel x86-64)**, **Windows (x86-64)**, and **Freestanding Embedded / RTOS (<64 KiB static SRAM)**.

## Install

```bash
anvil package:add pal
```

## Supported Targets (`ASMVEL_TARGET`)

| Target | Format / ABI | I/O & Clock Engine |
|---|---|---|
| `linux-x86_64` | ELF64 / SysV | Direct syscalls, `epoll`, `sendfile`, `getrandom`, `CLOCK_MONOTONIC` |
| `linux-aarch64` | ELF64 / AAPCS64 | `svc #0`, `epoll_pwait`, `sendfile`, `getrandom` |
| `linux-riscv64` | ELF64 / LP64D | `ecall`, `epoll_pwait`, `sendfile`, `getrandom` |
| `macos-arm64` | Mach-O / AAPCS64 | `libSystem`, `kqueue`/`kevent`, `arc4random_buf`, `clock_gettime_nsec_np` |
| `macos-x86_64` | Mach-O / SysV | `libSystem`, `kqueue`/`kevent`, `arc4random_buf`, `clock_gettime_nsec_np` |
| `windows-x86_64` | PE-COFF / Win64 | Winsock2 `WSAPoll`, Win32/UCRT fs, `BCryptGenRandom`, `GetTickCount64` |
| `embedded` | Freestanding | Weak board HAL (`av_emb_*`) + `-defsym AV_EMBEDDED=1` (<64 KiB SRAM) |

## Exported Primitives

- Filesystem: `av_pal_open`, `av_pal_read`, `av_pal_write`, `av_pal_close`, `av_pal_mkdir`, `av_pal_unlink`, `av_pal_rename`, `av_pal_sendfile`
- Event loop & Sockets: `av_pal_socket_tcp`, `av_pal_poll_create`, `av_pal_poll_ctl`, `av_pal_poll_wait`
- Time & Entropy: `av_pal_now`, `av_pal_clock_ns`, `av_pal_random`
