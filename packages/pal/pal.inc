# ============================================================================
#  packages/pal/pal.inc - Cross-platform ABI, OS/ISA target & embedded profiles
#
#  Supported --target triples:
#    linux-x86_64    (ELF64, SysV ABI, Linux syscalls + epoll)          [default]
#    linux-aarch64   (ELF64, AAPCS64, Linux ARM64 svc #0 + epoll)
#    linux-riscv64   (ELF64, LP64D, Linux RISC-V ecall + epoll)
#    macos-x86_64    (Mach-O 64, SysV ABI, Darwin libSystem + kqueue)
#    macos-arm64     (Mach-O 64, AAPCS64, Apple Silicon libSystem + kqueue)
#    windows-x86_64  (PE/COFF, Win64 ABI, Winsock2 + Win32 + BCrypt)
#    embedded        (Freestanding / RTOS / lwIP / Zephyr / bare-metal HAL)
# ============================================================================

.equ AV_OS_LINUX,      1
.equ AV_OS_MACOS,      2
.equ AV_OS_WINDOWS,    3
.equ AV_OS_EMBEDDED,   4

.equ AV_ARCH_X86_64,   1
.equ AV_ARCH_AARCH64,  2
.equ AV_ARCH_RISCV64,  3
.equ AV_ARCH_ARM32,    4

# Memory footprint profile: pass -defsym AV_EMBEDDED=1 for <64 KiB static SRAM
.ifdef AV_EMBEDDED
.equ AV_PAL_ARENA_SIZE,  16384
.equ AV_PAL_OUT_CAP,     8192
.equ AV_PAL_SB_CAP,      4096
.equ AV_PAL_HDR_CAP,     2048
.equ AV_PAL_BODY_MAX,    8192
.else
.equ AV_PAL_ARENA_SIZE,  8*1024*1024
.equ AV_PAL_OUT_CAP,     2*1024*1024
.equ AV_PAL_SB_CAP,      1024*1024
.equ AV_PAL_HDR_CAP,     32768
.equ AV_PAL_BODY_MAX,    67108864
.endif
