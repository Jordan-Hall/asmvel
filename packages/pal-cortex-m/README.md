# `asmvel/pal-cortex-m`

Installable pure-assembly target package for **cortex-m** (`Thumb-2`): 32-bit ARM Cortex-M0+/M4 Thumb-2 (Raspberry Pi Pico, STM32 — 442 B Flash, 64 B SRAM).

## Build For This Target

`anvil` automatically selects `pal-cortex-m` when you target `cortex-m` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=cortex-m
```

Or pin it in `asmvel.packages`:

```ini
target = cortex-m
packages = pal core http
```
