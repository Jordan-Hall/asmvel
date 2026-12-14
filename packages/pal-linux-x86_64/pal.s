# ============================================================================
#  packages/pal/targets/linux-x86_64/pal.s
#  Native Linux x86-64 Platform Abstraction Layer (raw syscalls + epoll)
# ============================================================================
.include "asmvel.inc"

.section .rodata
pal_target_str: .asciz "linux-x86_64 (ELF64, SysV ABI, Linux syscalls + epoll)"

.text

.globl av_pal_target_name
av_pal_target_name:
    lea rax, [rip + pal_target_str]
    ret

# av_pal_read(rdi=fd, rsi=buf, rdx=len) -> rax
.globl av_pal_read
av_pal_read:
    mov eax, SYS_read
    syscall
    ret

# av_pal_write(rdi=fd, rsi=buf, rdx=len) -> rax
.globl av_pal_write
av_pal_write:
    mov eax, SYS_write
    syscall
    ret

# av_pal_close(rdi=fd) -> rax
.globl av_pal_close
av_pal_close:
    mov eax, SYS_close
    syscall
    ret

# av_pal_open(rdi=path, esi=flags, edx=mode) -> rax
.globl av_pal_open
av_pal_open:
    mov eax, SYS_open
    syscall
    ret

# av_pal_mkdir(rdi=path, esi=mode) -> rax
.globl av_pal_mkdir
av_pal_mkdir:
    mov eax, SYS_mkdir
    syscall
    ret

# av_pal_unlink(rdi=path) -> rax
.globl av_pal_unlink
av_pal_unlink:
    mov eax, SYS_unlink
    syscall
    ret

# av_pal_now() -> rax = unix epoch seconds
.globl av_pal_now
av_pal_now:
    sub rsp, 24
    mov eax, SYS_clock_gettime
    xor edi, edi                      # CLOCK_REALTIME
    mov rsi, rsp
    syscall
    mov rax, [rsp]
    add rsp, 24
    ret

# av_pal_random(rdi=buf, rsi=len) -> rax
.globl av_pal_random
av_pal_random:
    mov eax, SYS_getrandom
    xor edx, edx
    syscall
    ret

# av_pal_socket_tcp() -> rax = fd
.globl av_pal_socket_tcp
av_pal_socket_tcp:
    mov eax, SYS_socket
    mov edi, 2                        # AF_INET
    mov esi, 1 | 0x80000              # SOCK_STREAM | SOCK_CLOEXEC
    xor edx, edx
    syscall
    ret

# av_pal_poll_create() -> rax = epoll fd
.globl av_pal_poll_create
av_pal_poll_create:
    mov eax, SYS_epoll_create1
    mov edi, 0x80000                  # EPOLL_CLOEXEC
    syscall
    ret

# av_pal_poll_ctl(edi=epfd, esi=op, edx=fd, rcx=ev_ptr) -> rax
.globl av_pal_poll_ctl
av_pal_poll_ctl:
    mov r10, rcx
    mov eax, SYS_epoll_ctl
    syscall
    ret

### Rename file or directory atomically via Linux rename syscall
.globl av_pal_rename
av_pal_rename:
    mov eax, 82                       # SYS_rename
    syscall
    ret

### Zero-copy kernel file-to-socket transfer via Linux sendfile(2)
# av_pal_sendfile(edi=out_fd, esi=in_fd, rdx=offset_ptr, rcx=count) -> rax
.globl av_pal_sendfile
av_pal_sendfile:
    mov r10, rcx
    mov eax, 40                       # SYS_sendfile
    syscall
    ret

### High-resolution monotonic clock in nanoseconds (CLOCK_MONOTONIC)
.globl av_pal_clock_ns
av_pal_clock_ns:
    sub rsp, 24
    mov eax, SYS_clock_gettime
    mov edi, 1                        # CLOCK_MONOTONIC
    mov rsi, rsp
    syscall
    mov rax, [rsp]
    imul rax, rax, 1000000000
    add rax, [rsp + 8]
    add rsp, 24
    ret

# av_pal_poll_wait(edi=epfd, rsi=events, edx=maxevents, ecx=timeout_ms) -> rax
.globl av_pal_poll_wait
av_pal_poll_wait:
    mov r10d, ecx
    mov eax, SYS_epoll_wait
    syscall
    ret
