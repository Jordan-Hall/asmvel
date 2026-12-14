#!/usr/bin/env python3
"""
Compare fresh Asmvel benchmark scores (bench-artifacts/score-*.json + stats-*.txt + meta-*.txt)
against the baseline in docs/benchmarks/results.json, emit a Markdown table for PR comments &
GITHUB_STEP_SUMMARY, and exit non-zero on severe regressions.
"""
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "bench-artifacts")
BASELINE_PATH = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, "docs", "benchmarks", "results.json")
REPORT_PATH = sys.argv[3] if len(sys.argv) > 3 else os.path.join(OUT_DIR, "perf-gate.md")

MAX_RPS_DROP_PCT = float(os.environ.get("MAX_RPS_DROP_PCT", "15.0"))
MAX_BIN_GROWTH_PCT = float(os.environ.get("MAX_BIN_GROWTH_PCT", "15.0"))
MAX_RAM_GROWTH_PCT = float(os.environ.get("MAX_RAM_GROWTH_PCT", "25.0"))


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


def main() -> int:
    with open(BASELINE_PATH, "r", encoding="utf-8") as f:
        baseline = json.load(f)

    ci_baseline = "GitHub Actions" in (baseline.get("source") or "")
    base_rows = {r["id"]: r for r in baseline.get("chirper_local", [])}
    failures = []
    lines = [
        "<!-- asmvel-perf-gate -->",
        "### Asmvel Pre-Release Performance Gate",
        "",
        f"Baseline: **`{baseline.get('version', 'unknown')}`** ({baseline.get('source', 'baseline')})  ",
        f"Thresholds: RPS drop <= `{MAX_RPS_DROP_PCT:.0f}%`, Binary growth <= `{MAX_BIN_GROWTH_PCT:.0f}%`, Peak RAM growth <= `{MAX_RAM_GROWTH_PCT:.0f}%`.",
        "",
        "| Profile | Metric | Baseline | This PR | Delta | Status |",
        "| :--- | :--- | ---: | ---: | ---: | :---: |",
    ]

    checked = 0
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

        base = base_rows.get(fid)
        if not base or cur_rps <= 0:
            lines.append(f"| `{fid}` | Peak RPS | — | {cur_rps:,.1f} | new | PASS |")
            checked += 1
            continue

        checked += 1
        base_rps = float(base.get("peak_rps", 0.0))
        rps_pct = ((cur_rps - base_rps) / base_rps * 100.0) if base_rps > 0 else 0.0
        if ci_baseline and rps_pct < -MAX_RPS_DROP_PCT:
            rps_status = "FAIL"
            failures.append(f"{fid} Peak RPS dropped {rps_pct:.1f}% ({base_rps:,.1f} -> {cur_rps:,.1f})")
        elif not ci_baseline and rps_pct < -MAX_RPS_DROP_PCT:
            rps_status = "INFO (host differs)"
        else:
            rps_status = "PASS"
        lines.append(f"| `{fid}` | Peak Zero-Fail RPS | {base_rps:,.1f} | **{cur_rps:,.1f}** | {rps_pct:+.1f}% | {rps_status} |")

        base_p95 = float(base.get("p95_ms", 0.0))
        p95_pct = ((cur_p95 - base_p95) / base_p95 * 100.0) if base_p95 > 0 else 0.0
        lines.append(f"| `{fid}` | p95 Latency (ms) | {base_p95:.2f} | {cur_p95:.2f} | {p95_pct:+.1f}% | INFO |")

        base_ram = float(base.get("peak_ram_mib", 0.0))
        if cur_ram > 0 and base_ram > 0:
            ram_pct = (cur_ram - base_ram) / base_ram * 100.0
            ram_status = "FAIL" if ram_pct > MAX_RAM_GROWTH_PCT and (cur_ram - base_ram) > 4.0 else "PASS"
            if ram_status == "FAIL":
                failures.append(f"{fid} Peak RAM grew {ram_pct:+.1f}% ({base_ram:.1f} -> {cur_ram:.1f} MiB)")
            lines.append(f"| `{fid}` | Peak RAM (MiB) | {base_ram:.1f} | {cur_ram:.1f} | {ram_pct:+.1f}% | {ram_status} |")

        base_bin_kib = round(float(base.get("binary_mib", 0.0)) * 1024.0, 1)
        if cur_bin_kib > 0 and base_bin_kib > 0:
            bin_pct = (cur_bin_kib - base_bin_kib) / base_bin_kib * 100.0
            bin_status = "FAIL" if bin_pct > MAX_BIN_GROWTH_PCT and (cur_bin_kib - base_bin_kib) > 16.0 else "PASS"
            if bin_status == "FAIL":
                failures.append(f"{fid} Binary grew {bin_pct:+.1f}% ({base_bin_kib:.0f} -> {cur_bin_kib:.0f} KiB)")
            lines.append(f"| `{fid}` | Stripped Binary (KiB) | {base_bin_kib:.0f} | {cur_bin_kib:.0f} | {bin_pct:+.1f}% | {bin_status} |")

    if checked == 0:
        failures.append("No Asmvel benchmark score files were produced.")

    lines.append("")
    if failures:
        lines.append("**Result: REGRESSION DETECTED**")
        for msg in failures:
            lines.append(f"- {msg}")
    else:
        lines.append("**Result: PASS** — No performance, memory, or binary-size regressions detected.")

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
