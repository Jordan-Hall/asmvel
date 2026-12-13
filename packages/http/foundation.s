# foundation.s - framework-level HTTP pieces that Laravel ships in
# bootstrap/app.php and Illuminate\Foundation:
#
#   HandleCors                         global; CORS_* settings, /api/* paths
#   PreventRequestsDuringMaintenance   global; `down` / `up` commands
#   GET /up                            health route
#   about                              environment overview
#
# CORS settings (config/cors.php):
#   CORS_ALLOWED_ORIGINS        "*" (default) or a comma list of origins
#   CORS_SUPPORTS_CREDENTIALS   true -> Access-Control-Allow-Credentials
#   CORS_EXPOSED_HEADERS        Access-Control-Expose-Headers
#   CORS_MAX_AGE                seconds a preflight may be cached (default 0)
.include "asmvel.inc"

global_middleware av_mw_cors
global_middleware av_mw_maintenance

route GET, "/up", av_health_up, "health"

command "down", cmd_down, "Put the application into maintenance mode [--secret=] [--with-secret] [--retry=] [--refresh=] [--status=]"
command "up", cmd_up, "Bring the application out of maintenance mode"
command "about", cmd_about, "Display basic information about your application"

.text
# =================================================================== CORS ===
.globl av_mw_cors
av_mw_cors:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                       # [0] allowed list C string  [8] credentials?
    mov rbx, rdi                      # next
    call av_path
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "/api/"
    call av_starts_with
    test eax, eax
    jz .Lcors_next
    cstr rdi, "Origin"
    call av_header
    test rdx, rdx
    jz .Lcors_next
    mov r12, rax                      # origin
    mov r13, rdx
    cstr rdi, "CORS_SUPPORTS_CREDENTIALS"
    call av_env
    xor ecx, ecx
    cmp rdx, 4
    jne 1f
    mov eax, [rax]
    or eax, 0x20202020
    cmp eax, 0x65757274               # "true"
    sete cl
1:  mov [rsp + 8], rcx
    # Allow-Origin: "*", or the request origin when it is allowed
    cstr rdi, "CORS_ALLOWED_ORIGINS"
    call av_env
    test rdx, rdx
    jz .Lcors_any
    cmp rdx, 1
    jne 2f
    cmp byte ptr [rax], '*'
    je .Lcors_any
2:  mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call av_list_contains
    test eax, eax
    jz .Lcors_denied
    jmp .Lcors_echo
.Lcors_any:
    cmp qword ptr [rsp + 8], 0        # "*" cannot carry credentials
    jne .Lcors_echo
    cstr rdi, "Access-Control-Allow-Origin"
    strlit rsi, rdx, "*"
    call av_add_header
    jmp .Lcors_cred
.Lcors_echo:
    cstr rdi, "Access-Control-Allow-Origin"
    mov rsi, r12
    mov rdx, r13
    call av_add_header
    cstr rdi, "Vary"
    strlit rsi, rdx, "Origin"
    call av_add_header
.Lcors_cred:
    cmp qword ptr [rsp + 8], 0
    je 3f
    cstr rdi, "Access-Control-Allow-Credentials"
    strlit rsi, rdx, "true"
    call av_add_header
3:  # preflight?
    call av_method
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "OPTIONS"
    call av_streq_cstr
    test eax, eax
    jz .Lcors_actual
    cstr rdi, "Access-Control-Request-Method"
    call av_header
    test rdx, rdx
    jz .Lcors_actual
    mov rsi, rax                      # allowed_methods ['*']: echo it
    cstr rdi, "Access-Control-Allow-Methods"
    call av_add_header
    cstr rdi, "Access-Control-Request-Headers"
    call av_header
    test rdx, rdx
    jz 4f
    mov rsi, rax
    cstr rdi, "Access-Control-Allow-Headers"
    call av_add_header
4:  cstr rdi, "CORS_MAX_AGE"
    xor esi, esi
    call av_env_int
    test rax, rax
    jle 5f
.weak av_add_header_int
    lea rcx, [rip + av_add_header_int]
    test rcx, rcx
    jz 5f
    mov rdi, rax
    cstr rsi, "Access-Control-Max-Age"
    call rcx
