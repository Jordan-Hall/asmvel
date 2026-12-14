# ============================================================================
#  packages/surreal/surreal.s
#  Full Native Pure-Assembly SurrealDB v2 SDK (HTTP/1.1 + TLS 1.3)
#  Supports: /rpc, /sql, /health, /version, /signin, /signup, select, create,
#  insert, update, merge, patch (RFC 6902), upsert, delete, let, unset,
#  query (full SurrealQL + transactions), graph RELATE & traversal,
#  vector similarity search (HNSW/MTREE), full-text search (@@), live/kill.
# ============================================================================
.include "asmvel.inc"

.weak av_tls_client_wrap
.weak av_tls_read
.weak av_tls_write_all
.weak av_tls_close
.weak av_otel_db_span_begin
.weak av_otel_db_span_end

.bss
.balign 16
sr_ns:         .skip 128
sr_db:         .skip 128
sr_token:      .skip 1024
sr_url:        .skip 512
sr_host:       .skip 256
sr_port:       .skip 16
sr_is_tls:     .skip 8
sr_rpc_id:     .skip 8
sr_resp_buf:   .skip 131072           # 128 KiB response buffer
sr_resp_len:   .skip 8
sr_status:     .skip 8

.equ SR_MAX_CONNS, 16
.equ SR_C_NAME,    0                  # char[64]
.equ SR_C_URL,     64                 # char[256]
.equ SR_C_NS,      320                # char[128]
.equ SR_C_DB,      448                # char[128]
.equ SR_C_TOKEN,   576                # char[448]
.equ SR_C_SIZE,    1024
sr_conns:      .skip SR_MAX_CONNS * SR_C_SIZE
sr_conn_count: .skip 8
sr_proto_ver:  .skip 8                # 0/4 = SurrealDB v4 (CBOR v2 + v3/v4), 3 = v3, 2 = v2
sr_cbor_buf:   .skip 4096

.text

# Helper: sr_copy_cstr(rdi = dst, rsi = src, rdx = max_len)
sr_copy_cstr:
    xor rcx, rcx
    dec rdx
1:  cmp rcx, rdx
    jae 2f
    mov al, [rsi + rcx]
    mov [rdi + rcx], al
    test al, al
    jz 3f
    inc rcx
    jmp 1b
2:  mov byte ptr [rdi + rcx], 0
3:  ret

# Parse SURREAL_URL (http://host:port or https://host:port) into sr_host, sr_port, sr_is_tls
sr_parse_url:
    push rbx
    push r12
    push r13
    mov rbx, rdi                      # url C-string
    mov qword ptr [rip + sr_is_tls], 0
    mov rdi, rbx
    cstr rsi, "https://"
    mov edx, 8
    call av_starts_with_n
    test eax, eax
    jz 1f
    mov qword ptr [rip + sr_is_tls], 1
    add rbx, 8
    lea rdi, [rip + sr_port]
    cstr rsi, "443"
    mov edx, 16
    call sr_copy_cstr
    jmp 2f
1:  mov rdi, rbx
    cstr rsi, "http://"
    mov edx, 7
    call av_starts_with_n
    test eax, eax
    jz 11f
    add rbx, 7
11: lea rdi, [rip + sr_port]
    cstr rsi, "8000"
    mov edx, 16
    call sr_copy_cstr
2:  # Copy host up to ':' or '/' or NUL
    lea r12, [rip + sr_host]
    xor r13d, r13d
3:  mov al, [rbx]
    test al, al
    jz 5f
    cmp al, '/'
    je 5f
    cmp al, ':'
    je 4f
    cmp r13d, 254
    jae 31f
    mov [r12 + r13], al
    inc r13
31: inc rbx
    jmp 3b
4:  mov byte ptr [r12 + r13], 0
    inc rbx
    lea r12, [rip + sr_port]
    xor r13d, r13d
41: mov al, [rbx]
    test al, al
    jz 51f
    cmp al, '/'
    je 51f
    cmp r13d, 14
    jae 42f
    mov [r12 + r13], al
    inc r13
42: inc rbx
    jmp 41b
5:  mov byte ptr [r12 + r13], 0
51: mov byte ptr [r12 + r13], 0
    pop r13
    pop r12
    pop rbx
    ret

# Local starts_with_n(rdi = s, rsi = prefix, rdx = n) -> eax = 1/0
av_starts_with_n:
    xor rcx, rcx
