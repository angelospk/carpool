# Carpool pilot capacity and expansion plan

## Decision

The prototype and the pilot run on a **separate VPS with 2 vCPU and 4 GB RAM**.
It must not share a machine with Vaultwarden. The current Oracle VM (1 GB RAM)
remains a small existing environment and is not the target for the pilot.

We keep one Go API, one PostgreSQL/PostGIS database and the existing OSRM
process. We do not add sharding, Kubernetes or Cloudflare Containers in the MVP.

## Pilot limits

These limits protect users and tell us when to expand.

| Signal | Green | Action |
|---|---:|---|
| RAM | below 75% for 15 minutes | investigate at 75%, add capacity at 85% |
| CPU | below 70% for 15 minutes | investigate at 70%, add capacity at 85% |
| Search p95 | below 250 ms | investigate above 250 ms, expand above 500 ms |
| Errors | below 1% | stop rollout and investigate above 2% |
| Database connections | below 70% of pool | reduce pool or add read capacity before saturation |

The first expansion target is **two stateless Go API VPS nodes** behind the
edge. The database stays single-writer. We move notifications and OSRM to
separate nodes only when their own measurements require it. A read replica is
the next database step. Sharding is outside the pilot plan.

## Monitoring and response

For the pilot we use a small monitor, not a large monitoring stack.

- `/v1/readyz` checks service health.
- Caddy and API logs record status, latency and request ID.
- A timer records RAM, CPU, disk, database connections and search p95.
- The monitor sends one signed webhook when a limit stays red for 15 minutes.
- The webhook creates a discussion thread with the measurements and the next
  checklist. It never changes production by itself.

The thread should produce a report, a backup check and a proposed change. A
human approves the VPS or replica change. Before the change, take a database
backup and save the current image tag. After the change, run readiness, smoke
and load checks. If they fail, restore the previous image or remove the new
node.

## Expansion checklist

1. Confirm the limit with five more minutes of measurements.
2. Check disk, backups and database connections.
3. Add the smallest required resource, starting with a second API node.
4. Run smoke and load checks.
5. Keep the change for one day and compare the same signals.
6. Record the result in this file.

The webhook is an early warning and planning tool. It is not an automatic
scaling system. That keeps cost and failure risk low while leaving a clear path
to more VPS nodes later.
