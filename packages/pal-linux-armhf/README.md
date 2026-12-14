# `asmvel/pal-linux-armhf`

Installable pure-assembly target package for **linux-armhf** (`ARMv7`): Linux ARMv7 32-bit hard-float (Raspberry Pi Zero/2/3, EABI svc #0).

## Build For This Target

`anvil` automatically selects `pal-linux-armhf` when you target `linux-armhf` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=linux-armhf
```

Or pin it in `asmvel.packages`:

```ini
target = linux-armhf
packages = pal core http
```
