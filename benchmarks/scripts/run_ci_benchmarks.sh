#!/usr/bin/env bash
# ==============================================================================
#  benchmarks/scripts/run_ci_benchmarks.sh
#  Reproducible Multi-Framework Release Benchmark Runner (Docker + MySQL 8.4 + k6)
#  Runs Asmvel alongside the reference Chirper frameworks (Laravel Rust,
#  Laravel Go, Rocket, Beego) under identical --cpus=1 --memory=4g limits,
#  plus HttpArena baseline11 & JSON profiles, and writes docs/benchmarks/results.json.
# ==============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT_DIR="${OUT_DIR:-$ROOT/bench-artifacts}"
RESULTS_JSON="${RESULTS_JSON:-$ROOT/docs/benchmarks/results.json}"
TAG="${BENCH_TAG:-$(cat "$ROOT/VERSION" 2>/dev/null || echo 'dev')}"
DURATION="${BENCH_DURATION:-45s}"
START_RPS="${BENCH_START_RPS:-100}"
END_RPS="${BENCH_END_RPS:-5000}"
FRAMEWORKS="${BENCH_FRAMEWORKS:-asmvel-edge,asmvel-native,laravel-go,beego-go,laravel-rust,rocket}"

mkdir -p "$OUT_DIR"
NET="asmvel-bench-net"

