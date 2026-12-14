# `asmvel/pal-macos-arm64`

Installable pure-assembly target package for **macos-arm64** (`ARM64`): macOS Apple Silicon (Mach-O ARM64, kqueue + Metal GPU probe).

## Build For This Target

`anvil` automatically selects `pal-macos-arm64` when you target `macos-arm64` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=macos-arm64
```

Or pin it in `asmvel.packages`:

```ini
target = macos-arm64
packages = pal core http
```
