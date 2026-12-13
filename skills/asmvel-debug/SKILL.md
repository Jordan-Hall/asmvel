---
name: asmvel-debug
description: Omarchy-style AI diagnostics and x86-64 assembly crash triage for Asmvel applications using `anvil ai:diagnose`, `/_ai/context`, `.asmvel/last-crash.json`, `ASMVEL_DEBUG=1`, and `strace -i`.
---

# Asmvel AI Diagnostics & Debugging Skill

Use this skill when diagnosing errors, 500 responses, SIGSEGV worker crashes, or performance regressions in an Asmvel app.

## 1. Collect the Scrubbed AI Diagnostic Bundle (First Step!)

```sh
anvil ai:diagnose --json           # prints full JSON bundle (secrets auto-redacted)
anvil ai:diagnose --out=diag.json  # save for sharing or attaching
anvil ai:diagnose --send           # POST directly to AI_API_URL (OpenAI / Ollama / Anthropic proxy)
```

When `APP_DEBUG=true`, a running server also exposes `GET http://127.0.0.1:<port>/_ai/context` (strictly localhost-only).

## 2. Triaging a Worker Crash (`SIGSEGV` / `SIGBUS` / `SIGFPE`)

1. Inspect `.asmvel/last-crash.json` (written automatically by the crash handler with signal, PID, and last request path).
2. Rebuild with symbols intact (disabling `-Wl,-s`):
   ```sh
   rm -f build/app && ASMVEL_DEBUG=1 anvil build
   ```
3. Capture the exact faulting instruction pointer (`RIP`) and memory address:
   ```sh
   strace -i -f -e signal=SIGSEGV -e trace=none ./build/app serve
   ```
4. Disassemble the faulting address:
   ```sh
   objdump -d --start-address=0x<RIP-0x30> --stop-address=0x<RIP+0x30> build/app
   ```

## Common Root Causes in Assembly

- **`si_code=SI_KERNEL, si_addr=NULL` inside `libssl`/`libc`**: Stack misaligned by 8 bytes before `call` (`movaps` fault). Fix with `sub rsp, 8` or switch the function to `fn_begin` / `end_fn`.
- **`si_addr=0x...000` (page boundary)**: Loop counter (`rcx`/`r13`) clobbered before a call or buffer overrun. Verify caller-saved registers were not clobbered by weak-symbol calls.
- **`--gc-sections` stripped a registration entry**: Ensure custom linker sections use the `"R"` (`SHF_GNU_RETAIN`) flag as defined in `packages/core/asmvel.inc`.
