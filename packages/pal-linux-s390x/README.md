# `asmvel/pal-linux-s390x`

Installable pure-assembly target package for **linux-s390x** (`s390x`): Linux IBM zSystems Mainframe (big-endian z/Architecture svc 0).

## Build For This Target

`anvil` automatically selects `pal-linux-s390x` when you target `linux-s390x` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=linux-s390x
```

Or pin it in `asmvel.packages`:

```ini
target = linux-s390x
packages = pal core http
```
