# routes/api.s - Realistic full-stack API routes (REST CRUD + Uploads + JSON-RPC 2.0)
.include "asmvel.inc"

route_group "/api"
    route_group "/v1"
        route "GET",    "/posts",       PostController_index,   name="posts.index"
        route "GET",    "/posts/{id}",  PostController_show,    name="posts.show"
        route "POST",   "/posts",       PostController_store,   name="posts.store"
        route "PUT",    "/posts/{id}",  PostController_update,  name="posts.update"
        route "DELETE", "/posts/{id}",  PostController_destroy, name="posts.destroy"
        route "POST",   "/uploads",     PostController_upload,  name="uploads.store"
    end_group
end_group

route "POST", "/rpc", av_jsonrpc_dispatch, name="rpc.dispatch"