1:  cmp rcx, rdx
    jae 7f
    mov al, [rdi + rcx]
    cmp al, [rsi + rcx]
    jne 8f
    inc rcx
    jmp 1b
7:  mov eax, 1
    ret
8:  xor eax, eax
    ret

# Ensure SurrealDB config initialized from .env (SURREAL_URL, SURREAL_NS, SURREAL_DB, SURREAL_TOKEN)
sr_ensure_init:
    cmp byte ptr [rip + sr_host], 0
    jne 9f
    push rbx
    cstr rdi, "SURREAL_URL"
    cstr rsi, "http://127.0.0.1:8000"
    call av_env_or
    mov rdi, rax
    call sr_parse_url

    cmp byte ptr [rip + sr_ns], 0
    jne 1f
    cstr rdi, "SURREAL_NS"
    cstr rsi, "app"
    call av_env_or
    lea rdi, [rip + sr_ns]
    mov rsi, rax
    mov edx, 128
    call sr_copy_cstr

1:  cmp byte ptr [rip + sr_db], 0
    jne 2f
    cstr rdi, "SURREAL_DB"
    cstr rsi, "main"
    call av_env_or
    lea rdi, [rip + sr_db]
    mov rsi, rax
    mov edx, 128
    call sr_copy_cstr

2:  cmp byte ptr [rip + sr_token], 0
    jne 3f
    cstr rdi, "SURREAL_TOKEN"
    call av_env
    test rdx, rdx
    jz 3f
    lea rdi, [rip + sr_token]
    mov rsi, rax
    mov edx, 1024
    call sr_copy_cstr
3:  pop rbx
9:  ret

# ============================================================= PUBLIC API ==

### Connect/configure SurrealDB endpoint URL (rdi = url C-string). Returns 0.
.globl av_surreal_connect
av_surreal_connect:
    sub rsp, 8
    call sr_parse_url
    xor eax, eax
    add rsp, 8
    ret

# Internal helper: compare C-strings rdi, rsi -> eax = 1 equal / 0 not
sr_cstr_eq:
1:  mov al, [rdi]
    cmp al, [rsi]
    jne 2f
    test al, al
    jz 3f
    inc rdi
    inc rsi
    jmp 1b
2:  xor eax, eax
    ret
3:  mov eax, 1
    ret

### Register (or update) a named SurrealDB connection at runtime without .env.
### Useful for multi-tenant SaaS or connecting to multiple SurrealDB clusters simultaneously.
### rdi = name, rsi = url, rdx = ns, rcx = db, r8 = token (or 0) -> rax = 0 ok / -1 full.
.globl av_surreal_register
av_surreal_register:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 8
    mov r12, rdi                      # name
    mov r13, rsi                      # url
    mov r14, rdx                      # ns
    mov r15, rcx                      # db
    mov rbp, r8                       # token (or 0)
    # Find existing slot or allocate new
    xor rbx, rbx
1:  cmp rbx, [rip + sr_conn_count]
    jae 2f
    imul rcx, rbx, SR_C_SIZE
    lea rdi, [rip + sr_conns]
    add rdi, rcx
    mov rsi, r12
    call sr_cstr_eq
    test eax, eax
    jnz 3f
    inc rbx
    jmp 1b
2:  mov rbx, [rip + sr_conn_count]
    cmp rbx, SR_MAX_CONNS
    jae 8f
    inc qword ptr [rip + sr_conn_count]
3:  imul rcx, rbx, SR_C_SIZE
    lea rbx, [rip + sr_conns]
    add rbx, rcx
    lea rdi, [rbx + SR_C_NAME]
    mov rsi, r12
    mov edx, 64
    call sr_copy_cstr
    lea rdi, [rbx + SR_C_URL]
    mov rsi, r13
    mov edx, 256
    call sr_copy_cstr
    lea rdi, [rbx + SR_C_NS]
    mov rsi, r14
    mov edx, 128
    call sr_copy_cstr
    lea rdi, [rbx + SR_C_DB]
    mov rsi, r15
    mov edx, 128
    call sr_copy_cstr
    mov byte ptr [rbx + SR_C_TOKEN], 0
    test rbp, rbp
    jz 4f
    lea rdi, [rbx + SR_C_TOKEN]
    mov rsi, rbp
    mov edx, 448
    call sr_copy_cstr
