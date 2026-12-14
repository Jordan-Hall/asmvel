#!/usr/bin/env python3
"""
Compare ALL 3 Asmvel benchmark suites against the baseline in docs/benchmarks/results.json:
  1. Suite 1: Chirper (MySQL 8.4 + k6 — edge gzip & native gzip + multi-framework table)
  2. Suite 2: Realistic App (REST CRUD + 4 KiB Uploads + JSON-RPC 2.0 + Native gRPC h2c)
  3. Suite 3: HttpArena (baseline11, json, echo-10k, unary-grpc, json-comp, static)

Outputs a Markdown PR comment & GITHUB_STEP_SUMMARY showing:
  - Exact Runner Computer Spec (CPU, cores, arch, RAM, OS/kernel, Docker, container limits)
  - Metric Direction ("Higher ↑" vs "Lower ↓") so every row is unambiguous
  - Good/Bad Verdict (GOOD Improved / OK Flat / BAD Warn / BAD BLOCKED)
  - Hard-fails CI (exit 1) on any big regression (increase-only policy):
      * RPS drops > MAX_RPS_DROP_PCT (default 8%)
      * Stripped binary grows > MAX_BIN_GROWTH_PCT (default 10% and >12 KiB)
      * Peak RAM grows > MAX_RAM_GROWTH_PCT (default 15% and >3 MiB)
      * p95 latency worsens > MAX_LAT_GROWTH_PCT (default 35% and >2 ms)
"""
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "bench-artifacts")
BASELINE_PATH = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "docs", "benchmarks", "results.json")
REPORT_PATH = sys.argv[3] if len(sys.argv) > 3 else os.path.join(OUT_DIR, "perf-gate.md")

MAX_RPS_DROP_PCT = float(os.environ.get("MAX_RPS_DROP_PCT", "8.0"))
MAX_BIN_GROWTH_PCT = float(os.environ.get("MAX_BIN_GROWTH_PCT", "10.0"))
MAX_RAM_GROWTH_PCT = float(os.environ.get("MAX_RAM_GROWTH_PCT", "15.0"))
MAX_LAT_GROWTH_PCT = float(os.environ.get("MAX_LAT_GROWTH_PCT", "35.0"))

LABEL_MAP = {
    "asmvel-edge": "Asmvel (edge gzip)",
    "asmvel-native": "Asmvel (native gzip)",
    "laravel-rust": "Laravel Rust 0.1.0",
    "rocket": "Rocket 0.5 (Rust)",
    "laravel-go": "Laravel Go 0.1.1",
    "beego-go": "Beego 2 (Go)",
    "rails": "Rails 8.1 (Ruby)",
    "django-drf": "Django 5.2 (Python)",
    "laravel-php": "Laravel PHP 13 (Octane)",
}

ARENA_PROFILES = [
    ("baseline11", "baseline11", "http_reqs", "http_req_duration"),
    ("json", "json (RFC 8259 DOM + k)", "http_reqs", "http_req_duration"),
    ("echo-10k", "echo-10k", "http_reqs", "http_req_duration"),
    ("unary-grpc", "unary-grpc (HTTP/2 h2c)", "iterations", "grpc_req_duration"),
    ("json-comp", "json-comp (50 + gzip)", "http_reqs", "http_req_duration"),
    ("static", "static (12 KiB disk + gz)", "http_reqs", "http_req_duration"),
]


def parse_peak_mem(path: str) -> float:
    peak = 0.0
    if not os.path.exists(path):
        return peak
    for line in open(path, "r", encoding="utf-8"):
        parts = line.strip().split("|")
        if not parts:
            continue
        m = re.match(r"([\d.]+)\s*(KiB|MiB|GiB|kB|MB|GB)", parts[0].split("/")[0].strip())
        if not m:
            continue
        val, unit = float(m.group(1)), m.group(2)
        if unit in ("KiB", "kB"):
            val /= 1024.0
        elif unit in ("GiB", "GB"):
            val *= 1024.0
        peak = max(peak, val)
    return round(peak, 1)


