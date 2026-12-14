# `asmvel/testing`

Write fast unit tests and full end-to-end HTTP tests right inside your app — runs directly in-process in milliseconds with zero external test runner needed.

## Install

Included automatically when running `anvil test` or `anvil test:unit`:

```bash
anvil package:add testing
```

## Quick Start: Write an API Test

Generate a new test file with `anvil make:test UserApiTest` or create `tests/Feature/UserApiTest.s`:

```asm
.include "asmvel.inc"

test_case "Feature/Users", "GET /api/health returns 200 OK JSON", test_health_ok
test_fn test_health_ok
    test_get_json "/api/health"
    assert_status 200
    assert_ctype "application/json"
    assert_json_has "status"
end_fn

test_case "Feature/Users", "POST /api/users creates a user", test_create_user
test_fn test_create_user
    test_header "Authorization", "Bearer my-token"
    test_post_json "/api/users", "{\"name\":\"Alice\"}"
    assert_status 201
    assert_body_contains "Alice"
end_fn
```

## Run Your Tests

```bash
anvil test:unit                       # run all native unit & HTTP feature tests
anvil test:unit --filter=Users        # run only tests matching "Users"
anvil test                            # run native tests + full E2E suite
```

## Available Testing Macros

| Macro | What it does |
|---|---|
| `test_get "/path"` | Send an in-process `GET` request |
| `test_get_json "/path"` | Send a `GET` request with `Accept: application/json` |
| `test_post_json "/path", "{...}"` | Send a `POST` JSON request |
| `test_put_json "/path", "{...}"` | Send a `PUT` JSON request |
| `test_patch_json "/path", "{...}"` | Send a `PATCH` JSON request |
| `test_delete_json "/path"` | Send a `DELETE` JSON request |
| `test_header "Name", "Value"` | Attach a custom header to the next request |
| `assert_status 200` | Check HTTP status code |
| `assert_body_contains "text"` | Check response body contains text |
| `assert_json_has "key"` | Check JSON response includes `"key":` |
| `assert_eq rax, 42, "msg"` | Assert integer equality |