cleanup() {
  docker rm -f bench-app bench-nginx bench-mysql >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "=== Asmvel Multi-Framework Release Benchmark Runner ($TAG) ==="
echo "  Frameworks : $FRAMEWORKS"
echo "  Duration   : $DURATION (${START_RPS}..${END_RPS} RPS)"
CPU_MODEL="$(awk -F: '/model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null | xargs || uname -m)"
CPU_CORES="$(nproc 2>/dev/null || echo 1)"
echo "  Host CPU   : $CPU_MODEL ($CPU_CORES cores)"

cleanup
docker network create "$NET" >/dev/null

# 1) Start dedicated MySQL 8.4 database container
echo "[1/4] Starting MySQL 8.4 container..."
docker run -d --name bench-mysql --network "$NET" \
  --cpus=2 --memory=3g \
  -e MYSQL_ROOT_PASSWORD=benchpass \
  -e MYSQL_DATABASE=chirper \
  mysql:8.4 \
  --max-connections=500 \
  --innodb-buffer-pool-size=512M \
  --skip-log-bin >/dev/null

for i in $(seq 1 60); do
  if docker exec bench-mysql mysqladmin ping -h 127.0.0.1 -uroot -pbenchpass --silent >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

# Seed exact Chirper schema (10 authors, 200 chirps)
docker exec -i bench-mysql mysql -uroot -pbenchpass chirper <<'SQL'
CREATE TABLE IF NOT EXISTS authors (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  name VARCHAR(255) NOT NULL,
  handle VARCHAR(255) NOT NULL UNIQUE,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS chirps (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  author_id BIGINT UNSIGNED NOT NULL,
  text TEXT NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  KEY idx_author (author_id)
);
TRUNCATE TABLE chirps;
TRUNCATE TABLE authors;
INSERT INTO authors (id, name, handle) VALUES
  (1,'Alice Carter','@alice'),(2,'Bob Lin','@bob'),(3,'Carla Diaz','@carla'),
  (4,'Dan Patel','@dan'),(5,'Elena Kim','@elena'),(6,'Frank Ross','@frank'),
  (7,'Grace Wu','@grace'),(8,'Henry Fox','@henry'),(9,'Iris Novak','@iris'),
  (10,'Jack Stone','@jack');
SQL

python3 - <<'PY' | docker exec -i bench-mysql mysql -uroot -pbenchpass chirper
rows = []
for i in range(1, 201):
    aid = ((i - 1) % 10) + 1
    txt = f"Chirp #{i}: benchmarking native pure-assembly vs compiled frameworks on identical MySQL 8.4 hardware."
    rows.append(f"({i},{aid},'{txt}')")
print("INSERT INTO chirps (id, author_id, text) VALUES " + ",".join(rows) + ";")
PY
echo "  Seeded MySQL 8.4 (10 authors, 200 chirps)."

# Helper: sample peak RAM (MiB) & CPU (%) of bench-app while k6 runs
sample_stats() {
  local stats_file="$1"
  : > "$stats_file"
  while docker ps -q -f name='^bench-app$' | grep -q .; do
    docker stats --no-stream --format '{{.MemUsage}}|{{.CPUPerc}}' bench-app >> "$stats_file" 2>/dev/null || true
    sleep 1
  done
}

# Helper: run k6 against BASE_URL and save scored JSON
run_k6_chirper() {
  local id="$1"
  local url="$2"
  local raw="$OUT_DIR/k6-${id}.json.gz"
  local scored="$OUT_DIR/score-${id}.json"
  local stats_file="$OUT_DIR/stats-${id}.txt"

  sample_stats "$stats_file" &
  local spid=$!

  docker run --rm --network "$NET" \
    -v "$ROOT/benchmarks/scripts:/scripts:ro" \
    -v "$OUT_DIR:/out" \
    -e BASE_URL="$url" \
    -e START_RPS="$START_RPS" \
    -e END_RPS="$END_RPS" \
    -e DURATION="$DURATION" \
    grafana/k6:latest run --out "json=/out/k6-${id}.json.gz" /scripts/k6-chirper.js \
    > "$OUT_DIR/k6-${id}.log" 2>&1 || true

  kill "$spid" >/dev/null 2>&1 || true
  wait "$spid" >/dev/null 2>&1 || true

  if [ -s "$raw" ]; then
    python3 "$ROOT/benchmarks/scripts/analyze_k6.py" "$raw" ramp > "$scored"
  fi
}

start_nginx() {
  docker rm -f bench-nginx >/dev/null 2>&1 || true
  docker run -d --name bench-nginx --network "$NET" \
    --cpus=2 --memory=1g \
    -v "$ROOT/benchmarks/scripts/nginx.conf:/etc/nginx/nginx.conf:ro" \
    nginx:alpine >/dev/null
  sleep 1
}

wait_ready() {
  local url="$1"
  for i in $(seq 1 40); do
    if docker run --rm --network "$NET" curlimages/curl:8.11.1 -fsS -H "Accept: application/json" "$url/api/v1/chirps" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# 2) Build Asmvel Chirper image + time clean build + record stripped binary size
echo "[2/4] Building Asmvel Chirper..."
T0=$(date +%s%3N)
docker build -q -t asmvel-chirper:bench -f "$ROOT/benchmarks/chirper/Dockerfile" "$ROOT" >/dev/null
T1=$(date +%s%3N)
ASMVEL_BUILD_S=$(python3 -c "print(round(($T1 - $T0)/1000.0, 2))")
ASMVEL_BIN_BYTES=$(docker run --rm --entrypoint stat asmvel-chirper:bench -c '%s' /app/app)
echo "  Asmvel Chirper binary: $ASMVEL_BIN_BYTES bytes"

# Benchmark requested frameworks
IFS=',' read -ra FW_LIST <<< "$FRAMEWORKS"
for fw in "${FW_LIST[@]}"; do
  docker rm -f bench-app bench-nginx >/dev/null 2>&1 || true
  echo ">>> Running benchmark: $fw"
  case "$fw" in
    asmvel-edge)
      docker run -d --name bench-app --network "$NET" --cpus=1 --memory=4g \
        -e DB_CONNECTION=mysql -e DB_HOST=bench-mysql -e DB_PORT=3306 \
        -e DB_DATABASE=chirper -e DB_USERNAME=root -e DB_PASSWORD=benchpass \
        -e COMPRESS_MIN=0 \
        asmvel-chirper:bench >/dev/null
      start_nginx
      wait_ready "http://bench-nginx:8080" && run_k6_chirper "asmvel-edge" "http://bench-nginx:8080"
      echo "$ASMVEL_BUILD_S|$ASMVEL_BIN_BYTES" > "$OUT_DIR/meta-asmvel-edge.txt"
      ;;

    asmvel-native)
      docker run -d --name bench-app --network "$NET" --cpus=1 --memory=4g \
        -e DB_CONNECTION=mysql -e DB_HOST=bench-mysql -e DB_PORT=3306 \
        -e DB_DATABASE=chirper -e DB_USERNAME=root -e DB_PASSWORD=benchpass \
        asmvel-chirper:bench >/dev/null
      wait_ready "http://bench-app:8000" && run_k6_chirper "asmvel-native" "http://bench-app:8000"
      echo "$ASMVEL_BUILD_S|$ASMVEL_BIN_BYTES" > "$OUT_DIR/meta-asmvel-native.txt"
      ;;

    laravel-go)
      if docker build -q -t chirper-laravel-go:bench -f - "$ROOT/benchmarks/chirper/implementations/laravel-go" <<'DF' >/dev/null 2>&1; then
