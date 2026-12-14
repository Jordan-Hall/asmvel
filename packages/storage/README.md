# `asmvel/storage`

Store, read, check, and delete files across **local disk**, **public uploads**, **in-memory disk**, and **S3 / Cloudflare R2 / MinIO** — with built-in AWS SigV4 signing and TLS 1.3.

## Install

```bash
anvil package:add storage
```

## Quick Start: Save & Read a File

Write the exact same code whether you're saving locally in development or to Amazon S3 / Cloudflare R2 in production:

```asm
.include "asmvel.inc"

controller_fn AvatarController_upload
    # Read uploaded file from multipart form field "avatar"
    file_upload "avatar"             # rax = data_ptr, rdx = data_len
    mov r12, rax
    mov r13, rdx

    # Write to active FILESYSTEM_DISK (local, public, s3, or memory)
    strlit r14, r15, "avatars/user-1.png"
    storage_write r14, r15, r12, r13

    respond_status 201
    respond_json
    json_obj
        json_field_lit "stored", "avatars/user-1.png"
    json_end
end_fn
```

## Everyday Storage Macros

```asm
storage_write path_p, path_l, data_p, data_l   # save bytes
storage_get   path_p, path_l                   # rax = ptr, rdx = len
storage_exists path_p, path_l                  # eax = 1 if exists
storage_delete path_p, path_l                  # remove file
```

## Configuration (`.env`)

```env
# Local or public disk (default)
FILESYSTEM_DISK=public
FILESYSTEM_ROOT=storage/app

# Or switch to Amazon S3 / Cloudflare R2 / MinIO:
# FILESYSTEM_DISK=s3
# S3_BUCKET=my-uploads
# S3_REGION=us-east-1
# S3_ENDPOINT=https://s3.amazonaws.com
# AWS_ACCESS_KEY_ID=...
# AWS_SECRET_ACCESS_KEY=...
```

Link public uploads for static serving:

```bash
anvil storage:link
```
