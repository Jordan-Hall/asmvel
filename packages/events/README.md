# `asmvel/events`

Decouple parts of your app by firing named events (like `user.registered` or `order.paid`) and letting one or more listeners react automatically.

## Install

```bash
anvil package:add events
```

## Quick Start: Register a Listener & Fire an Event

Scaffold files with `anvil make:listener SendWelcomeEmail` or write directly:

```asm
.include "asmvel.inc"

# Attach listener(s) to an event name
listen "user.registered", SendWelcomeListener

# Listener receives (rdi = payload_ptr, rsi = payload_len)
action_fn SendWelcomeListener
    log_info "New user registered!"
    xor eax, eax
end_fn

# Anywhere in a controller, dispatch the event:
controller_fn SignupController_store
    # ... save user ...
    cstr rdi, "user.registered"
    strlit rsi, rdx, "alice@example.com"
    call av_event_dispatch
end_fn
```

List all registered events and listeners:

```bash
anvil event:list
```
