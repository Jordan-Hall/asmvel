# ============================================================================
#  main.s - entry point and the console kernel (the "artisan" of the binary)
#  Commands live in the asmvel_commands section: {name, handler, description}.
#  Framework modules and the app register them the same way (`command` macro).
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_commands
.weak __stop_asmvel_commands

.bss
.balign 8
m_argc: .skip 8
m_argv: .skip 8
sorted: .skip 8 * 256

.text
# rax = argv[i] (C string) or 0
.globl av_arg
av_arg:
    cmp rdi, [rip + m_argc]
    jae 1f
    mov rax, [rip + m_argv]
    mov rax, [rax + rdi*8]
    ret
1:  xor eax, eax
    ret

# (rax,rdx) = argv[i] as (ptr,len), or (0,0)
.globl av_arg_n
av_arg_n:
    sub rsp, 8
    call av_arg
    xor edx, edx
    test rax, rax
    jz 1f
    push rax
    mov rdi, rax
    call av_strlen
    mov rdx, rax
    pop rax
1:  add rsp, 8
    ret

# (rax,rdx) = value of option rdi (C string like "--secret"): "--secret=x" gives
# "x", a bare "--secret" gives ("",0) with rax != 0; rax = 0 when absent
.globl av_option
av_option:
    push rbx
    push r12
    push r13
    mov r12, rdi
    call av_strlen
    mov r13, rax
    mov ebx, 2
1:  mov rdi, rbx
    call av_arg
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call prefix_c
    test eax, eax
    jnz 2f
    inc rbx
    jmp 1b
2:  mov rdi, rbx
    call av_arg
    add rax, r13
    movzx ecx, byte ptr [rax]
    test ecx, ecx
    jz 3f
    cmp ecx, '='
    jne 4f                            # longer option that merely shares a prefix
    inc rax
3:  mov r12, rax
    mov rdi, rax
    call av_strlen
    mov rdx, rax
    mov rax, r12
    jmp 9f
4:  inc rbx
    mov rdi, rbx
    jmp 1b
8:  xor eax, eax
    xor edx, edx
9:  pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if C string rdi starts with the rdx bytes at rsi
prefix_c:
    xor eax, eax
1:  test rdx, rdx
    jz 2f
    mov cl, [rsi]
    cmp cl, [rdi]
    jne 9f
    inc rdi
    inc rsi
    dec rdx
    jmp 1b
2:  mov eax, 1
9:  ret

.globl av_has_flag
av_has_flag:
    sub rsp, 8
    call av_option
    test rax, rax
    setnz al
    movzx eax, al
    add rsp, 8
    ret

# rax = strcmp(rdi, rsi) sign
strcmp_c:
1:  movzx eax, byte ptr [rdi]
    movzx ecx, byte ptr [rsi]
    sub eax, ecx
    jnz 2f
    test ecx, ecx
    jz 2f
    inc rdi
    inc rsi
    jmp 1b
2:  ret

# order: commands without a ':' namespace first, then by name
cmp_cmd:
    push rdi
    push rsi
    sub rsp, 8
    call has_colon
    mov r8d, eax
    mov rdi, [rsp + 8]
    call has_colon
    mov rsi, [rsp + 8]
    mov rdi, [rsp + 16]
    sub r8d, eax
    mov eax, r8d
    jnz 1f
    call strcmp_c
1:  add rsp, 24
    ret

has_colon:
    xor eax, eax
1:  mov cl, [rdi]
    test cl, cl
    jz 9f
    inc rdi
    cmp cl, ':'
    jne 1b
    inc eax
9:  ret

# rax = command entry for C string rdi, or 0
find_command:
    push rbx
    push r12
    push r13
    mov r13, rdi
    lea rbx, [rip + __start_asmvel_commands]
    lea r12, [rip + __stop_asmvel_commands]
1:  cmp rbx, r12
    jae 8f
    mov rdi, [rbx]
    mov rsi, r13
    call strcmp_c
    test eax, eax
    jz 9f
    add rbx, 24
    jmp 1b
8:  xor ebx, ebx
9:  mov rax, rbx
    pop r13
    pop r12
    pop rbx
    ret

.globl main
main:
    push rbx
    push r12
    push r13
    mov [rip + m_argc], rdi
    mov [rip + m_argv], rsi
    mov [rip + av_envp], rdx
    call av_env_load
    mov edi, 1
    call av_arg
    test rax, rax
    jnz 1f
    lea rax, [rip + s_serve]
