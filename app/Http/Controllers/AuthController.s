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

# POST /login   (LoginRequest: validation + 5 attempts per email|ip per minute)
controller AuthController_login
    push rbx
    push r12
    push r13
    push r14
    push r15
    validate "email:required|string|email;password:required|string", 9f
    call throttle_key
    mov r14, rax
    mov r15, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_rate_attempts
    cmp rax, 5
    jae .Llogin_locked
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
    input "remember"                  # Auth::attempt($credentials, $remember)
    test rax, rax
    jz .Llogin_no_remember
    call av_auth_id
    mov rdi, rax
    mov rsi, rdx
    call av_auth_remember
.Llogin_no_remember:
    mov rdi, r14
    mov rsi, r15
    call av_rate_clear
    flash "status", "Welcome back!"
    redirect_route "dashboard"
    jmp 9f
1:  mov rdi, r14
    mov rsi, r15
    mov edx, 5
    mov ecx, 60
    call av_rate_hit
    strlit rdi, rsi, "auth.failed"
    call av_trans_find
    test rax, rax
    jnz 2f
    strlit rax, rdx, "These credentials do not match our records."
2:  mov rsi, rax
    cstr rdi, "email"
    call av_validation_fail
    jmp 9f
.Llogin_locked:
    mov r13, rdx                      # seconds until the window resets
    strlit rdi, rsi, "auth.throttle"
    call av_trans_find
    test rax, rax
    jnz 3f
    strlit rax, rdx, "Too many login attempts. Please try again in :seconds seconds."
3:  mov rbx, rax
    mov r12, rdx
    mov rdi, rax
    mov rsi, rdx
    strlit rdx, rcx, ":seconds"
    call av_find
    mov r14, rax
    call av_sb_reset
    test r14, r14
    js 4f
    mov rdi, rbx
    mov rsi, r14
    call av_sb_mem
    mov rdi, r13
    call av_sb_int
    lea rdi, [rbx + r14 + 8]
    mov rsi, r12
    sub rsi, r14
    sub rsi, 8
    call av_sb_mem
    jmp 5f
4:  mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
5:  call av_sb_finish
    mov rsi, rax
    cstr rdi, "email"
    call av_validation_fail
9:  pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = "login:<lowercased email>|<client ip>"
throttle_key:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    call av_client_ip
    mov r13, rax
    mov r14, rdx
    input "email"
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rbx, rax
    mov r12, rdx
    xor ecx, ecx
1:  cmp rcx, r12
    jae 2f
    movzx eax, byte ptr [rbx + rcx]
    lea edx, [rax - 'A']
    cmp edx, 25
    ja 11f
    add eax, 32
    mov [rbx + rcx], al
11: inc rcx
    jmp 1b
2:  call av_sb_reset
    cstr rdi, "login:"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    mov dil, '|'
    call av_sb_char
    mov rdi, r13
    mov rsi, r14
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# POST /register
controller AuthController_register
    push rbx
    push r12
    push r13
    sub rsp, 64                       # binds: name, email, password
    validate "name:required|string|max:255;email:required|string|lowercase|email|max:255|unique:users;password:required|confirmed|min:8", 9f
    input "name"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp], rax
    mov [rsp + 8], rdx
    input "email"
    mov rdi, rax
    mov rsi, rdx
    call av_trim
    mov [rsp + 16], rax
    mov [rsp + 24], rdx
    input "password"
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
    jz 1f
    strlit rsi, rdx, "The email has already been taken."
    cstr rdi, "email"
    call av_validation_fail           # lost a race with another sign-up
    jmp 9f
1:  cstr rdi, "SELECT id FROM users WHERE email = ?"
    lea rsi, [rsp + 16]
    mov edx, 1
    call av_db_value
    mov rdi, rax
    mov rsi, rdx
    call av_auth_login
    # event(new Registered($user)); listeners queue the welcome email
    mov rax, [rsp + 16]
    mov rcx, [rsp + 24]
    event "Registered", rax, rcx
    flash "status", "Account created. Welcome aboard!"
    redirect_route "dashboard"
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
