# Asmvel IDE Plugins & Language Server (`ide/`)

Real-time **inline memory/stack/ABI diagnostics (`anvil check --json`)**, **1-click Quick-Fix Code Actions (`MEM002`/`MEM004`/`MEM005`)**, **syntax highlighting**, **hover docs for 851+ macros & symbols**, **autocomplete**, and **go-to-definition** — with **zero external dependencies**.

## Pre-Built Downloads (GitHub Releases & CI/CD)

Every GitHub Release and every CI run on `master` automatically builds and publishes ready-to-install plugin packages:

| Editor | Release Download Asset | Install Command |
| :--- | :--- | :--- |
| **VS Code / Cursor / Windsurf / VSCodium** | [`asmvel-vscode-<ver>.vsix`](https://github.com/Jordan-Hall/asmvel/releases/latest) | `code --install-extension asmvel-vscode-*.vsix` (or `cursor --install-extension ...`) |
| **Neovim 0.11+** | [`asmvel-neovim-lsp-<ver>.tar.gz`](https://github.com/Jordan-Hall/asmvel/releases/latest) | Extract and `:lua dofile("/path/to/asmvel-neovim-lsp/ide/neovim/asmvel.lua")` |
| **Zed** | [`asmvel-zed-<ver>.tar.gz`](https://github.com/Jordan-Hall/asmvel/releases/latest) | Extract & load via Zed **Install Dev Extension** (`extension.toml` + bundled LSP) |

You can also grab the latest pre-release build from the **`ide-plugins`** artifact on any [GitHub Actions CI run](https://github.com/Jordan-Hall/asmvel/actions/workflows/ci.yml), or package them locally at any time:

```sh
./ide/package-ide.sh dist
```

## 1. VS Code / Cursor / Windsurf / VSCodium (`ide/vscode/`)

Download `asmvel-vscode-<ver>.vsix` from [GitHub Releases](https://github.com/Jordan-Hall/asmvel/releases/latest) and install with one command:

```sh
code --install-extension asmvel-vscode-*.vsix
# Or for Cursor:
cursor --install-extension asmvel-vscode-*.vsix
```

Or install directly from a local checkout (zero `npm install` required):

```sh
./ide/package-ide.sh dist && code --install-extension dist/asmvel-vscode-*.vsix
```

Reload the window — every `.s` file gets rich Asmvel DSL + x86-64/ARM64 syntax highlighting, live `anvil check` error/warning squiggles on open & save, offline hover docs + autocomplete for all 823+ symbols, and Command Palette commands (`Asmvel: Run Memory & ABI Check`, `Run Pure-Assembly Unit Tests`, `Build Release Binary`).

## 2. Neovim (`ide/neovim/asmvel.lua`)

Extract `asmvel-neovim-lsp-<ver>.tar.gz` and source `ide/neovim/asmvel.lua` from your `init.lua` to automatically attach the bundled `ide/lsp/asmvel-lsp.js` whenever opening `.s` files inside any Asmvel project.

## 3. Zed, Helix, Emacs &amp; JetBrains (Universal LSP)

Point any LSP client at the bundled `asmvel-lsp.js` (included in both release tarballs and the repo):

```sh
node /path/to/asmvel-neovim-lsp/ide/lsp/asmvel-lsp.js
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
| `MEM007` | Error | Raw `.globl` function pushed register(s) and executed `ret` with zero matching `pop` |
| `MEM008` | Warning | SQL literal formatted with `%s` (SQL injection risk — bind `?` params via `av_db_bind_str`) |
| `ABI001` | Warning | Callee-saved register (`rbx`/`r12`) clobbered in raw `.globl` function without `push` |
| `ABI002` | Error | Misaligned 16-byte stack (`rsp % 16 != 0`) before `call` in DSL function |
| `DSL001` | Error | Unclosed `controller_fn`/`action_fn`/`test_fn` or `json_obj` block |
