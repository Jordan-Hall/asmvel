# `asmvel/pal-avr`

Installable pure-assembly target package for **avr** (`AVR 8-bit`): 8-bit AVR RISC (Arduino Uno / Nano ATmega328P — 428 B Flash, 32 B SRAM, PROGMEM).

## Build For This Target

`anvil` automatically selects `pal-avr` when you target `avr` — zero unused architectures are compiled or bundled:

```bash
anvil build --target=avr
```

Or pin it in `asmvel.packages`:

```ini
target = avr
packages = pal core http
```
