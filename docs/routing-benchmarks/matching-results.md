# Matching route-vs-table benchmark

Run UTC: `2026-12-29T08:35:28Z`
OSRM: `http://127.0.0.1:5000`

This compares the current exact insertion fan-out with a table pre-filter.
The table is not a booking authority. Re-route the selected order before booking.

| Measure | Result |
|---|---:|
| Candidate insertion orders | 6 |
| Current route calls per batch | 8 |
| Table calls per batch | 1 |
| Route request p50 / p95 | 6.07 / 8.41 ms |
| 8 route calls p50 / p95 | 49.24 / 58.13 ms |
| Table request p50 / p95 | 15.44 / 18.68 ms |
| Same best insertion order | 100% |
| Best duration gap p50 / p95 | 387.4 / 387.4 s |

The fixture uses six points along the Alexandroupoli–Komotini corridor.
