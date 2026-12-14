# ============================================================================
#  packages/telemetry/otel.s
#  Pure x86-64 Assembly OpenTelemetry (OTel) Standards Package
#
#  Implements:
#    - W3C Trace Context (traceparent v00): strict parse, crypto 128-bit trace_id
#      & 64-bit span_id generation, automatic HTTP response propagation
#    - OTLP/HTTP JSON v1.3 Exporter: POST /v1/traces, /v1/metrics, /v1/logs
#      over native TCP + OpenSSL 3.5 TLS 1.3 (OTEL_EXPORTER_OTLP_ENDPOINT)
#    - Custom Spans, Counters & Nanosecond Latency Histograms
#    - Prometheus / OpenMetrics Exposition (GET /metrics) & `anvil otel:status`
# ============================================================================
.include "asmvel.inc"

.weak av_tls_client_wrap
.weak av_tls_read
.weak av_tls_write_all
.weak av_tls_close
.weak av_server_workers
.weak av_gpu_backend_name

command "otel:status", cmd_otel_status, "Show OpenTelemetry (W3C Trace Context, OTLP & Prometheus) status"
route "GET", "/metrics", OtelController_metrics, "otel.metrics"

.equ OTEL_MAX_SPANS,  32
.equ SPAN_NAME,       0               # char[64]
.equ SPAN_TRACE_ID,   64              # char[33]
.equ SPAN_SPAN_ID,    97              # char[17]
.equ SPAN_PARENT_ID,  114             # char[17]
.equ SPAN_STATUS,     136             # qword (HTTP status)
.equ SPAN_START_NS,   144             # qword (Unix ns)
.equ SPAN_END_NS,     152             # qword (Unix ns)
.equ SPAN_SIZE,       160

.bss
.balign 16
otel_trace_id:       .skip 33         # 32 lowercase hex + NUL
otel_span_id:        .skip 17         # 16 lowercase hex + NUL
otel_parent_id:      .skip 17         # 16 lowercase hex + NUL
otel_flags:          .skip 4          # "01\0"
otel_tp_buf:         .skip 64         # "00-<32>-<16>-<2>\0"
otel_req_start_mono: .skip 8
otel_req_start_unix: .skip 8
otel_custom_name:    .skip 64
otel_custom_start:   .skip 8
otel_spans:          .skip OTEL_MAX_SPANS * SPAN_SIZE
otel_span_count:     .skip 8
otel_req_total:      .skip 8
otel_err_total:      .skip 8
otel_dur_sum_ms:     .skip 8
otel_custom_cnt:     .skip 8
otel_db_spans_total: .skip 8
otel_db_dur_us:      .skip 8
otel_sr_spans_total: .skip 8
# 9 latency histogram buckets: <=1, <=5, <=10, <=25, <=50, <=100, <=250, <=1000, +Inf
otel_buckets:        .skip 9 * 8
otel_json_buf:       .skip 32768
otel_host_buf:       .skip 256
otel_port_buf:       .skip 16
otel_is_tls:         .skip 8

.section .rodata
otel_hex_chars: .asciz "0123456789abcdef"
otel_def_svc:   .asciz "asmvel-service"
otel_def_flags: .asciz "01"
otel_bucket_le:
    .quad 1, 5, 10, 25, 50, 100, 250, 1000

.text

# Helper: current wallclock Unix nanoseconds via SYS_clock_gettime(CLOCK_REALTIME=0)
otel_unix_ns:
    sub rsp, 24
    mov eax, 228                      # SYS_clock_gettime
    xor edi, edi                      # CLOCK_REALTIME
    mov rsi, rsp
    syscall
    mov rax, [rsp]                    # tv_sec
    imul rax, rax, 1000000000
    add rax, [rsp + 8]                # tv_nsec
    add rsp, 24
    ret

# Helper: encode rsi random bytes into rdi lowercase hex buffer (2*rsi chars + NUL)
otel_gen_hex:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi                      # dst hex
    mov r12, rsi                      # byte count (<= 16)
    mov rdi, rsp
    mov rsi, r12
    call av_pal_random
    # Guarantee non-zero per W3C Trace Context spec
    or byte ptr [rsp], 1
    lea r13, [rip + otel_hex_chars]
    xor ecx, ecx
