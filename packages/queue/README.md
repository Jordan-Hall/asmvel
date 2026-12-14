# `asmvel/queue`

Offload slow work — like sending emails, resizing images, or syncing webhooks — to background queue workers and scheduled cron tasks.

## Install

```bash
anvil package:add queue
```

## Quick Start: Create & Dispatch a Background Job

Scaffold a job with `anvil make:job SendInvoice` or define it in `app/Jobs/SendInvoice.s`:

```asm
.include "asmvel.inc"

job "send-invoice", Job_send_invoice

action_fn Job_send_invoice
    # rdi = payload_ptr, rsi = payload_len
    log_info "Processing invoice job in background..."
    xor eax, eax                     # return 0 = success, non-zero = retry
end_fn
```

Dispatch it from any controller so your HTTP response returns immediately:

```asm
cstr rdi, "send-invoice"
strlit rsi, rdx, "{\"invoice_id\":99}"
call av_job_dispatch
```

## Run the Background Worker & Manage Failed Jobs

```bash
anvil queue:work --queue=default,emails
anvil queue:failed                   # list failed jobs
anvil queue:retry all                # retry all failed jobs
anvil schedule:run                   # run due scheduled tasks (from cron)
```
