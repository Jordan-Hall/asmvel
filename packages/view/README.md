# `asmvel/view`

**Asmvel Templates** — expressive HTML template engine with layouts (`@extends`, `@section`, `@yield`, `@include`), control flow (`@if`, `@elseif`, `@else`, `@unless`, `@isset`, `@empty`, `@foreach`, `@forelse`), auth/gate directives (`@auth`, `@guest`, `@can`, `@cannot`), CSRF/method helpers (`@csrf`, `@method`), expression evaluator (`??`, `?:`, ternary, `.`, arithmetic), and a **native x86-64 AOT compiler** (`anvil view:cache`).

## Install

```bash
anvil package:add view
```

## Ahead-of-Time (AOT) Compilation

`anvil view:cache` compiles all `resources/views/**/*.html` files directly into x86-64 machine code (`storage/framework/views/compiled_views.s`) with zero runtime template parsing overhead:

```bash
anvil view:cache   # compile templates to native x86-64 code
anvil view:clear   # remove compiled templates
```