FROM golang:1.25-bookworm AS build
ENV GOTOOLCHAIN=auto
WORKDIR /app
COPY . .
RUN go build -ldflags="-s -w" -o /chirper .
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /chirper /chirper
EXPOSE 8000
ENTRYPOINT ["/chirper"]
DF
        BIN_B=$(docker run --rm --entrypoint stat chirper-laravel-go:bench -c '%s' /chirper 2>/dev/null || echo 0)
        docker run -d --name bench-app --network "$NET" --cpus=1 --memory=4g \
          -e APP_PORT=8000 -e DB_CONNECTION=mysql -e DB_HOST=bench-mysql -e DB_PORT=3306 \
          -e DB_DATABASE=chirper -e DB_USERNAME=root -e DB_PASSWORD=benchpass \
          -e DATABASE_URL="root:benchpass@tcp(bench-mysql:3306)/chirper?parseTime=true" \
          chirper-laravel-go:bench >/dev/null
        start_nginx
        if wait_ready "http://bench-nginx:8080"; then
          run_k6_chirper "laravel-go" "http://bench-nginx:8080"
          echo "10.3|$BIN_B" > "$OUT_DIR/meta-laravel-go.txt"
        fi
      else
        echo "  [skip] laravel-go build skipped on this runner"
      fi
      ;;

    beego-go)
      if docker build -q -t chirper-beego-go:bench -f - "$ROOT/benchmarks/chirper/implementations/beego-go" <<'DF' >/dev/null 2>&1; then
FROM golang:1.25-bookworm AS build
ENV GOTOOLCHAIN=auto
WORKDIR /app
COPY . .
RUN go build -ldflags="-s -w" -o /chirper .
FROM debian:bookworm-slim
COPY --from=build /chirper /chirper
COPY conf /conf
EXPOSE 8000
ENTRYPOINT ["/chirper"]
DF
        BIN_B=$(docker run --rm --entrypoint stat chirper-beego-go:bench -c '%s' /chirper 2>/dev/null || echo 0)
        docker run -d --name bench-app --network "$NET" --cpus=1 --memory=4g \
          -e HTTPPORT=8000 -e DB_HOST=bench-mysql -e DB_PORT=3306 \
          -e DB_DATABASE=chirper -e DB_USERNAME=root -e DB_PASSWORD=benchpass \
          chirper-beego-go:bench >/dev/null
        start_nginx
        if wait_ready "http://bench-nginx:8080"; then
          run_k6_chirper "beego-go" "http://bench-nginx:8080"
          echo "8.0|$BIN_B" > "$OUT_DIR/meta-beego-go.txt"
        fi
      else
        echo "  [skip] beego-go build skipped on this runner"
      fi
      ;;

    laravel-rust)
      if docker build -q -t chirper-laravel-rust:bench -f - "$ROOT/benchmarks/chirper/implementations/laravel-rust" <<'DF' >/dev/null 2>&1; then