5:  cstr rdi, "Vary"
    strlit rsi, rdx, "Access-Control-Request-Method, Access-Control-Request-Headers"
    call av_add_header
    mov edi, 204
    call av_status
    jmp .Lcors_done
.Lcors_actual:
    cstr rdi, "CORS_EXPOSED_HEADERS"
    call av_env
    test rdx, rdx
    jz .Lcors_next
    mov rsi, rax
    cstr rdi, "Access-Control-Expose-Headers"
    call av_add_header
    jmp .Lcors_next
.Lcors_denied:                        # no CORS headers: the browser blocks it
    cstr rdi, "Vary"
    strlit rsi, rdx, "Origin"
    call av_add_header
.Lcors_next:
    mov rax, rbx
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    jmp rax
.Lcors_done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# ======================================================= maintenance mode ===
# storage/framework/down holds {"secret":..,"retry":..,"refresh":..,"status":..}
.globl av_mw_maintenance
av_mw_maintenance:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov eax, SYS_access
    lea rdi, [rip + down_path]
    xor esi, esi                      # F_OK
    syscall
    test rax, rax
    jnz .Lmm_next
    lea rdi, [rip + down_path]
    call av_read_file
    test rax, rax
    jz .Lmm_next
    mov r12, rax
    mov r13, rdx
    mov rdi, r12
    mov rsi, r13
    strlit rdx, rcx, "secret"
    call av_json_get
    test rdx, rdx
    jz .Lmm_down
    mov r14, rax                      # secret
    mov r15, rdx
    mov rdi, rax
    mov rsi, rdx
    call bypass_value
    mov [rsp], rax                    # expected cookie (64 hex)
    # GET /<secret>: set the bypass cookie and go home
    call av_path
    lea rcx, [r15 + 1]
    cmp rdx, rcx
    jne 1f
    cmp byte ptr [rax], '/'
    jne 1f
    lea rdi, [rax + 1]
    mov rsi, r14
    mov rdx, r15
    call av_memeq_ct
    test eax, eax
    jz 1f
    call av_sb_reset
    lea rdi, [rip + bypass_cookie]
    call av_sb_cstr
    mov edi, '='
    call av_sb_char
    mov rdi, [rsp]
    mov esi, 64
    call av_sb_mem
    cstr rdi, "; Path=/; HttpOnly; SameSite=Lax; Max-Age=43200"
    call av_sb_cstr
    call av_is_secure
    test eax, eax
    jz 0f
    cstr rdi, "; Secure"
    call av_sb_cstr
0:  call av_sb_finish
    mov rsi, rax
    cstr rdi, "Set-Cookie"
    call av_add_header
    cstr rdi, "/"
    call av_redirect
    jmp .Lmm_done
1:  lea rdi, [rip + bypass_cookie]
    call av_cookie
    cmp rdx, 64
    jne .Lmm_down
    mov rdi, rax
    mov rsi, [rsp]
    mov edx, 64
    call av_memeq_ct
    test eax, eax
    jnz .Lmm_next
.Lmm_down:
    mov rdi, r12
    mov rsi, r13
    strlit rdx, rcx, "retry"
    call av_json_get
    test rdx, rdx
    jz 2f
    mov rsi, rax
    cstr rdi, "Retry-After"
    call av_add_header
2:  mov rdi, r12
    mov rsi, r13
    strlit rdx, rcx, "refresh"
    call av_json_get
    test rdx, rdx
    jz 3f
    mov rsi, rax
    cstr rdi, "Refresh"
    call av_add_header
3:  mov rdi, r12
    mov rsi, r13
    strlit rdx, rcx, "status"
    call av_json_get
    mov ebx, 503
    test rdx, rdx
    jz 4f
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test rdx, rdx
    jz 4f
    cmp rax, 100
    jb 4f
    cmp rax, 599
    ja 4f
    mov rbx, rax
4:  mov rdi, rbx
    call av_abort
    jmp .Lmm_done
.Lmm_next:
    mov rax, rbx
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    jmp rax
.Lmm_done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# (rax,rdx) = hex sha256("asmvel-maintenance|" + secret (rdi,rsi))
bypass_value:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    cstr rdi, "asmvel-maintenance|"
    call av_sb_cstr
    mov rdi, rbx
    mov rsi, r12
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_sha256_hex
    add rsp, 8
    pop r12
    pop rbx
    ret

