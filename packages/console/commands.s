# commands.s - migrate:status and the failed-job commands
.include "asmvel.inc"

command "migrate:status", cmd_migrate_status, "Show the status of each migration"
command "queue:failed", cmd_queue_failed, "List all of the failed queue jobs"
command "queue:retry", cmd_queue_retry, "Retry failed jobs: queue:retry <id ...|all>"
command "queue:forget", cmd_queue_forget, "Delete a failed queue job: queue:forget <id>"
command "queue:flush", cmd_queue_flush, "Flush all of the failed queue jobs"

.text
# print rdi dots (at least 2) from the dots string
dots:
    sub rsp, 8
    cmp rdi, 2
    jge 1f
    mov edi, 2
1:  cmp rdi, 72
    jle 2f
    mov edi, 72
2:  mov rsi, rdi
    lea rdi, [rip + dot_str]
    call av_print
    add rsp, 8
    ret

action cmd_migrate_status
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # [0] bind  [16] batch  [24] itoa buf
    call av_migration_files
    mov r12, rax
    mov r13, rdx
    test r12, r12
    jnz 1f
    cstr rdi, "\n   INFO  No migrations found.\n\n"
    call av_print_cstr
    jmp 8f
1:  cstr rdi, "\n  Migration name "
    call av_print_cstr
    mov edi, 38
    call dots
    cstr rdi, " Batch / Status\n"
    call av_print_cstr
    xor r14d, r14d
2:  cmp r14, r12
    jae 7f
    mov rbx, [r13 + r14*8]
    mov rdi, rbx
    call av_strlen
    mov r15, rax
    mov [rsp], rbx
    mov [rsp + 8], rax
    cstr rdi, "SELECT batch FROM migrations WHERE migration = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    cstr rdi, "  "
    call av_print_cstr
    mov rdi, rbx
    lea rsi, [r15 - 4]                # without ".sql"
    call av_print
    mov edi, 1
    call print_spaces
    mov edi, 64
    sub rdi, r15
    cmp qword ptr [rsp + 16], 0
    jne 3f
    sub rdi, 1
    call dots
    cstr rdi, " \033[33mPending\033[0m\n"
    call av_print_cstr
    jmp 4f
3:  sub rdi, [rsp + 24]
    call dots
    cstr rdi, " ["
    call av_print_cstr
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call av_print
    cstr rdi, "] \033[32mRan\033[0m\n"
    call av_print_cstr
4:  inc r14
    jmp 2b
7:  cstr rdi, "\n"
    call av_print_cstr
8:  xor eax, eax
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

print_spaces:
    sub rsp, 8
    mov rsi, rdi
    lea rdi, [rip + space_str]
    call av_print
    add rsp, 8
    ret

action cmd_queue_failed
    sub rsp, 8
    cstr rdi, "SELECT group_concat(line, char(10)) FROM (SELECT '  ' || failed_at || ' ' || id || ' ' || substr('........................................................................', 1, max(2, 58 - length(id) - length(queue) - length(job))) || ' database@' || queue || ' ' || job AS line FROM failed_jobs ORDER BY id)"
    xor esi, esi
    xor edx, edx
    call av_db_value
    test rdx, rdx
    jz 1f
    push rax
    push rdx
    cstr rdi, "\n"
    call av_print_cstr
    pop rsi
    pop rdi
    call av_print
    cstr rdi, "\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
1:  cstr rdi, "\n   INFO  No failed jobs found.\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret

# queue:retry <id ...> | all
action cmd_queue_retry
    push rbx
    push r12
    push r13
    sub rsp, 32                       # [0] bind
    mov edi, 2
    call av_arg_n
    test rdx, rdx
    jnz 1f
    cstr rdi, "usage: queue:retry <id ...|all>\n"
    call av_print_cstr
    mov ebx, 1
    jmp 9f
1:  mov rdi, rax
    mov rsi, rdx
    cstr rdx, "all"
    call av_streq_cstr
    test eax, eax
    jz 2f
    cstr rdi, "SELECT group_concat(id) FROM failed_jobs"
    xor esi, esi
    xor edx, edx
    call av_db_value
    test rdx, rdx
    jnz 11f
    cstr rdi, "\n   INFO  No retryable jobs found.\n\n"
    call av_print_cstr
    xor ebx, ebx
    jmp 9f
11: mov r12, rax                      # "1,2,3" -> walk it
    mov r13, rdx
    cstr rdi, "\n   INFO  Pushing failed queue jobs back onto the queue.\n\n"
    call av_print_cstr
    xor ebx, ebx
12: test r13, r13
    jz 9f
    mov rdi, r12
    mov rcx, r13
    mov al, ','
    repne scasb
    mov rsi, rdi
    sub rsi, r12                      # length incl. the comma (or the rest)
    mov rdx, rsi
    cmp byte ptr [r12 + rsi - 1], ','
    jne 14f
    dec rsi
14: push rdx
    sub rsp, 8
    mov rdi, r12
    call retry_one
    or ebx, eax
    add rsp, 8
    pop rdx
    add r12, rdx
    sub r13, rdx
    jmp 12b
2:  cstr rdi, "\n   INFO  Pushing failed queue jobs back onto the queue.\n\n"
    call av_print_cstr
    xor ebx, ebx
    mov r12d, 2
3:  mov rdi, r12
    call av_arg_n
    test rdx, rdx
    jz 8f
    mov rdi, rax
    mov rsi, rdx
    call retry_one
    or ebx, eax
    inc r12
    jmp 3b
8:  cstr rdi, "\n"
    call av_print_cstr
9:  mov eax, ebx
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

# retry failed job id (rdi,rsi): back onto its queue. rax = 0 ok / 1 missing
retry_one:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12, rsi
    mov [rsp], rdi
    mov [rsp + 8], rsi
    cstr rdi, "INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) SELECT queue, job, payload, 0, unixepoch(), unixepoch() FROM failed_jobs WHERE id = CAST(? AS INTEGER)"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    test rdx, rdx
    jz 8f
    cstr rdi, "DELETE FROM failed_jobs WHERE id = CAST(? AS INTEGER)"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    cstr rdi, "  "
    call av_print_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_print
    cstr rdi, " "
    call av_print_cstr
    mov edi, 64
    sub rdi, r12
    call dots
    cstr rdi, " \033[32mDONE\033[0m\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
8:  cstr rdi, "   ERROR  Unable to find failed job with ID ["
    call av_print_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_print
    cstr rdi, "].\n"
    call av_print_cstr
    mov eax, 1
9:  add rsp, 24
    pop r12
    pop rbx
    ret

action cmd_queue_forget
    sub rsp, 24
    mov edi, 2
    call av_arg_n
    test rdx, rdx
    jz 7f
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "DELETE FROM failed_jobs WHERE id = CAST(? AS INTEGER)"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    test rdx, rdx
    jz 8f
    cstr rdi, "\n   INFO  Failed job deleted successfully.\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 24
    ret
7:  cstr rdi, "usage: queue:forget <id>\n"
    call av_print_cstr
    mov eax, 1
    add rsp, 24
    ret
8:  cstr rdi, "\n   ERROR  No failed job matches the given ID.\n\n"
    call av_print_cstr
    mov eax, 1
    add rsp, 24
    ret

action cmd_queue_flush
    sub rsp, 8
    cstr rdi, "DELETE FROM failed_jobs"
    xor esi, esi
    xor edx, edx
    call av_db_run
    cstr rdi, "\n   INFO  All failed jobs deleted successfully.\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret

.section .rodata
dot_str:   .ascii "........................................................................"
space_str: .ascii "                                                                        "
