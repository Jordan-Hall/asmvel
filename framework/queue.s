# ============================================================================
#  queue.s - database queue (dispatch / queue:work) and task scheduler
# ============================================================================
.include "asmvel.inc"

.equ MAX_TRIES,   3
.equ RETRY_AFTER, 90       # seconds before a reserved job counts as stuck
.equ MAX_TASKS,   64

.weak __start_asmvel_jobs
.weak __stop_asmvel_jobs
.weak __start_asmvel_schedule
.weak __stop_asmvel_schedule

.bss
.balign 8
last_run:   .skip MAX_TASKS * 8
q_stop:     .skip 8
q_names:    .skip 16         # --queue list (p,l)
tsbuf:      .skip 32
wstatus:    .skip 8

.text
# (rax,rdx) = arena copy of text column rsi of statement rdi
col_dup:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    call sqlite3_column_text@PLT
    mov r13, rax
    mov rdi, rbx
    mov esi, r12d
    call sqlite3_column_bytes@PLT
    mov rdi, r13
    movsxd rsi, eax
    test rdi, rdi
    jnz 1f
    xor esi, esi
    lea rdi, [rip + empty]
1:  call av_dup
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
empty: .byte 0
default_q: .asciz "default"
.text

# print "  YYYY-MM-DD HH:MM:SS " prefix
print_stamp:
    sub rsp, 8
    cstr rdi, "  "
    call av_print_cstr
    call av_now
    mov rdi, rax
    lea rsi, [rip + tsbuf]
    call av_fmt_time
    lea rdi, [rip + tsbuf]
    mov rsi, rax
    call av_print
    cstr rdi, " "
    call av_print_cstr
    add rsp, 8
    ret

# Run function rax with (rdi,rsi) in a forked child.  rax = 0 success.
# The child exits with the handler's return value (0 = success).
run_forked:
    push rbx
    push r12
    push r13
    mov rbx, rax
    mov r12, rdi
    mov r13, rsi
    mov eax, SYS_fork
    syscall
    test rax, rax
    js 8f
    jnz 2f
    # child: fresh DB connection, then run
    call av_db_forget
    mov rdi, r12
    mov rsi, r13
    call rbx
    mov edi, eax
    and edi, 0xff
    mov eax, SYS_exit_group
    syscall
2:  mov rdi, rax
    lea rsi, [rip + wstatus]
    xor edx, edx
    xor r10d, r10d
    mov eax, SYS_wait4
    syscall
    cmp rax, -4                       # EINTR
    je 2b
    mov eax, [rip + wstatus]          # 0 = exited with status 0
    jmp 9f
8:  mov eax, 1
9:  pop r13
    pop r12
    pop rbx
    ret

sleep_ms:
    sub rsp, 24
    xor edx, edx
    mov rax, rdi
    mov ecx, 1000
    div rcx
    mov [rsp], rax
    imul rdx, rdx, 1000000
    mov [rsp + 8], rdx
    mov rdi, rsp
    xor esi, esi
    mov eax, SYS_nanosleep
    syscall
    add rsp, 24
    ret

# ================================================================ dispatch ==
# av_dispatch(rdi = job name C string, rsi = payload, rdx = len) -> rax = 0 ok
.globl av_dispatch
av_dispatch:
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    lea rdi, [rip + default_q]
    jmp av_dispatch_on

# dispatch(...)->onQueue(q): av_dispatch_on(rdi = queue C string, rsi = job, rdx = payload, rcx = len)
.globl av_dispatch_on
av_dispatch_on:
    push rbx
    push r12
    sub rsp, 56
    mov [rsp + 32], rdx
    mov [rsp + 40], rcx
    test rdx, rdx
    jnz 1f
    lea rax, [rip + empty]
    mov [rsp + 32], rax
1:  mov rbx, rsi
    mov r12, rdi
    call av_strlen
    mov [rsp], r12
    mov [rsp + 8], rax
    mov rdi, rbx
    call av_strlen
    mov [rsp + 16], rbx
    mov [rsp + 24], rax
    cstr rdi, "INSERT INTO jobs (queue, job, payload, attempts, available_at, created_at) VALUES (?, ?, ?, 0, unixepoch(), unixepoch())"
    mov rsi, rsp
    mov edx, 3
    call av_db_run
    add rsp, 56
    pop r12
    pop rbx
    ret

# rax = handler for job name (rdi,rsi) or 0
find_job:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    mov rbx, [rip + __start_asmvel_jobs@GOTPCREL]
1:  mov rax, [rip + __stop_asmvel_jobs@GOTPCREL]
    test rbx, rbx
    jz 8f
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
2:  mov rax, [rbx + 8]
    jmp 9f
8:  xor eax, eax
9:  pop r13
    pop r12
    pop rbx
    ret

