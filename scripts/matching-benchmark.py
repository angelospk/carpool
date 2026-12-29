#!/usr/bin/env python3
"""Compare the current insertion fan-out with one OSRM table request.

This is a measurement aid for the two-party matching cap. It does not change
the matcher. Run it against the local OSRM sidecar, for example:

  python3 scripts/matching-benchmark.py --osrm-url http://127.0.0.1:5000

The table result is a ranking pre-filter. A final route call is still needed
before booking because OSRM route semantics and stored geometry remain the
authority.
"""

from __future__ import annotations

import argparse
import json
import pathlib
import statistics
import time
import urllib.request


ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "docs/routing-benchmarks/matching-results.json"
UA = "carpool-matching-benchmark/1.0 (research; contact: repo maintainer)"

# A corridor-shaped fixture based on the repository's real Evros coordinates.
POINTS = {
    "origin": (25.8743, 40.8476),
    "old_pickup": (25.82, 40.85),
    "old_dropoff": (25.70, 40.92),
    "new_pickup": (25.62, 40.97),
    "new_dropoff": (25.5288, 41.0172),
    "destination": (25.4048, 41.1224),
}
BASE_STOPS = ["old_pickup", "old_dropoff"]
NEW_STOPS = ["new_pickup", "new_dropoff"]


def get_json(url: str, timeout: float) -> tuple[dict, float]:
    started = time.perf_counter()
    request = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        body = response.read()
    return json.loads(body), time.perf_counter() - started


def coords(names: list[str]) -> str:
    return ";".join(f"{POINTS[name][0]},{POINTS[name][1]}" for name in names)


def route_url(base: str, names: list[str], continue_straight: str) -> str:
    # Match geo.OSRM.Route, which asks for the full shape and steps so ferry
    # legs can be detected and stored routes can be drawn.
    radiuses = ";".join(["20000"] * len(names))
    query = f"overview=full&geometries=polyline6&steps=true&radiuses={radiuses}"
    if continue_straight != "default":
        query += f"&continue_straight={continue_straight}"
    return f"{base.rstrip('/')}/route/v1/driving/{coords(names)}?{query}"


def table_url(base: str, names: list[str]) -> str:
    radiuses = ";".join(["20000"] * len(names))
    return f"{base.rstrip('/')}/table/v1/driving/{coords(names)}?annotations=duration,distance&radiuses={radiuses}"


def candidates() -> list[list[str]]:
    out = []
    for i in range(len(BASE_STOPS) + 1):
        for j in range(i, len(BASE_STOPS) + 1):
            stops = BASE_STOPS[:i] + [NEW_STOPS[0]] + BASE_STOPS[i:j] + [NEW_STOPS[1]] + BASE_STOPS[j:]
            out.append(["origin"] + stops + ["destination"])
    return out


def route_minutes(body: dict) -> float:
    return float(body["routes"][0]["duration"]) / 60


def table_minutes(body: dict, order: list[str], table_names: list[str]) -> float | None:
    durations = body["durations"]
    indices = [table_names.index(name) for name in order]
    legs = [durations[a][b] for a, b in zip(indices, indices[1:])]
    if any(leg is None for leg in legs):
        return None
    return sum(float(leg) for leg in legs) / 60


