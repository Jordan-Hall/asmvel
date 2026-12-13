# ============================================================================
#  main.s - entry point and console commands (the "artisan" of the binary)
# ============================================================================
.include "asmvel.inc"

.bss
.balign 8
m_argc: .skip 8
m_argv: .skip 8

.text
# rax = argv[i] or 0
arg:
    cmp rdi, [rip + m_argc]
    jae 1f
    mov rax, [rip + m_argv]
    mov rax, [rax + rdi*8]
    ret
1:  xor eax, eax
    ret

# rax = 1 if any argv[2..] equals C string rdi
has_flag:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov ebx, 2
1:  mov rdi, rbx
    call arg
    test rax, rax
    jz 8f
    mov rdi, rax
    mov rsi, r12
    call streq_c
    test eax, eax
    jnz 9f
    inc rbx
    jmp 1b
8:  xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret

# rax = 1 if C strings rdi and rsi are equal
streq_c:
1:  mov al, [rdi]
    cmp al, [rsi]
    jne 2f
    test al, al
    jz 3f
    inc rdi
    inc rsi
    jmp 1b
2:  xor eax, eax
    ret
3:  mov eax, 1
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
    call arg
    test rax, rax
    jz .Lserve
    mov rbx, rax

.macro command name, target
    mov rdi, rbx
    cstr rsi, "\name"
    call streq_c
    test eax, eax
    jnz \target
.endm
    command "serve", .Lserve
    command "route:list", .Lroutes
    command "migrate", .Lmigrate
    command "migrate:rollback", .Lrollback
    command "migrate:fresh", .Lfresh
    command "db:seed", .Lseed
    command "queue:work", .Lwork
    command "schedule:work", .Lsched_work
    command "schedule:run", .Lsched_run
    command "schedule:list", .Lsched_list
    command "hash", .Lhash
    command "hash:check", .Lhash_check
    command "pbkdf2", .Lpbkdf2
    command "help", .Lhelp
    command "--help", .Lhelp
    cstr rdi, "\n  ERROR  Command \""
    call av_eprint_cstr
    mov rdi, rbx
    call av_eprint_cstr
    cstr rdi, "\" is not defined. Try `help`.\n\n"
    call av_eprint_cstr
    mov eax, 1
    jmp .Lret

.Lserve:
    call av_serve
    jmp .Lok
.Lroutes:
    call av_route_list
    jmp .Lok
.Lmigrate:
    call av_migrate
    jmp .Lseed_flag
.Lrollback:
    call av_migrate_rollback
    jmp .Lret
.Lfresh:
    call av_migrate_fresh
.Lseed_flag:
    test eax, eax
    jnz .Lret
    cstr rdi, "--seed"
    call has_flag
    test eax, eax
    jz .Lok
.Lseed:
    call av_db_seed
    jmp .Lret
.Lwork:
    cstr rdi, "--stop-when-empty"
    call has_flag
    mov edi, eax
    call av_queue_work
    jmp .Lret
.Lsched_work:
    call av_schedule_work
    jmp .Lok
.Lsched_run:
    call av_schedule_run
    jmp .Lret
.Lsched_list:
    call av_schedule_list
    jmp .Lok

.Lhash:                               # hash <password>
    mov edi, 2
    call arg
    test rax, rax
    jz .Lusage
    mov rbx, rax
    mov rdi, rax
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_hash_password
    mov rdi, rax
    mov rsi, rdx
    call av_print
    cstr rdi, "\n"
    call av_print_cstr
    jmp .Lok

.Lhash_check:                         # hash:check <password> <hash>  -> exit 0 if valid
    mov edi, 3
    call arg
    test rax, rax
    jz .Lusage
    mov r12, rax
    mov rdi, rax
    call av_strlen
    mov r13, rax
    mov edi, 2
    call arg
    mov rbx, rax
    mov rdi, rax
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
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
    jmp .Lret

.Lpbkdf2:                             # pbkdf2 <password> <salt> <iterations> -> hex
    mov edi, 4
    call arg
    test rax, rax
    jz .Lusage
    mov rbx, rax
    mov rdi, rax
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_atoi
    mov r13, rax                      # iterations
    sub rsp, 112                      # keeps 16-byte alignment (3 pushes + 112)
    mov edi, 2
    call arg
    mov [rsp + 64], rax
    mov rdi, rax
    call av_strlen
    mov [rsp + 72], rax
    mov edi, 3
    call arg
    mov [rsp + 80], rax
    mov rdi, rax
    call av_strlen
    mov rcx, rax
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    mov rdx, [rsp + 80]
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
    add rsp, 112
    jmp .Lok

.Lusage:
    cstr rdi, "  Missing arguments. Try `help`.\n"
    call av_eprint_cstr
    mov eax, 1
    jmp .Lret

.Lhelp:
    lea rdi, [rip + help_text]
    call av_print_cstr
.Lok:
    xor eax, eax
.Lret:
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
help_text:
    .ascii "\nAsmvel Framework (x86-64 assembly)\n\n"
    .ascii "Usage:\n  app <command> [options]\n\n"
    .ascii "Available commands:\n"
    .ascii "  serve                 Serve the application (APP_HOST/APP_PORT)\n"
    .ascii "  route:list            List all registered routes\n"
    .ascii "  migrate [--seed]      Run the database migrations\n"
    .ascii "  migrate:rollback      Roll back the last batch of migrations\n"
    .ascii "  migrate:fresh [--seed] Drop the database and re-run all migrations\n"
    .ascii "  db:seed               Run database/seeders/DatabaseSeeder.sql\n"
    .ascii "  queue:work            Process jobs [--stop-when-empty]\n"
    .ascii "  schedule:work         Run the scheduler in the foreground\n"
    .ascii "  schedule:run          Run tasks due this minute (for cron)\n"
    .ascii "  schedule:list         List scheduled tasks\n"
    .ascii "  hash <password>       Hash a password (PBKDF2-SHA256)\n"
    .ascii "  hash:check <pw> <h>   Verify a password against a hash\n"
    .asciz "  pbkdf2 <pw> <salt> <iterations>   Raw PBKDF2-HMAC-SHA256 (hex)\n\n"