1:  cmp rcx, r12
    jae 2f
    movzx eax, byte ptr [rsp + rcx]
    mov edx, eax
    shr eax, 4
    and edx, 15
    mov al, [r13 + rax]
    mov [rbx + rcx*2], al
    mov dl, [r13 + rdx]
    mov [rbx + rcx*2 + 1], dl
    inc rcx
    jmp 1b
2:  mov byte ptr [rbx + r12*2], 0
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

# Helper: validate rcx lowercase hex chars at rdi & check not all '0' -> eax = 1 valid / 0 invalid
otel_valid_hex_nz:
    xor r8d, r8d                      # non-zero seen flag
    xor edx, edx
1:  cmp rdx, rcx
    jae 7f
    movzx eax, byte ptr [rdi + rdx]
    cmp al, '0'
    jb 8f
    cmp al, '9'
    jbe 2f
    cmp al, 'a'
    jb 8f
    cmp al, 'f'
    ja 8f
2:  cmp al, '0'
    je 3f
    mov r8d, 1
3:  inc rdx
    jmp 1b
7:  mov eax, r8d
    ret
8:  xor eax, eax
    ret

# Helper: rebuild otel_tp_buf = "00-<trace_id>-<span_id>-<flags>" (55 bytes)
otel_format_tp:
    lea rdi, [rip + otel_tp_buf]
    mov byte ptr [rdi + 0], '0'
    mov byte ptr [rdi + 1], '0'
    mov byte ptr [rdi + 2], '-'
    lea rsi, [rip + otel_trace_id]
    add rdi, 3
    mov ecx, 32
    rep movsb
    mov byte ptr [rdi], '-'
    inc rdi
    lea rsi, [rip + otel_span_id]
    mov ecx, 16
    rep movsb
    mov byte ptr [rdi], '-'
    inc rdi
    mov al, [rip + otel_flags]
    mov [rdi], al
    mov al, [rip + otel_flags + 1]
    mov [rdi + 1], al
    mov byte ptr [rdi + 2], 0
    ret

### Parse and validate a W3C Trace Context `traceparent` header (v00).
### Format: `00-<32 lowercase hex>-<16 lowercase hex>-<2 hex>` (55 bytes; rejects all-zero IDs).
### rdi = ptr, rsi = len -> eax = 1 valid (populated otel_trace_id/parent_id/flags), 0 invalid.
.globl av_otel_parse_traceparent
av_otel_parse_traceparent:
    push rbx
    push r12
    sub rsp, 8
    cmp rsi, 55
    jne .Lpt_bad
    mov rbx, rdi
    # Must start with "00-" and have dashes at 35 and 52
    cmp byte ptr [rbx + 0], '0'
    jne .Lpt_bad
    cmp byte ptr [rbx + 1], '0'
    jne .Lpt_bad
    cmp byte ptr [rbx + 2], '-'
    jne .Lpt_bad
    cmp byte ptr [rbx + 35], '-'
    jne .Lpt_bad
    cmp byte ptr [rbx + 52], '-'
    jne .Lpt_bad
    # Validate 32-hex non-zero trace-id
    lea rdi, [rbx + 3]
    mov ecx, 32
    call otel_valid_hex_nz
    test eax, eax
    jz .Lpt_bad
    # Validate 16-hex non-zero parent-id
    lea rdi, [rbx + 36]
    mov ecx, 16
    call otel_valid_hex_nz
    test eax, eax
    jz .Lpt_bad
    # Validate 2-hex flags (may be "00" or "01")
    movzx eax, byte ptr [rbx + 53]
    cmp al, '0'
    jb .Lpt_bad
    cmp al, 'f'
    ja .Lpt_bad
    movzx eax, byte ptr [rbx + 54]
    cmp al, '0'
    jb .Lpt_bad
    cmp al, 'f'
    ja .Lpt_bad
    # Copy parsed fields
    lea rdi, [rip + otel_trace_id]
    lea rsi, [rbx + 3]
    mov ecx, 32
    rep movsb
    mov byte ptr [rdi], 0
    lea rdi, [rip + otel_parent_id]
    lea rsi, [rbx + 36]
    mov ecx, 16
    rep movsb
    mov byte ptr [rdi], 0
    mov al, [rbx + 53]
    mov [rip + otel_flags], al
    mov al, [rbx + 54]
    mov [rip + otel_flags + 1], al
    mov byte ptr [rip + otel_flags + 2], 0
    mov eax, 1
    jmp .Lpt_ret
.Lpt_bad:
    xor eax, eax
.Lpt_ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