# ============================================================== queue:work ==
# av_queue_work(rdi = 1 to stop when the queue is empty)
.globl av_queue_work
av_queue_work:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 104
    # [rsp]     binds (2 x 16)
    # [rsp+32]  job id (p,l)   [rsp+48] name (p,l)   [rsp+64] payload (p,l)
    # [rsp+80]  attempts       [rsp+88] start us
    mov [rip + q_stop], rdi
    # --queue=high,default : the queues to work, in priority order
    cstr rdi, "--queue"
    call av_option
    test rdx, rdx
    jnz 1f
    lea rax, [rip + default_q]
    mov edx, 7
1:  mov [rip + q_names], rax
    mov [rip + q_names + 8], rdx
    cstr rdi, "\n   INFO  Processing jobs from the ["
    call av_print_cstr
    mov rdi, [rip + q_names]
    mov rsi, [rip + q_names + 8]
    call av_print
    cstr rdi, "] queue.\n\n"
    call av_print_cstr
.Lq_loop:
    call av_arena_mark
    mov rbp, rax
    cstr rdi, "UPDATE jobs SET reserved_at = unixepoch(), attempts = attempts + 1 WHERE id = (SELECT id FROM jobs WHERE (reserved_at IS NULL OR reserved_at < unixepoch() - 90) AND available_at <= unixepoch() AND instr(',' || ?1 || ',', ',' || queue || ',') > 0 ORDER BY instr(',' || ?1 || ',', ',' || queue || ','), id LIMIT 1) RETURNING id, job, payload, attempts"
    lea rsi, [rip + q_names]
    mov edx, 1
    call av_db_prepare
    mov rbx, rax
    mov rdi, rax
    call sqlite3_step@PLT
    cmp eax, SQLITE_ROW
    jne .Lq_none
    mov rdi, rbx
    xor esi, esi
    call col_dup
    mov [rsp + 32], rax
    mov [rsp + 40], rdx
    mov rdi, rbx
    mov esi, 1
    call col_dup
    mov [rsp + 48], rax
    mov [rsp + 56], rdx
    mov rdi, rbx
    mov esi, 2
    call col_dup
    mov [rsp + 64], rax
    mov [rsp + 72], rdx
    mov rdi, rbx
    mov esi, 3
    call sqlite3_column_int64@PLT
    mov [rsp + 80], rax
    mov rdi, rbx
    call sqlite3_step@PLT             # finish the statement so the write commits
    mov rdi, rbx
    call sqlite3_finalize@PLT
    # ---- run it
    call print_stamp
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    call av_print
    cstr rdi, " ... RUNNING\n"
    call av_print_cstr
    call av_now_us
    mov [rsp + 88], rax
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    call find_job
    test rax, rax
    jz .Lq_unknown
    mov rdi, [rsp + 64]
    mov rsi, [rsp + 72]
    call run_forked
    mov r12d, eax
    call print_stamp
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    call av_print
    test r12d, r12d
    jnz .Lq_failed
    cstr rdi, " ... DONE "
    call av_print_cstr
    call av_now_us
    sub rax, [rsp + 88]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call av_print_int
    cstr rdi, "ms\n"
    call av_print_cstr
    lea rax, [rsp + 32]
    mov rcx, [rax]
    mov [rsp], rcx
    mov rcx, [rax + 8]
    mov [rsp + 8], rcx
    cstr rdi, "DELETE FROM jobs WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    jmp .Lq_next

.Lq_unknown:
    call print_stamp
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    call av_print
    mov qword ptr [rsp + 80], MAX_TRIES   # no handler: fail permanently
    lea r13, [rip + msg_unknown]
    jmp .Lq_fail_common
.Lq_failed:
    lea r13, [rip + msg_failed]
.Lq_fail_common:
    cmp qword ptr [rsp + 80], MAX_TRIES
    jl .Lq_retry
    cstr rdi, " ... FAIL\n"
    call av_print_cstr
    mov rax, [rsp + 32]
    mov [rsp], rax
    mov rax, [rsp + 40]
    mov [rsp + 8], rax
    mov [rsp + 16], r13
    mov rdi, r13
    call av_strlen
    mov [rsp + 24], rax
    cstr rdi, "INSERT INTO failed_jobs (queue, job, payload, exception, failed_at) SELECT queue, job, payload, ?2, datetime('now') FROM jobs WHERE id = ?1"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    cstr rdi, "DELETE FROM jobs WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    jmp .Lq_next
.Lq_retry:
    cstr rdi, " ... RETRY (attempt "
    call av_print_cstr
    mov rdi, [rsp + 80]
    call av_print_int
    cstr rdi, ")\n"
    call av_print_cstr
    mov rax, [rsp + 32]
    mov [rsp], rax
    mov rax, [rsp + 40]
    mov [rsp + 8], rax
    cstr rdi, "UPDATE jobs SET reserved_at = NULL, available_at = unixepoch() + attempts * 5 WHERE id = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    jmp .Lq_next

