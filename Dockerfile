# Multi-platform Asmvel Full 22-Package Runtime & Toolchain Container
# Enables running the full 22-package x86-64 runtime + 303/303 spec suite identically
# on macOS (Apple Silicon & Intel), Windows (Docker Desktop / WSL2), ARM64, and Linux.
FROM --platform=linux/amd64 ubuntu:26.04 AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
    binutils gcc make libsqlite3-dev zlib1g-dev libssl-dev \
    libzstd1 libbrotli1 ca-certificates curl git python3 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /asmvel
COPY . .
RUN make anvil demo && cd examples/demo && cp -n .env.example .env && ../../anvil key:generate && ../../anvil view:cache && ../../anvil migrate --seed

FROM --platform=linux/amd64 ubuntu:26.04
RUN apt-get update && apt-get install -y --no-install-recommends \
    libsqlite3-0 zlib1g libssl3t64 libzstd1 libbrotli1 ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=builder /asmvel/anvil /usr/local/bin/anvil
COPY --from=builder /asmvel/examples/demo /app
EXPOSE 8000 8443/tcp 8443/udp
CMD ["./build/app", "serve"]