### Start an OpenTelemetry HTTP server request trace (called automatically by router weak hook).
### Parses incoming W3C `traceparent` or generates fresh 128-bit trace_id + 64-bit span_id,
### and sets outgoing `traceparent` response header.
.globl av_otel_start_request_trace
av_otel_start_request_trace:
    push rbx
    sub rsp, 8
    mov byte ptr [rip + otel_parent_id], 0
    cstr rdi, "traceparent"
    call av_header
    test rax, rax
    jz .Lsrt_new
    mov rdi, rax
    mov rsi, rdx
    call av_otel_parse_traceparent
    test eax, eax
    jnz .Lsrt_span
.Lsrt_new:
    lea rdi, [rip + otel_trace_id]
    mov esi, 16
    call otel_gen_hex
    mov word ptr [rip + otel_flags], 0x3130     # "01"
    mov byte ptr [rip + otel_flags + 2], 0
.Lsrt_span:
    lea rdi, [rip + otel_span_id]
    mov esi, 8
    call otel_gen_hex
    call otel_format_tp
    # Propagate W3C traceparent on response header
    cstr rdi, "traceparent"
    lea rsi, [rip + otel_tp_buf]
    mov edx, 55
    call av_add_header
    call av_pal_clock_ns
    mov [rip + otel_req_start_mono], rax
    call otel_unix_ns
    mov [rip + otel_req_start_unix], rax
    add rsp, 8
    pop rbx
    ret

### End current HTTP request trace: records duration histogram, counters, completed span,
### and exports via OTLP/HTTP when OTEL_EXPORTER_OTLP_ENDPOINT is configured.
.globl av_otel_end_request_trace
av_otel_end_request_trace:
    push rbx
    push r12
    push r13
    call av_pal_clock_ns
    sub rax, [rip + otel_req_start_mono]
    # Convert ns -> ms (integer)
    xor edx, edx
    mov rcx, 1000000
    div rcx
    mov rbx, rax                      # duration_ms
    inc qword ptr [rip + otel_req_total]
    add [rip + otel_dur_sum_ms], rbx
    # Check HTTP response status >= 500 -> increment error counter
    call av_resp_status_get
    mov r12, rax
    cmp r12, 500
    jl 1f
    inc qword ptr [rip + otel_err_total]
1:  # Update cumulative latency histogram buckets
    lea r8, [rip + otel_bucket_le]
    lea r9, [rip + otel_buckets]
    xor ecx, ecx
2:  cmp ecx, 8
    jae 3f
    cmp rbx, [r8 + rcx*8]
    jg 21f
    inc qword ptr [r9 + rcx*8]
21: inc ecx
    jmp 2b
3:  inc qword ptr [r9 + 8*8]          # +Inf bucket
    # Record completed span into ring buffer
    mov rax, [rip + otel_span_count]
    mov rcx, rax
    and rcx, (OTEL_MAX_SPANS - 1)
    imul r13, rcx, SPAN_SIZE
    lea r13, [rip + otel_spans]
    imul rcx, rcx, SPAN_SIZE
    add r13, rcx
    inc qword ptr [rip + otel_span_count]
    # Copy span name = HTTP path (truncated to 63 bytes)
    call av_path
    mov rcx, rdx
    cmp rcx, 63
    jbe 31f
    mov ecx, 63
31: mov rdi, r13
    mov rsi, rax
    rep movsb
    mov byte ptr [rdi], 0
    # Copy trace_id, span_id, parent_id
    lea rdi, [r13 + SPAN_TRACE_ID]
    lea rsi, [rip + otel_trace_id]
    mov ecx, 33
    rep movsb
    lea rdi, [r13 + SPAN_SPAN_ID]
    lea rsi, [rip + otel_span_id]
    mov ecx, 17
    rep movsb
    lea rdi, [r13 + SPAN_PARENT_ID]
    lea rsi, [rip + otel_parent_id]
    mov ecx, 17
    rep movsb
    mov [r13 + SPAN_STATUS], r12
    mov rax, [rip + otel_req_start_unix]
    mov [r13 + SPAN_START_NS], rax
    call otel_unix_ns
    mov [r13 + SPAN_END_NS], rax
    # If OTEL_EXPORTER_OTLP_ENDPOINT is set, export trace batch automatically
    cstr rdi, "OTEL_EXPORTER_OTLP_ENDPOINT"
    call av_env
    test rdx, rdx
    jz 9f
    call av_otel_build_otlp_traces_json
    cstr rdi, "/v1/traces"
    mov rsi, rax
    # rdx already len
    call av_otel_export_otlp
