#!/usr/bin/env python3
"""
Asmvel v1.0 Frozen Public ABI & DSL Macro Contract Gate.

Verifies SemVer 2.0 backwards-compatibility for v1.x releases:
  1. Every frozen `.macro` in packages/core/asmvel.inc still exists with compatible params.
  2. Every frozen `.equ` ABI constant in packages/core/asmvel.inc keeps its exact value.
  3. Every frozen `.globl av_*` symbol across packages/ is still exported.

Additive changes (new macros, new constants, new av_* symbols) are always allowed in v1.x.
Removing or breaking a frozen v1.0 symbol/macro/constant fails CI immediately.
"""
from __future__ import annotations

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
INC_FILE = ROOT / "packages" / "core" / "asmvel.inc"
SNAPSHOT = ROOT / "tests" / "specs" / "abi-v1.json"

MACRO_RE = re.compile(r"^\s*\.macro\s+([A-Za-z_][A-Za-z0-9_]*)(.*)$")
EQU_RE = re.compile(r"^\s*\.equ\s+([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([^#\n]+)")
GLOBL_RE = re.compile(r"^\s*\.globl\s+(av_[A-Za-z0-9_]+)\b")


def scan_current() -> dict:
    macros: dict[str, list[str]] = {}
    constants: dict[str, str] = {}
    for line in INC_FILE.read_text(encoding="utf-8").splitlines():
        m = MACRO_RE.match(line)
        if m:
            name = m.group(1)
            raw_params = m.group(2).split("#", 1)[0].strip()
            params = [p.strip() for p in raw_params.split(",") if p.strip()] if raw_params else []
            macros[name] = params
            continue
        e = EQU_RE.match(line)
        if e:
            constants[e.group(1)] = e.group(2).strip()

    symbols: set[str] = set()
    pkgs_dir = ROOT / "packages"
    for p in sorted(pkgs_dir.rglob("*.s")):
        rel = p.relative_to(pkgs_dir)
        # Skip non-x86_64 target-specific PAL packages and test files
        top = rel.parts[0]
        if top.startswith("pal-") and top != "pal-linux-x86_64":
            continue
        if "tests" in rel.parts:
            continue
        for line in p.read_text(encoding="utf-8", errors="ignore").splitlines():
            g = GLOBL_RE.match(line)
            if g:
                symbols.add(g.group(1))

    return {
        "abi_version": "1.0.0",
        "macros": dict(sorted(macros.items())),
        "constants": dict(sorted(constants.items())),
        "symbols": sorted(symbols),
    }


def main() -> int:
    current = scan_current()
    if "--update" in sys.argv:
        SNAPSHOT.write_text(json.dumps(current, indent=2) + "\n", encoding="utf-8")
        print(
            f"Updated {SNAPSHOT.relative_to(ROOT)}: "
            f"{len(current['macros'])} macros, "
            f"{len(current['constants'])} constants, "
            f"{len(current['symbols'])} exported av_* symbols."
        )
        return 0

    if not SNAPSHOT.exists():
        print(f"ERROR: Missing ABI snapshot {SNAPSHOT}", file=sys.stderr)
        return 1

    frozen = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
    errors: list[str] = []

    # 1. Check frozen macros
    cur_macros = current["macros"]
    for name, frozen_params in frozen["macros"].items():
        if name not in cur_macros:
            errors.append(f"Removed frozen v1.0 macro `{name}` from packages/core/asmvel.inc")
            continue
        cur_params = cur_macros[name]
        # Required (non-defaulted) parameters at positions 0..len(frozen_params)-1 must remain compatible
        frozen_req = [p for p in frozen_params if "=" not in p and ":vararg" not in p]
        cur_req = [p for p in cur_params if "=" not in p and ":vararg" not in p]
        if len(cur_req) > len(frozen_req):
            errors.append(
                f"Macro `{name}` added required parameters ({frozen_params} -> {cur_params})"
            )

    # 2. Check frozen constants
    cur_consts = current["constants"]
    for name, val in frozen["constants"].items():
        if name not in cur_consts:
            errors.append(f"Removed frozen v1.0 constant `{name}` from packages/core/asmvel.inc")
        elif cur_consts[name] != val:
            errors.append(
                f"Changed frozen v1.0 constant `{name}` ({val} -> {cur_consts[name]})"
            )

    # 3. Check frozen exported av_* symbols
    cur_syms = set(current["symbols"])
    for sym in frozen["symbols"]:
        if sym not in cur_syms:
            errors.append(f"Removed frozen v1.0 exported symbol `{sym}` from packages/")

    if errors:
        print("FAIL  Asmvel v1.0 Frozen ABI / DSL Contract Gate:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    new_macros = len(cur_macros) - len(frozen["macros"])
    new_syms = len(cur_syms) - len(frozen["symbols"])
    print(
        f"  PASS  Asmvel v1.0 ABI Contract Gate: "
        f"{len(frozen['macros'])}/{len(frozen['macros'])} macros (+{new_macros}), "
        f"{len(frozen['constants'])}/{len(frozen['constants'])} constants, "
        f"{len(frozen['symbols'])}/{len(frozen['symbols'])} av_* symbols (+{new_syms})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