4:  xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  add rsp, 8
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Switch active SurrealDB connection by registered name (swaps URL, NS, DB, and JWT token).
### rdi = name C-string -> rax = 0 ok / -1 not found.
.globl av_surreal_use_conn
av_surreal_use_conn:
    push rbx
    push r12
    sub rsp, 8
    mov r12, rdi
    xor rbx, rbx
1:  cmp rbx, [rip + sr_conn_count]
    jae 8f
    imul rcx, rbx, SR_C_SIZE
    lea rdi, [rip + sr_conns]
    add rdi, rcx
    mov rsi, r12
    call sr_cstr_eq
    test eax, eax
    jnz 2f
    inc rbx
    jmp 1b
2:  imul rcx, rbx, SR_C_SIZE
    lea rbx, [rip + sr_conns]
    add rbx, rcx
    lea rdi, [rbx + SR_C_URL]
    call sr_parse_url
    lea rdi, [rip + sr_ns]
    lea rsi, [rbx + SR_C_NS]
    mov edx, 128
    call sr_copy_cstr
    lea rdi, [rip + sr_db]
    lea rsi, [rbx + SR_C_DB]
    mov edx, 128
    call sr_copy_cstr
    lea rdi, [rip + sr_token]
    lea rsi, [rbx + SR_C_TOKEN]
    mov edx, 448
    call sr_copy_cstr
    xor eax, eax
    jmp 9f
8:  mov rax, -1
9:  add rsp, 8
    pop r12
    pop rbx
    ret

### Select active SurrealDB namespace and database (rdi = ns C-string, rsi = db C-string).
.globl av_surreal_use
av_surreal_use:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    lea rdi, [rip + sr_ns]
    mov rsi, rbx
    mov edx, 128
    call sr_copy_cstr
    lea rdi, [rip + sr_db]
    mov rsi, r12
    mov edx, 128
    call sr_copy_cstr
    xor eax, eax
    add rsp, 8
    pop r12
    pop rbx
    ret

### Set Bearer JWT token for SurrealDB record/root authentication (rdi = token C-string).
.globl av_surreal_authenticate
av_surreal_authenticate:
    sub rsp, 8
    mov rsi, rdi
    lea rdi, [rip + sr_token]
    mov edx, 1024
    call sr_copy_cstr
    xor eax, eax
    add rsp, 8
    ret

### Clear active SurrealDB authentication token (invalidate session).
.globl av_surreal_invalidate
av_surreal_invalidate:
    mov byte ptr [rip + sr_token], 0
    xor eax, eax
    ret

### Format SurrealDB Record ID `table:id` into request arena -> (rax=ptr, rdx=len).
### rdi = table C-string, rsi = id C-string
.globl av_surreal_thing
av_surreal_thing:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, ":"
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    add rsp, 8
    pop r12
    pop rbx
    ret

### Build SurrealDB JSON-RPC 2.0 request envelope in arena -> (rax=ptr, rdx=len).
### rdi = method C-string (e.g. "select", "create", "query", "merge", "patch", "live")
### rsi = params JSON array C-string (e.g. "[\"users\"]")
.globl av_surreal_rpc_build
av_surreal_rpc_build:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    inc qword ptr [rip + sr_rpc_id]
    call av_sb_reset
    strlit rdi, rsi, "{\"id\":"
    call av_sb_mem
    mov rdi, [rip + sr_rpc_id]
    call av_sb_int
    strlit rdi, rsi, ",\"method\":\""
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, "\",\"params\":"
    call av_sb_mem
    test r12, r12
    jz 1f
    cmp byte ptr [r12], 0
    je 1f
    mov rdi, r12
    call av_sb_cstr
    jmp 2f
1:  strlit rdi, rsi, "[]"
    call av_sb_mem
2:  strlit rdi, rsi, "}"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    add rsp, 8
    pop r12
    pop rbx
    ret

### Build SurrealQL graph RELATE statement in arena -> (rax=ptr, rdx=len).
### rdi = in_record, rsi = edge_table, rdx = out_record, rcx = content_json (or NULL)
.globl av_surreal_relate_sql
av_surreal_relate_sql:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    call av_sb_reset
    strlit rdi, rsi, "RELATE "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, "->"
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, "->"
    call av_sb_mem
    mov rdi, r13
    call av_sb_cstr
    test r14, r14
    jz 1f
    cmp byte ptr [r14], 0
    je 1f
    strlit rdi, rsi, " CONTENT "
    call av_sb_mem
    mov rdi, r14
    call av_sb_cstr