1:  mov rbx, rax
    mov rdi, rax
    call find_command
    test rax, rax
    jz 2f
    call [rax + 8]
    jmp 9f
2:  cstr rdi, "\n  ERROR  Command \""
    call av_eprint_cstr
    mov rdi, rbx
    call av_eprint_cstr
    cstr rdi, "\" is not defined. Run `list` to see all commands.\n\n"
    call av_eprint_cstr
    mov eax, 1
9:  pop r13
    pop r12
    pop rbx
    ret

# ------------------------------------------------------------------ list ----
command "list", cmd_list, "List commands"
command "help", cmd_list, "Display help (lists commands)"
cmd_list:
    push rbx
    push r12
    push r13
    push r14
    push r15
    lea rbx, [rip + __start_asmvel_commands]
    lea r12, [rip + __stop_asmvel_commands]
    xor r13d, r13d                    # count
1:  cmp rbx, r12                      # insertion sort by name
    jae 5f
    cmp r13, 256
    jae 5f
    mov r14, r13
2:  test r14, r14
    jz 3f
    lea rax, [rip + sorted]
    mov rax, [rax + r14*8 - 8]
    mov rdi, [rax]
    mov rsi, [rbx]
    call cmp_cmd
    test eax, eax
    jle 3f
    lea rcx, [rip + sorted]
    mov rax, [rcx + r14*8 - 8]
    mov [rcx + r14*8], rax
    dec r14
    jmp 2b
3:  lea rcx, [rip + sorted]
    mov [rcx + r14*8], rbx
    inc r13
    add rbx, 24
    jmp 1b
5:  cstr rdi, "\nAsmvel Framework (x86-64 assembly)\n\nUsage:\n  app <command> [arguments] [--options]\n\nAvailable commands:\n"
    call av_print_cstr
    xor r14d, r14d                    # index
    xor r15d, r15d                    # previous group (ptr) / len in rbx
    xor ebx, ebx
6:  cmp r14, r13
    jae 9f
    lea rax, [rip + sorted]
    mov r12, [rax + r14*8]
    mov rdi, [r12]                    # group = text before ':' (if any)
    call av_strlen
    mov rsi, rax
    mov rdi, [r12]
    xor ecx, ecx
7:  cmp rcx, rsi
    je 71f
    cmp byte ptr [rdi + rcx], ':'
    je 72f
    inc rcx
    jmp 7b
71: xor ecx, ecx                      # no group
72: test rcx, rcx
    jz 74f
    cmp rcx, rbx
    jne 73f
    test r15, r15
    jz 73f
    push rcx
    push rdi
    mov rsi, r15
    mov rdx, rcx
    call av_memeq
    pop rdi
    pop rcx
    test eax, eax
    jnz 74f
73: mov r15, rdi
    mov rbx, rcx
    push rcx
    push rdi
    cstr rdi, " "
    call av_print_cstr
    pop rdi
    pop rsi
    push rsi
    push rdi
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    pop rdi
    pop rcx
74: call av_sb_reset
    cstr rdi, "  "
    call av_sb_cstr
    mov rdi, [r12]
    call av_sb_cstr
    mov rdi, [r12]
    call av_strlen
    mov rcx, 26
    sub rcx, rax
    jg 75f
    mov ecx, 1
75: push rcx
    sub rsp, 8
    mov dil, ' '
    call av_sb_char
    add rsp, 8
    pop rcx
    dec rcx
    jnz 75b
    mov rdi, [r12 + 16]
    call av_sb_cstr
    mov dil, 10
    call av_sb_char
    call av_sb_finish
    mov rdi, rax
    call av_print_cstr
    inc r14
    jmp 6b
9:  cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# -------------------------------------------------------- built-in commands --
command "serve", cmd_serve, "Serve the application (APP_HOST, APP_PORT)"
cmd_serve:
    sub rsp, 8
    call av_serve
    add rsp, 8
    ret

command "route:list", cmd_routes, "List all registered routes"
cmd_routes:
    sub rsp, 8
    call av_route_list
    xor eax, eax
    add rsp, 8
    ret

command "migrate", cmd_migrate, "Run the database migrations [--seed]"
cmd_migrate:
    sub rsp, 8
    call av_migrate
    jmp seed_flag

command "migrate:fresh", cmd_fresh, "Drop all tables and re-run all migrations [--seed]"
cmd_fresh:
    sub rsp, 8
    call av_migrate_fresh
seed_flag:
    test eax, eax
    jnz 9f
    cstr rdi, "--seed"
    call av_has_flag
    test eax, eax
    jz 9f
    call av_db_seed