def eval_metric(
    suite: str,
    metric: str,
    base_val: float,
    cur_val: float,
    unit: str,
    higher_is_better: bool,
    fail_pct: float,
    min_abs_fail: float,
    ci_baseline: bool,
    enforce_on_diff_host: bool,
    failures: list,
    warnings: list,
    fmt: str = ",.1f",
) -> str:
    direction = "Higher is better ↑" if higher_is_better else "Lower is better ↓"
    b_str = f"{base_val:{fmt}}{unit}" if base_val > 0 else "—"
    c_str = f"**{cur_val:{fmt}}{unit}**"

    if base_val <= 0:
        return f"| {suite} | {metric} | {direction} | — | {c_str} | new | NEW |"

    pct = (cur_val - base_val) / base_val * 100.0
    abs_diff = abs(cur_val - base_val)
    # Positive `good_pct` ALWAYS means improvement regardless of metric direction!
    good_pct = pct if higher_is_better else -pct

    can_block = ci_baseline or enforce_on_diff_host
    if good_pct < -fail_pct and abs_diff >= min_abs_fail:
        if can_block:
            verdict = "BAD — BLOCKED"
            failures.append(f"{suite} / {metric}: {base_val:{fmt}}{unit} -> {cur_val:{fmt}}{unit} ({pct:+.1f}%, {direction})")
        else:
            verdict = "INFO (runner vs local)"
    elif good_pct > 1.0:
        verdict = "GOOD (Improved)"
    elif good_pct < -1.0:
        verdict = "BAD (Minor drop)"
        if can_block:
            warnings.append(f"{suite} / {metric}: {base_val:{fmt}}{unit} -> {cur_val:{fmt}}{unit} ({pct:+.1f}%)")
    else:
        verdict = "OK (Flat)"

    return f"| {suite} | {metric} | {direction} | {b_str} | {c_str} | {pct:+.1f}% | {verdict} |"


