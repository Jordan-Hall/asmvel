# app/Jobs/SendWelcomeEmail.s - queued job: rdi = payload, rsi = len. Return 0 on success.
# Payload = the recipient address; the body is resources/views/emails/welcome.html.
.include "asmvel.inc"

job "SendWelcomeEmail", SendWelcomeEmail
job "AlwaysFails", AlwaysFails

action SendWelcomeEmail
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    # Mail::to($email)->send(new WelcomeMail) - the mailer comes from MAIL_MAILER
    mov rsi, rbx
    mov rdx, r12
    cstr rdi, "email"
    call av_view_with
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "Welcome to Asmvel!"
    cstr rcx, "emails.welcome"
    call av_mail_view
    test rax, rax
    jnz 9f                            # failed: the worker retries with backoff
    log_info "welcome email sent"
    xor eax, eax
9:  add rsp, 8
    pop r12
    pop rbx
    ret

# Demonstrates retries and failed_jobs
action AlwaysFails
    mov eax, 1
    ret
