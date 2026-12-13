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