1:  strlit rdi, rsi, ";"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Build SurrealQL Vector Similarity Search (HNSW/MTREE KNN) query in arena -> (rax=ptr, rdx=len).
### rdi = table, rsi = col, rdx = vec_json ("[0.1,0.2]"), rcx = k (int), r8 = metric ("cosine"|"euclidean"|"dot")
.globl av_surreal_vector_sql
av_surreal_vector_sql:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    call av_sb_reset
    strlit rdi, rsi, "SELECT *, vector::distance::"
    call av_sb_mem
    mov rdi, r15
    call av_sb_cstr
    strlit rdi, rsi, "("
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, ", "
    call av_sb_mem
    mov rdi, r13
    call av_sb_cstr
    strlit rdi, rsi, ") AS score FROM "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, " WHERE "
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, " <|"
    call av_sb_mem
    mov rdi, r14
    call av_sb_int
    strlit rdi, rsi, ","
    call av_sb_mem
    mov rdi, r15
    call av_sb_cstr
    strlit rdi, rsi, "|> "
    call av_sb_mem
    mov rdi, r13
    call av_sb_cstr
    strlit rdi, rsi, " ORDER BY score;"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Build SurrealQL Full-Text Search (BM25 @@) query in arena -> (rax=ptr, rdx=len).
### rdi = table, rsi = col, rdx = search_term
.globl av_surreal_fts_sql
av_surreal_fts_sql:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call av_sb_reset
    strlit rdi, rsi, "SELECT *, search::score(1) AS score FROM "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, " WHERE "
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, " @1@ '"
    call av_sb_mem
    mov rdi, r13
    call av_sb_cstr
    strlit rdi, rsi, "' ORDER BY score DESC;"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    pop r13
    pop r12
    pop rbx
    ret

# =================================================== HTTP / TLS TRANSPORT ==
# av_surreal_http(rdi = method C-str, rsi = path C-str, rdx = body_p, rcx = body_l, r8 = content_type C-str)
# -> (rax = response_body_p, rdx = response_body_l); sr_status holds HTTP status (0 on connect error).
.globl av_surreal_http
av_surreal_http:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48                       # [0]=method, [8]=path, [16]=body_p, [24]=body_l, [32]=ctype, [40]=ssl
    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    mov [rsp + 24], rcx
    mov [rsp + 32], r8
    mov qword ptr [rsp + 40], 0
    mov qword ptr [rip + sr_status], 0
    mov qword ptr [rip + sr_resp_len], 0

    call sr_ensure_init

    # Build HTTP/1.1 request in arena via sb
    call av_sb_reset
    mov rdi, [rsp + 0]
    call av_sb_cstr
    strlit rdi, rsi, " "
    call av_sb_mem
    mov rdi, [rsp + 8]
    call av_sb_cstr
    strlit rdi, rsi, " HTTP/1.1\r\nHost: "
    call av_sb_mem
    lea rdi, [rip + sr_host]
    call av_sb_cstr
    strlit rdi, rsi, ":"
    call av_sb_mem
    lea rdi, [rip + sr_port]
    call av_sb_cstr
    strlit rdi, rsi, "\r\nAccept: application/json\r\nSurreal-NS: "
    call av_sb_mem
    lea rdi, [rip + sr_ns]
    call av_sb_cstr
    strlit rdi, rsi, "\r\nSurreal-DB: "
    call av_sb_mem
    lea rdi, [rip + sr_db]
    call av_sb_cstr
    strlit rdi, rsi, "\r\nContent-Type: "
    call av_sb_mem
    mov rdi, [rsp + 32]
    call av_sb_cstr
    strlit rdi, rsi, "\r\nContent-Length: "
    call av_sb_mem
    mov rdi, [rsp + 24]
    call av_sb_int
    # Optional Bearer Authorization header
    cmp byte ptr [rip + sr_token], 0
    je 1f
    strlit rdi, rsi, "\r\nAuthorization: Bearer "
    call av_sb_mem
    lea rdi, [rip + sr_token]
    call av_sb_cstr
1:  strlit rdi, rsi, "\r\nConnection: close\r\n\r\n"
    call av_sb_mem
    mov rdi, [rsp + 16]
    mov rsi, [rsp + 24]
    test rsi, rsi
    jz 2f
    call av_sb_mem
