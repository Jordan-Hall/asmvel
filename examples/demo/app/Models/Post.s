# app/Models/Post.s
.include "asmvel.inc"

# GAS macro invocations must fit on one line.
model Post, "posts", fillable="title,body", soft_deletes=1, owner="user_id", rules="title:required|string|max:255;body:nullable|string|max:10000", sortable="title,created_at,updated_at"

model User, "users", fillable="name,email", hidden="password,api_token,remember_token,email_verified_at"

belongs_to Post, "author", User, "user_id"
has_many   User, "posts",  Post, "user_id"

# Full REST controller backed by the Post model
model_controller PostController, Post
