#!/usr/bin/env python3
"""Measure route responses from configurable OSRM and Valhalla endpoints.

This is a small, polite benchmark for comparison only. It does not claim that
the public endpoints are suitable for production. The default pause is above
one second so a run stays within the public demo's fair-use guidance.

Examples:
  python3 scripts/routing-benchmark.py
  python3 scripts/routing-benchmark.py --osrm-url http://127.0.0.1:5000 \
      --valhalla-url http://127.0.0.1:8002 --repeats 5

The input scenarios and the expected OSRM values come from the repository's
Evros corridor notes. They are a baseline, not independent ground truth.
"""

from __future__ import annotations

import argparse
import csv
import json
import pathlib
import statistics
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_SCENARIOS = ROOT / "docs/routing-benchmarks/scenarios.csv"
DEFAULT_OUT = ROOT / "docs/routing-benchmarks"
USER_AGENT = "carpool-routing-benchmark/1.0 (research; contact: repo maintainer)"


def read_scenarios(path: pathlib.Path) -> list[dict]:
    with path.open(newline="", encoding="utf-8") as fh:
        return list(csv.DictReader(fh))


def request_json(url: str, timeout: float) -> tuple[dict | None, float, str | None]:
    started = time.perf_counter()
    try:
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=timeout) as response:
            body = response.read()
        elapsed = time.perf_counter() - started
        return json.loads(body), elapsed, None
    except (OSError, ValueError, urllib.error.URLError, urllib.error.HTTPError) as exc:
        return None, time.perf_counter() - started, f"{type(exc).__name__}: {exc}"


def osrm_url(base: str, row: dict) -> str:
    coords = f"{row['from_lon']},{row['from_lat']};{row['to_lon']},{row['to_lat']}"
    return f"{base.rstrip('/')}/route/v1/driving/{coords}?overview=false&steps=false&alternatives=false"


def valhalla_url(base: str, row: dict) -> str:
    payload = {
        "locations": [
            {"lat": float(row["from_lat"]), "lon": float(row["from_lon"]), "type": "break"},
            {"lat": float(row["to_lat"]), "lon": float(row["to_lon"]), "type": "break"},
        ],
        "costing": "auto",
        "units": "kilometers",
        "directions_options": {"units": "kilometers"},
    }
    query = urllib.parse.urlencode({"json": json.dumps(payload, separators=(",", ":"))})
    return f"{base.rstrip('/')}/route?{query}"


def parse_response(engine: str, body: dict) -> tuple[float, float] | None:
    if engine == "osrm":
        if body.get("code") != "Ok" or not body.get("routes"):
            return None
        route = body["routes"][0]
        return float(route["distance"]) / 1000.0, float(route["duration"]) / 60.0
    trip = body.get("trip")
    if not trip:
        return None
    summary = trip.get("summary", {})
    if "length" not in summary or "time" not in summary:
        return None
    return float(summary["length"]), float(summary["time"]) / 60.0


def percentile(values: list[float], p: float) -> float | None:
    if not values:
        return None
    values = sorted(values)
    if len(values) == 1:
        return values[0]
    position = (len(values) - 1) * p
    low, high = int(position), min(int(position) + 1, len(values) - 1)
    return values[low] + (values[high] - values[low]) * (position - low)


def number(value: float | None) -> str:
    return "" if value is None else f"{value:.3f}"


def percent(value: float | None) -> str:
    return "n/a" if value is None else f"{value:.3f}%"


def run_engine(engine: str, base: str, scenarios: list[dict], repeats: int, pause: float, timeout: float) -> list[dict]:
    rows: list[dict] = []
    make_url = osrm_url if engine == "osrm" else valhalla_url
    for scenario in scenarios:
        for repeat in range(1, repeats + 1):
            url = make_url(base, scenario)
            body, latency, error = request_json(url, timeout)
            parsed = parse_response(engine, body) if body else None
            expected_km = float(scenario["expected_osrm_km"])
            expected_min = float(scenario["expected_osrm_min"]) if scenario.get("expected_osrm_min") else None
            rows.append(
                {
                    "engine": engine,
                    "scenario": scenario["id"],
                    "repeat": repeat,
                    "ok": bool(parsed),
                    "latency_s": latency,
                    "distance_km": parsed[0] if parsed else None,
                    "duration_min": parsed[1] if parsed else None,
                    "distance_delta_pct_vs_repo_osrm": ((parsed[0] / expected_km) - 1) * 100 if parsed else None,
                    "duration_delta_pct_vs_repo_osrm": ((parsed[1] / expected_min) - 1) * 100 if parsed and expected_min else None,
                    "error": error or (None if parsed else "response did not contain a route"),
                }
            )
            if pause:
                time.sleep(pause)
    return rows


