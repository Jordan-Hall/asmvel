# `asmvel/pal-embedded`

Installable pure-assembly target package for **embedded** (`MCU`): Freestanding Generic MCU HAL (<64 KiB AV_EMBEDDED / 7.6 KiB AV_TINY SRAM).

## Build For This Target

`anvil` automatically selects `pal-embedded` when you target `embedded` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=embedded --profile=tiny
```

Or pin it in `asmvel.packages`:

```ini
target = embedded
packages = pal core http
```
