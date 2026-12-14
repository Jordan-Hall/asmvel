FROM debian:trixie-slim AS builder
RUN apt-get update && apt-get install -y --no-install-recommends \
        binutils gcc libc6-dev libsqlite3-dev zlib1g-dev libssl-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY packages ./packages
COPY tools ./tools
COPY benchmarks/http-arena ./benchmarks/http-arena
RUN rm -rf /src/benchmarks/http-arena/build \
    && for f in tools/anvil/*.s; do as -I tools/anvil --fatal-warnings "$f" -o "/tmp/$(basename "$f").o"; done \
    && gcc -no-pie -o /src/anvil /tmp/*.o \
    && cd /src/benchmarks/http-arena && /src/anvil build \
    && strip /src/benchmarks/http-arena/build/app

FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
        libsqlite3-0 zlib1g libssl3t64 libdeflate0 \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=builder /src/benchmarks/http-arena/build/app /app/app
COPY --from=builder /src/benchmarks/http-arena/entrypoint.sh /app/entrypoint.sh
RUN chmod +x /app/entrypoint.sh
ENV APP_ENV=production \
    APP_HOST=0.0.0.0 \
    APP_PORT=8080 \
    TLS_HOST=0.0.0.0 \
    TLS_PORT=8081 \
    GRPC_HOST=0.0.0.0 \
    GRPC_PORT=50051 \
    LOG_LEVEL=warning \
    ACCESS_LOG=false
EXPOSE 8080 8081 50051
ENTRYPOINT ["/app/entrypoint.sh"]