def percentile(values: list[float], p: float) -> float:
    values = sorted(values)
    pos = (len(values) - 1) * p
    lo, hi = int(pos), min(int(pos) + 1, len(values) - 1)
    return values[lo] + (values[hi] - values[lo]) * (pos - lo)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--osrm-url", default="http://127.0.0.1:5000")
    parser.add_argument("--out", type=pathlib.Path, default=DEFAULT_OUT)
    parser.add_argument("--repeats", type=int, default=30)
    parser.add_argument("--timeout", type=float, default=30)
    parser.add_argument("--continue-straight", choices=("default", "true", "false"), default="default")
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("--repeats must be at least 1")

    orders = candidates()
    table_names = list(POINTS)
    route_latencies: list[float] = []
    route_batch_latencies: list[float] = []
    table_latencies: list[float] = []
    route_winners: list[float] = []
    table_winners: list[float] = []
    route_table_same = 0
    route_table_gap: list[float] = []
    route_call_count = 2 + len(orders)  # own route + current itinerary + trial orders

    for _ in range(args.repeats):
        route_times = []
        batch_started = time.perf_counter()
        for order in [["origin", "destination"], ["origin"] + BASE_STOPS + ["destination"]] + orders:
            body, elapsed = get_json(route_url(args.osrm_url, order, args.continue_straight), args.timeout)
            if body.get("code") != "Ok" or not body.get("routes"):
                raise RuntimeError(f"OSRM returned no route for {order}: {body}")
            route_latencies.append(elapsed)
            route_times.append(route_minutes(body))
        route_batch_latencies.append(time.perf_counter() - batch_started)
        route_winner = min(route_times[2:])
        route_winners.append(route_winner)

        table_body, elapsed = get_json(table_url(args.osrm_url, table_names), args.timeout)
        if table_body.get("code") != "Ok" or not table_body.get("durations"):
            raise RuntimeError(f"OSRM returned no table: {table_body}")
        table_latencies.append(elapsed)
        values = [table_minutes(table_body, order, table_names) for order in orders]
        available = [(index, value) for index, value in enumerate(values) if value is not None]
        if not available:
            raise RuntimeError("OSRM table has no complete candidate order")
        table_winner = min(value for _, value in available)
        table_winners.append(table_winner)
        route_best_index = route_times[2:].index(route_winner)
        table_best_index = next(index for index, value in available if value == table_winner)
        route_table_same += route_best_index == table_best_index
        route_table_gap.append(abs(route_winner - table_winner) * 60)

    result = {
        "run_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "osrm_url": args.osrm_url,
        "continue_straight": args.continue_straight,
        "repeats": args.repeats,
        "candidate_orders": len(orders),
        "current_route_calls_per_batch": route_call_count,
        "table_calls_per_batch": 1,
        "route_latency_p50_ms": percentile([x * 1000 for x in route_latencies], .5),
        "route_latency_p95_ms": percentile([x * 1000 for x in route_latencies], .95),
        "route_batch_latency_p50_ms": percentile([x * 1000 for x in route_batch_latencies], .5),
        "route_batch_latency_p95_ms": percentile([x * 1000 for x in route_batch_latencies], .95),
        "table_latency_p50_ms": percentile([x * 1000 for x in table_latencies], .5),
        "table_latency_p95_ms": percentile([x * 1000 for x in table_latencies], .95),
        "best_order_agreement": route_table_same / args.repeats,
        "best_duration_gap_p50_seconds": statistics.median(route_table_gap),
        "best_duration_gap_p95_seconds": percentile(route_table_gap, .95),
        "points": POINTS,
        "orders": orders,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    md = args.out.with_suffix(".md")
    md.write_text(
        "\n".join([
            "# Matching route-vs-table benchmark", "",
            f"Run UTC: `{result['run_utc']}`", f"OSRM: `{args.osrm_url}`",
            "", "This compares the current exact insertion fan-out with a table pre-filter.",
            "The table is not a booking authority. Re-route the selected order before booking.", "",
            "| Measure | Result |", "|---|---:|",
            f"| Candidate insertion orders | {len(orders)} |",
            f"| Current route calls per batch | {route_call_count} |",
            "| Table calls per batch | 1 |",
            f"| Route request p50 / p95 | {result['route_latency_p50_ms']:.2f} / {result['route_latency_p95_ms']:.2f} ms |",
            f"| {route_call_count} route calls p50 / p95 | {result['route_batch_latency_p50_ms']:.2f} / {result['route_batch_latency_p95_ms']:.2f} ms |",
            f"| Table request p50 / p95 | {result['table_latency_p50_ms']:.2f} / {result['table_latency_p95_ms']:.2f} ms |",
            f"| Same best insertion order | {result['best_order_agreement']:.0%} |",
            f"| Best duration gap p50 / p95 | {result['best_duration_gap_p50_seconds']:.1f} / {result['best_duration_gap_p95_seconds']:.1f} s |",
            "", "The fixture uses six points along the Alexandroupoli–Komotini corridor.",
        ]) + "\n", encoding="utf-8")
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