9:  pop r13
    pop r12
    pop rbx
    ret

### Return active W3C traceparent string (rax = ptr, rdx = 55).
.globl av_otel_get_traceparent
av_otel_get_traceparent:
    cmp byte ptr [rip + otel_trace_id], 0
    jne 1f
    sub rsp, 8
    lea rdi, [rip + otel_trace_id]
    mov esi, 16
    call otel_gen_hex
    lea rdi, [rip + otel_span_id]
    mov esi, 8
    call otel_gen_hex
    mov word ptr [rip + otel_flags], 0x3130
    mov byte ptr [rip + otel_flags + 2], 0
    call otel_format_tp
    add rsp, 8
1:  lea rax, [rip + otel_tp_buf]
    mov edx, 55
    ret

### Begin a custom named OpenTelemetry child span (rdi = name C-string).
.globl av_otel_span_begin
av_otel_span_begin:
    push rbx
    mov rbx, rdi
    lea rdi, [rip + otel_custom_name]
    xor ecx, ecx
1:  cmp ecx, 63
    jae 2f
    mov al, [rbx + rcx]
    mov [rdi + rcx], al
    test al, al
    jz 3f
    inc ecx
    jmp 1b
2:  mov byte ptr [rdi + rcx], 0
3:  call otel_unix_ns
    mov [rip + otel_custom_start], rax
    pop rbx
    ret

### End the active custom span and append it to the OpenTelemetry span ring buffer.
.globl av_otel_span_end
av_otel_span_end:
    push rbx
    push r12
    sub rsp, 8
    cmp byte ptr [rip + otel_trace_id], 0
    jne 0f
    call av_otel_get_traceparent
0:  mov rax, [rip + otel_span_count]
    and rax, (OTEL_MAX_SPANS - 1)
    imul rax, rax, SPAN_SIZE
    lea rbx, [rip + otel_spans]
    add rbx, rax
    inc qword ptr [rip + otel_span_count]
    lea rdi, [rbx + SPAN_NAME]
    lea rsi, [rip + otel_custom_name]
    mov ecx, 64
    rep movsb
    lea rdi, [rbx + SPAN_TRACE_ID]
    lea rsi, [rip + otel_trace_id]
    mov ecx, 33
    rep movsb
    lea rdi, [rbx + SPAN_SPAN_ID]
    mov esi, 8
    call otel_gen_hex
    lea rdi, [rbx + SPAN_PARENT_ID]
    lea rsi, [rip + otel_span_id]
    mov ecx, 17
    rep movsb
    mov qword ptr [rbx + SPAN_STATUS], 200
    mov rax, [rip + otel_custom_start]
    mov [rbx + SPAN_START_NS], rax
    call otel_unix_ns
    mov [rbx + SPAN_END_NS], rax
    add rsp, 8
    pop r12
    pop rbx
    ret

### Increment custom OpenTelemetry application counter by rdi (default 1 when rdi==0).
.globl av_otel_counter_inc
av_otel_counter_inc:
    test rdi, rdi
    jnz 1f
    mov edi, 1
1:  add [rip + otel_custom_cnt], rdi
    mov rax, [rip + otel_custom_cnt]
    ret

### Build spec-compliant OTLP/HTTP JSON v1.3 Traces envelope (resourceSpans/scopeSpans/spans).
### Returns (rax = json ptr, rdx = len).
.globl av_otel_build_otlp_traces_json
av_otel_build_otlp_traces_json:
    push rbx
    push r12
    push r13
    call av_sb_reset
    strlit rdi, rsi, "{\"resourceSpans\":[{\"resource\":{\"attributes\":[{\"key\":\"service.name\",\"value\":{\"stringValue\":\""
    call av_sb_mem
    cstr rdi, "OTEL_SERVICE_NAME"
    lea rsi, [rip + otel_def_svc]
    call av_env_or
    mov rdi, rax
    call av_sb_cstr
    strlit rdi, rsi, "\"}},{\"key\":\"host.arch\",\"value\":{\"stringValue\":\"x86_64\"}},{\"key\":\"host.cpu.cores\",\"value\":{\"intValue\":\""
    call av_sb_mem
    call av_cpu_count
    mov rdi, rax
    call av_sb_int
    strlit rdi, rsi, "\"}}]},\"scopeSpans\":[{\"scope\":{\"name\":\"asmvel.telemetry\",\"version\":\"1.0.0\"},\"spans\":["
    call av_sb_mem
    # Emit latest span(s) (up to 8) from the circular ring buffer
    mov r12, [rip + otel_span_count]
    cmp r12, 8
    jbe 1f
    mov r12d, 8
