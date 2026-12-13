# app/Http/Controllers/Auth/EmailVerificationController.s - MustVerifyEmail
#   GET  /verify-email                     Verify_notice  (verification.notice)
#   GET  /verify-email/{id}/{hash}         Verify_verify  (verification.verify; auth, signed, throttle)
#   POST /email/verification-notification  Verify_send    (verification.send; auth, throttle)
#
# The link is a temporary signed URL (60 minutes); {hash} is sha256(email),
# so a link stops working once the address changes.
.include "asmvel.inc"

controller Verify_notice
    sub rsp, 8
    call is_verified
    test eax, eax
    jz 1f
    redirect_route "dashboard"
    jmp 9f
1:  view "auth.verify-email"
9:  add rsp, 8
    ret

controller Verify_verify
    push rbx
    push r12
    sub rsp, 8
    call av_auth_id
    mov rbx, rax
    mov r12, rdx
    param "id"
    mov rdi, rax
    mov rsi, rdx
    mov rdx, rbx
    mov rcx, r12
    call av_streq
    test eax, eax
    jz .Lforbidden
    strlit rdi, rsi, "email"
    call av_auth_user_col
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    mov rbx, rax
    param "hash"
    cmp rdx, 64
    jne .Lforbidden
    mov rdi, rax
    mov rsi, rbx
    mov edx, 64
    call av_memeq_ct
    test eax, eax
    jz .Lforbidden
    call is_verified
    test eax, eax
    jnz 1f
    call av_auth_id
    mov [rip + vbind], rax
    mov [rip + vbind + 8], rdx
    cstr rdi, "UPDATE users SET email_verified_at = CURRENT_TIMESTAMP WHERE id = ? AND email_verified_at IS NULL"
    lea rsi, [rip + vbind]
    mov edx, 1
    call av_db_run
    strlit rdi, rsi, "email"
    call av_auth_user_col
    event "Verified", rax, rdx
1:  redirect_to "/dashboard?verified=1"
    jmp 9f
.Lforbidden:
    mov edi, 403
    xor esi, esi
    call av_abort_msg
9:  add rsp, 8
    pop r12
    pop rbx
    ret

controller Verify_send
    sub rsp, 8
    call is_verified
    test eax, eax
    jz 1f
    redirect_route "dashboard"
    jmp 9f
1:  strlit rdi, rsi, "email"
    call av_auth_user_col
    mov rdi, rax
    mov rsi, rdx
    call SendEmailVerificationNotification
    flash "status", "A new verification link has been sent to the email address you provided during registration."
    redirect_route "verification.notice"
9:  add rsp, 8
    ret

# eax = 1 if the signed-in user has verified their address
is_verified:
    sub rsp, 8
    strlit rdi, rsi, "email_verified_at"
    call av_auth_user_col
    xor eax, eax
    test rdx, rdx
    setnz al
    add rsp, 8
    ret

# Listener for Registered (and the resend button): rdi = email, rsi = len.
# Mails a signed verification link unless the address is already verified.
action SendEmailVerificationNotification
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi
    mov r12, rsi
    mov [rsp], rdi
    mov [rsp + 8], rsi
    cstr rdi, "SELECT id FROM users WHERE email = ? AND email_verified_at IS NULL"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jz 9f
    mov r13, rax
    mov [rsp + 8], rdx                # id length
    mov rdi, rbx
    mov rsi, r12
    call av_sha256_hex
    mov [rsp], rax
    call av_sb_reset
    cstr rdi, "/verify-email/"
    call av_sb_cstr
    mov rdi, r13
    mov rsi, [rsp + 8]
    call av_sb_mem
    mov edi, '/'
    call av_sb_char
    mov rdi, [rsp]
    mov esi, 64
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    mov edx, 3600
    call av_signed_url
    mov rdi, rax
    mov rsi, rdx
    call av_url
    mov rsi, rax
    cstr rdi, "url"
    call av_view_with
    mov rdi, rbx
    mov rsi, r12
    cstr rdx, "Verify Email Address"
    cstr rcx, "emails.verify-email"
    call av_mail_view
9:  xor eax, eax                      # never stop other Registered listeners
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

.bss
.balign 8
vbind: .skip 16
