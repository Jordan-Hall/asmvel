# `asmvel/database`

Multi-database layer supporting **SQLite3**, native pure-assembly **PostgreSQL (v3 wire protocol + SCRAM-SHA-256)**, and native pure-assembly **MySQL 8.4 (caching_sha2_password)**, plus the **Asmvel ORM** (query builder, pagination, eager-loaded relations, soft deletes, timestamps, ownership policies, transactions, and migrations).

## Install

```bash
anvil package:add database
```

## Configuration

```env
DB_CONNECTION=sqlite   # sqlite | pgsql | mysql
DB_DATABASE=database/database.sqlite
DB_HOST=127.0.0.1
DB_PORT=5432
DB_USERNAME=asmvel
DB_PASSWORD=secret
```

## Declaring Models & Migrations

```asm
model Post, "posts", fillable="title,body", soft_deletes=1, owner="user_id", rules="title:required|string|max:255"
```

CLI commands: `anvil migrate`, `anvil migrate:fresh`, `anvil migrate:rollback`, `anvil migrate:status`, `anvil db:seed`.
