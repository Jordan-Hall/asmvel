FROM debian:bookworm-slim AS builder
RUN apt-get update && apt-get install -y --no-install-recommends \
        binutils gcc libc6-dev libsqlite3-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY packages ./packages
COPY tools ./tools
COPY benchmarks/chirper ./benchmarks/chirper
RUN rm -rf /src/benchmarks/chirper/build \
    && for f in tools/anvil/*.s; do as -I tools/anvil --fatal-warnings "$f" -o "/tmp/$(basename "$f").o"; done \
    && gcc -no-pie -o /src/anvil /tmp/*.o \
    && cd /src/benchmarks/chirper && /src/anvil build \
    && strip /src/benchmarks/chirper/build/app

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
        libsqlite3-0 zlib1g libdeflate0 \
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
