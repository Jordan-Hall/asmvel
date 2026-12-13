# routes/api.s - stateless JSON routes (no session, no CSRF)
.include "asmvel.inc"

# RateLimiter::for('api'): 60 requests a minute per user, or per IP for guests
throttle ApiThrottle, 60, 60

route GET,  "/api/health", ApiController_health, "api.health"
route POST, "/api/tokens", ApiController_token,  "api.tokens", ApiThrottle

route_group "/api", av_mw_token, ApiThrottle
    route GET, "/user", ApiController_user, "api.user"
    api_resource "/posts", PostController, "posts"
end_group