9:  add rsp, 8
    ret

command "migrate:rollback", cmd_rollback, "Roll back the last batch of migrations"
cmd_rollback:
    sub rsp, 8
    call av_migrate_rollback
    add rsp, 8
    ret

command "db:seed", cmd_seed, "Seed the database [--class=Name -> database/seeders/Name.sql]"
cmd_seed:
    sub rsp, 8
    call av_db_seed
    add rsp, 8
    ret

.weak av_queue_work
.weak av_schedule_work
.weak av_schedule_run
.weak av_schedule_list

command "queue:work", cmd_work, "Process jobs on the queue [--stop-when-empty]"
cmd_work:
    sub rsp, 8
    lea rax, [rip + av_queue_work]
    test rax, rax
    jz 1f
    cstr rdi, "--stop-when-empty"
    call av_has_flag
    mov edi, eax
    lea rcx, [rip + av_queue_work]
    call rcx
    add rsp, 8
    ret
1:  mov eax, 1
    add rsp, 8
    ret

command "schedule:work", cmd_sched_work, "Run the scheduler in the foreground"
cmd_sched_work:
    sub rsp, 8
    lea rcx, [rip + av_schedule_work]
    test rcx, rcx
    jz 1f
    call rcx
    xor eax, eax
    add rsp, 8
    ret
1:  mov eax, 1
    add rsp, 8
    ret

command "schedule:run", cmd_sched_run, "Run the scheduled tasks that are due (for cron)"
cmd_sched_run:
    sub rsp, 8
    lea rcx, [rip + av_schedule_run]
    test rcx, rcx
    jz 1f
    call rcx
    add rsp, 8
    ret
1:  mov eax, 1
    add rsp, 8
    ret

command "schedule:list", cmd_sched_list, "List the scheduled tasks"
cmd_sched_list:
    sub rsp, 8
    lea rcx, [rip + av_schedule_list]
    test rcx, rcx
    jz 1f
    call rcx
    xor eax, eax
    add rsp, 8
    ret
1:  mov eax, 1
    add rsp, 8
    ret

command "hash", cmd_hash, "Hash a password: hash <password> (HASH_DRIVER)"
cmd_hash:
    push rbx
    mov edi, 2
    call av_arg_n
    test rax, rax
    jz usage_pop1
    mov rdi, rax
    mov rsi, rdx
    call av_hash_password
    mov rdi, rax
    mov rsi, rdx
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    pop rbx
    ret
usage_pop1:
    cstr rdi, "  Missing arguments. Run `list`.\n"
    call av_eprint_cstr
    mov eax, 1
    pop rbx
    ret

command "hash:check", cmd_hash_check, "Verify a password: hash:check <password> <hash>"
cmd_hash_check:
    push rbx
    push r12
    push r13
    mov edi, 3
    call av_arg_n
    test rax, rax
    jz 8f
    mov r12, rax
    mov r13, rdx
    mov edi, 2
    call av_arg_n
    mov rdi, rax
    mov rsi, rdx
    mov rdx, r12
    mov rcx, r13
    call av_verify_password
    mov rbx, rax
    cstr rdi, "valid\n"
    test ebx, ebx
    jnz 1f
    cstr rdi, "invalid\n"
1:  call av_print_cstr
    xor eax, eax
    test ebx, ebx
    sete al
    jmp 9f
8:  cstr rdi, "  Missing arguments. Run `list`.\n"
    call av_eprint_cstr
    mov eax, 1
9:  pop r13
    pop r12
    pop rbx
    ret

command "pbkdf2", cmd_pbkdf2, "Raw PBKDF2-HMAC-SHA256: pbkdf2 <pw> <salt> <iterations>"
cmd_pbkdf2:
    push rbx
    push r12
    push r13
    sub rsp, 112
    mov edi, 4
    call av_arg_n
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    mov r13, rax
    mov edi, 2
    call av_arg_n
    mov [rsp + 64], rax
    mov [rsp + 72], rdx
    mov edi, 3
    call av_arg_n
    mov rcx, rdx
    mov rdx, rax
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    mov r8, r13
    mov r9, rsp
    call av_pbkdf2
    mov rdi, rsp
    mov esi, 32
    lea rdx, [rsp + 32]
    call av_hex
    lea rdi, [rsp + 32]
    mov esi, 64
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
8:  cstr rdi, "  Missing arguments. Run `list`.\n"
    call av_eprint_cstr
    mov eax, 1
9:  add rsp, 112
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
s_serve: .asciz "serve"
