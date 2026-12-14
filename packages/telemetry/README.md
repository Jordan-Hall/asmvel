# `asmvel/telemetry` — Pure-Assembly OpenTelemetry (OTel) Standards Package

Standards-compliant observability for Asmvel in **100% pure x86-64 assembly** — zero C, zero Go, zero external agents required.

## Supported Standards

- **W3C Trace Context (`traceparent` v00):** Automatically parses incoming `traceparent` headers on every HTTP request (validating hex & rejecting all-zero IDs per W3C spec), generates cryptographic 128-bit `trace_id` + 64-bit `span_id`, and propagates `traceparent` on responses.
- **OTLP/HTTP JSON v1.3 (`POST /v1/traces`, `/v1/metrics`, `/v1/logs`):** Native pure-assembly exporter over TCP + OpenSSL 3.5 TLS 1.3 to any OpenTelemetry Collector, Jaeger, Grafana Tempo, Honeycomb, Datadog, or Axiom endpoint (`OTEL_EXPORTER_OTLP_ENDPOINT`, `OTEL_SERVICE_NAME`, `OTEL_EXPORTER_OTLP_HEADERS`).
- **Prometheus / OpenMetrics (`/metrics`):** Built-in `GET /metrics` exposition reporting `asmvel_http_requests_total`, `asmvel_http_errors_total`, `asmvel_http_request_duration_ms_bucket` histograms, `asmvel_cpu_cores` (auto-detected), `asmvel_server_workers`, and custom counters.

## Quick Start

Add `telemetry` to `asmvel.packages`:

```ini
packages = pal core crypto http telemetry console
```

Configure in `.env` (optional — Prometheus `/metrics` and W3C `traceparent` work immediately with zero config):

```dotenv
OTEL_SERVICE_NAME=my-asmvel-api
OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:4318
```

Use custom spans, counters, and trace-correlated OTLP logs in any controller:

```asm
.include "asmvel.inc"

controller_fn OrderController_store
    otel_span_begin "orders.charge_card"
    # ... business logic ...
    otel_counter_inc
    otel_log "INFO", "Order charged successfully"
    otel_span_end

    respond_status 201
    respond_json
    json_obj
        json_field_lit "status", "ok"
    json_end
end_fn
```

Inspect live telemetry status in the terminal:

```sh
anvil otel:status
curl http://127.0.0.1:8000/metrics
```