1:  xor ebx, ebx
2:  cmp rbx, r12
    jae 4f
    test rbx, rbx
    jz 21f
    mov dil, ','
    call av_sb_char
21: mov rax, [rip + otel_span_count]
    sub rax, r12                      # oldest of the latest r12 spans
    add rax, rbx                      # current span sequence index
    and rax, (OTEL_MAX_SPANS - 1)     # wrap into 32-slot ring buffer
    imul rax, rax, SPAN_SIZE
    lea r13, [rip + otel_spans]
    add r13, rax
    strlit rdi, rsi, "{\"traceId\":\""
    call av_sb_mem
    lea rdi, [r13 + SPAN_TRACE_ID]
    call av_sb_cstr
    strlit rdi, rsi, "\",\"spanId\":\""
    call av_sb_mem
    lea rdi, [r13 + SPAN_SPAN_ID]
    call av_sb_cstr
    strlit rdi, rsi, "\",\"parentSpanId\":\""
    call av_sb_mem
    lea rdi, [r13 + SPAN_PARENT_ID]
    call av_sb_cstr
    strlit rdi, rsi, "\",\"name\":\""
    call av_sb_mem
    lea rdi, [r13 + SPAN_NAME]
    call av_sb_cstr
    strlit rdi, rsi, "\",\"kind\":2,\"startTimeUnixNano\":\""
    call av_sb_mem
    mov rdi, [r13 + SPAN_START_NS]
    call av_sb_int
    strlit rdi, rsi, "\",\"endTimeUnixNano\":\""
    call av_sb_mem
    mov rdi, [r13 + SPAN_END_NS]
    call av_sb_int
    strlit rdi, rsi, "\",\"attributes\":[{\"key\":\"http.response.status_code\",\"value\":{\"intValue\":\""
    call av_sb_mem
    mov rdi, [r13 + SPAN_STATUS]
    call av_sb_int
    strlit rdi, rsi, "\"}}]}"
    call av_sb_mem
    inc rbx
    jmp 2b
4:  strlit rdi, rsi, "]}]}]}"
    call av_sb_mem
    call av_sb_finish
    pop r13
    pop r12
    pop rbx
    ret

### Build spec-compliant OTLP/HTTP JSON v1.3 Metrics envelope (resourceMetrics).
### Returns (rax = json ptr, rdx = len).
.globl av_otel_build_otlp_metrics_json
av_otel_build_otlp_metrics_json:
    sub rsp, 8
    call av_sb_reset
    strlit rdi, rsi, "{\"resourceMetrics\":[{\"resource\":{\"attributes\":[{\"key\":\"service.name\",\"value\":{\"stringValue\":\""
    call av_sb_mem
    cstr rdi, "OTEL_SERVICE_NAME"
    lea rsi, [rip + otel_def_svc]
    call av_env_or
    mov rdi, rax
    call av_sb_cstr
    strlit rdi, rsi, "\"}}]},\"scopeMetrics\":[{\"scope\":{\"name\":\"asmvel.telemetry\",\"version\":\"0.6.0\"},\"metrics\":[{\"name\":\"http.server.request.count\",\"sum\":{\"isMonotonic\":true,\"aggregationTemporality\":2,\"dataPoints\":[{\"asInt\":\""
    call av_sb_mem
    mov rdi, [rip + otel_req_total]
    call av_sb_int
    strlit rdi, rsi, "\"}]}},{\"name\":\"system.cpu.count\",\"gauge\":{\"dataPoints\":[{\"asInt\":\""
    call av_sb_mem
    call av_cpu_count
    mov rdi, rax
    call av_sb_int
    strlit rdi, rsi, "\"}]}}]}]}]}"
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    ret

### Build spec-compliant OTLP/HTTP JSON v1.3 Logs envelope correlated with active traceId & spanId.
### rdi = severity C-str ("INFO"|"WARN"|"ERROR"), rsi = body C-str -> (rax = json ptr, rdx = len).
.globl av_otel_build_otlp_logs_json
av_otel_build_otlp_logs_json:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    cmp byte ptr [rip + otel_trace_id], 0
    jne 0f
    call av_otel_get_traceparent
