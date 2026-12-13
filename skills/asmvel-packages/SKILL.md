---
name: asmvel-packages
description: Create, configure, install, and distribute modular Asmvel assembly packages using `anvil package:*` and `asmvel.packages`.
---

# Asmvel Package Development Skill

## Declaring Packages in an App (`asmvel.packages`)

Keep binaries tiny by listing only the packages your app actually uses:

```ini
framework_git = https://github.com/Jordan-Hall/asmvel.git
packages = pal core crypto tls http database ai console
```

## CLI Commands

```sh
anvil package:sync                    # clone/pull framework packages via git
anvil package:list                    # show active packages, versions, and native libs
anvil package:add <name>              # enable a framework or third-party package
anvil package:remove <name>           # disable a package
anvil package:install <git-url>       # clone a third-party package into packages/
anvil package:new <name>              # scaffold packages/<name>/{package.conf,<name>.s}
```

## Package Format (`package.conf`)

```ini
name = mypkg
version = 1.0.0
description = Short description of what this package provides
depends = core http
libs =
```

- Every `.s` file inside `packages/<name>/` is automatically assembled by `anvil build`.
- Register routes, commands, middleware, models, jobs, or RPC/gRPC handlers using the standard `asmvel.inc` macros (all sections carry `SHF_GNU_RETAIN` so `--gc-sections` preserves registrations while dead-stripping unused code).
- For optional shared libraries (like `libzstd.so.1` or `libbrotlienc.so.1`), prefer lazy `dlopen`/`dlsym` so apps have zero hard build-time `-dev` dependency.
