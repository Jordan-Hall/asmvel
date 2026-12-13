# ============================================================================
#  examples/demo/tests/Feature/ApiTest.s
#  Pure-Assembly In-Process E2E HTTP Feature Tests (runs via `anvil test`)
# ============================================================================
.include "asmvel.inc"

test_case "Feature/HTTP", "GET /up returns 200 OK health probe", test_up_route
test_fn test_up_route
    test_get_json "/up"
    assert_status 200
    assert_ctype "application/json"
    assert_body_contains "\"status\":\"up\""
end_fn

test_case "Feature/HTTP", "GET /api/health returns 200 JSON payload", test_api_health
test_fn test_api_health
    test_get_json "/api/health"
    assert_status 200
    assert_ctype "application/json"
    assert_body_contains "\"framework\":\"asmvel\""
end_fn

test_case "Feature/HTTP", "GET unknown route returns 404 JSON for JSON clients", test_404_json
test_fn test_404_json
    test_get_json "/api/does-not-exist"
    assert_status 404
    assert_ctype "application/json"
end_fn

test_case "Feature/HTTP", "RFC 9457 Accept: application/problem+json emits Problem Details", test_rfc9457_problem
test_fn test_rfc9457_problem
    test_header "Accept", "application/problem+json"
    test_get "/api/does-not-exist"
    assert_status 404
    assert_ctype "application/problem+json"
    assert_body_contains "\"status\":404"
end_fn

test_case "Feature/HTTP", "GET /api/user without bearer token returns 401 JSON", test_api_auth_401
test_fn test_api_auth_401
    test_get_json "/api/user"
    assert_status 401
    assert_ctype "application/json"
end_fn

test_case "Feature/HTTP", "GET /hello/{name} renders route param safely", test_hello_param
test_fn test_hello_param
    test_get "/hello/Asmvel"
    assert_status 200
    assert_body_contains "Asmvel"
end_fn

test_case "Feature/Inertia", "GET /inertia-demo initial visit renders HTML5 data-page shell + Vary", test_inertia_html
test_fn test_inertia_html
    test_get "/inertia-demo"
    assert_status 200
    assert_body_contains "data-page="
    assert_header_contains "Vary: X-Inertia"
end_fn

test_case "Feature/Inertia", "GET /inertia-demo with X-Inertia: true returns JSON page object", test_inertia_xhr
test_fn test_inertia_xhr
    test_header "X-Inertia", "true"
    test_get "/inertia-demo"
    assert_status 200
    assert_ctype "application/json"
    assert_header_contains "X-Inertia: true"
    assert_body_contains "\"component\":"
end_fn