2:  call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov r12, rax                      # req_p
    mov r13, rdx                      # req_l

    # Connect TCP socket: av_tcp_connect(host, port)
    lea rdi, [rip + sr_host]
    lea rsi, [rip + sr_port]
    call av_tcp_connect
    test eax, eax
    js .Lsr_err
    mov ebx, eax                      # fd

    # Optional TLS 1.3 wrap if https://
    cmp qword ptr [rip + sr_is_tls], 0
    je .Lsr_plain_send
    lea rax, [rip + av_tls_client_wrap]
    test rax, rax
    jz .Lsr_close_err
    mov edi, ebx
    lea rsi, [rip + sr_host]
    call rax
    test rax, rax
    jz .Lsr_close_err
    mov [rsp + 40], rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r13
    call av_tls_write_all
    # Read TLS response into sr_resp_buf
    xor r14d, r14d
.Lsr_tls_rd:
    mov rax, 131071
    sub rax, r14
    jle .Lsr_parse_resp
    mov rdi, [rsp + 40]
    lea rsi, [rip + sr_resp_buf]
    add rsi, r14
    mov rdx, rax
    call av_tls_read
    test rax, rax
    jle .Lsr_parse_resp
    add r14, rax
    jmp .Lsr_tls_rd

.Lsr_plain_send:
    mov edi, ebx
    mov rsi, r12
    mov rdx, r13
    call av_write_all
    xor r14d, r14d
.Lsr_plain_rd:
    mov rax, 131071
    sub rax, r14
    jle .Lsr_parse_resp
    mov edi, ebx
    lea rsi, [rip + sr_resp_buf]
    add rsi, r14
    mov rdx, rax
    call av_pal_read
    test rax, rax
    jle .Lsr_parse_resp
    add r14, rax
    jmp .Lsr_plain_rd

.Lsr_parse_resp:
    mov rdi, [rsp + 40]
    test rdi, rdi
    jz 3f
    call av_tls_close
    jmp 4f
3:  mov edi, ebx
    call av_pal_close
4:  lea r15, [rip + sr_resp_buf]
    mov byte ptr [r15 + r14], 0
    mov [rip + sr_resp_len], r14
    # Parse HTTP status code (after "HTTP/1.x ")
    cmp r14, 12
    jb .Lsr_err
    lea rdi, [r15 + 9]
    mov esi, 3
    call av_atoi
    mov [rip + sr_status], rax
    # Find \r\n\r\n separator
    mov rdi, r15
    mov rsi, r14
    strlit rdx, rcx, "\r\n\r\n"
    call av_find
    test rax, rax
    js .Lsr_raw_ret
    add rax, 4
    lea rdx, [r14]
    sub rdx, rax
    add rax, r15
    jmp .Lsr_done
.Lsr_raw_ret:
    mov rax, r15
    mov rdx, r14
    jmp .Lsr_done
.Lsr_close_err:
    mov edi, ebx
    call av_pal_close
.Lsr_err:
    cstr rax, "{\"error\":\"surrealdb connection failed\"}"
    mov rdi, rax
    push rax
    call av_strlen
    mov rdx, rax
    pop rax
.Lsr_done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Execute any SurrealDB JSON-RPC method (rdi = method, rsi = params_json) -> (rax=json, rdx=len).
.globl av_surreal_rpc
av_surreal_rpc:
    jmp sr_call_rpc

### Execute raw SurrealQL (transactions, DEFINE, GRAPH, VECTOR, FTS, LIVE) -> (rax=json, rdx=len).
### rdi = surrealql C-string
.globl av_surreal_query
av_surreal_query:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    xor r13d, r13d
    mov rax, [rip + av_otel_db_span_begin@GOTPCREL]
    test rax, rax
    jz 1f
    cstr rdi, "surrealdb.query"
    call rax
    mov r13, rax
1:  mov rdi, rbx
    call av_strlen
    mov r12, rax
    cstr rdi, "POST"
    cstr rsi, "/sql"
    mov rdx, rbx
    mov rcx, r12
    cstr r8, "text/plain"
    call av_surreal_http
    mov r14, rax
    mov r12, rdx
    mov rax, [rip + av_otel_db_span_end@GOTPCREL]
    test rax, rax
    jz 2f
    mov rdi, r13
    call rax
2:  mov rax, r14
    mov rdx, r12
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Health check (GET /health) -> (rax, rdx); sr_status == 200 when healthy.
.globl av_surreal_health
av_surreal_health:
    sub rsp, 8
    cstr rdi, "GET"
    cstr rsi, "/health"
    xor edx, edx
    xor ecx, ecx
    cstr r8, "text/plain"
    call av_surreal_http
    add rsp, 8
    ret