def write_outputs(out_dir: pathlib.Path, metadata: dict, rows: list[dict]) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "routing-results.json").write_text(
        json.dumps({"metadata": metadata, "rows": rows}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    fields = list(rows[0]) if rows else ["engine", "scenario"]
    with (out_dir / "routing-results.csv").open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)

    lines = [
        "# Routing benchmark results",
        "",
        f"Run UTC: `{metadata['run_utc']}`",
        f"Repeats per scenario: `{metadata['repeats']}`. Pause: `{metadata['pause_seconds']}` s.",
        "",
        "The repository values are a recorded OSRM baseline. They are not independent ground truth.",
        "Public endpoints are comparison targets only and must not be used as the production backend.",
        "",
        "| Engine | Scenario | OK | p50 latency (s) | Distance km | Duration min | Δ distance vs repo OSRM | Δ duration vs repo OSRM |",
        "|---|---|---:|---:|---:|---:|---:|---:|",
    ]
    for engine in sorted({r["engine"] for r in rows}):
        for scenario in sorted({r["scenario"] for r in rows if r["engine"] == engine}):
            group = [r for r in rows if r["engine"] == engine and r["scenario"] == scenario]
            good = [r for r in group if r["ok"]]
            latencies = [r["latency_s"] for r in group]
            distance = statistics.median([r["distance_km"] for r in good]) if good else None
            duration = statistics.median([r["duration_min"] for r in good]) if good else None
            ddelta = statistics.median([r["distance_delta_pct_vs_repo_osrm"] for r in good]) if good else None
            duration_deltas = [r["duration_delta_pct_vs_repo_osrm"] for r in good if r["duration_delta_pct_vs_repo_osrm"] is not None]
            tdelta = statistics.median(duration_deltas) if duration_deltas else None
            lines.append(
                f"| {engine} | {scenario} | {len(good)}/{len(group)} | {number(percentile(latencies, .5))} | "
                f"{number(distance)} | {number(duration)} | {percent(ddelta)} | {percent(tdelta)} |"
            )
    (out_dir / "routing-results.md").write_text("\n".join(lines) + "\n", encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--scenarios", type=pathlib.Path, default=DEFAULT_SCENARIOS)
    parser.add_argument("--out-dir", type=pathlib.Path, default=DEFAULT_OUT)
    parser.add_argument("--osrm-url", default="https://router.project-osrm.org")
    parser.add_argument("--valhalla-url", default="https://valhalla1.openstreetmap.de")
    parser.add_argument("--engines", default="osrm,valhalla", help="comma-separated engines to run")
    parser.add_argument("--repeats", type=int, default=2)
    parser.add_argument("--pause", type=float, default=1.1)
    parser.add_argument("--timeout", type=float, default=30)
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("--repeats must be at least 1")
    scenarios = read_scenarios(args.scenarios)
    if not scenarios:
        parser.error("scenario file is empty")

    engines = [name.strip().lower() for name in args.engines.split(",") if name.strip()]
    unknown = set(engines) - {"osrm", "valhalla"}
    if unknown:
        parser.error("unknown engine(s): " + ", ".join(sorted(unknown)))
    rows = []
    if "osrm" in engines:
        rows += run_engine("osrm", args.osrm_url, scenarios, args.repeats, args.pause, args.timeout)
    if "valhalla" in engines:
        rows += run_engine("valhalla", args.valhalla_url, scenarios, args.repeats, args.pause, args.timeout)
    metadata = {
        "run_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "engine_urls": {name: url for name, url in (("osrm", args.osrm_url), ("valhalla", args.valhalla_url)) if name in engines},
        "engines": engines,
        "repeats": args.repeats,
        "pause_seconds": args.pause,
        "timeout_seconds": args.timeout,
        "scenario_file": str(args.scenarios),
    }
    write_outputs(args.out_dir, metadata, rows)
    print(json.dumps({"metadata": metadata, "rows": len(rows)}, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
