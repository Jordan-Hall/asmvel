# app/Http/Controllers/Auth/PasswordResetController.s - Breeze's password reset flow
#   GET  /forgot-password          PasswordReset_create   (password.request)
#   POST /forgot-password          PasswordReset_store    (password.email)
#   GET  /reset-password/{token}   PasswordReset_edit     (password.reset)
#   POST /reset-password           PasswordReset_update   (password.store)
#
# Tokens: 32 random bytes, emailed in the link; only sha256(token) is stored.
# They expire after AUTH_PASSWORD_TIMEOUT minutes (default 60), and one email
# can ask for a new link at most once a minute. The response never says
# whether the address has an account.
.include "asmvel.inc"

command "auth:clear-resets", cmd_clear_resets, "Flush expired password reset tokens"

controller PasswordReset_create
    sub rsp, 8
    view "auth.forgot-password"
    add rsp, 8
    ret

# POST /forgot-password
controller PasswordReset_store
    push rbx
    push r12
    push r13
    sub rsp, 80                       # [0] email bind  [16] token hash bind  [48] itoa buffer
    validate "email:required|string|email", 9f
    input "email"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "SELECT id FROM users WHERE email = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jz .Lsent                         # no such user: same answer
    cstr rdi, "SELECT 1 FROM password_reset_tokens WHERE email = ? AND created_at > unixepoch() - 60"
    mov rsi, rsp
    mov edx, 1
    call av_db_value
    test rax, rax
    jnz .Lsent                        # throttled: a link went out < 60 s ago
    mov edi, 32
    call av_random_hex
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    cstr rdi, "INSERT INTO password_reset_tokens (email, token, created_at) VALUES (?1, ?2, unixepoch()) ON CONFLICT(email) DO UPDATE SET token = excluded.token, created_at = excluded.created_at"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    # url('/reset-password/<token>?email=<email>')
    call av_sb_reset
    cstr rdi, "/reset-password/"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    cstr rdi, "?email="
    call av_sb_cstr
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call av_sb_urlencode
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_url
    mov rsi, rax
    cstr rdi, "url"
    call av_view_with
    cstr rdi, "AUTH_PASSWORD_TIMEOUT"
    mov esi, 60
    call av_env_int
    lea rsi, [rsp + 48]
    mov rdi, rax
    call av_itoa
    lea rdi, [rsp + 48]
    mov rsi, rax
    call av_dup
    mov rsi, rax
    cstr rdi, "expire"
    call av_view_with
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    cstr rdx, "Reset Password Notification"
    cstr rcx, "emails.reset-password"
    call av_mail_view
.Lsent:
    flash "status", "We have emailed your password reset link."
    redirect_route "password.request"
9:  add rsp, 80
    pop r13
    pop r12
    pop rbx
    ret

# GET /reset-password/{token}?email=...
controller PasswordReset_edit
    sub rsp, 8
    param "token"
    mov rsi, rax
    cstr rdi, "token"
    call av_view_with
    cstr rdi, "email"
    call av_query
    mov rsi, rax
    cstr rdi, "email"
    call av_view_with
    view "auth.reset-password"
    add rsp, 8
    ret

# POST /reset-password
controller PasswordReset_update
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 72                       # [0] email bind  [16] new hash bind  [32] lifetime  [40] itoa buffer
    validate "token:required|string;email:required|string|email;password:required|string|confirmed|min:8", 9f
    input "email"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp], rax
    mov [rsp + 8], rdx
    cstr rdi, "AUTH_PASSWORD_TIMEOUT"
    mov esi, 60
    call av_env_int
    imul rax, rax, 60
    mov [rsp + 32], rax
    call av_now
    sub rax, [rsp + 32]
    lea rsi, [rsp + 40]                # cutoff as text, bind 2
    mov rdi, rax
    call av_itoa
    lea rdi, [rsp + 40]
    mov rsi, rax
    call av_dup
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    cstr rdi, "SELECT token FROM password_reset_tokens WHERE email = ?1 AND created_at > CAST(?2 AS INTEGER)"
    mov rsi, rsp
    mov edx, 2
    call av_db_value
    cmp rdx, 64
    jne .Linvalid
    mov r13, rax
    input "token"
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    mov rdi, rax
    mov rsi, r13
    mov edx, 64
    call av_memeq_ct
    test eax, eax
    jz .Linvalid
    input "password"
    mov rdi, rax
    mov rsi, rdx
    call av_hash_password
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    cstr rdi, "UPDATE users SET password = ?2, remember_token = NULL, updated_at = CURRENT_TIMESTAMP WHERE email = ?1"
    mov rsi, rsp
    mov edx, 2
    call av_db_run
    cstr rdi, "DELETE FROM password_reset_tokens WHERE email = ?"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    # sign out every session of this user (the old password may be known)
    cstr rdi, "DELETE FROM sessions WHERE user_id = (SELECT id FROM users WHERE email = ?)"
    mov rsi, rsp
    mov edx, 1
    call av_db_run
    mov rax, [rsp]
    mov rcx, [rsp + 8]
    event "PasswordReset", rax, rcx
    flash "status", "Your password has been reset."
    redirect_route "login"
    jmp 9f
.Linvalid:
    strlit rsi, rdx, "This password reset token is invalid."
    cstr rdi, "email"
    call av_validation_fail
9:  add rsp, 72
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

action cmd_clear_resets
    sub rsp, 8
    cstr rdi, "DELETE FROM password_reset_tokens WHERE created_at < unixepoch() - 60 * CAST(? AS INTEGER)"
    call clear_binds
    call av_db_run
    cstr rdi, "\n   INFO  Expired reset tokens cleared successfully.\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret

# rsi = binds (AUTH_PASSWORD_TIMEOUT as text), edx = 1; keeps rdi
clear_binds:
    push rbx
    sub rsp, 32
    mov rbx, rdi
    cstr rdi, "AUTH_PASSWORD_TIMEOUT"
    mov esi, 60
    call av_env_int
    mov rdi, rax
    mov rsi, rsp
    call av_itoa
    mov rdi, rsp
    mov rsi, rax
    call av_dup
    lea rdi, [rip + cr_bind]
    mov [rdi], rax
    mov [rdi + 8], rdx
    mov rsi, rdi
    mov rdi, rbx
    mov edx, 1
    add rsp, 32
    pop rbx
    ret

.bss
.balign 8
cr_bind: .skip 16
