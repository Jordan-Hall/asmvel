# `asmvel/pal-linux-x86_64`

Installable pure-assembly target package for **linux-x86_64** (`x86-64`): Linux x86-64 (ELF64 SysV ABI, epoll, raw syscalls).

## Build For This Target

`anvil` automatically selects `pal-linux-x86_64` when you target `linux-x86_64` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=linux-x86_64
```

Or pin it in `asmvel.packages`:

```ini
target = linux-x86_64
packages = pal core http
```
