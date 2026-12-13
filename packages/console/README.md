# `asmvel/console`

Application binary `main` entry point and linker-section CLI dispatcher (`command "<name>", <handler>, "<description>"`), plus built-in maintenance (`down`/`up`), `about`, `route:list`, `env`, and `inspire` commands.

## Install

```bash
anvil package:add console
```

## Registering Custom Commands

```asm
.include "asmvel.inc"

command "hello:world", cmd_hello, "Print a greeting"

action_fn cmd_hello
    cstr rdi, "Hello from Asmvel!\n"
    call av_print_cstr
    xor eax, eax
end_fn
```
