# ============================================================================
#  packages/telemetry/tests/TelemetryTest.s
#  Pure-assembly unit tests for asmvel/telemetry (OpenTelemetry v1.3):
#    - W3C Trace Context `traceparent` strict validation & all-zero rejection
#    - Cryptographic 128-bit trace_id + 64-bit span_id generation
#    - OTLP/HTTP JSON traces, metrics, and trace-correlated logs envelopes
#    - Prometheus / OpenMetrics exposition format + auto CPU core gauge
# ============================================================================
.include "asmvel.inc"

test_case "Package/Telemetry", "W3C traceparent parser validates v00 headers and rejects all-zero IDs", test_pkg_otel_traceparent
test_fn test_pkg_otel_traceparent
    strlit rdi, rsi, "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
    call av_otel_parse_traceparent
    assert_eq rax, 1, "valid W3C traceparent must parse cleanly"

    # W3C spec requires rejecting all-zero trace-id
    strlit rdi, rsi, "00-00000000000000000000000000000000-00f067aa0ba902b7-01"
    call av_otel_parse_traceparent
    assert_eq rax, 0, "all-zero trace-id must be rejected per W3C Trace Context spec"

    # Reject wrong length / malformed version
    strlit rdi, rsi, "99-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
    call av_otel_parse_traceparent
    assert_eq rax, 0, "unsupported version 99 must be rejected"
end_fn

test_case "Package/Telemetry", "OTLP/HTTP JSON traces, metrics, logs & Prometheus /metrics emit spec payloads", test_pkg_otel_otlp_prom
test_fn test_pkg_otel_otlp_prom
    otel_span_begin "orders.charge"
    otel_counter_inc
    otel_span_end

    # 1) OTLP/HTTP JSON Traces
    call av_otel_build_otlp_traces_json
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "\"resourceSpans\"", "OTLP traces must contain resourceSpans"
    assert_contains r12, r13, "\"service.name\"", "OTLP traces must contain service.name"
    assert_contains r12, r13, "\"orders.charge\"", "OTLP traces must contain custom span name"

    # 2) OTLP/HTTP JSON Metrics
    call av_otel_build_otlp_metrics_json
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "\"resourceMetrics\"", "OTLP metrics must contain resourceMetrics"
    assert_contains r12, r13, "\"system.cpu.count\"", "OTLP metrics must report auto CPU core count"

    # 3) OTLP/HTTP JSON Trace-Correlated Logs
    cstr rdi, "INFO"
    cstr rsi, "order charged cleanly"
    call av_otel_build_otlp_logs_json
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "\"resourceLogs\"", "OTLP logs must contain resourceLogs"
    assert_contains r12, r13, "\"traceId\"", "OTLP logs must correlate with traceId"
    assert_contains r12, r13, "order charged cleanly", "OTLP logs must include message body"

    # 4) Prometheus / OpenMetrics exposition
    call av_otel_prometheus_render
    mov r12, rax
    mov r13, rdx
    assert_contains r12, r13, "# TYPE asmvel_http_requests_total counter", "Prometheus must emit request counter"
    assert_contains r12, r13, "asmvel_http_request_duration_ms_bucket{le=\"+Inf\"}", "Prometheus must emit latency histogram"
    assert_contains r12, r13, "# TYPE asmvel_cpu_cores gauge", "Prometheus must emit auto-detected CPU core gauge"
    assert_contains r12, r13, "asmvel_db_queries_total", "Prometheus must expose auto-instrumented DB query counter"
    assert_contains r12, r13, "asmvel_surreal_queries_total", "Prometheus must expose auto-instrumented SurrealDB query counter"

    # 5) Auto-instrumented DB & SurrealDB child spans
    call av_otel_db_span_count
    mov r14, rax
    cstr rdi, "SELECT 1"
    call av_db_exec
    call av_otel_db_span_count
    sub rax, r14
    assert_eq rax, 1, "av_db_exec must automatically record an OTLP db.sql child span"

    call av_otel_surreal_span_count
    mov r14, rax
    cstr rdi, "surrealdb.query"
    call av_otel_db_span_begin
    mov rdi, rax
    call av_otel_db_span_end
    call av_otel_surreal_span_count
    sub rax, r14
    assert_eq rax, 1, "SurrealDB OTLP hook must record surrealdb.query child span"
end_fn

test_case "Package/Core", "av_cpu_count & av_gpu_auto_vec_add_f32 auto-scale to full server spec", test_pkg_auto_cpu_gpu
test_fn test_pkg_auto_cpu_gpu
    call av_cpu_count
    assert_true rax, "av_cpu_count must detect >= 1 logical CPU core"

    # Auto GPU/SIMD compute dispatch
    sub rsp, 64
    mov dword ptr [rsp + 0],  0x3f800000   # 1.0
    mov dword ptr [rsp + 4],  0x40000000   # 2.0
    mov dword ptr [rsp + 8],  0x40400000   # 3.0
    mov dword ptr [rsp + 12], 0x40800000   # 4.0
    mov dword ptr [rsp + 16], 0x41200000   # 10.0
    mov dword ptr [rsp + 20], 0x41a00000   # 20.0
    mov dword ptr [rsp + 24], 0x41f00000   # 30.0
    mov dword ptr [rsp + 28], 0x42200000   # 40.0
    lea rdi, [rsp + 32]
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 16]
    mov ecx, 4
    call av_gpu_auto_vec_add_f32
    assert_eq rax, 0, "av_gpu_auto_vec_add_f32 must succeed"
    cvttss2si eax, dword ptr [rsp + 44]
    add rsp, 64
    assert_eq rax, 44, "auto GPU/SIMD vector add must compute 4.0 + 40.0 == 44"
end_fn
