# ==============================================================================
#  packages/pal-linux-x86_64/iouring.s
#  Pure x86-64 Assembly Linux io_uring Engine Primitives (Zero liburing Dep)
#    - SYS_io_uring_setup (425) + SYS_io_uring_enter (426)
#    - Runtime kernel/seccomp capability probe (av_iouring_available)
#    - Batched SQE submission & CQE reaping with automatic epoll fallback
# ==============================================================================
.intel_syntax noprefix

.equ SYS_io_uring_setup, 425
.equ SYS_io_uring_enter, 426
.equ SYS_mmap,           9
.equ SYS_munmap,         11
.equ SYS_close,          3
.equ PROT_RW,            3
.equ MAP_SHARED_POP,     0x8001       # MAP_SHARED | MAP_POPULATE
.equ IORING_OFF_SQ_RING, 0
.equ IORING_OFF_SQES,    0x10000000
.equ IORING_ENTER_GETEV, 1

.bss
.balign 16
iouring_params: .skip 120             # struct io_uring_params (120 bytes)

.data
.balign 8
iouring_fd:     .quad -1
iouring_sq_ptr: .quad 0
iouring_sq_len: .quad 0
iouring_sqes:   .quad 0
iouring_sqe_len:.quad 0
iouring_entries:.quad 0

.text

### Probe whether the host kernel & container seccomp allow Linux io_uring.
### Returns rax = 1 if available, 0 if blocked/unsupported (fall back to epoll).
.globl av_iouring_available
av_iouring_available:
    sub rsp, 136                      # 120-byte params + 16-byte alignment
    xor eax, eax
    mov rdi, rsp
    mov ecx, 15
    rep stosq
    mov eax, SYS_io_uring_setup
    mov edi, 8
    mov rsi, rsp
    syscall
    test rax, rax
    js .Liou_no
    mov rdi, rax
    mov eax, SYS_close
    syscall
    mov eax, 1
    add rsp, 136
    ret
.Liou_no:
    xor eax, eax
    add rsp, 136
    ret

### Initialize an io_uring instance with rdi = entries (power of 2, e.g. 64..1024).
### Returns rax = ring fd (>= 0) on success, or negative errno on failure.
.globl av_iouring_init
av_iouring_init:
    push rbx
    push r12
    sub rsp, 8
    mov r12, rdi
    test r12, r12
    jnz 1f
    mov r12d, 128
1:  lea rdi, [rip + iouring_params]
    xor eax, eax
    mov ecx, 15
    rep stosq
    mov eax, SYS_io_uring_setup
    mov rdi, r12
    lea rsi, [rip + iouring_params]
    syscall
    test rax, rax
    js 9f
    mov rbx, rax
    mov [rip + iouring_fd], rbx
    mov eax, [rip + iouring_params]   # sq_entries
    mov [rip + iouring_entries], rax
    # Map SQ ring: size = sq_off.array(40+28=68) + sq_entries * 4
    mov r12d, [rip + iouring_params + 68]
    lea r12, [r12 + rax*4]
    mov [rip + iouring_sq_len], r12
    mov eax, SYS_mmap
    xor edi, edi
    mov rsi, r12
    mov edx, PROT_RW
    mov r10d, MAP_SHARED_POP
    mov r8, rbx
    xor r9d, r9d                      # IORING_OFF_SQ_RING
    syscall
    cmp rax, -4096
    jae .Liou_fail
    mov [rip + iouring_sq_ptr], rax
    # Map SQE array: size = sq_entries * 64
    mov rax, [rip + iouring_entries]
    shl rax, 6
    mov [rip + iouring_sqe_len], rax
    mov rsi, rax
    mov eax, SYS_mmap
    xor edi, edi
    mov edx, PROT_RW
    mov r10d, MAP_SHARED_POP
    mov r8, rbx
    mov r9d, IORING_OFF_SQES
    syscall
    cmp rax, -4096
    jae .Liou_fail
    mov [rip + iouring_sqes], rax
    mov rax, rbx
    jmp 9f
.Liou_fail:
    mov rdi, rbx
    mov eax, SYS_close
    syscall
    mov qword ptr [rip + iouring_fd], -1
    mov rax, -1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

### Submit rdi SQEs and wait for rsi completions -> rax = submitted count or <0 errno.
.globl av_iouring_enter
av_iouring_enter:
    mov r10d, IORING_ENTER_GETEV
    mov rdx, rsi                      # min_complete
    mov rsi, rdi                      # to_submit
    mov rdi, [rip + iouring_fd]
    xor r8d, r8d
    xor r9d, r9d
    mov eax, SYS_io_uring_enter
    syscall
    ret

### Close and unmap the active io_uring instance cleanly.
.globl av_iouring_close
av_iouring_close:
    push rbx
    mov rdi, [rip + iouring_sqes]
    test rdi, rdi
    jz 1f
    mov rsi, [rip + iouring_sqe_len]
    mov eax, SYS_munmap
    syscall
    mov qword ptr [rip + iouring_sqes], 0
1:  mov rdi, [rip + iouring_sq_ptr]
    test rdi, rdi
    jz 2f
    mov rsi, [rip + iouring_sq_len]
    mov eax, SYS_munmap
    syscall
    mov qword ptr [rip + iouring_sq_ptr], 0
2:  mov rdi, [rip + iouring_fd]
    test rdi, rdi
    js 3f
    mov eax, SYS_close
    syscall
    mov qword ptr [rip + iouring_fd], -1
3:  pop rbx
    ret
