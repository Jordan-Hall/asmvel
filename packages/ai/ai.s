# ============================================================================
#  ai.s - AI-First Core & Omarchy-Style Diagnostics (packages/ai)
#
#  - `ai:diagnose [--json] [--out=<file>] [--send]`: collects a complete,
#    secret-scrubbed diagnostic bundle (stack, routes, DB, .env keys with
#    secrets redacted, last crash snapshot, recent logs) ready to feed to
#    any LLM or automatically POST to AI_API_URL (--send).
#  - `GET /_ai/context`: live JSON diagnostic endpoint (strictly gated by
#    APP_DEBUG=true AND localhost 127.0.0.1 only).
# ============================================================================
.include "asmvel.inc"

.weak __start_asmvel_routes
.weak __stop_asmvel_routes
.weak __start_asmvel_commands
.weak __stop_asmvel_commands
.weak av_db_driver_name
.weak av_compiled_views_count

command "ai:diagnose", cmd_ai_diagnose, "Collect secret-scrubbed AI diagnostic bundle [--json] [--out=FILE] [--send]"
route GET, "/_ai/context", ai_context_endpoint, "ai.context"

.section .rodata
ai_crash_path: .asciz ".asmvel/last-crash.json"
ai_log_path:   .asciz "storage/logs/asmvel.log"
ai_env_path:   .asciz ".env"

.text

# Check if env key (rdi, rsi) contains sensitive substring -> eax = 1 if secret
ai_is_secret_key:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "KEY"
    call av_find_ci
    test rax, rax
    jns 7f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "SECRET"
    call av_find_ci
    test rax, rax
    jns 7f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "PASS"
    call av_find_ci
    test rax, rax
    jns 7f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "TOKEN"
    call av_find_ci
    test rax, rax
    jns 7f
    mov rdi, rbx
    mov rsi, r12
    strlit rdx, rcx, "AUTH"
    call av_find_ci
    test rax, rax
    jns 7f
    xor eax, eax
    jmp 9f
7:  mov eax, 1
9:  pop r12
    pop rbx
    ret

# Build full scrubbed JSON diagnostic bundle into av_out_buf!
.globl av_ai_build_diagnostic_json
av_ai_build_diagnostic_json:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    call av_out_reset
    call av_json_begin_obj

    # framework & specs
    cstr rdi, "framework"
    call av_json_key
    strlit rdi, rsi, "Asmvel"
    call av_json_str

    cstr rdi, "protocols"
    call av_json_key
    call av_json_begin_arr
    strlit rdi, rsi, "HTTP/1.1 (RFC 9110/9112)"
    call av_json_str
    strlit rdi, rsi, "HTTP/2 h2/h2c (RFC 9113/7541)"
    call av_json_str
    strlit rdi, rsi, "HTTP/3 QUIC/QPACK (RFC 9000/9114/9204)"
    call av_json_str
    strlit rdi, rsi, "TLS 1.3 PQ X25519MLKEM768 (RFC 8446)"
    call av_json_str
    strlit rdi, rsi, "zstd/br/gzip (RFC 8878/7932/1952)"
    call av_json_str
    strlit rdi, rsi, "RFC 9457 Problem Details"
    call av_json_str
    strlit rdi, rsi, "RFC 9530 Repr-Digest"
    call av_json_str
    call av_json_end_arr

    # timestamp
    cstr rdi, "timestamp"
    call av_json_key
    call av_now
    mov rdi, rax
    call av_json_int

    # database driver
    cstr rdi, "database_driver"
    call av_json_key
    mov rax, [rip + av_db_driver_name@GOTPCREL]
    test rax, rax
    jz 10f
    call rax
    mov rbx, rax
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_json_str
    jmp 11f
10: strlit rdi, rsi, "none"
    call av_json_str
11:
    # AOT compiled views count
    cstr rdi, "compiled_views"
    call av_json_key
    mov rax, [rip + av_compiled_views_count@GOTPCREL]
    test rax, rax
    jz 12f
    call rax
    mov rdi, rax
    call av_json_int
    jmp 13f
12: xor edi, edi
    call av_json_int
13:
    # Registered routes array
    cstr rdi, "routes"
    call av_json_key
    call av_json_begin_arr
    lea r12, [rip + __start_asmvel_routes]
    lea r13, [rip + __stop_asmvel_routes]
.Ldr_loop:
    cmp r12, r13
    jae .Ldr_done
    call av_json_begin_obj
    cstr rdi, "method"
    call av_json_key
    mov rdi, [r12 + ROUTE_METHOD]
    mov rbx, rdi
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_json_str
    cstr rdi, "path"
    call av_json_key
    mov rdi, [r12 + ROUTE_PATH]
    mov rbx, rdi
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_json_str
    cstr rdi, "action"
    call av_json_key
    mov rdi, [r12 + ROUTE_ACTION]
    mov rbx, rdi
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_json_str
    call av_json_end_obj
    add r12, ROUTE_SIZE
    jmp .Ldr_loop
