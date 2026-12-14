# ============================================================================
#  packages/pal/targets/macos-x86_64/pal.s
#  macOS x86-64 Platform Abstraction Layer (Mach-O, Darwin libSystem + kqueue)
#  Assemble with: clang -target x86_64-apple-darwin -c pal.s
# ============================================================================
.intel_syntax noprefix

.section __TEXT,__cstring
pal_target_str: .asciz "macos-x86_64 (Mach-O, SysV ABI, Darwin libSystem + kqueue)"

.section __TEXT,__text
.globl _av_pal_target_name
_av_pal_target_name:
    lea rax, [rip + pal_target_str]
    ret

.globl _av_pal_read
_av_pal_read:
    jmp _read

.globl _av_pal_write
_av_pal_write:
    jmp _write

.globl _av_pal_close
_av_pal_close:
    jmp _close

.globl _av_pal_open
_av_pal_open:
    jmp _open

.globl _av_pal_mkdir
_av_pal_mkdir:
    jmp _mkdir

.globl _av_pal_unlink
_av_pal_unlink:
    jmp _unlink

.globl _av_pal_rename
_av_pal_rename:
    jmp _rename

.globl _av_pal_clock_ns
_av_pal_clock_ns:
    mov edi, 4                        # CLOCK_MONOTONIC_RAW on Darwin
    jmp _clock_gettime_nsec_np

.globl _av_pal_now
_av_pal_now:
    xor edi, edi
    jmp _time

.globl _av_pal_random
_av_pal_random:
    sub rsp, 8
    call _arc4random_buf
    xor eax, eax
    add rsp, 8
    ret

.globl _av_pal_socket_tcp
_av_pal_socket_tcp:
    mov edi, 2                        # AF_INET
    mov esi, 1                        # SOCK_STREAM
    xor edx, edx
    jmp _socket

.globl _av_pal_poll_create
_av_pal_poll_create:
    jmp _kqueue

# av_pal_poll_wait(edi=kq, rsi=evlist, edx=nevents, ecx=timeout_ms)
.globl _av_pal_poll_wait
_av_pal_poll_wait:
    sub rsp, 24
    mov r10d, edx                     # preserve nevents across idiv!
    mov eax, ecx
    cdq
    mov r11d, 1000
    idiv r11d
    mov [rsp], rax                    # tv_sec
    imul rdx, rdx, 1000000
    mov [rsp + 8], rdx                # tv_nsec
    mov r9, rsp                       # timeout
    mov r8d, r10d                     # nevents
    mov rcx, rsi                      # eventlist
    xor esi, esi                      # changelist = NULL
    xor edx, edx                      # nchanges = 0
    call _kevent
    add rsp, 24
    ret
