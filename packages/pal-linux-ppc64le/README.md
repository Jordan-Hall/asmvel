# `asmvel/pal-linux-ppc64le`

Installable pure-assembly target package for **linux-ppc64le** (`PPC64LE`): Linux IBM POWER9/10 little-endian (ELFv2 sc syscalls).

## Build For This Target

`anvil` automatically selects `pal-linux-ppc64le` when you target `linux-ppc64le` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=linux-ppc64le
```

Or pin it in `asmvel.packages`:

```ini
target = linux-ppc64le
packages = pal core http
```