### Get SurrealDB server version (GET /version) -> (rax, rdx).
.globl av_surreal_version
av_surreal_version:
    sub rsp, 8
    cstr rdi, "GET"
    cstr rsi, "/version"
    xor edx, edx
    xor ecx, ecx
    cstr r8, "text/plain"
    call av_surreal_http
    add rsp, 8
    ret

### Sign in (POST /signin, rdi = credentials JSON C-string) -> (rax, rdx).
.globl av_surreal_signin
av_surreal_signin:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    cstr rdi, "POST"
    cstr rsi, "/signin"
    mov rdx, rbx
    mov rcx, r12
    cstr r8, "application/json"
    call av_surreal_http
    add rsp, 8
    pop r12
    pop rbx
    ret

### Sign up (POST /signup, rdi = credentials JSON C-string) -> (rax, rdx).
.globl av_surreal_signup
av_surreal_signup:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    call av_strlen
    mov r12, rax
    cstr rdi, "POST"
    cstr rsi, "/signup"
    mov rdx, rbx
    mov rcx, r12
    cstr r8, "application/json"
    call av_surreal_http
    add rsp, 8
    pop r12
    pop rbx
    ret

# Helper: build 1-arg JSON array `["<arg>"]` in arena -> (rax=ptr, rdx=len)
sr_params_1str:
    push rbx
    mov rbx, rdi
    call av_sb_reset
    strlit rdi, rsi, "[\""
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, "\"]"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    pop rbx
    ret

# Helper: build 2-arg JSON array `["<str>", <raw_json>]` in arena -> (rax=ptr, rdx=len)
sr_params_str_json:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    strlit rdi, rsi, "[\""
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, "\","
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, "]"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    add rsp, 8
    pop r12
    pop rbx
    ret

# Helper: call RPC method (rdi=method, rsi=params_cstr) directly (fixed clean version)
sr_call_rpc:
    push rbx
    push r12
    sub rsp, 8
    call av_surreal_rpc_build
    mov rbx, rax
    mov r12, rdx
    cstr rdi, "POST"
    cstr rsi, "/rpc"
    mov rdx, rbx
    mov rcx, r12
    cstr r8, "application/json"
    call av_surreal_http
    add rsp, 8
    pop r12
    pop rbx
    ret

### Select all records in table or single record `table:id` (rdi = thing C-string).
.globl av_surreal_select
av_surreal_select:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "select"
    call sr_call_rpc
    add rsp, 8
    ret

### Create record (rdi = table or table:id, rsi = JSON object C-string).
.globl av_surreal_create
av_surreal_create:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "create"
    call sr_call_rpc
    add rsp, 8
    ret

### Bulk insert records (rdi = table, rsi = JSON object or array C-string).
.globl av_surreal_insert
av_surreal_insert:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "insert"
    call sr_call_rpc
    add rsp, 8
    ret

### Replace record(s) completely (rdi = thing, rsi = JSON object C-string).
.globl av_surreal_update
av_surreal_update:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "update"
    call sr_call_rpc
    add rsp, 8
    ret

### Deep-merge partial JSON fields into record(s) (rdi = thing, rsi = JSON object C-string).
.globl av_surreal_merge
av_surreal_merge:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "merge"
    call sr_call_rpc
    add rsp, 8
    ret

### Apply RFC 6902 JSON Patch ops to record(s) (rdi = thing, rsi = JSON patch array C-string).
.globl av_surreal_patch
av_surreal_patch:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "patch"
    call sr_call_rpc
    add rsp, 8
    ret

### Upsert record(s) (rdi = thing, rsi = JSON object C-string).
.globl av_surreal_upsert
av_surreal_upsert:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "upsert"
    call sr_call_rpc
    add rsp, 8
    ret

### Delete record(s) or table (rdi = thing C-string).
.globl av_surreal_delete
av_surreal_delete:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "delete"
    call sr_call_rpc
    add rsp, 8
    ret

### Define session variable `$key = val` (rdi = key, rsi = JSON value).
.globl av_surreal_let
av_surreal_let:
    sub rsp, 8
    call sr_params_str_json
    mov rsi, rax
    cstr rdi, "let"
    call sr_call_rpc
    add rsp, 8
    ret

### Unset session variable `$key` (rdi = key).
.globl av_surreal_unset
av_surreal_unset:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "unset"
    call sr_call_rpc
    add rsp, 8
    ret

