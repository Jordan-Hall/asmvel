# app/Http/Controllers/AuthController.s
.include "asmvel.inc"

controller AuthController_showLogin
    sub rsp, 8
    view "auth.login"
    add rsp, 8
    ret

controller AuthController_showRegister
    sub rsp, 8
    view "auth.register"
    add rsp, 8
    ret

# POST /login
controller AuthController_login
    push rbx
    push r12
    push r13
    input "email"
    mov rbx, rax
    mov r12, rdx
    input "password"
    mov rcx, rdx
    mov rdx, rax
    mov rdi, rbx
    mov rsi, r12
    call av_auth_attempt
    test eax, eax
    jz 1f
    flash "status", "Welcome back!"
    redirect_to "/dashboard"
    jmp 9f
1:  flash "error", "These credentials do not match our records."
    mov rsi, rbx
    mov rdx, r12
    cstr rdi, "old_email"
    call av_flash
    redirect_to "/login"
9:  pop r13
    pop r12
    pop rbx
    ret

# POST /register
controller AuthController_register
    push rbx
    push r12
    push r13
    sub rsp, 64                       # binds: name, email, password
    input "name"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    test rdx, rdx
    jz .Lreg_invalid
    mov [rsp], rax
    mov [rsp + 8], rdx
    input "email"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    test rdx, rdx
    jz .Lreg_invalid
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, "@"
    call av_find
    test rax, rax
    jle .Lreg_invalid
    input "password"
    cmp rdx, 8
    jb .Lreg_short
    mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_hash_password
    mov [rsp + 32], rax
    mov [rsp + 40], rdx
    cstr rdi, "INSERT INTO users (name, email, password) VALUES (?, ?, ?)"
    mov rsi, rsp
    mov edx, 3
    call av_db_run
    test eax, eax
    jnz .Lreg_taken
    cstr rdi, "SELECT id FROM users WHERE email = ?"
    lea rsi, [rsp + 16]
    mov edx, 1
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_auth_login
    # queue the welcome email (payload = the address)
    mov rsi, [rsp + 16]
    mov rdx, [rsp + 24]
    dispatch_job "SendWelcomeEmail"
    flash "status", "Account created. Welcome aboard!"
    redirect_to "/dashboard"
    jmp 9f
.Lreg_short:
    flash "error", "The password must be at least 8 characters."
    jmp 8f
.Lreg_taken:
    flash "error", "That email address is already registered."
    jmp 8f
.Lreg_invalid:
    flash "error", "Please enter your name and a valid email address."
8:  redirect_to "/register"
9:  add rsp, 64
    pop r13
    pop r12
    pop rbx
    ret

# POST /logout
controller AuthController_logout
    sub rsp, 8
    call av_auth_logout
    flash "status", "You have been logged out."
    redirect_to "/"
    add rsp, 8
    ret
