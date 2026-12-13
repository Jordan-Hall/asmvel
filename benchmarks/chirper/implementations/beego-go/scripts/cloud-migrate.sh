#!/bin/sh
set -eu

# Bee generates and compiles its migration runner; it needs Go and module access.
command -v go >/dev/null 2>&1 || {
    echo "bee migrate requires Go; set GO_FULL_IMAGE=true in Laravel Cloud." >&2
    exit 1
}

# Bee writes its generated runner beside the migrations.
source_dir=$(CDPATH= cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/chirper-beego-deploy.XXXXXX")
trap 'rm -rf "$work"' EXIT
cp -R "$source_dir/cmd" "$source_dir/database" "$source_dir/internal" \
    "$source_dir/go.mod" "$source_dir/go.sum" "$work/"
chmod -R u+w "$work"
cd "$work"
mkdir bin

export GOMODCACHE="$work/modcache"
export GOCACHE="$work/buildcache"
# Keep the downloaded modules removable by the unprivileged deploy user.
export GOFLAGS="${GOFLAGS:+$GOFLAGS }-modcacherw"

if [ -x "$source_dir/bin/mysql-dsn" ]; then
    cp "$source_dir/bin/mysql-dsn" bin/
else
    CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o bin/mysql-dsn ./cmd/mysql-dsn
fi
if [ -x "$source_dir/bin/bee" ]; then
    cp "$source_dir/bin/bee" bin/
else
    GOBIN="$work/bin" CGO_ENABLED=0 go install github.com/beego/bee/v2@v2.3.0
fi

# Do not enable shell tracing: the DSN contains credentials.
dsn="$(./bin/mysql-dsn)"
./bin/bee migrate -driver=mysql -conn="$dsn"
