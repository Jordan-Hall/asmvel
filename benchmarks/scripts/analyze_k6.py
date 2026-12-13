#!/usr/bin/env python3
"""Score a k6 JSON (.json or .json.gz) run using the exact Laravel 2026 10-second window rules."""
import gzip
import json
import sys
from collections import defaultdict
from datetime import datetime

def parse_ts(s):
    # RFC3339Nano -> float seconds
    s = s.rstrip("Z")
    if "+" in s[10:]:
        s = s.split("+", 1)[0]
    if "." in s:
        base, frac = s.split(".", 1)
        frac = (frac + "000000")[:6]
        dt = datetime.fromisoformat(f"{base}.{frac}")
    else:
        dt = datetime.fromisoformat(s)
    return dt.timestamp()

def percentile(sorted_vals, p):
    if not sorted_vals:
        return 0.0
    n = len(sorted_vals)
    pos = (n - 1) * p / 100.0
    lo = int(pos)
    hi = min(lo + 1, n - 1)
    frac = pos - lo
    return sorted_vals[lo] + (sorted_vals[hi] - sorted_vals[lo]) * frac

def analyze(path, mode="ramp"):
    opener = gzip.open if path.endswith(".gz") else open
    t0 = None
    win_ok = defaultdict(int)
    win_fail = defaultdict(int)
    win_durs = defaultdict(list)
    win_chk_fail = defaultdict(int)
    win_drops = defaultdict(int)
    total_ok = total_fail = total_drops = total_chk_fail = 0
    all_durs = []

    with opener(path, "rt", encoding="utf-8") as f:
        for line in f:
            if not line.startswith('{"metric"'):
                continue
            obj = json.loads(line)
            if obj.get("type") != "Point":
                continue
            m = obj["metric"]
            d = obj["data"]
            tags = d.get("tags") or {}
            phase = tags.get("phase")
            ts = parse_ts(d["time"])
            if m == "dropped_iterations":
                val = int(d["value"])
                total_drops += val
                if t0 is not None:
                    win_drops[int((ts - t0) // 10)] += val
                continue
            if phase != "load":
                continue
            if t0 is None:
                t0 = ts
            w = max(0, int((ts - t0) // 10))
            if m == "http_req_failed":
                if d["value"] == 0:
                    win_ok[w] += 1
                    total_ok += 1
                else:
                    win_fail[w] += 1
                    total_fail += 1
            elif m == "http_req_duration":
                v = float(d["value"])
                win_durs[w].append(v)
                all_durs.append(v)
            elif m == "checks":
                if d["value"] == 0:
                    win_chk_fail[w] += 1
                    total_chk_fail += 1

    windows = sorted(set(win_ok.keys()) | set(win_fail.keys()))
    # Exclude partial last window if there are >= 2 windows
    full_windows = windows[:-1] if len(windows) >= 2 else windows
    if mode == "ramp":
        zero_fail = [w for w in full_windows if win_fail[w] == 0 and win_ok[w] > 0]
        if not zero_fail:
            best_w = max(full_windows, key=lambda w: win_ok[w]) if full_windows else 0
        else:
            best_w = max(zero_fail, key=lambda w: win_ok[w])
    else:
        best_w = max(full_windows, key=lambda w: (win_ok[w], -w)) if full_windows else 0

    durs = sorted(win_durs[best_w])
    all_sorted = sorted(all_durs)
    res = {
        "mode": mode,
        "best_window": best_w,
        "peak_rps": round(win_ok[best_w] / 10.0, 1),
        "window_ok": win_ok[best_w],
        "window_fail": win_fail[best_w],
        "window_chk_fail": win_chk_fail[best_w],
        "window_drops": win_drops[best_w],
        "p50_ms": round(percentile(durs, 50), 2),
        "p95_ms": round(percentile(durs, 95), 2),
        "p99_ms": round(percentile(durs, 99), 2),
        "overall_p50_ms": round(percentile(all_sorted, 50), 2),
        "overall_p95_ms": round(percentile(all_sorted, 95), 2),
        "overall_p99_ms": round(percentile(all_sorted, 99), 2),
        "total_ok": total_ok,
        "total_fail": total_fail,
        "total_chk_fail": total_chk_fail,
        "total_drops": total_drops,
    }
    print(json.dumps(res, indent=2))

if __name__ == "__main__":
    analyze(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "ramp")