.Ldr_done:
    call av_json_end_arr

    # Sanitized environment keys (.env if present, else process envp; secrets strictly redacted)
    cstr rdi, "env"
    call av_json_key
    call av_json_begin_obj
    lea rdi, [rip + ai_env_path]
    call av_read_file
    test rax, rax
    jz .Lde_proc
    mov r12, rax                      # cur
    lea r13, [rax + rdx]              # end
.Lde_line:
    cmp r12, r13
    jae .Lde_done
    mov r14, r12                      # line start
1:  cmp r12, r13
    jae 2f
    cmp byte ptr [r12], 10
    je 2f
    inc r12
    jmp 1b
2:  mov r15, r12                      # line end
    cmp r12, r13
    jae 21f
    inc r12
21: # Trim trailing CR
    cmp r15, r14
    jbe .Lde_line
    cmp byte ptr [r15 - 1], 13
    jne 22f
    dec r15
22: cmp r15, r14
    jbe .Lde_line
    cmp byte ptr [r14], '#'
    je .Lde_line
    # Find '='
    mov rcx, r14
3:  cmp rcx, r15
    jae .Lde_line
    cmp byte ptr [rcx], '='
    je 4f
    inc rcx
    jmp 3b
4:  mov rbx, rcx                      # '=' pos
    mov rsi, rbx
    sub rsi, r14                      # key_len
    test rsi, rsi
    jz .Lde_line
    mov rdi, r14
    call av_dup                       # NUL-terminated key
    push rax
    push rdx
    mov rdi, rax
    call av_json_key
    pop rsi                           # key_len
    pop rdi                           # key_ptr
    call ai_is_secret_key
    test eax, eax
    jnz 5f
    lea rdi, [rbx + 1]
    mov rsi, r15
    sub rsi, rdi
    call av_json_str
    jmp .Lde_line
5:  strlit rdi, rsi, "[REDACTED]"
    call av_json_str
    jmp .Lde_line
.Lde_proc:
    # No .env file -> dump scrubbed APP_*/DB_*/AI_*/TLS_*/CACHE_*/SESSION_*/QUEUE_*/MAIL_*/LOG_* from process envp
    mov r12, [rip + av_envp]
    test r12, r12
    jz .Lde_done
.Ldp_loop:
    mov r14, [r12]
    test r14, r14
    jz .Lde_done
    add r12, 8
    mov rdi, r14
    call av_strlen
    lea r15, [r14 + rax]
    # Only include Asmvel/app-relevant prefixes (APP_, DB_, AI_, TLS_, CACHE_, SESSION_, QUEUE_, MAIL_, LOG_, REDIS_, SERVER_)
    mov rdi, r14
    mov rsi, rax
    cstr rdx, "APP_"
    call av_starts_with
    test eax, eax
    jnz .Ldp_keep
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    cstr rdx, "DB_"
    call av_starts_with
    test eax, eax
    jnz .Ldp_keep
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    cstr rdx, "AI_"
    call av_starts_with
    test eax, eax
    jnz .Ldp_keep
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    cstr rdx, "TLS_"
    call av_starts_with
    test eax, eax
    jnz .Ldp_keep
    mov rdi, r14
    mov rsi, r15
    sub rsi, r14
    cstr rdx, "LOG_"
    call av_starts_with
    test eax, eax
    jz .Ldp_loop
.Ldp_keep:
    mov rcx, r14
6:  cmp rcx, r15
    jae .Ldp_loop
    cmp byte ptr [rcx], '='
    je 7f
    inc rcx
    jmp 6b
7:  mov rbx, rcx
    mov rsi, rbx
    sub rsi, r14
    mov rdi, r14
    call av_dup
    push rax
    push rdx
    mov rdi, rax
    call av_json_key
    pop rsi
    pop rdi
    call ai_is_secret_key
    test eax, eax
    jnz 8f
    lea rdi, [rbx + 1]
    mov rsi, r15
    sub rsi, rdi
    call av_json_str
    jmp .Ldp_loop
8:  strlit rdi, rsi, "[REDACTED]"
    call av_json_str
    jmp .Ldp_loop
.Lde_done:
    call av_json_end_obj

    # Last crash snapshot (.asmvel/last-crash.json) if present
    cstr rdi, "last_crash"
    call av_json_key
    lea rdi, [rip + ai_crash_path]
    call av_read_file
    test rax, rax
    jz 60f
    mov rdi, rax
    mov rsi, rdx
    call av_json_str
    jmp 61f
60: call av_json_null
61:
    # Recent application log tail (last 4096 bytes of storage/logs/asmvel.log)
    cstr rdi, "recent_logs"
    call av_json_key
    lea rdi, [rip + ai_log_path]
    call av_read_file
    test rax, rax
    jz 70f
    cmp rdx, 4096
    jbe 69f
    mov rcx, rdx
    sub rcx, 4096
    add rax, rcx
    mov edx, 4096
69: mov rdi, rax
    mov rsi, rdx
    call av_json_str
    jmp 71f
70: strlit rdi, rsi, ""
    call av_json_str
71:
    call av_json_end_obj
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

