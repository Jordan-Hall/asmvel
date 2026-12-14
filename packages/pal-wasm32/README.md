# `asmvel/pal-wasm32`

Installable pure-assembly target package for **wasm32** (`Wasm32`): Pure WebAssembly 1.0 / WASI Preview 1 (853 B .wasm HTTP runtime).

## Build For This Target

`anvil` automatically selects `pal-wasm32` when you target `wasm32` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=wasm32
```

Or pin it in `asmvel.packages`:

```ini
target = wasm32
packages = pal core http
```
