# Asmvel IDE Plugins & Language Server (`ide/`)

Real-time **inline memory/stack/ABI diagnostics (`anvil check --json`)**, **syntax highlighting**, **hover docs for 820+ macros & symbols**, **autocomplete**, and **go-to-definition** — with **zero external dependencies**.

## 1. VS Code / Cursor / Windsurf / VSCodium (`ide/vscode/`)

Symlink or copy `ide/vscode` into your editor's extensions directory (zero `npm install` required!):

```sh
ln -s "$PWD/ide/vscode" ~/.vscode/extensions/asmvel.asmvel-0.6.0
# Or for Cursor:
ln -s "$PWD/ide/vscode" ~/.cursor/extensions/asmvel.asmvel-0.6.0
```

Reload the window — every `.s` file gets rich Asmvel DSL + x86-64/ARM64 syntax highlighting, live `anvil check` error/warning squiggles on open & save, and Command Palette commands (`Asmvel: Run Memory & ABI Check`, `Run Pure-Assembly Unit Tests`, `Build Release Binary`).

## 2. Neovim (`ide/neovim/asmvel.lua`)

Source `ide/neovim/asmvel.lua` from your `init.lua` to automatically attach `ide/lsp/asmvel-lsp.js` whenever opening `.s` files inside any Asmvel project.

## 3. Zed, Helix, Emacs &amp; JetBrains (Universal LSP)

Point any LSP client at:

```sh
node /path/to/asmvel/ide/lsp/asmvel-lsp.js
```

## Diagnostics Powered by `anvil check`

| Code | Severity | What It Catches (Zero New Syntax) |
| :--- | :--- | :--- |
| `MEM001` | Error | Unbalanced `push`/`pop` or `sub rsp`/`add rsp` before `end_fn` |
| `MEM002` | Warning | Raw `malloc`/`calloc`/`realloc` without `free@PLT` (suggests auto-freed `av_alloc` arena) |
| `MEM003` | Warning | `SYS_open`/`SYS_socket` without matching `SYS_close` |
| `MEM004` | Error | Unbounded C string copy (`strcpy`/`strcat`/`sprintf`/`gets`) |
| `MEM005` | Warning | Immediate `[rax]` dereference after nullable call without `test rax, rax` |
| `MEM006` | Error | Stack-pointer escape (`lea rax, [rsp/rbp]` returned — use-after-return) |
| `ABI001` | Warning | Callee-saved register (`rbx`/`r12`) clobbered in raw `.globl` function without `push` |
| `ABI002` | Error | Misaligned 16-byte stack (`rsp % 16 != 0`) before `call` in DSL function |
| `DSL001` | Error | Unclosed `controller_fn`/`action_fn`/`test_fn` or `json_obj` block |
