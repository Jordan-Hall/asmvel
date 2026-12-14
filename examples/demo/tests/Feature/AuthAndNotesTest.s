# ============================================================================
#  examples/demo/tests/Feature/AuthAndNotesTest.s
#  Real-world example showing how to write HTTP feature tests in Asmvel:
#    - Testing web pages, 401 Bearer auth guards, 422 JSON validation errors,
#      and public routes in-process via `anvil test:unit`.
# ============================================================================
.include "asmvel.inc"

test_case "Feature/Auth", "GET /login renders the login HTML form with 200 OK", test_login_page_renders
test_fn test_login_page_renders
    test_get "/login"
    assert_status 200
    assert_ctype "text/html"
    assert_body_contains "Log in"
end_fn

test_case "Feature/Auth", "POST /api/tokens with empty JSON fails validation with 422", test_api_token_validation
test_fn test_api_token_validation
    test_post_json "/api/tokens", "{}"
    assert_status 422
    assert_ctype "application/json"
    assert_body_contains "message"
end_fn

test_case "Feature/Notes", "POST /api/posts without Bearer token returns 401 Unauthorized", test_posts_create_requires_auth
test_fn test_posts_create_requires_auth
    test_post_json "/api/posts", "{\"title\":\"Unauthorized\"}"
    assert_status 401
    assert_ctype "application/json"
end_fn

test_case "Feature/Notes", "GET /api/posts without Bearer token returns 401 Unauthorized", test_posts_index_requires_auth
test_fn test_posts_index_requires_auth
    test_get_json "/api/posts"
    assert_status 401
    assert_ctype "application/json"
end_fn

test_case "Feature/Web", "GET / renders home page HTML with 200 OK", test_home_page_renders
test_fn test_home_page_renders
    test_get "/"
    assert_status 200
    assert_ctype "text/html"
    assert_body_contains "<!DOCTYPE html>"
end_fn