### Start a Live Query subscription on table (rdi = table C-string) -> returns live query UUID.
.globl av_surreal_live
av_surreal_live:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "live"
    call sr_call_rpc
    add rsp, 8
    ret

### Kill an active Live Query subscription (rdi = live_uuid C-string).
.globl av_surreal_kill
av_surreal_kill:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "kill"
    call sr_call_rpc
    add rsp, 8
    ret

### Execute Graph RELATE: `RELATE in->edge->out CONTENT data` (rdi=in, rsi=edge, rdx=out, rcx=json).
.globl av_surreal_relate
av_surreal_relate:
    sub rsp, 8
    call av_surreal_relate_sql
    mov rdi, rax
    call av_surreal_query
    add rsp, 8
    ret

### Execute Graph Traversal: `SELECT <path> FROM <start_id>` (rdi=start_id, rsi=path_expr).
.globl av_surreal_traverse
av_surreal_traverse:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    strlit rdi, rsi, "SELECT "
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, " FROM "
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, ";"
    call av_sb_mem
    call av_sb_finish
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov rdi, rax
    call av_surreal_query
    add rsp, 8
    pop r12
    pop rbx
    ret

### Execute Vector KNN Similarity Search (rdi=table, rsi=col, rdx=vec_json, rcx=k, r8=metric).
.globl av_surreal_vector_search
av_surreal_vector_search:
    sub rsp, 8
    call av_surreal_vector_sql
    mov rdi, rax
    call av_surreal_query
    add rsp, 8
    ret

### Execute Full-Text BM25 Search (rdi=table, rsi=col, rdx=query_term).
.globl av_surreal_fts
av_surreal_fts:
    sub rsp, 8
    call av_surreal_fts_sql
    mov rdi, rax
    call av_surreal_query
    add rsp, 8
    ret

### Last SurrealDB HTTP status code (rax = status, e.g. 200).
.globl av_surreal_status
av_surreal_status:
    mov rax, [rip + sr_status]
    ret

# =============================================== SurrealDB v3 & v4 Full API ==

### Set active SurrealDB target protocol version (edi = 2 | 3 | 4; default 4).
.globl av_surreal_set_protocol
av_surreal_set_protocol:
    cmp edi, 2
    jl 1f
    cmp edi, 4
    jg 1f
    mov [rip + sr_proto_ver], rdi
    xor eax, eax
    ret
1:  mov rax, -1
    ret

### Return active SurrealDB protocol version (2, 3, or 4; defaults to 4).
.globl av_surreal_protocol_version
av_surreal_protocol_version:
    mov rax, [rip + sr_proto_ver]
    test rax, rax
    jnz 1f
    mov eax, 4
1:  ret

### SurrealDB v3/v4 Readiness Probe: GET /ready (returns 200 ready vs 503 initializing).
.globl av_surreal_ready
av_surreal_ready:
    sub rsp, 8
    cstr rdi, "GET"
    cstr rsi, "/ready"
    cstr rdx, "application/json"
    xor ecx, ecx
    xor r8d, r8d
    call av_surreal_http
    add rsp, 8
    ret

### Build SurrealDB v3/v4 GraphQL JSON body: {"query":"...","variables":...}.
### rdi = query C-string, rsi = variables JSON C-string (or 0) -> (rax = ptr, rdx = len).
.globl av_surreal_graphql_body
av_surreal_graphql_body:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    call av_sb_reset
    strlit rdi, rsi, "{\"query\":\""
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    mov dil, '"'
    call av_sb_char
    test r12, r12
    jz 1f
    cmp byte ptr [r12], 0
    je 1f
    strlit rdi, rsi, ",\"variables\":"
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
1:  mov dil, '}'
    call av_sb_char
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

### Execute a SurrealDB v3/v4 GraphQL query or mutation via POST /graphql.
### rdi = GraphQL query C-string, rsi = variables JSON C-string (or 0) -> (rax, rdx) response.
.globl av_surreal_graphql
av_surreal_graphql:
    sub rsp, 8
    call av_surreal_graphql_body
    mov rcx, rax
    mov r8, rdx
    cstr rdi, "POST"
    cstr rsi, "/graphql"
    cstr rdx, "application/json"
    call av_surreal_http
    add rsp, 8
    ret

