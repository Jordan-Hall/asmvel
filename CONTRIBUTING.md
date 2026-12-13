# Contributing to Asmvel

Thank you for contributing to **Asmvel**!

## Commit Convention (Conventional Commits v1.0.0 — Enforced in CI)

All commits and Pull Requests to `master` **must** follow [Conventional Commits v1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):

```text
<type>[(scope)][!]: <short summary>
```

Enable the built-in zero-dependency commit hook locally in one command:

```sh
git config core.hooksPath tools/hooks
```

| Type | Purpose | Release Impact |
|---|---|---|
| `feat` | New framework feature, package, or CLI capability | Minor bump |
| `fix` | Bug fix or spec compliance fix | Patch bump |
| `perf` | Throughput, memory, or binary size optimization | Patch bump |
| `refactor` | Structural code change with no behavior change | — |
| `docs` | Documentation, website, package README, or course updates | — |
| `test` | Pure-assembly unit/E2E tests or `tests/specs/` RFC vectors | — |
| `build` | `Makefile`, `anvil`, or linker changes | — |
| `ci` | GitHub Actions / release pipeline changes | — |
| `chore` | Maintenance and tooling | — |

Add `!` before `:` (e.g., `feat(tls)!: enforce TLS 1.3 only`) or a `BREAKING CHANGE:` footer for breaking changes.

## Self-Documenting Assembly & Package Standards

- Every package under `packages/<name>/` must include `package.conf` and `README.md`.
- Document exported `.globl` functions and `.macro` definitions with `###` doc-comments directly above the symbol, then run `./anvil doc` to update `docs/registry/`.
- Keep all SysV AMD64 stack frames 16-byte aligned before any external `call` (use `action_fn`/`controller_fn`/`end_fn`).
- Never use leading-zero GAS local labels (`01:` is octal); use `10:`, `20:`, or `.Lname:`.

## Required Verification Before Opening a PR

```sh
make clean && make anvil demo chirper realistic http-arena
./anvil doc
make test-specs   # Pure-assembly unit/E2E tests + official RFC 9106 / OpenBSD / RFC 8259 vectors
make test         # Full 303-check HTTP/1.1, HTTP/2, HTTP/3 QUIC, TLS 1.3 PQ, S3 & Inertia suite
```

All PRs require passing CI checks across **Linux x86-64 (+ Embedded `<64 KiB` SRAM)**, **Linux ARM64 & RISC-V 64**, **macOS Apple Silicon & Intel**, **Windows x86-64**, and **Conventional Commits v1.0.0**.
