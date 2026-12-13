# app/Http/Controllers/HomeController.s
.include "asmvel.inc"

controller HomeController_index
    sub rsp, 8
    view_collection "posts", "SELECT id, title, created_at FROM posts ORDER BY id DESC LIMIT 5"
    view "welcome"
    add rsp, 8
    ret

# GET /hello/{name}
controller HomeController_hello
    sub rsp, 8
    param "name"
    view_with "name", rax, rdx
    view "hello"
    add rsp, 8
    ret
