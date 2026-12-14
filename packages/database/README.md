# `asmvel/database`

Models, query builder, pagination, soft deletes, migrations, and native drivers for **SQLite**, **MySQL 8.4**, and **PostgreSQL** — switch databases with a single `.env` setting.

## Install

```bash
anvil package:add database
```

## Quick Start: Define a Model & Query It

Define your model in `app/Models/Post.s`:

```asm
.include "asmvel.inc"

# Declare table, mass-assignable columns, soft deletes, and validation rules
model Post, "posts", \
    fillable="title,body", \
    soft_deletes=1, \
    owner="user_id", \
    rules="title:required|string|max:255;body:required|string"
```

Query and paginate records right inside a controller:

```asm
controller_fn PostController_index
    respond_json
    q_for Post                       # rax = new query builder
    mov r12, rax
    q_latest r12                     # ORDER BY id DESC
    q_paginate_json r12, 15          # outputs paginated JSON (?page=1)
end_fn
```

## Run Raw Parameterized SQL

All queries use bound parameters (`?`) to prevent SQL injection:

```asm
action_fn count_published_posts
    sub rsp, 32
    strlit r12, r13, "published"
    bind_slot rsp, 0, r12, r13       # bind param #0
    db_value "SELECT COUNT(*) FROM posts WHERE status = ?", rsp, 1
    add rsp, 32                      # rax = ptr to count string, rdx = len
end_fn
```

## Migrations & CLI Commands

```bash
anvil make:migration create_posts_table   # creates database/migrations/*.sql
anvil migrate                             # run pending migrations
anvil migrate:status                      # inspect applied migrations
anvil db:seed                             # run seeders
```

## Switching Databases (`.env`)

```env
# SQLite (default, zero setup)
DB_CONNECTION=sqlite
DB_DATABASE=database/app.sqlite

# MySQL 8.4 (native wire protocol)
# DB_CONNECTION=mysql
# DB_HOST=127.0.0.1
# DB_PORT=3306
# DB_DATABASE=myapp
# DB_USERNAME=root
# DB_PASSWORD=secret

# PostgreSQL (native SCRAM-SHA-256 wire protocol)
# DB_CONNECTION=pgsql
# DB_HOST=127.0.0.1
# DB_PORT=5432
```