0:  call av_sb_reset
    strlit rdi, rsi, "{\"resourceLogs\":[{\"resource\":{\"attributes\":[{\"key\":\"service.name\",\"value\":{\"stringValue\":\""
    call av_sb_mem
    cstr rdi, "OTEL_SERVICE_NAME"
    lea rsi, [rip + otel_def_svc]
    call av_env_or
    mov rdi, rax
    call av_sb_cstr
    strlit rdi, rsi, "\"}}]},\"scopeLogs\":[{\"scope\":{\"name\":\"asmvel.telemetry\",\"version\":\"0.6.0\"},\"logRecords\":[{\"timeUnixNano\":\""
    call av_sb_mem
    call otel_unix_ns
    mov rdi, rax
    call av_sb_int
    strlit rdi, rsi, "\",\"severityText\":\""
    call av_sb_mem
    mov rdi, rbx
    call av_sb_cstr
    strlit rdi, rsi, "\",\"body\":{\"stringValue\":\""
    call av_sb_mem
    mov rdi, r12
    call av_sb_cstr
    strlit rdi, rsi, "\"},\"traceId\":\""
    call av_sb_mem
    lea rdi, [rip + otel_trace_id]
    call av_sb_cstr
    strlit rdi, rsi, "\",\"spanId\":\""
    call av_sb_mem
    lea rdi, [rip + otel_span_id]
    call av_sb_cstr
    strlit rdi, rsi, "\"}]}]}]}"
    call av_sb_mem
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

### Export OTLP/HTTP JSON payload to OTEL_EXPORTER_OTLP_ENDPOINT + signal path
### (e.g. "/v1/traces", "/v1/metrics", "/v1/logs") over native TCP or OpenSSL 3.5 TLS 1.3.
### rdi = signal_path_cstr, rsi = json_p, rdx = json_l -> rax = 0 ok / -1 err.
.globl av_otel_export_otlp
av_otel_export_otlp:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                       # [0]=fd, [8]=ssl, [16]=signal_path
    mov [rsp + 16], rdi
    mov r12, rsi                      # body ptr
    mov r13, rdx                      # body len
    mov qword ptr [rsp], -1
    mov qword ptr [rsp + 8], 0
    cstr rdi, "OTEL_EXPORTER_OTLP_ENDPOINT"
    call av_env
    test rdx, rdx
    jz .Leo_err
    # Parse http:// or https:// host[:port]
    mov rbx, rax
    mov r14, rdx
    mov qword ptr [rip + otel_is_tls], 0
    mov dword ptr [rip + otel_port_buf], 0x0038313434  # fallback below
    mov byte ptr [rip + otel_port_buf + 0], '4'
    mov byte ptr [rip + otel_port_buf + 1], '3'
    mov byte ptr [rip + otel_port_buf + 2], '1'
    mov byte ptr [rip + otel_port_buf + 3], '8'
    mov byte ptr [rip + otel_port_buf + 4], 0
    mov rdi, rbx
    mov rsi, r14
    cstr rdx, "https://"
    call av_starts_with
    test eax, eax
    jz 1f
    mov qword ptr [rip + otel_is_tls], 1
    mov byte ptr [rip + otel_port_buf + 0], '4'
    mov byte ptr [rip + otel_port_buf + 1], '4'
    mov byte ptr [rip + otel_port_buf + 2], '3'
    mov byte ptr [rip + otel_port_buf + 3], 0
    add rbx, 8
    sub r14, 8
    jmp 2f
1:  mov rdi, rbx
    mov rsi, r14
    cstr rdx, "http://"
    call av_starts_with
    test eax, eax
    jz 2f
    add rbx, 7
    sub r14, 7
2:  lea rdi, [rip + otel_host_buf]
    xor ecx, ecx
21: cmp rcx, r14
    jae 24f
    mov al, [rbx + rcx]
    cmp al, ':'
    je 22f
    cmp al, '/'
    je 24f
    cmp ecx, 254
    jae 211f
    mov [rdi + rcx], al
211: inc rcx
    jmp 21b
22: mov byte ptr [rdi + rcx], 0
    inc rcx
    lea rdi, [rip + otel_port_buf]
    xor r8d, r8d
