# Routing benchmark results

Run UTC: `2026-12-29T08:27:38Z`
Repeats per scenario: `3`. Pause: `0.1` s.

The repository values are a recorded OSRM baseline. They are not independent ground truth.
Public endpoints are comparison targets only and must not be used as the production backend.

| Engine | Scenario | OK | p50 latency (s) | Distance km | Duration min | Δ distance vs repo OSRM | Δ duration vs repo OSRM |
|---|---|---:|---:|---:|---:|---:|---:|
| osrm | alex-kavala | 3/3 | 0.004 | 148.912 | 107.490 | 42.910% | n/a |
| osrm | alex-komotini | 3/3 | 0.004 | 57.882 | 45.570 | -0.717% | n/a |
| osrm | alex-orestiada | 3/3 | 0.004 | 114.493 | 89.107 | 0.081% | n/a |
| osrm | alex-xanthi | 3/3 | 0.004 | 102.782 | 75.622 | 2.885% | n/a |
