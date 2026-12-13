# app/Models/Chirp.s
.include "asmvel.inc"

model Chirp, "chirps", fillable="text,author_id", per_page=50
belongs_to Chirp, "author", Author, "author_id"