23: cmp rcx, r14
    jae 231f
    mov al, [rbx + rcx]
    cmp al, '/'
    je 231f
    cmp r8d, 14
    jae 232f
    mov [rdi + r8], al
    inc r8
232: inc rcx
    jmp 23b
231: mov byte ptr [rdi + r8], 0
    jmp 3f
24: mov byte ptr [rdi + rcx], 0
3:  # Connect TCP socket
    lea rdi, [rip + otel_host_buf]
    lea rsi, [rip + otel_port_buf]
    call av_tcp_connect
    test rax, rax
    js .Leo_err
    mov [rsp], rax
    # Build HTTP/1.1 POST request
    call av_sb_reset
    strlit rdi, rsi, "POST "
    call av_sb_mem
    mov rdi, [rsp + 16]
    call av_sb_cstr
    strlit rdi, rsi, " HTTP/1.1\r\nHost: "
    call av_sb_mem
    lea rdi, [rip + otel_host_buf]
    call av_sb_cstr
    strlit rdi, rsi, "\r\nContent-Type: application/json\r\nConnection: close\r\nContent-Length: "
    call av_sb_mem
    mov rdi, r13
    call av_sb_int
    strlit rdi, rsi, "\r\n\r\n"
    call av_sb_mem
    mov rdi, r12
    mov rsi, r13
    call av_sb_mem
    call av_sb_finish
    mov r14, rax                      # req ptr
    mov r15, rdx                      # req len
    cmp qword ptr [rip + otel_is_tls], 0
    je .Leo_plain
    lea rax, [rip + av_tls_client_wrap]
    test rax, rax
    jz .Leo_close
    mov rdi, [rsp]
    lea rsi, [rip + otel_host_buf]
    call rax
    test rax, rax
    jz .Leo_close
    mov [rsp + 8], rax
    mov rdi, rax
    mov rsi, r14
    mov rdx, r15
    lea rax, [rip + av_tls_write_all]
    call rax
    mov rdi, [rsp + 8]
    lea rax, [rip + av_tls_close]
    call rax
    jmp .Leo_ok
.Leo_plain:
    mov rdi, [rsp]
    mov rsi, r14
    mov rdx, r15
    call av_write_all
.Leo_ok:
    mov rdi, [rsp]
    mov eax, SYS_close
    syscall
    xor eax, eax
    jmp .Leo_ret
.Leo_close:
    mov rdi, [rsp]
    mov eax, SYS_close
    syscall
.Leo_err:
    mov rax, -1
.Leo_ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

### Render Prometheus / OpenMetrics exposition text -> (rax = ptr, rdx = len).
.globl av_otel_prometheus_render
av_otel_prometheus_render:
    push rbx
    push r12
    sub rsp, 8
    call av_sb_reset
    strlit rdi, rsi, "# HELP asmvel_http_requests_total Total HTTP requests handled\n# TYPE asmvel_http_requests_total counter\nasmvel_http_requests_total "
    call av_sb_mem
    mov rdi, [rip + otel_req_total]
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_http_errors_total Total HTTP 5xx error responses\n# TYPE asmvel_http_errors_total counter\nasmvel_http_errors_total "
    call av_sb_mem
    mov rdi, [rip + otel_err_total]
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_http_request_duration_ms HTTP request latency histogram (ms)\n# TYPE asmvel_http_request_duration_ms histogram\n"
    call av_sb_mem
    xor ebx, ebx
    lea r12, [rip + otel_bucket_le]
1:  cmp ebx, 8
    jae 2f
    strlit rdi, rsi, "asmvel_http_request_duration_ms_bucket{le=\""
    call av_sb_mem
    mov rdi, [r12 + rbx*8]
    call av_sb_int
    strlit rdi, rsi, "\"} "
    call av_sb_mem
    lea rax, [rip + otel_buckets]
    mov rdi, [rax + rbx*8]
    call av_sb_int
    mov dil, 10
    call av_sb_char
    inc ebx
    jmp 1b