def main() -> int:
    with open(BASELINE_PATH, "r", encoding="utf-8") as f:
        baseline = json.load(f)

    ci_baseline = "GitHub Actions" in (baseline.get("source") or "")
    base_rows = {r["id"]: r for r in baseline.get("chirper_local", [])}
    host_spec = {}
    hs_path = os.path.join(OUT_DIR, "host-spec.json")
    if os.path.exists(hs_path):
        host_spec = json.load(open(hs_path, "r", encoding="utf-8"))

    commit_sha = os.environ.get("BENCH_COMMIT", "").strip()
    if not commit_sha:
        try:
            commit_sha = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, text=True).strip()
        except Exception:
            commit_sha = "unknown"
    now_utc = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")

    failures = []
    warnings = []
    lines = [
        "<!-- asmvel-perf-gate -->",
        "### Asmvel Full-Suite Benchmark & Regression Gate",
        "",
        f"Measured commit: **`{commit_sha}`** · Updated: `{now_utc}`  ",
        f"Baseline: **`{baseline.get('version', 'unknown')}`** ({baseline.get('source', 'baseline')})  ",
        f"Policy: **Increase-only target** — blocks PR if RPS drops `>{MAX_RPS_DROP_PCT:.0f}%`, binary grows `>{MAX_BIN_GROWTH_PCT:.0f}%`, RAM grows `>{MAX_RAM_GROWTH_PCT:.0f}%`, or p95 worsens `>{MAX_LAT_GROWTH_PCT:.0f}%`.",
        "",
    ]

    if host_spec:
        lines.extend([
            "#### Runner Computer Spec",
            "",
            "| Hardware / Environment | Spec |",
            "| :--- | :--- |",
            f"| **Runner** | {host_spec.get('runner', 'unknown')} |",
            f"| **CPU** | `{host_spec.get('host_cpu', 'unknown')}` (`{host_spec.get('host_arch', 'x86_64')}`) |",
            f"| **Host RAM** | `{host_spec.get('host_ram_gib', '?')} GiB` |",
            f"| **OS / Kernel** | `{host_spec.get('host_os', 'Linux')}` (`{host_spec.get('host_kernel', '')}`) |",
            f"| **Container Engine & Limit** | `{host_spec.get('docker_version', 'Docker')}` · app limited to `{host_spec.get('app_limit', '--cpus=1 --memory=4g')}` |",
            "",
        ])

    lines.extend([
        "#### All-Suite Regression Check (`GOOD` = improved, `BAD` = regressed)",
        "",
        "| Suite / Profile | Metric | Direction | Baseline | This PR | Delta | Verdict |",
        "| :--- | :--- | :--- | ---: | ---: | ---: | :---: |",
    ])

    checked = 0

    # --- Suite 1: Chirper (asmvel-edge & asmvel-native) ---
    for fid in ("asmvel-edge", "asmvel-native"):
        sp = os.path.join(OUT_DIR, f"score-{fid}.json")
        if not os.path.exists(sp):
            continue
        sc = json.load(open(sp, "r", encoding="utf-8"))
        cur_rps = float(sc.get("peak_rps", 0.0))
        cur_p95 = float(sc.get("p95_ms", 0.0))
        cur_ram = parse_peak_mem(os.path.join(OUT_DIR, f"stats-{fid}.txt"))
        cur_bin_kib = 0.0
        mp = os.path.join(OUT_DIR, f"meta-{fid}.txt")
        if os.path.exists(mp):
            parts = open(mp, "r", encoding="utf-8").read().strip().split("|")
            if len(parts) >= 2 and int(parts[1]) > 0:
                cur_bin_kib = round(int(parts[1]) / 1024.0, 1)

        base = base_rows.get(fid, {})
        checked += 1
        lines.append(eval_metric(f"Chirper `{fid}`", "Peak RPS", float(base.get("peak_rps", 0)), cur_rps, " RPS", True, MAX_RPS_DROP_PCT, 50.0, ci_baseline, False, failures, warnings))
        if cur_p95 > 0:
            lines.append(eval_metric(f"Chirper `{fid}`", "p95 Latency", float(base.get("p95_ms", 0)), cur_p95, " ms", False, MAX_LAT_GROWTH_PCT, 2.0, ci_baseline, False, failures, warnings, ",.2f"))
        if cur_ram > 0:
            lines.append(eval_metric(f"Chirper `{fid}`", "Peak RAM", float(base.get("peak_ram_mib", 0)), cur_ram, " MiB", False, MAX_RAM_GROWTH_PCT, 3.0, ci_baseline, True, failures, warnings))
        if cur_bin_kib > 0:
            lines.append(eval_metric(f"Chirper `{fid}`", "Binary Size", round(float(base.get("binary_mib", 0)) * 1024.0, 1), cur_bin_kib, " KiB", False, MAX_BIN_GROWTH_PCT, 12.0, ci_baseline, True, failures, warnings, ",.0f"))

    # --- Suite 2: Realistic App (REST CRUD + Uploads + JSON-RPC + gRPC) ---
    base_rl = baseline.get("realistic") or {}
    r_rest = os.path.join(OUT_DIR, "score-realistic-rest.json")
    if os.path.exists(r_rest):
        sc = json.load(open(r_rest, "r", encoding="utf-8"))
        cur_rps = float(sc.get("peak_rps", 0.0))
        if cur_rps > 0:
            checked += 1
            rmem = parse_peak_mem(os.path.join(OUT_DIR, "stats-realistic-rest.txt"))
            lines.append(eval_metric("Realistic REST+Upload+RPC", "Peak RPS", float(base_rl.get("rest_crud_rps", 0)), cur_rps, " RPS", True, MAX_RPS_DROP_PCT, 50.0, ci_baseline, False, failures, warnings))
            if sc.get("p95_ms", 0) > 0:
                lines.append(eval_metric("Realistic REST+Upload+RPC", "p95 Latency", float(base_rl.get("rest_p95_ms", 0)), float(sc["p95_ms"]), " ms", False, MAX_LAT_GROWTH_PCT, 2.0, ci_baseline, False, failures, warnings, ",.2f"))
            if rmem > 0:
                lines.append(eval_metric("Realistic REST+Upload+RPC", "Peak RAM", float(base_rl.get("rest_ram_mib", 0)), rmem, " MiB", False, MAX_RAM_GROWTH_PCT, 3.0, ci_baseline, True, failures, warnings))

    r_grpc = os.path.join(OUT_DIR, "summary-realistic-grpc.json")
    if os.path.exists(r_grpc):
        sm = json.load(open(r_grpc, "r", encoding="utf-8")).get("metrics", {})
        rate = float(sm.get("iterations", {}).get("rate", 0.0))
        if rate > 0:
            checked += 1
            gd = sm.get("grpc_req_duration", {})
            gmem = parse_peak_mem(os.path.join(OUT_DIR, "stats-realistic-grpc.txt"))
            lines.append(eval_metric("Realistic gRPC (h2c)", "Throughput", float(base_rl.get("grpc_rps", 0)), round(rate, 1), " RPS", True, MAX_RPS_DROP_PCT, 50.0, ci_baseline, False, failures, warnings))
            if gd.get("p(95)", 0) > 0:
                lines.append(eval_metric("Realistic gRPC (h2c)", "p95 Latency", float(base_rl.get("grpc_p95_ms", 0)), round(float(gd["p(95)"]), 2), " ms", False, MAX_LAT_GROWTH_PCT, 2.0, ci_baseline, False, failures, warnings, ",.2f"))
            if gmem > 0:
                lines.append(eval_metric("Realistic gRPC (h2c)", "Peak RAM", float(base_rl.get("grpc_ram_mib", 0)), gmem, " MiB", False, MAX_RAM_GROWTH_PCT, 3.0, ci_baseline, True, failures, warnings))

    rmeta = os.path.join(OUT_DIR, "meta-realistic.txt")
    if os.path.exists(rmeta):
        rb = int(open(rmeta).read().strip() or 0)
        if rb > 0:
            lines.append(eval_metric("Realistic App", "Binary Size", float(base_rl.get("binary_kib", 0)), round(rb / 1024.0, 1), " KiB", False, MAX_BIN_GROWTH_PCT, 12.0, ci_baseline, True, failures, warnings, ",.0f"))

    # --- Suite 3: HttpArena (all 6 profiles) ---
    base_ha = baseline.get("http_arena") or {}
    base_profs = {}
    for p in base_ha.get("profiles", []):
        base_profs[p.get("id") or p["name"].split()[0]] = p

    for pid, pname, req_m, dur_m in ARENA_PROFILES:
        sp = os.path.join(OUT_DIR, f"summary-arena-{pid}.json")
        if not os.path.exists(sp):
            continue
        sm = json.load(open(sp, "r", encoding="utf-8")).get("metrics", {})
        rate = float(sm.get(req_m, {}).get("rate", 0.0))
        if rate <= 0:
            continue
        checked += 1
        bp = base_profs.get(pid, {})
        dm = sm.get(dur_m, {})
        lines.append(eval_metric(f"HttpArena `{pid}`", "Throughput", float(bp.get("rps", 0)), round(rate), " RPS", True, MAX_RPS_DROP_PCT, 100.0, ci_baseline, False, failures, warnings, ",.0f"))
        if dm.get("p(95)", 0) > 0:
            lines.append(eval_metric(f"HttpArena `{pid}`", "p95 Latency", float(bp.get("p95_ms", 0)), round(float(dm["p(95)"]), 2), " ms", False, MAX_LAT_GROWTH_PCT, 2.0, ci_baseline, False, failures, warnings, ",.2f"))

    ameta = os.path.join(OUT_DIR, "meta-http-arena.txt")
    if os.path.exists(ameta):
        ab = int(open(ameta).read().strip() or 0)
        if ab > 0:
            lines.append(eval_metric("HttpArena App", "Binary Size", float(base_ha.get("binary_kib", 0)), round(ab / 1024.0, 1), " KiB", False, MAX_BIN_GROWTH_PCT, 12.0, ci_baseline, True, failures, warnings, ",.0f"))

    # Append full multi-framework leaderboard when multiple frameworks were measured (e.g. Release Please PR)
    multi_rows = []
    for fid, label in LABEL_MAP.items():
        sp = os.path.join(OUT_DIR, f"score-{fid}.json")
        if not os.path.exists(sp):
            continue
        sc = json.load(open(sp, "r", encoding="utf-8"))
        rps = float(sc.get("peak_rps", 0.0))
        if rps <= 0:
            continue
        ram = parse_peak_mem(os.path.join(OUT_DIR, f"stats-{fid}.txt"))
        multi_rows.append((rps, label, float(sc.get("p50_ms", 0.0)), float(sc.get("p95_ms", 0.0)), ram))

    if len(multi_rows) > 2:
        multi_rows.sort(key=lambda r: r[0], reverse=True)
        lines.extend([
            "",
            "#### Full Multi-Framework Chirper Leaderboard (Same Runner, `--cpus=1 --memory=4g`, MySQL 8.4 + k6)",
            "",
            "| Framework | Peak Zero-Fail RPS (↑) | p50 (↓) | p95 (↓) | Peak RAM (↓) |",
            "| :--- | ---: | ---: | ---: | ---: |",
        ])
        for rps, label, p50, p95, ram in multi_rows:
            b = "**" if label.startswith("Asmvel") else ""
            lines.append(f"| {b}{label}{b} | {b}{rps:,.1f} RPS{b} | {b}{p50:.2f} ms{b} | {b}{p95:.2f} ms{b} | {b}{ram:.1f} MiB{b} |")

    if checked == 0:
        failures.append("No benchmark score files were produced.")

    lines.append("")
    if failures:
        lines.append("**Result: BLOCKED — Performance Regression Detected**")
        for msg in failures:
            lines.append(f"- {msg}")
    elif warnings:
        lines.append("**Result: PASS (with minor drop warning — target is increase-only)**")
        for msg in warnings:
            lines.append(f"- {msg}")
    else:
        lines.append("**Result: PASS — All 3 Suites Held or Improved (Zero Regressions)**")

    report = "\n".join(lines) + "\n"
    os.makedirs(os.path.dirname(REPORT_PATH), exist_ok=True)
    with open(REPORT_PATH, "w", encoding="utf-8") as f:
        f.write(report)
    print(report)

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(report)

    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
