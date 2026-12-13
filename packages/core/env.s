# ============================================================================
#  env.s - .env loading and lookup (process environment wins, like Laravel)
# ============================================================================
.include "asmvel.inc"

.equ MAX_ENV, 128

.bss
.balign 16
env_tab: .skip MAX_ENV * 32

.data
.balign 8
.globl av_envp
av_envp:   .quad 0
env_count: .quad 0

.text
# Load ./.env (missing file is fine)
.globl av_env_load
av_env_load:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cstr rdi, ".env"
    call av_read_file
    test rax, rax
    jz 9f
    mov rbx, rax                      # cursor
    lea r12, [rax + rdx]              # end
1:  cmp rbx, r12
    jae 9f
    mov r13, rbx                      # line end
2:  cmp r13, r12
    jae 3f
    cmp byte ptr [r13], 10
    je 3f
    inc r13
    jmp 2b
3:  mov rdi, rbx
    mov rsi, r13
    sub rsi, rbx
    call av_trim
    lea rbx, [r13 + 1]
    test rdx, rdx
    jz 1b
    cmp byte ptr [rax], '#'
    je 1b
    mov r14, rax                      # line start
    lea r15, [rax + rdx]              # line end
    mov rcx, rax
4:  cmp rcx, r15
    jae 1b                            # no '=' -> ignore line
    cmp byte ptr [rcx], '='
    je 5f
    inc rcx
    jmp 4b
5:  mov rax, [rip + env_count]
    cmp rax, MAX_ENV
    jae 9f
    shl rax, 5
    lea r8, [rip + env_tab]
    add r8, rax
    push r8
    push rcx
    mov rdi, r14
    mov rsi, rcx
    sub rsi, r14
    call av_trim
    mov r8, [rsp + 8]
    mov [r8], rax
    mov [r8 + 8], rdx
    mov rcx, [rsp]
    lea rdi, [rcx + 1]
    mov rsi, r15
    sub rsi, rdi
    call av_trim
    # strip matching quotes
    cmp rdx, 2
    jb 6f
    movzx ecx, byte ptr [rax]
    cmp cl, '"'
    je 51f
    cmp cl, 39
    jne 6f
51: cmp cl, [rax + rdx - 1]
    jne 6f
    inc rax
    sub rdx, 2
6:  pop rcx
    pop r8
    mov [r8 + 16], rax
    mov [r8 + 24], rdx
    inc qword ptr [rip + env_count]
    jmp 1b
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = value for C string key rdi, or (0,0)
.globl av_env
av_env:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    # 1) process environment
    mov r13, [rip + av_envp]
    test r13, r13
    jz 4f
1:  mov r14, [r13]
    test r14, r14
    jz 4f
    mov rdi, r14
    mov rsi, rbx
    mov rdx, r12
    call av_memeq
    test eax, eax
    jz 2f
    cmp byte ptr [r14 + r12], '='
    jne 2f
    lea rdi, [r14 + r12 + 1]
    mov r15, rdi
    call av_strlen
    mov rdx, rax
    mov rax, r15
    jmp 9f
2:  add r13, 8
    jmp 1b
    # 2) .env table
4:  xor r13d, r13d
    lea r14, [rip + env_tab]
5:  cmp r13, [rip + env_count]
    jae 8f
    mov rdi, [r14]
    mov rsi, [r14 + 8]
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    test eax, eax
    jnz 6f
    inc r13
    add r14, 32
    jmp 5b
6:  mov rax, [r14 + 16]
    mov rdx, [r14 + 24]
    jmp 9f
8:  xor eax, eax
    xor edx, edx
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_env_or(rdi = key, rsi = default C string) -> (rax,rdx), NUL-terminated
.globl av_env_or
av_env_or:
    push rbx
    mov rbx, rsi
    call av_env
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    pop rbx
    ret
1:  mov rdi, rbx
    call av_strlen
    mov rdx, rax
    mov rax, rbx
    pop rbx
    ret

# av_env_int(rdi = key, rsi = default) -> rax
.globl av_env_int
av_env_int:
    push rbx
    mov rbx, rsi
    call av_env
    test rax, rax
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test edx, edx
    jz 1f
    pop rbx
    ret
1:  mov rax, rbx
    pop rbx
    ret
