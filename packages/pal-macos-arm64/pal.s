// ============================================================================
//  packages/pal/targets/macos-arm64/pal.s
//  Apple Silicon (macOS ARM64) Platform Abstraction Layer (libSystem + kqueue)
//  Assemble with: clang -target arm64-apple-darwin -c pal.s
// ============================================================================
.section __TEXT,__cstring
pal_target_str: .asciz "macos-arm64 (Mach-O, AAPCS64, Apple Silicon libSystem + kqueue)"

.section __TEXT,__text
.balign 4

.globl _av_pal_target_name
_av_pal_target_name:
    adrp x0, pal_target_str@PAGE
    add  x0, x0, pal_target_str@PAGEOFF
    ret

.globl _av_pal_read
_av_pal_read:
    b _read

.globl _av_pal_write
_av_pal_write:
    b _write

.globl _av_pal_close
_av_pal_close:
    b _close

.globl _av_pal_open
_av_pal_open:
    b _open

.globl _av_pal_mkdir
_av_pal_mkdir:
    b _mkdir

.globl _av_pal_unlink
_av_pal_unlink:
    b _unlink

.globl _av_pal_rename
_av_pal_rename:
    b _rename

.globl _av_pal_clock_ns
_av_pal_clock_ns:
    mov x0, #4                        // CLOCK_MONOTONIC_RAW on Darwin
    b _clock_gettime_nsec_np

.globl _av_pal_now
_av_pal_now:
    mov x0, #0
    b _time

.globl _av_pal_random
_av_pal_random:
    stp x29, x30, [sp, #-16]!
    bl  _arc4random_buf
    mov x0, #0
    ldp x29, x30, [sp], #16
    ret

.globl _av_pal_socket_tcp
_av_pal_socket_tcp:
    mov x0, #2
    mov x1, #1
    mov x2, #0
    b _socket

.globl _av_pal_poll_create
_av_pal_poll_create:
    b _kqueue

// _av_pal_poll_wait(w0=kq, x1=evlist, w2=nevents, w3=timeout_ms)
.globl _av_pal_poll_wait
_av_pal_poll_wait:
    stp x29, x30, [sp, #-32]!
    mov x4, #1000
    sdiv x5, x3, x4                   // tv_sec
    msub x6, x5, x4, x3               // rem_ms
    movz x7, #0x4240
    movk x7, #0x000f, lsl #16         // 1_000_000
    mul x6, x6, x7                    // tv_nsec
    stp x5, x6, [sp, #16]
    mov x5, sp
    add x5, x5, #16                   // timeout ptr
    mov x4, x2                        // nevents
    mov x3, x1                        // eventlist
    mov x2, #0                        // nchanges
    mov x1, #0                        // changelist
    bl _kevent
    ldp x29, x30, [sp], #32
    ret

// _av_pal_gpu_probe() -> x0 = 5 (Apple Metal) if Metal.framework loads, else 0 (NEON SIMD)
.globl _av_pal_gpu_probe
_av_pal_gpu_probe:
    stp x29, x30, [sp, #-16]!
    adrp x0, Lmetal_path@PAGE
    add x0, x0, Lmetal_path@PAGEOFF
    mov w1, #1                        // RTLD_LAZY
    bl _dlopen
    cbz x0, 1f
    mov w0, #5                        // GPU_BACKEND_METAL
    b 2f
1:  mov w0, #0
2:  ldp x29, x30, [sp], #16
    ret

.section __TEXT,__cstring,cstring_literals
Lmetal_path: .asciz "/System/Library/Frameworks/Metal.framework/Metal"