# down [--secret=s | --with-secret] [--retry=s] [--refresh=s] [--status=n]
action cmd_down
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    xor r14d, r14d                    # secret
    xor r15d, r15d
    cstr rdi, "--secret"
    call av_option
    test rdx, rdx
    jz 1f
    mov r14, rax
    mov r15, rdx
    jmp 2f
1:  cstr rdi, "--with-secret"
    call av_option
    test rax, rax
    jz 2f
    mov edi, 16
    call av_random_hex
    mov r14, rax
    mov r15, rdx
2:  lea rdi, [rip + fw_dir]
    call av_mkdir_p
    call av_sb_reset
    mov edi, '{'
    call av_sb_char
    cstr rdi, "\"time\":"
    call av_sb_cstr
    call av_now
    mov rdi, rax
    call av_sb_int
    test r15, r15
    jz 3f
    cstr rdi, ",\"secret\":"
    call av_sb_cstr
.weak av_sb_json_str
    lea rcx, [rip + av_sb_json_str]
    test rcx, rcx
    jz 3f
    mov rdi, r14
    mov rsi, r15
    call rcx
3:  cstr rdi, "--retry"
    lea rsi, [rip + k_retry]
    call down_int
    cstr rdi, "--refresh"
    lea rsi, [rip + k_refresh]
    call down_int
    cstr rdi, "--status"
    lea rsi, [rip + k_status]
    call down_int
    mov edi, '}'
    call av_sb_char
    call av_sb_finish
    mov rsi, rax
    lea rdi, [rip + down_path]
    call av_write_file
    test rax, rax
    jnz 8f
    cstr rdi, "\n   INFO  Application is now in maintenance mode.\n\n"
    call av_print_cstr
    test r15, r15
    jz 4f
    cstr rdi, "   INFO  You may bypass maintenance mode via ["
    call av_print_cstr
    call av_sb_reset
    mov edi, '/'
    call av_sb_char
    mov rdi, r14
    mov rsi, r15
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_url
    mov rdi, rax
    mov rsi, rdx
    call av_print
    cstr rdi, "].\n\n"
    call av_print_cstr
4:  xor eax, eax
    jmp 9f
8:  cstr rdi, "\n   ERROR  Failed to enter maintenance mode.\n\n"
    call av_print_cstr
    mov eax, 1
9:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# append ,"key":<int> when option rdi has a numeric value; rsi = key C string
down_int:
    push rbx
    push r12
    push r13
    mov rbx, rsi
    call av_option
    test rdx, rdx
    jz 9f
    mov r12, rax
    mov r13, rdx
    mov rdi, rax
    mov rsi, rdx
    call av_atoi
    test rdx, rdx
    jz 9f
    mov edi, ','
    call av_sb_char
    mov edi, '"'
    call av_sb_char
    mov rdi, rbx
    call av_sb_cstr
    cstr rdi, "\":"
    call av_sb_cstr
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
9:  pop r13
    pop r12
    pop rbx
    ret

action cmd_up
    sub rsp, 8
    lea rdi, [rip + down_path]
    call av_unlink
    test rax, rax
    jnz 1f
    cstr rdi, "\n   INFO  Application is now live.\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
1:  cstr rdi, "\n   INFO  Application is already up.\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret

# ============================================================== GET /up ===
controller av_health_up
    sub rsp, 8
    cstr rdi, "SELECT 1"              # the database answers
    xor esi, esi
    xor edx, edx
    call av_db_value
    test rax, rax
    jz 1f
    call av_wants_json
    test eax, eax
    jz 2f
    call av_json_header
    call av_json_begin_obj
    cstr rdi, "status"
    call av_json_key
    strlit rdi, rsi, "up"
    call av_json_str
    call av_json_end_obj
    add rsp, 8
    ret
2:  cstr rdi, "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>"
    call av_out_cstr
    cstr rdi, "APP_NAME"
    call av_env
    mov rdi, rax
    mov rsi, rdx
    call av_out_html
    cstr rdi, "</title></head><body><h1>Application up</h1><p>HTTP request received. Response successfully rendered.</p></body></html>"
    call av_out_cstr
    add rsp, 8
    ret
1:  mov edi, 500
    call av_abort
    add rsp, 8
    ret

