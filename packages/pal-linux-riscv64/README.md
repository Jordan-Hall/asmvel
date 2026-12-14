# `asmvel/pal-linux-riscv64`

Installable pure-assembly target package for **linux-riscv64** (`RV64GC`): Linux RISC-V 64 (RV64GC, ecall keep-alive runtime).

## Build For This Target

`anvil` automatically selects `pal-linux-riscv64` when you target `linux-riscv64` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=linux-riscv64
```

Or pin it in `asmvel.packages`:

```ini
target = linux-riscv64
packages = pal core http
```