### Format SurrealDB v3/v4 DEFINE API endpoint path: `/api/<ns>/<db>/<endpoint>`.
### rdi = endpoint path C-string (e.g. "/v1/orders") -> (rax = ptr, rdx = len).
.globl av_surreal_api_path
av_surreal_api_path:
    push rbx
    mov rbx, rdi
    call av_sb_reset
    strlit rdi, rsi, "/api/"
    call av_sb_mem
    lea rdi, [rip + sr_ns]
    cmp byte ptr [rdi], 0
    jne 1f
    cstr rdi, "test"
1:  call av_sb_cstr
    mov dil, '/'
    call av_sb_char
    lea rdi, [rip + sr_db]
    cmp byte ptr [rdi], 0
    jne 2f
    cstr rdi, "test"
2:  call av_sb_cstr
    cmp byte ptr [rbx], '/'
    je 3f
    mov dil, '/'
    call av_sb_char
3:  mov rdi, rbx
    call av_sb_cstr
    call av_sb_finish
    pop rbx
    ret

### Call a custom SurrealDB v3/v4 DEFINE API endpoint (`/api/<ns>/<db>/<endpoint>`).
### rdi = HTTP method C-str, rsi = endpoint path C-str, rdx = JSON body C-str (or 0).
.globl av_surreal_api_call
av_surreal_api_call:
    push rbx
    push r12
    push r13
    mov rbx, rdi                      # method
    mov r12, rdx                      # body or 0
    mov rdi, rsi
    call av_surreal_api_path
    mov rdi, rax
    mov rsi, rdx
    call av_dup
    mov r13, rax                      # /api/ns/db/endpoint C-str
    xor ecx, ecx
    xor r8d, r8d
    test r12, r12
    jz 1f
    mov rcx, r12
    mov rdi, r12
    call av_strlen
    mov r8, rax
1:  mov rdi, rbx
    mov rsi, r13
    cstr rdx, "application/json"
    call av_surreal_http
    pop r13
    pop r12
    pop rbx
    ret

### SurrealDB v3/v4 Client-Side Interactive Transaction: BEGIN -> returns txn UUID response.
.globl av_surreal_begin
av_surreal_begin:
    sub rsp, 8
    cstr rdi, "begin"
    cstr rsi, "[]"
    call sr_call_rpc
    add rsp, 8
    ret

### SurrealDB v3/v4 Client-Side Interactive Transaction: COMMIT (rdi = txn UUID C-string).
.globl av_surreal_commit
av_surreal_commit:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "commit"
    call sr_call_rpc
    add rsp, 8
    ret

### SurrealDB v3/v4 Client-Side Interactive Transaction: CANCEL / ROLLBACK (rdi = txn UUID C-string).
.globl av_surreal_cancel
av_surreal_cancel:
    sub rsp, 8
    call sr_params_1str
    mov rsi, rax
    cstr rdi, "cancel"
    call sr_call_rpc
    add rsp, 8
    ret

### SurrealDB v2/v3/v4 Database Export: GET /export -> (rax, rdx) SurrealQL dump.
.globl av_surreal_export
av_surreal_export:
    sub rsp, 8
    cstr rdi, "GET"
    cstr rsi, "/export"
    cstr rdx, "application/octet-stream"
    xor ecx, ecx
    xor r8d, r8d
    call av_surreal_http
    add rsp, 8
    ret

### SurrealDB v2/v3/v4 Database Import: POST /import (rdi = surql_p, rsi = surql_l).
.globl av_surreal_import
av_surreal_import:
    sub rsp, 8
    mov rcx, rdi
    mov r8, rsi
    cstr rdi, "POST"
    cstr rsi, "/import"
    cstr rdx, "application/octet-stream"
    call av_surreal_http
    add rsp, 8
    ret

### SurrealDB v3/v4 Binary CBOR v2 RPC call (`Content-Type: application/cbor` to `/rpc`).
### rdi = method C-string (e.g. "version", "health", "begin") -> (rax, rdx) CBOR response.
.globl av_surreal_rpc_cbor2
av_surreal_rpc_cbor2:
    sub rsp, 8
    inc qword ptr [rip + sr_rpc_id]
    mov rdx, rdi                      # method
    mov rsi, [rip + sr_rpc_id]        # id
    lea rdi, [rip + sr_cbor_buf]
    call av_cbor2_build_rpc
    mov r8, rax                       # cbor len
    lea rcx, [rip + sr_cbor_buf]      # cbor ptr
    cstr rdi, "POST"
    cstr rsi, "/rpc"
    cstr rdx, "application/cbor"
    call av_surreal_http
    add rsp, 8
    ret
