# `asmvel/testing`

Built-in **100% pure-assembly testing framework** for unit tests, RFC spec vector tests, and microsecond in-process end-to-end HTTP feature tests (`anvil test` / `./build/app test:run`).

## Install

```bash
anvil package:add testing
```

## Writing Pure-Assembly Unit & E2E Tests

Place `.s` test files anywhere under `tests/` (for example `tests/Feature/ApiTest.s` or `tests/Unit/CryptoTest.s`). Production builds omit `tests/` automatically; `anvil test` compiles and runs all registered `test_case` entries before external spec checks:

```asm
.include "asmvel.inc"

test_case "Feature/API", "GET /api/health returns 200 JSON", test_api_health
test_fn test_api_health
    test_get_json "/api/health"
    assert_status 200
    assert_ctype  "application/json"
    assert_body_contains "\"ok\":true"
end_fn
```

## Running Tests

```bash
anvil test                          # runs native pure-assembly tests + official spec suite + e2e
./build/app test:run                # runs all pure-assembly test_case entries directly
./build/app test:run --filter=API   # filter tests by suite or name substring
```

## Available Assertions & HTTP Helpers

- `assert_eq actual, expected, "msg"` / `assert_ne actual, val, "msg"` / `assert_true cond, "msg"`
- `assert_str_eq ptr, len, "expected", "msg"` / `assert_contains ptr, len, "substr", "msg"`
- `test_header "Name", "Value"` — queue a custom header for the next in-process request
- `test_get "/path"` / `test_get_json "/path"` / `test_post_json "/path", "{...}"` / `test_req "DELETE", "/path", ""`
- `assert_status 200` / `assert_ctype "application/json"` / `assert_body_contains "text"` / `assert_header_contains "text"`
