# `asmvel/events`

Compile-time linker-section event bus supporting both synchronous listeners and queued (`ShouldQueue`) background listeners with zero runtime reflection overhead.

## Install

```bash
anvil package:add events
```

## Declaring & Dispatching Events

```asm
listener "user.registered", on_user_registered
queued_listener "user.registered", send_welcome_job

# Dispatch from any controller:
cstr rdi, "user.registered"
mov rsi, payload_ptr
mov rdx, payload_len
call av_event_dispatch
```

CLI: `anvil event:list`