# ================================================================ about ===
action cmd_about
    push rbx
    sub rsp, 16
    cstr rdi, "\n  Environment\n"
    call av_print_cstr
    lea rbx, [rip + about_env]
1:  mov rdi, [rbx]
    test rdi, rdi
    jz 2f
    call about_row
    add rbx, 24
    jmp 1b
2:  cstr rdi, "  Maintenance Mode ................................................ "
    call av_print_cstr
    lea rdi, [rip + down_path]
    call av_file_exists
    cstr rdi, "OFF\n"
    test eax, eax
    jz 3f
    cstr rdi, "ON\n"
3:  call av_print_cstr
    cstr rdi, "  SHA-NI .......................................................... "
    call av_print_cstr
    call av_sha256_uses_ni
    cstr rdi, "NOT USED\n"
    test eax, eax
    jz 4f
    cstr rdi, "USED\n"
4:  call av_print_cstr
    cstr rdi, "  Views ........................................................... "
    call av_print_cstr
.weak av_compiled_view_count
    lea rcx, [rip + av_compiled_view_count]
    xor eax, eax
    test rcx, rcx
    jz 40f
    call rcx
40: test rax, rax
    jz 41f
    push rax
    cstr rdi, "CACHED ("
    call av_print_cstr
    pop rdi
    call av_print_int
    cstr rdi, " compiled)\n"
    call av_print_cstr
    jmp 42f
41: cstr rdi, "INTERPRETED\n"
    call av_print_cstr
42: cstr rdi, "\n  Drivers\n"
    call av_print_cstr
    lea rbx, [rip + about_drivers]
5:  mov rdi, [rbx]
    test rdi, rdi
    jz 6f
    call about_row
    add rbx, 24
    jmp 5b
6:  cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 16
    pop rbx
    ret

# print one row: rbx -> {label C string, env key C string or 0, default C string}
about_row:
    push r12
    push r13
    push r14
    mov rdi, [rbx]
    call av_print_cstr
    mov rdi, [rbx + 8]
    test rdi, rdi
    jz 1f
    call av_env
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_print
    jmp 2f
1:  mov rdi, [rbx + 16]
    call av_print_cstr
2:  cstr rdi, "\n"
    call av_print_cstr
    pop r14
    pop r13
    pop r12
    ret

.section .rodata
down_path:     .asciz "storage/framework/down"
fw_dir:        .asciz "storage/framework"
bypass_cookie: .asciz "asmvel_maintenance"
k_retry:       .asciz "retry"
k_refresh:     .asciz "refresh"
k_status:      .asciz "status"

.macro about label, key, default
    .pushsection .rodata.about, "a"
    9998\@: .asciz "\label"
    9999\@: .asciz "\default"
    .popsection
    .quad 9998\@b
    .ifb \key
    .quad 0
    .else
    .pushsection .rodata.about, "a"
    9997\@: .asciz "\key"
    .popsection
    .quad 9997\@b
    .endif
    .quad 9999\@b
.endm

.balign 8
about_env:
    about "  Application Name ................................................ ", "APP_NAME", "Asmvel"
    about "  Asmvel Version .................................................. ", , "1.0.0"
    about "  Architecture .................................................... ", , "x86-64 Linux (GNU as, SysV ABI)"
    about "  Environment ..................................................... ", "APP_ENV", "production"
    about "  URL ............................................................. ", "APP_URL", "(request host)"
    about "  Address ......................................................... ", "APP_HOST", "127.0.0.1"
    about "  Port ............................................................ ", "APP_PORT", "8000"
    .quad 0
about_drivers:
    about "  Database ........................................................ ", "DB_CONNECTION", "sqlite"
    about "  Database File ................................................... ", "DB_DATABASE", "database/database.sqlite"
    about "  Cache ........................................................... ", "CACHE_DRIVER", "database"
    about "  Hashing ......................................................... ", "HASH_DRIVER", "argon2id"
    about "  Logs ............................................................ ", "LOG_CHANNEL", "single"
    about "  Log Level ....................................................... ", "LOG_LEVEL", "debug"
    about "  Mail ............................................................ ", "MAIL_MAILER", "log"
    about "  Queue ........................................................... ", "QUEUE_CONNECTION", "database"
    about "  Session ......................................................... ", "SESSION_DRIVER", "database"
    .quad 0
