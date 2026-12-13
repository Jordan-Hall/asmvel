#!/bin/sh
set -eu

# Bee compiles migration files during deployment; set GO_FULL_IMAGE=true in Cloud.
CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o app .
CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o bin/mysql-dsn ./cmd/mysql-dsn
GOBIN="$PWD/bin" CGO_ENABLED=0 go install github.com/beego/bee/v2@v2.3.0
