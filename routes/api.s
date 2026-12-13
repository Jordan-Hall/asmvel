# routes/api.s - stateless JSON routes (no session, no CSRF)
.include "asmvel.inc"

route GET,  "/api/health", ApiController_health, "api.health"
route POST, "/api/tokens", ApiController_token,  "api.tokens"

route_group "/api", av_mw_token
    route GET, "/user", ApiController_user, "api.user"
    api_resource "/posts", PostController, "posts"
end_group
