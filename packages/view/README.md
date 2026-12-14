# `asmvel/view`

HTML templates with layouts, partials, loops, conditionals, automatic XSS escaping, and an ahead-of-time (`anvil view:cache`) compiler that turns templates directly into native machine code.

## Install

```bash
anvil package:add view
```

## Quick Start: Create & Render a Template

1. Create `resources/views/layouts/app.av.html`:

```html
<!doctype html>
<html lang="{{ $app.locale }}">
<head><title>@yield('title', 'Asmvel')</title></head>
<body>
    <main>@yield('content')</main>
</body>
</html>
```

2. Create `resources/views/welcome.av.html`:

```html
@extends('layouts.app')
@section('title', 'Home')

@section('content')
    <h1>Hello, {{ $name ?? 'World' }}!</h1>

    @if($logged_in)
        <p>Welcome back.</p>
    @else
        <a href="/login">Sign in</a>
    @endif
@endsection
```

3. Render it from a controller:

```asm
controller_fn HomeController_index
    view_var "name", "Jordan"
    render "welcome"
end_fn
```

## Compile Templates for Production

```bash
anvil view:cache     # compiles templates to native x86-64 machine code
anvil view:clear     # removes compiled cache (switches back to hot reload)
```
