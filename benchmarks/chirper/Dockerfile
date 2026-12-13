FROM debian:bookworm-slim AS builder
RUN apt-get update && apt-get install -y --no-install-recommends \
        binutils gcc libc6-dev libsqlite3-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY packages ./packages
COPY tools ./tools
COPY benchmarks/chirper ./benchmarks/chirper
RUN for f in tools/artisan/*.s; do as -I tools/artisan --fatal-warnings "$f" -o "/tmp/$(basename "$f").o"; done \
    && gcc -no-pie -o /src/artisan /tmp/*.o \
    && cd /src/benchmarks/chirper && /src/artisan build \
    && strip /src/benchmarks/chirper/build/app

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
        libsqlite3-0 zlib1g \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=builder /src/benchmarks/chirper/build/app /app/app
COPY --from=builder /src/benchmarks/chirper/database /app/database
ENV APP_ENV=production \
    APP_DEBUG=false \
    APP_HOST=0.0.0.0 \
    APP_PORT=8000 \
    LOG_CHANNEL=stderr \
    LOG_LEVEL=warning \
    ACCESS_LOG=false \
    SERVER_WORKERS=20
EXPOSE 8000
ENTRYPOINT ["/app/app"]
CMD ["serve"]
