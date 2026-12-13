# `asmvel/lang`

Lightweight JSON localization (`lang/<locale>.json`) with placeholder interpolation (`:seconds`, `:attribute`), nested namespace keys, session locale persistence, and automatic `?lang=<code>` / `Accept-Language` middleware.

## Install

```bash
anvil package:add lang
```

## Configuration & Usage

```env
APP_LOCALE=en
APP_FALLBACK_LOCALE=en
APP_LOCALES=en,es
```

In templates: `@lang('auth.failed')` or `{{ __('welcome') }}`. In assembly: `av_trans(key_p, key_l)`.
