# `asmvel/pal-riscv32`

Installable pure-assembly target package for **riscv32** (`RV32IMAC`): 32-bit RISC-V RV32IMAC (ESP32-C3/C6, CH32V003 — 437 B Flash, 64 B SRAM).

## Build For This Target

`anvil` automatically selects `pal-riscv32` when you target `riscv32` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=riscv32
```

Or pin it in `asmvel.packages`:

```ini
target = riscv32
packages = pal core http
```