.Lq_none:
    mov rdi, rbx
    call sqlite3_finalize@PLT
    cmp qword ptr [rip + q_stop], 0
    jne .Lq_done
    mov edi, 1000
    call sleep_ms
.Lq_next:
    mov rdi, rbp
    call av_arena_reset
    jmp .Lq_loop
.Lq_done:
    xor eax, eax
    add rsp, 104
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.section .rodata
msg_failed:  .asciz "Job handler returned an error or crashed"
msg_unknown: .asciz "No handler registered for this job"
.text

# ============================================================ scheduler ====
# rax = number of tasks ; rbx-style iteration done by callers
task_count:
    mov rax, [rip + __start_asmvel_schedule@GOTPCREL]
    test rax, rax
    jz 1f
    mov rcx, [rip + __stop_asmvel_schedule@GOTPCREL]
    sub rcx, rax
    mov rax, rcx
    xor edx, edx
    mov ecx, 24
    div rcx
    ret
1:  xor eax, eax
    ret

# schedule:list
.globl av_schedule_list
av_schedule_list:
    push rbx
    push r12
    push r13
    call task_count
    mov r12, rax
    mov rbx, [rip + __start_asmvel_schedule@GOTPCREL]
    test r12, r12
    jnz 1f
    cstr rdi, "  No scheduled tasks.\n"
    call av_print_cstr
    jmp 9f
1:  cstr rdi, "\n  EVERY     NEXT DUE              TASK\n"
    call av_print_cstr
2:  test r12, r12
    jz 9f
    cstr rdi, "  "
    call av_print_cstr
    mov rdi, [rbx]
    call av_print_int
    cstr rdi, "s\t    "
    call av_print_cstr
    call av_now
    xor edx, edx
    mov rcx, [rbx]
    div rcx
    inc rax
    imul rdi, rax, 1
    imul rdi, [rbx]
    lea rsi, [rip + tsbuf]
    call av_fmt_time
    lea rdi, [rip + tsbuf]
    mov rsi, rax
    call av_print
    cstr rdi, "   "
    call av_print_cstr
    mov rdi, [rbx + 16]
    call av_print_cstr
    cstr rdi, "\n"
    call av_print_cstr
    add rbx, 24
    dec r12
    jmp 2b
9:  pop r13
    pop r12
    pop rbx
    ret

# Run every task that is due at unix time rdi (now % every == 0, once per second)
run_due:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r14, rdi
    call task_count
    mov r12, rax
    mov rbx, [rip + __start_asmvel_schedule@GOTPCREL]
    xor r13d, r13d                    # index
1:  cmp r13, r12
    jae 9f
    cmp r13, MAX_TASKS
    jae 9f
    lea rcx, [rip + last_run]
    cmp [rcx + r13*8], r14
    je 3f
    mov rcx, [rbx]
    test rcx, rcx
    jz 3f
    mov rax, r14
    xor edx, edx
    div rcx
    test rdx, rdx
    jnz 3f
    lea rcx, [rip + last_run]
    mov [rcx + r13*8], r14
    call print_stamp
    cstr rdi, "Running ["
    call av_print_cstr
    mov rdi, [rbx + 16]
    call av_print_cstr
    cstr rdi, "] "
    call av_print_cstr
    call av_now_us
    mov r15, rax
    mov rax, [rbx + 8]
    xor edi, edi
    xor esi, esi
    call run_forked
    test eax, eax
    jnz 2f
    cstr rdi, "DONE "
    call av_print_cstr
    call av_now_us
    sub rax, r15
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call av_print_int
    cstr rdi, "ms\n"
    call av_print_cstr
    jmp 3f
2:  cstr rdi, "FAIL\n"
    call av_print_cstr
3:  add rbx, 24
    inc r13
    jmp 1b
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# schedule:work - check every second, run due tasks
.globl av_schedule_work
av_schedule_work:
    push rbx
    cstr rdi, "\n   INFO  Running scheduled tasks every second.\n\n"
    call av_print_cstr
1:  call av_arena_mark
    mov rbx, rax
    call av_now
    mov rdi, rax
    call run_due
    mov rdi, rbx
    call av_arena_reset
    mov edi, 250
    call sleep_ms
    jmp 1b

# schedule:run - run tasks due this minute-aligned instant once (cron entry point)
.globl av_schedule_run
av_schedule_run:
    sub rsp, 8
    call av_now
    xor edx, edx
    mov ecx, 60
    div rcx
    imul rdi, rax, 60
    call run_due
    xor eax, eax
    add rsp, 8
    ret