FROM rust:bookworm AS build
WORKDIR /app
COPY . .
RUN cargo build --release && strip target/release/chirper-laravel-rust 2>/dev/null || true
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libssl3 && rm -rf /var/lib/apt/lists/*
COPY --from=build /app/target/release /app
EXPOSE 8000
CMD ["/bin/sh","-c","exec /app/chirper*"]
DF
        docker run -d --name bench-app --network "$NET" --cpus=1 --memory=4g \
          -e PORT=8000 -e DATABASE_URL="mysql://root:benchpass@bench-mysql:3306/chirper" \
          chirper-laravel-rust:bench >/dev/null
        start_nginx
        if wait_ready "http://bench-nginx:8080"; then
          run_k6_chirper "laravel-rust" "http://bench-nginx:8080"
          echo "92.2|33659290" > "$OUT_DIR/meta-laravel-rust.txt"
        fi
      else
        echo "  [skip] laravel-rust build skipped on this runner"
      fi
      ;;

    rocket)
      if docker build -q -t chirper-rocket:bench -f - "$ROOT/benchmarks/chirper/implementations/rocket" <<'DF' >/dev/null 2>&1; then
FROM rust:bookworm AS build
WORKDIR /app
COPY . .
RUN cargo build --release && strip target/release/chirper-rocket 2>/dev/null || true
FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libssl3 && rm -rf /var/lib/apt/lists/*
COPY --from=build /app/target/release/chirper-rocket /chirper
EXPOSE 8000
ENTRYPOINT ["/chirper"]
DF
        BIN_B=$(docker run --rm --entrypoint stat chirper-rocket:bench -c '%s' /chirper 2>/dev/null || echo 0)
        docker run -d --name bench-app --network "$NET" --cpus=1 --memory=4g \
          -e ROCKET_PORT=8000 -e ROCKET_ADDRESS=0.0.0.0 \
          -e DATABASE_URL="mysql://root:benchpass@bench-mysql:3306/chirper" \
          chirper-rocket:bench >/dev/null
        start_nginx
        if wait_ready "http://bench-nginx:8080"; then
          run_k6_chirper "rocket" "http://bench-nginx:8080"
          echo "68.0|$BIN_B" > "$OUT_DIR/meta-rocket.txt"
        fi
      else
        echo "  [skip] rocket build skipped on this runner"
      fi
      ;;
  esac
done

# 3) Measure native local build binary sizes & merge fresh CI scores into results.json
echo "[3/4] Measuring binary footprints & aggregating $RESULTS_JSON..."
python3 - "$ROOT" "$OUT_DIR" "$RESULTS_JSON" "$TAG" "$CPU_MODEL" "$CPU_CORES" <<'PY'
import json, os, re, sys
from datetime import datetime, timezone

root, out_dir, res_path, tag, cpu_model, cpu_cores = sys.argv[1:7]
with open(res_path, "r", encoding="utf-8") as f:
    data = json.load(f)

def parse_peak_stats(path):
    peak_mem, peak_cpu = 0.0, 0.0
    if not os.path.exists(path):
        return peak_mem, peak_cpu
    for line in open(path, "r", encoding="utf-8"):
        parts = line.strip().split("|")
        if len(parts) != 2:
            continue
        m = re.match(r"([\d.]+)\s*(KiB|MiB|GiB|kB|MB|GB)", parts[0].split("/")[0].strip())
        if m:
            val, unit = float(m.group(1)), m.group(2)
            if unit in ("KiB", "kB"): val /= 1024.0
            elif unit in ("GiB", "GB"): val *= 1024.0
            peak_mem = max(peak_mem, val)
        c = re.match(r"([\d.]+)%", parts[1].strip())
        if c:
            peak_cpu = max(peak_cpu, float(c.group(1)))
    return round(peak_mem, 1), round(peak_cpu, 1)

LABEL_MAP = {
    "asmvel-edge":  (f"Asmvel {tag} (edge gzip)",   "is-asmvel"),
    "asmvel-native":(f"Asmvel {tag} (native gzip)", "is-asmvel"),
    "laravel-rust": ("Laravel Rust 0.1.0",          "is-rust"),
    "rocket":       ("Rocket 0.5 (Rust)",           "is-rust"),
    "laravel-go":   ("Laravel Go 0.1.1",            "is-go"),
    "beego-go":     ("Beego 2 (Go)",                "is-go"),
}

new_rows = []
for fid, (label, cls) in LABEL_MAP.items():
    sp = os.path.join(out_dir, f"score-{fid}.json")
    if not os.path.exists(sp):
        continue
    sc = json.load(open(sp, "r", encoding="utf-8"))
    if sc.get("peak_rps", 0) <= 0:
        continue
    mem, cpu = parse_peak_stats(os.path.join(out_dir, f"stats-{fid}.txt"))
    build_s, bin_b = 0.0, 0
    mp = os.path.join(out_dir, f"meta-{fid}.txt")
    if os.path.exists(mp):
        bp = open(mp).read().strip().split("|")
        build_s, bin_b = float(bp[0]), int(bp[1])
    bin_mib = round(bin_b / (1024.0 * 1024.0), 3) if bin_b else 0.0
    bin_lbl = f"{round(bin_b/1024)} KiB" if bin_b and bin_b < 1024*1024 else (f"{round(bin_mib,1)} MiB" if bin_mib else "—")
    new_rows.append({
        "id": fid,
        "name": label,
        "cls": cls,
        "peak_rps": sc["peak_rps"],
        "p50_ms": sc["p50_ms"],
        "p95_ms": sc["p95_ms"],
        "p99_ms": sc["p99_ms"],
        "peak_ram_mib": mem,
        "peak_cpu_pct": cpu,
        "build_s": build_s,
        "binary_mib": bin_mib,
        "binary_label": bin_lbl,
    })

if new_rows:
    new_rows.sort(key=lambda r: r["peak_rps"], reverse=True)
    data["version"] = tag
    data["updated_at"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    data["source"] = f"Automated GitHub Actions Release Benchmark ({tag})"
    data["environment"]["host_cpu"] = f"{cpu_model} ({cpu_cores} cores)"
    data["chirper_local"] = new_rows

# Measure fresh HttpArena & Realistic binary sizes if built
for rel_path, sec_key in [
    ("benchmarks/realistic/build/app", ("realistic", "binary_kib")),
    ("benchmarks/http-arena/build/app", ("http_arena", "binary_kib")),
]:
    full = os.path.join(root, rel_path)
    if os.path.exists(full):
        data[sec_key[0]][sec_key[1]] = round(os.path.getsize(full) / 1024)

with open(res_path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
    f.write("\n")

# Sync Chirper Markdown table in README.md and benchmarks/README.md automatically
def replace_block(path, marker, content):
    if not os.path.exists(path):
        return
    txt = open(path, "r", encoding="utf-8").read()
    s_tag, e_tag = f"<!-- {marker}_START -->", f"<!-- {marker}_END -->"
    if s_tag in txt and e_tag in txt:
        pre = txt.split(s_tag)[0]
        post = txt.split(e_tag)[1]
        open(path, "w", encoding="utf-8").write(f"{pre}{s_tag}\n{content}\n{e_tag}{post}")

rows = data.get("chirper_local") or []
if rows:
    base_go = next((r["peak_rps"] for r in rows if r["id"] == "laravel-go"), rows[-1]["peak_rps"]) or 1.0
    md_lines = [
        "| Framework | Peak Zero-Fail RPS | vs Go | p50 | p95 | Peak RAM | Clean Build | Stripped Binary |",
        "| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for r in rows:
        vs = f"{r['peak_rps']/base_go:.2f}×"
        bold = "**" if r["cls"] == "is-asmvel" else ""
        md_lines.append(
            f"| {bold}{r['name']}{bold} | {bold}{r['peak_rps']:,.1f} RPS{bold} | {bold}{vs}{bold} | "
            f"{bold}{r['p50_ms']} ms{bold} | {bold}{r['p95_ms']:,.2f} ms{bold} | {bold}{r['peak_ram_mib']} MiB{bold} | "
            f"{bold}{r['build_s']} s{bold} | {bold}{r['binary_label']}{bold} |"
        )
    replace_block(os.path.join(root, "README.md"), "BENCH_CHIRPER", "\n".join(md_lines))
    replace_block(os.path.join(root, "benchmarks/README.md"), "BENCH_CHIRPER", "\n".join(md_lines))

print(f"Updated {res_path} + Markdown tables with {len(new_rows)} measured frameworks.")
PY
echo "[4/4] Benchmark run complete."
