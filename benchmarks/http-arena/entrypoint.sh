#!/bin/sh
set -e
if [ -f /certs/server.crt ] && [ -f /certs/server.key ]; then
    TLS_HOST=0.0.0.0 TLS_PORT=8081 TLS_CERT=/certs/server.crt TLS_KEY=/certs/server.key /app/app serve:tls &
fi
exec /app/app serve
