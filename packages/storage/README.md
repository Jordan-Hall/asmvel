# `asmvel/storage`

Multi-disk file storage (`public`, `local`, `memory`, `s3`) with content-sniffed safe extensions, directory traversal protection, and a **built-in pure-assembly AWS S3 / Cloudflare R2 / MinIO client** using AWS Signature Version 4 (`AWS4-HMAC-SHA256`) over native TLS 1.3.

## Install

```bash
anvil package:add storage
```

## Configuration

```env
FILESYSTEM_DISK=s3       # public | local | memory | s3
FILESYSTEM_ROOT=storage/app
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=auto
AWS_BUCKET=my-bucket
AWS_ENDPOINT=https://<account>.r2.cloudflarestorage.com
```

## Key Symbols

- `av_storage_put(rel_p, rel_l, data_p, data_l)` / `av_storage_get` / `av_storage_delete` / `av_storage_exists`
- Direct S3 symbols: `av_s3_put`, `av_s3_get`, `av_s3_exists`, `av_s3_delete`
