# `asmvel/console`

Build your own custom CLI commands inside your app binary — automatically registered and discoverable via `anvil list`.

## Install

Included automatically in every Asmvel project:

```bash
anvil package:add console
```

## Quick Start: Create a Custom CLI Command

Generate a command file with `anvil make:command CleanupLogs` or write `app/Console/Commands/CleanupLogs.s`:

```asm
.include "asmvel.inc"

command "logs:clean", cmd_logs_clean, "Delete old log files [--dry-run]"

action_fn cmd_logs_clean
    cstr rdi, "--dry-run"
    call av_has_flag
    test eax, eax
    jnz .Ldry

    cstr rdi, "Cleaned old log files.\n"
    call av_print_cstr
    xor eax, eax
    jmp .Ldone
.Ldry:
    cstr rdi, "[dry-run] Would clean old log files.\n"
    call av_print_cstr
    xor eax, eax
.Ldone:
end_fn
```

Run it from your terminal:

```bash
anvil logs:clean --dry-run
```

## Built-In Commands Included

`anvil about`, `anvil route:list`, `anvil down`, `anvil up`, `anvil list`.
