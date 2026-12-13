# ============================================================================
#  events.s - Event::dispatch / listeners (Laravel's event bus)
#
#    listen        "Registered", SendWelcomeNote   # sync: fn(payload p, l)
#    listen_queued "Registered", "SendWelcomeEmail" # pushes the job, same payload
#
#  av_event(event cstr, payload p, l) -> rax = listeners run. A sync listener
#  that returns eax != 0 stops propagation (Laravel: `return false`).
# ============================================================================
.include "asmvel.inc"

.equ L_EVENT, 0
.equ L_FN,    8
.equ L_JOB,   16
.equ L_NAME,  24
.equ L_SIZE,  32

.weak __start_asmvel_listeners
.weak __stop_asmvel_listeners

.text
.globl av_event
av_event:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    xor r15d, r15d
    mov rbx, [rip + __start_asmvel_listeners@GOTPCREL]
    test rbx, rbx
    jz 9f
1:  cmp rbx, [rip + __stop_asmvel_listeners@GOTPCREL]
    jae 9f
    mov rdi, [rbx + L_EVENT]
    mov rsi, r12
    call strcmp@PLT
    test eax, eax
    jnz 3f
    inc r15
    mov rax, [rbx + L_FN]
    test rax, rax
    jz 2f
    mov rdi, r13
    mov rsi, r14
    call rax
    test eax, eax
    jnz 9f                            # listener halted the event
    jmp 3f
2:  mov rdi, [rbx + L_JOB]
    mov rsi, r13
    mov rdx, r14
    call av_dispatch
3:  add rbx, L_SIZE
    jmp 1b
9:  mov rax, r15
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

command "event:list", cmd_event_list, "List the application's events and listeners"
cmd_event_list:
    push rbx
    push r12
    push r13
    mov rbx, [rip + __start_asmvel_listeners@GOTPCREL]
    test rbx, rbx
    jz 8f
    xor r13d, r13d                    # events printed so far
    mov r12, rbx                      # outer: first entry of each event
1:  cmp r12, [rip + __stop_asmvel_listeners@GOTPCREL]
    jae 9f
    # skip if an earlier entry has the same event
    mov rbx, [rip + __start_asmvel_listeners@GOTPCREL]
2:  cmp rbx, r12
    jae 3f
    mov rdi, [rbx + L_EVENT]
    mov rsi, [r12 + L_EVENT]
    call strcmp@PLT
    test eax, eax
    jz 7f
    add rbx, L_SIZE
    jmp 2b
3:  inc r13
    cstr rdi, "\n  "
    call av_print_cstr
    mov rdi, [r12 + L_EVENT]
    call av_print_cstr
    cstr rdi, "\n"
    call av_print_cstr
    mov rbx, r12
4:  cmp rbx, [rip + __stop_asmvel_listeners@GOTPCREL]
    jae 7f
    mov rdi, [rbx + L_EVENT]
    mov rsi, [r12 + L_EVENT]
    call strcmp@PLT
    test eax, eax
    jnz 6f
    cstr rdi, "  \xe2\x87\x82 "
    call av_print_cstr
    mov rdi, [rbx + L_JOB]
    test rdi, rdi
    jnz 5f
    mov rdi, [rbx + L_NAME]
    call av_print_cstr
    cstr rdi, "\n"
    call av_print_cstr
    jmp 6f
5:  call av_print_cstr
    cstr rdi, " (ShouldQueue)\n"
    call av_print_cstr
6:  add rbx, L_SIZE
    jmp 4b
7:  add r12, L_SIZE
    jmp 1b
8:  cstr rdi, "\n   INFO  Your application doesn't have any events matching the given criteria.\n"
    call av_print_cstr
9:  cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
