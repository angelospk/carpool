# Routing benchmark results

Run UTC: `2026-12-29T08:27:37Z`
Repeats per scenario: `2`. Pause: `1.1` s.

The repository values are a recorded OSRM baseline. They are not independent ground truth.
Public endpoints are comparison targets only and must not be used as the production backend.

| Engine | Scenario | OK | p50 latency (s) | Distance km | Duration min | Δ distance vs repo OSRM | Δ duration vs repo OSRM |
|---|---|---:|---:|---:|---:|---:|---:|
| osrm | alex-kavala | 2/2 | 0.233 | 148.912 | 107.572 | 42.910% | n/a |
| osrm | alex-komotini | 2/2 | 0.318 | 57.882 | 45.852 | -0.717% | n/a |
| osrm | alex-orestiada | 2/2 | 0.235 | 114.491 | 89.262 | 0.080% | n/a |
| osrm | alex-xanthi | 2/2 | 0.233 | 102.782 | 75.727 | 2.885% | n/a |
| valhalla | alex-kavala | 2/2 | 0.306 | 149.734 | 95.784 | 43.699% | n/a |
| valhalla | alex-komotini | 2/2 | 0.288 | 57.903 | 44.311 | -0.681% | n/a |
| valhalla | alex-orestiada | 2/2 | 0.314 | 114.568 | 91.438 | 0.147% | n/a |
| valhalla | alex-xanthi | 2/2 | 0.283 | 102.748 | 70.277 | 2.851% | n/a |
