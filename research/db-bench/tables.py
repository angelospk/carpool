#!/usr/bin/env python3
"""Prints the report tables from results/raw.jsonl."""
import json, statistics as st
R = [json.loads(l) for l in open("results/raw.jsonl")]
OPTS = ["asis", "sqlfix", "tuned", "rust", "blood", "stdb"]
def key(r): return (r["opt"], r["server"], r["n"], r.get("city", False), r.get("op"))
best = {key(r): r for r in R if r["kind"] == "best"}
reps = {}
for r in R:
    if r["kind"] == "repeat":
        reps.setdefault(key(r), []).append(r)
def fmt(v): return "–" if v is None else (str(int(v)) if v == int(v) else str(v))
for server in ["micro", "a1"]:
    for n, city in [(1000, False), (10000, False), (100000, False), (10000, True)]:
        print(f"\n## {server} n={n} city={city}: max req/s (ok repeats of 3)")
        for o in OPTS:
            cells = []
            for op in ["search", "pos", "mixed"]:
                b = best.get((o, server, n, city, op))
                cells.append("" if not b else f'{fmt(b["max_rate"])} ({b["ok_repeats"]})')
            if any(cells): print(o, *cells, sep=" | ")
        print(f"-- detail: op, p50/p95/p99 ms (median of repeats), spread of p95, cpu%, ram MB, write MB")
        for o in OPTS:
            for op in ["search", "pos", "mixed"]:
                rs = reps.get((o, server, n, city, op))
                if not rs: continue
                k = "pos" if op == "pos" else "search"
                m = lambda f: round(st.median(f(r) for r in rs), 1)
                p95 = [r[k]["p95"] for r in rs if k in r]
                extra = f' delivery p95 {m(lambda r: r["delivery"]["p95"])}' if "delivery" in rs[0] else ""
                print(o, op, f'rate {rs[0]["rate"]}', f'{m(lambda r: r[k]["p50"])}/{m(lambda r: r[k]["p95"])}/{m(lambda r: r[k]["p99"])}',
                      f'[{min(p95)}-{max(p95)}]', f'cpu {m(lambda r: r["cpu_pct"])} ram {m(lambda r: r["ram_mb"])} wr {m(lambda r: r["write_mb"])} err {sum(r["errors"] for r in rs)}{extra}')
print("\n## start: cold start s / RAM MB (median)")
for o in OPTS:
    for server in ["micro", "a1"]:
        s = [r for r in R if r["kind"] == "start" and r["opt"] == o and r["server"] == server and r["n"] == 10000 and not r["city"]]
        if s: print(o, server, round(st.median(r["cold_start_s"] for r in s), 1), round(st.median(r["ram_mb"] for r in s)))