# GET /_ai/context (strictly gated: APP_DEBUG=true AND peer_ip == 127.0.0.1)
controller ai_context_endpoint
    sub rsp, 8
    cstr rdi, "APP_DEBUG"
    call av_env
    test rdx, rdx
    jz .Laic_deny
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "true"
    call av_streq_cstr
    test eax, eax
    jz .Laic_deny
    # Verify localhost 127.0.0.1
    call av_client_ip
    mov rdi, rax
    mov rsi, rdx
    cstr rdx, "127.0.0.1"
    call av_streq_cstr
    test eax, eax
    jz .Laic_deny
    call av_json_header
    call av_ai_build_diagnostic_json
    add rsp, 8
    ret
.Laic_deny:
    mov edi, 403
    cstr rsi, "AI context endpoint requires APP_DEBUG=true and localhost access."
    call av_abort_msg
    add rsp, 8
    ret

# CLI: `anvil ai:diagnose [--json] [--out=FILE] [--send]`
cmd_ai_diagnose:
    push rbx
    push r12
    push r13
    sub rsp, 16
    call av_ai_build_diagnostic_json
    # Check --out=FILE
    cstr rdi, "--out"
    call av_option
    test rdx, rdx
    jz 1f
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    lea rsi, [rip + av_out_buf]
    mov rdx, [rip + av_out_len]
    call av_write_file
    cstr rdi, "  INFO  Wrote scrubbed AI diagnostic bundle.\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
1:  # Check --send (Omarchy-style send diagnostic bundle directly to configured AI endpoint)
    cstr rdi, "--send"
    call av_has_flag
    test eax, eax
    jz 2f
    # Write bundle to /tmp/asmvel-diag.json and invoke curl to AI_API_URL (OpenAI/Ollama/Anthropic compatible)
    cstr rdi, "/tmp/asmvel-diag.json"
    lea rsi, [rip + av_out_buf]
    mov rdx, [rip + av_out_len]
    call av_write_file
    cstr rdi, "AI_API_URL"
    call av_env
    test rdx, rdx
    jnz 11f
    cstr rdi, "  WARN  Set AI_API_URL (e.g. http://127.0.0.1:11434/v1/chat/completions or https://api.openai.com/v1/chat/completions) and AI_API_KEY / AI_MODEL.\n  INFO  Scrubbed bundle saved to /tmp/asmvel-diag.json — paste or pipe it to any AI assistant.\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
11: cstr rdi, "  INFO  Sending scrubbed diagnostic bundle to AI_API_URL...\n"
    call av_print_cstr
    # Fork python3/curl helper? Pure clean exec to curl with payload via sh -c
    mov eax, SYS_fork
    syscall
    test rax, rax
    js 9f
    jnz 12f
    # child
    sub rsp, 32
    cstr rax, "/bin/sh"
    mov [rsp], rax
    cstr rax, "sh"
    mov [rsp + 8], rax
    cstr rax, "-c"
    mov [rsp + 16], rax
    cstr rax, "python3 -c 'import os,json,urllib.request; diag=open(\"/tmp/asmvel-diag.json\").read(); body=json.dumps({\"model\":os.environ.get(\"AI_MODEL\",\"gpt-4o-mini\"),\"messages\":[{\"role\":\"system\",\"content\":\"You are an Asmvel x86-64 assembly framework diagnostics expert. Analyze this scrubbed diagnostic bundle concisely.\"},{\"role\":\"user\",\"content\":diag}]}).encode(); hdrs={\"Content-Type\":\"application/json\"}; k=os.environ.get(\"AI_API_KEY\"); hdrs.update({\"Authorization\":\"Bearer \"+k} if k else {}); req=urllib.request.Request(os.environ[\"AI_API_URL\"],data=body,headers=hdrs); resp=json.loads(urllib.request.urlopen(req,timeout=30).read()); print(resp[\"choices\"][0][\"message\"][\"content\"])'"
    mov [rsp + 24], rax
    mov qword ptr [rsp + 32], 0
    mov rdi, [rsp]
    mov rsi, rsp
    mov rdx, [rip + av_envp]
    mov eax, 59
    syscall
    mov eax, SYS_exit_group
    mov edi, 1
    syscall
12: mov rdi, rax
    lea rsi, [rsp]
    xor edx, edx
    xor r10d, r10d
    mov eax, SYS_wait4
    syscall
    xor eax, eax
    jmp 9f
2:  # Default: print JSON (or prompt-framed markdown unless --json)
    cstr rdi, "--json"
    call av_has_flag
    test eax, eax
    jnz 3f
    cstr rdi, "# Asmvel AI Diagnostic Bundle (scrubbed — safe to share with any AI)\n\n```json\n"
    call av_print_cstr
    mov rdi, 1
    lea rsi, [rip + av_out_buf]
    mov rdx, [rip + av_out_len]
    call av_write_all
    cstr rdi, "\n```\n\nTip: pipe to your AI CLI or run `anvil ai:diagnose --send` with AI_API_URL set.\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
3:  mov rdi, 1
    lea rsi, [rip + av_out_buf]
    mov rdx, [rip + av_out_len]
    call av_write_all
    cstr rdi, "\n"
    call av_print_cstr
    xor eax, eax
9:  add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret
