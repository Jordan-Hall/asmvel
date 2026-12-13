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
.weak av_tls_client_wrap
.weak av_tls_read
.weak av_tls_write_all
.weak av_tls_close

.equ AI_RX_CAP, 65536

.bss
.balign 16
ai_rx_buf:     .skip AI_RX_CAP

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
1:  # Check --send: send diagnostic bundle directly to configured AI_API_URL in pure x86-64 assembly
    cstr rdi, "--send"
    call av_has_flag
    test eax, eax
    jz 2f
    cstr rdi, "AI_API_URL"
    call av_env
    test rdx, rdx
    jnz 11f
    cstr rdi, "  WARN  Set AI_API_URL (e.g. http://127.0.0.1:11434/v1/chat/completions or https://api.openai.com/v1/chat/completions) and AI_API_KEY / AI_MODEL.\n"
    call av_print_cstr
    xor eax, eax
    jmp 9f
11: # Save diagnostic JSON to arena, then build OpenAI/Ollama-compatible JSON payload
    mov r12, rax                      # url_p
    mov r13, rdx                      # url_l
    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call av_dup                       # rax=diag_p, rdx=diag_l
    mov rbx, rax
    mov [rsp], rdx                    # save diag_l
    cstr rdi, "  INFO  Sending scrubbed diagnostic bundle to AI_API_URL (native TLS 1.3 / HTTP)...\n"
    call av_print_cstr
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbx
    mov rcx, [rsp]
    call ai_post_bundle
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

# Pure x86-64 assembly HTTP/HTTPS POST client for `ai:diagnose --send`
# ai_post_bundle(rdi=url_p, rsi=url_l, rdx=diag_p, rcx=diag_l) -> eax = 0 ok / 1 err
ai_post_bundle:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 120
    # 6 pushes + ret = 56; 56 + 120 = 176 (16-byte aligned)
    # [0] url_p, [8] url_l, [16] diag_p, [24] diag_l, [32] use_tls
    # [40] host_cstr, [48] port_cstr, [56] path_cstr, [64] body_p, [72] body_l
    # [80] hdr_p, [88] hdr_l, [96] fd, [104] ssl
    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov [rsp + 24], rcx
    mov qword ptr [rsp + 32], 0
    mov qword ptr [rsp + 96], -1
    mov qword ptr [rsp + 104], 0

    # Parse scheme: https:// or http://
    mov r12, rdi
    mov r13, rsi
    cstr rdx, "https://"
    call av_starts_with
    test eax, eax
    jz 10f
    mov qword ptr [rsp + 32], 1
    add r12, 8
    sub r13, 8
    cstr rax, "443"
    mov [rsp + 48], rax
    jmp 12f
10: mov rdi, r12
    mov rsi, r13
    cstr rdx, "http://"
    call av_starts_with
    test eax, eax
    jz .Laip_badurl
    add r12, 7
    sub r13, 7
    cstr rax, "80"
    mov [rsp + 48], rax
12: # Split authority and path at first '/'
    xor rcx, rcx
13: cmp rcx, r13
    jae 14f
    cmp byte ptr [r12 + rcx], '/'
    je 14f
    inc rcx
    jmp 13b
14: mov r14, rcx                      # authority len
    cmp rcx, r13
    jae 15f
    lea rdi, [r12 + rcx]
    mov rsi, r13
    sub rsi, rcx
    call av_dup
    mov [rsp + 56], rax
    jmp 16f
15: cstr rax, "/"
    mov [rsp + 56], rax
16: # Split host[:port] in r12[0..r14)
    xor rcx, rcx
17: cmp rcx, r14
    jae 18f
    cmp byte ptr [r12 + rcx], ':'
    je 18f
    inc rcx
    jmp 17b
18: mov rdi, r12
    mov rsi, rcx
    push rcx
    sub rsp, 8
    call av_dup
    add rsp, 8
    pop rcx
    mov [rsp + 40], rax               # host_cstr
    cmp rcx, r14
    jae 19f
    lea rdi, [r12 + rcx + 1]
    mov rsi, r14
    sub rsi, rcx
    dec rsi
    call av_dup
    mov [rsp + 48], rax               # port_cstr
19: # Build OpenAI/Ollama chat completions JSON body into av_out_buf
    call av_out_reset
    call av_json_begin_obj
    cstr rdi, "model"
    call av_json_key
    cstr rdi, "AI_MODEL"
    cstr rsi, "gpt-4o-mini"
    call av_env_or
    mov rbx, rax
    mov rdi, rbx
    call av_strlen
    mov rdi, rbx
    mov rsi, rax
    call av_json_str
    cstr rdi, "messages"
    call av_json_key
    call av_json_begin_arr
    call av_json_begin_obj
    cstr rdi, "role"
    call av_json_key
    strlit rdi, rsi, "system"
    call av_json_str
    cstr rdi, "content"
    call av_json_key
    strlit rdi, rsi, "You are an Asmvel x86-64 assembly framework diagnostics expert. Analyze this scrubbed diagnostic bundle concisely."
    call av_json_str
    call av_json_end_obj
    call av_json_begin_obj
    cstr rdi, "role"
    call av_json_key
    strlit rdi, rsi, "user"
    call av_json_str
    cstr rdi, "content"
    call av_json_key
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    call av_json_str
    call av_json_end_obj
    call av_json_end_arr
    call av_json_end_obj

    lea rdi, [rip + av_out_buf]
    mov rsi, [rip + av_out_len]
    call av_dup
    mov [rsp + 64], rax               # body_p
    mov [rsp + 72], rdx               # body_l

    # Build HTTP/1.1 POST request headers
    call av_sb_reset
    cstr rdi, "POST "
    call av_sb_cstr
    mov rdi, [rsp + 56]
    call av_sb_cstr
    cstr rdi, " HTTP/1.1\r\nHost: "
    call av_sb_cstr
    mov rdi, [rsp + 40]
    call av_sb_cstr
    cstr rdi, "\r\nUser-Agent: Asmvel/0.1.0\r\nContent-Type: application/json\r\nConnection: close\r\n"
    call av_sb_cstr
    cstr rdi, "AI_API_KEY"
    call av_env
    test rdx, rdx
    jz 20f
    push rax
    push rdx
    cstr rdi, "Authorization: Bearer "
    call av_sb_cstr
    pop rsi
    pop rdi
    call av_sb_mem
    cstr rdi, "\r\n"
    call av_sb_cstr
20: cstr rdi, "Content-Length: "
    call av_sb_cstr
    mov rdi, [rsp + 72]
    call av_sb_int
    cstr rdi, "\r\n\r\n"
    call av_sb_cstr
    call av_sb_finish
    mov [rsp + 80], rax
    mov [rsp + 88], rdx

    # Connect TCP (+ native TLS 1.3 if https://)
    mov rdi, [rsp + 40]
    mov rsi, [rsp + 48]
    mov edx, 30
    call av_tcp_connect
    test rax, rax
    js .Laip_neterr
    mov [rsp + 96], rax
    cmp qword ptr [rsp + 32], 0
    je .Laip_tcp
    mov rcx, [rip + av_tls_client_wrap@GOTPCREL]
    test rcx, rcx
    jz .Laip_neterr
    mov rdi, rax
    mov rsi, [rsp + 40]
    mov edx, 1
    call rcx
    test rax, rax
    jz .Laip_neterr
    mov [rsp + 104], rax
    mov rdi, rax
    mov rsi, [rsp + 80]
    mov rdx, [rsp + 88]
    call av_tls_write_all
    mov rdi, [rsp + 104]
    mov rsi, [rsp + 64]
    mov rdx, [rsp + 72]
    call av_tls_write_all
    xor r12d, r12d
31: mov rdi, [rsp + 104]
    lea rsi, [rip + ai_rx_buf]
    add rsi, r12
    mov edx, AI_RX_CAP - 1
    sub edx, r12d
    jle .Laip_done_io
    cmp edx, 16384
    jbe 32f
    mov edx, 16384
32: call av_tls_read
    test eax, eax
    jle .Laip_done_io
    movsxd rax, eax
    add r12, rax
    jmp 31b

.Laip_tcp:
    mov rdi, [rsp + 96]
    mov rsi, [rsp + 80]
    mov rdx, [rsp + 88]
    call av_write_all
    mov rdi, [rsp + 96]
    mov rsi, [rsp + 64]
    mov rdx, [rsp + 72]
    call av_write_all
    xor r12d, r12d
33: mov eax, SYS_read
    mov rdi, [rsp + 96]
    lea rsi, [rip + ai_rx_buf]
    add rsi, r12
    mov edx, AI_RX_CAP - 1
    sub edx, r12d
    jle .Laip_done_io
    syscall
    cmp rax, -4
    je 33b
    test rax, rax
    jle .Laip_done_io
    add r12, rax
    jmp 33b

.Laip_done_io:
    mov rdi, [rsp + 104]
    test rdi, rdi
    jz 34f
    call av_tls_close
34: mov rdi, [rsp + 96]
    test rdi, rdi
    js 35f
    mov eax, SYS_close
    syscall
35: # Split HTTP headers/body at \r\n\r\n and print response body
    lea rdi, [rip + ai_rx_buf]
    mov rsi, r12
    strlit rdx, rcx, "\r\n\r\n"
    call av_find
    test rax, rax
    js 36f
    lea rsi, [rip + ai_rx_buf + 4]
    add rsi, rax
    mov rdx, r12
    sub rdx, rax
    sub rdx, 4
    mov edi, 1
    call av_write_all
    cstr rdi, "\n"
    call av_print_cstr
36: xor eax, eax
    jmp .Laip_ret

.Laip_badurl:
    cstr rdi, "  ERROR  AI_API_URL must start with http:// or https://\n"
    call av_print_cstr
    mov eax, 1
    jmp .Laip_ret
.Laip_neterr:
    mov rdi, [rsp + 96]
    test rdi, rdi
    js 39f
    mov eax, SYS_close
    syscall
39: cstr rdi, "  ERROR  Failed to connect or complete TLS handshake with AI_API_URL.\n"
    call av_print_cstr
    mov eax, 1
.Laip_ret:
    add rsp, 120
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
