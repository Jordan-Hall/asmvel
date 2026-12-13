# ============================================================================
#  gate.s - authorization gates (Laravel's Gate::define / allows / authorize)
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_gates
.weak __stop_asmvel_gates

.text
# av_allows(rdi,rsi = gate name, rdx,rcx = argument) -> eax 1 when allowed.
# Guests are denied, as are unknown gates.
.globl av_allows
av_allows:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    test r12, r12
    jz 8f
    lea rbx, [rip + __start_asmvel_gates]
1:  lea rax, [rip + __stop_asmvel_gates]
    cmp rbx, rax
    jae 8f
    mov rdi, r12
    mov rsi, r13
    mov rdx, [rbx]
    call av_streq_cstr
    test eax, eax
    jnz 2f
    add rbx, 16
    jmp 1b
2:  call av_auth_id
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r14
    mov rcx, r15
    call [rbx + 8]
    test eax, eax
    setnz al
    movzx eax, al
    jmp 9f
8:  xor eax, eax
9:  add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# av_authorize(same arguments) -> eax 1 allowed; else 403 made and eax 0
.globl av_authorize
av_authorize:
    sub rsp, 8
    call av_allows
    test eax, eax
    jnz 1f
    mov edi, 403
    cstr rsi, "This action is unauthorized."
    call av_abort_msg
    xor eax, eax
1:  add rsp, 8
    ret

# `app gate:list` style helper: rax = number of gates
.globl av_gate_count
av_gate_count:
    lea rax, [rip + __stop_asmvel_gates]
    lea rcx, [rip + __start_asmvel_gates]
    sub rax, rcx
    shr rax, 4
    ret
