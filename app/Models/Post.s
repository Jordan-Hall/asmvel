# app/Models/Post.s
.include "asmvel.inc"

#     name   table     $fillable       $hidden
model Post,  "posts",  "title,body"
model User,  "users",  "name,email",   "password,api_token"

# Full REST controller backed by the Post model
model_controller PostController, Post
