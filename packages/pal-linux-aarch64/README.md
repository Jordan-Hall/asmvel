# `asmvel/pal-linux-aarch64`

Installable pure-assembly target package for **linux-aarch64** (`AArch64`): Linux ARM64 / AArch64 (Graviton, Raspberry Pi 4/5, svc #0 keep-alive).

## Build For This Target

`anvil` automatically selects `pal-linux-aarch64` when you target `linux-aarch64` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=linux-aarch64
```

Or pin it in `asmvel.packages`:

```ini
target = linux-aarch64
packages = pal core http
```
