# `asmvel/pal-windows-x86_64`

Installable pure-assembly target package for **windows-x86_64** (`x86-64`): Windows x86-64 (PE-COFF Win64, WSAPoll + CUDA/ROCm/DX12 probe).

## Build For This Target

`anvil` automatically selects `pal-windows-x86_64` when you target `windows-x86_64` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=windows-x86_64
```

Or pin it in `asmvel.packages`:

```ini
target = windows-x86_64
packages = pal core http
```
