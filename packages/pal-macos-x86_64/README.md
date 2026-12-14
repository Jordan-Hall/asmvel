# `asmvel/pal-macos-x86_64`

Installable pure-assembly target package for **macos-x86_64** (`x86-64`): macOS Intel x86-64 (Mach-O SysV, kqueue + libSystem).

## Build For This Target

`anvil` automatically selects `pal-macos-x86_64` when you target `macos-x86_64` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=macos-x86_64
```

Or pin it in `asmvel.packages`:

```ini
target = macos-x86_64
packages = pal core http
```