2:  strlit rdi, rsi, "asmvel_http_request_duration_ms_bucket{le=\"+Inf\"} "
    call av_sb_mem
    mov rdi, [rip + otel_buckets + 64]
    call av_sb_int
    strlit rdi, rsi, "\nasmvel_http_request_duration_ms_sum "
    call av_sb_mem
    mov rdi, [rip + otel_dur_sum_ms]
    call av_sb_int
    strlit rdi, rsi, "\nasmvel_http_request_duration_ms_count "
    call av_sb_mem
    mov rdi, [rip + otel_req_total]
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_cpu_cores Auto-detected available server CPU cores\n# TYPE asmvel_cpu_cores gauge\nasmvel_cpu_cores "
    call av_sb_mem
    call av_cpu_count
    mov rdi, rax
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_server_workers Active prefork epoll server workers\n# TYPE asmvel_server_workers gauge\nasmvel_server_workers "
    call av_sb_mem
    lea rax, [rip + av_server_workers]
    test rax, rax
    jz 3f
    call rax
    jmp 4f
3:  call av_cpu_count
4:  mov rdi, rax
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_custom_counter User application OpenTelemetry counter\n# TYPE asmvel_custom_counter counter\nasmvel_custom_counter "
    call av_sb_mem
    mov rdi, [rip + otel_custom_cnt]
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_db_queries_total Auto-instrumented SQL database queries\n# TYPE asmvel_db_queries_total counter\nasmvel_db_queries_total "
    call av_sb_mem
    mov rdi, [rip + otel_db_spans_total]
    call av_sb_int
    strlit rdi, rsi, "\n# HELP asmvel_surreal_queries_total Auto-instrumented SurrealDB queries\n# TYPE asmvel_surreal_queries_total counter\nasmvel_surreal_queries_total "
    call av_sb_mem
    mov rdi, [rip + otel_sr_spans_total]
    call av_sb_int
    mov dil, 10
    call av_sb_char
    call av_sb_finish
    add rsp, 8
    pop r12
    pop rbx
    ret

### Auto-instrumented DB/SurrealDB child span begin (called via weak hook from database & surreal packages).
### rdi = span_name C-string (e.g. "db.sql" or "surrealdb.query") -> rax = start_us.
.globl av_otel_db_span_begin
av_otel_db_span_begin:
    push rbx
    mov rbx, rdi
    cmp byte ptr [rbx], 's'
    jne 1f
    cmp byte ptr [rbx + 1], 'u'
    jne 1f
    inc qword ptr [rip + otel_sr_spans_total]
    jmp 2f
1:  inc qword ptr [rip + otel_db_spans_total]
2:  mov rdi, rbx
    call av_otel_span_begin
    call av_now_us
    pop rbx
    ret

### Auto-instrumented DB/SurrealDB child span end (rdi = start_us returned by av_otel_db_span_begin).
.globl av_otel_db_span_end
av_otel_db_span_end:
    push rbx
    mov rbx, rdi
    call av_now_us
    sub rax, rbx
    js 1f
    add [rip + otel_db_dur_us], rax
1:  call av_otel_span_end
    pop rbx
    ret

.globl av_otel_db_span_count
av_otel_db_span_count:
    mov rax, [rip + otel_db_spans_total]
    ret

.globl av_otel_surreal_span_count
av_otel_surreal_span_count:
    mov rax, [rip + otel_sr_spans_total]
    ret

# Built-in GET /metrics Prometheus / OpenMetrics endpoint
controller_fn OtelController_metrics
    cstr rdi, "text/plain; version=0.0.4; charset=utf-8"
    call av_content_type
    call av_otel_prometheus_render
    mov rdi, rax
    mov rsi, rdx
    call av_out
end_fn

# CLI command: `anvil otel:status`
cmd_otel_status:
    sub rsp, 8
    cstr rdi, "\n  Asmvel OpenTelemetry (OTel v1.3) Status\n  ---------------------------------------\n  W3C Trace Context : enabled (traceparent v00)\n  Prometheus Metrics: GET /metrics (OpenMetrics 0.0.4)\n  CPU Cores (Auto)  : "
    call av_print_cstr
    call av_cpu_count
    mov rdi, rax
    call av_print_int
    cstr rdi, "\n  Service Name      : "
    call av_print_cstr
    cstr rdi, "OTEL_SERVICE_NAME"
    lea rsi, [rip + otel_def_svc]
    call av_env_or
    mov rdi, rax
    call av_print_cstr
    cstr rdi, "\n  OTLP Endpoint     : "
    call av_print_cstr
    cstr rdi, "OTEL_EXPORTER_OTLP_ENDPOINT"
    cstr rsi, "(not set — local spans & /metrics active)"
    call av_env_or
    mov rdi, rax
    call av_print_cstr
    cstr rdi, "\n\n"
    call av_print_cstr
    xor eax, eax
    add rsp, 8
    ret
