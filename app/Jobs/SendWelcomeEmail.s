# app/Jobs/SendWelcomeEmail.s - queued job: rdi = payload, rsi = len. Return 0 on success.
.include "asmvel.inc"

job "SendWelcomeEmail", SendWelcomeEmail
job "AlwaysFails", AlwaysFails

action SendWelcomeEmail
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    # A real app would talk SMTP here; we "send" to storage/logs/mail.log.
    call av_sb_reset
    cstr rdi, "To: "
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    cstr rdi, "\nSubject: Welcome to Asmvel!\n\nThanks for signing up.\n---\n"
    call av_sb_cstr
    call av_sb_finish
    mov rsi, rax
    cstr rdi, "storage/logs/mail.log"
    call av_append_file
    log_info "welcome email sent"
    xor eax, eax
    add rsp, 8
    pop r12
    pop rbx
    ret

# Demonstrates retries and failed_jobs
action AlwaysFails
    mov eax, 1
    ret
