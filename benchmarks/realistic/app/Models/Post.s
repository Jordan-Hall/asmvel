# app/Models/Post.s
.include "asmvel.inc"

model Post, "posts", fillable="title,body,author_id", per_page=20, rules="title:required|string|max:255;body:required|string|max:10000"
belongs_to Post, "author", Author, "author_id"
