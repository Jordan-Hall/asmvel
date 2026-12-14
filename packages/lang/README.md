# `asmvel/lang`

Translate your app into multiple languages using simple JSON dictionary files (`lang/es.json`, `lang/fr.json`, etc.) with automatic browser locale detection and URL switching.

## Install

```bash
anvil package:add lang
```

## Quick Start: Add a Translation File

1. Create `lang/es.json`:

```json
{
  "Welcome back": "Bienvenido de nuevo",
  "Signed out.": "Sesión cerrada."
}
```

2. Use `__('...')` in your HTML templates:

```html
<html lang="{{ $app.locale }}">
<body>
    <h1>{{ __('Welcome back') }}</h1>
    <a href="?lang=en">English</a> | <a href="?lang=es">Español</a>
</body>
</html>
```

3. Or translate strings inside a controller:

```asm
cstr rdi, "Signed out."
call av_trans                        # rax = translated ptr, rdx = len
```

## Configuration (`.env`)

```env
APP_LOCALE=en
APP_FALLBACK_LOCALE=en
```
