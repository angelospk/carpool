#!/usr/bin/env python3
"""Small host monitor for the Carpool pilot.

The monitor has no third-party dependencies. It samples host resources and the
API readiness endpoint, keeps only alert state on disk, and sends a signed JSON
event to a configured webhook after a limit stays red for the grace period.
The receiver is responsible for opening a discussion thread. This process
never changes production by itself.
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import os
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def env_float(name: str, default: float) -> float:
    try:
        return float(os.environ.get(name, default))
    except ValueError as exc:
        raise SystemExit(f"{name} must be a number") from exc


def env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except ValueError as exc:
        raise SystemExit(f"{name} must be an integer") from exc


@dataclass(frozen=True)
class Config:
    api_url: str = os.environ.get("CARPOOL_API_URL", "http://127.0.0.1:8187/v1/readyz")
    webhook_url: str = os.environ.get("CARPOOL_MONITOR_WEBHOOK_URL", "")
    webhook_secret: str = os.environ.get("CARPOOL_MONITOR_WEBHOOK_SECRET", "")
    state_file: Path = Path(os.environ.get("CARPOOL_MONITOR_STATE", "/var/lib/carpool-monitor/state.json"))
    grace_seconds: int = env_int("CARPOOL_MONITOR_GRACE_SECONDS", 900)
    cooldown_seconds: int = env_int("CARPOOL_MONITOR_COOLDOWN_SECONDS", 3600)
    interval_seconds: int = env_int("CARPOOL_MONITOR_INTERVAL_SECONDS", 60)
    ram_limit: float = env_float("CARPOOL_MONITOR_RAM_LIMIT", 0.75)
    cpu_limit: float = env_float("CARPOOL_MONITOR_CPU_LIMIT", 0.70)
    disk_limit: float = env_float("CARPOOL_MONITOR_DISK_LIMIT", 0.85)
    db_limit: float = env_float("CARPOOL_MONITOR_DB_LIMIT", 0.70)
    db_pool_size: int = env_int("CARPOOL_MONITOR_DB_POOL_SIZE", 20)
    db_connections_file: str = os.environ.get("CARPOOL_MONITOR_DB_CONNECTIONS_FILE", "")
    db_container: str = os.environ.get("CARPOOL_MONITOR_DB_CONTAINER", "carpool-db-1")
    search_p95_file: str = os.environ.get("CARPOOL_MONITOR_SEARCH_P95_FILE", "")
    search_p95_limit_ms: float = env_float("CARPOOL_MONITOR_SEARCH_P95_LIMIT_MS", 250)
    disk_path: str = os.environ.get("CARPOOL_MONITOR_DISK_PATH", "/opt/carpool")


def read_cpu() -> tuple[int, int]:
    fields = Path("/proc/stat").read_text().splitlines()[0].split()[1:]
    values = [int(value) for value in fields]
    idle = values[3] + (values[4] if len(values) > 4 else 0)
    return sum(values), idle


def cpu_percent(wait: float) -> float:
    total_a, idle_a = read_cpu()
    time.sleep(wait)
    total_b, idle_b = read_cpu()
    total = total_b - total_a
    return 0.0 if total <= 0 else (1 - (idle_b - idle_a) / total) * 100


def ram_percent() -> float:
    values: dict[str, int] = {}
    for line in Path("/proc/meminfo").read_text().splitlines():
        key, value = line.split(":", 1)
        values[key] = int(value.strip().split()[0])
    total = values["MemTotal"]
    available = values.get("MemAvailable", values["MemFree"])
    return (total - available) / total * 100


def readiness(url: str) -> tuple[bool, str]:
    try:
        with urllib.request.urlopen(url, timeout=5) as response:
            return 200 <= response.status < 300, f"HTTP {response.status}"
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        return False, str(exc)


def number_file(path: str) -> float | None:
    if not path:
        return None


def db_connections(config: Config) -> float | None:
    value = number_file(config.db_connections_file)
    if value is not None or not config.db_container:
        return value
    try:
        output = subprocess.check_output(
            ["docker", "exec", config.db_container, "psql", "-U", "carpool", "-d", "carpool", "-tAc",
             "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database()"],
            text=True, stderr=subprocess.DEVNULL, timeout=5,
        )
        return float(output.strip())
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    try:
        return float(Path(path).read_text().strip())
    except (OSError, ValueError):
        return None


def collect(config: Config) -> dict[str, Any]:
    disk = shutil.disk_usage(config.disk_path)
    metrics: dict[str, Any] = {
        "ram_percent": round(ram_percent(), 2),
        "cpu_percent": round(cpu_percent(min(config.interval_seconds, 5)), 2),
        "disk_percent": round(disk.used / disk.total * 100, 2),
        "host": socket.gethostname(),
    }
    ready, detail = readiness(config.api_url)
    metrics["ready"] = ready
    metrics["ready_detail"] = detail
    connections = db_connections(config)
    if connections is not None and config.db_pool_size > 0:
        metrics["db_connections"] = connections
        metrics["db_connections_percent"] = round(connections / config.db_pool_size * 100, 2)
    search_p95 = number_file(config.search_p95_file)
    if search_p95 is not None:
        metrics["search_p95_ms"] = round(search_p95, 2)
    return metrics


def breaches(metrics: dict[str, Any], config: Config) -> list[str]:
    result: list[str] = []
    checks = (
        ("ram", metrics["ram_percent"] >= config.ram_limit * 100, f"RAM {metrics['ram_percent']:.1f}% >= {config.ram_limit * 100:.0f}%"),
        ("cpu", metrics["cpu_percent"] >= config.cpu_limit * 100, f"CPU {metrics['cpu_percent']:.1f}% >= {config.cpu_limit * 100:.0f}%"),
        ("disk", metrics["disk_percent"] >= config.disk_limit * 100, f"disk {metrics['disk_percent']:.1f}% >= {config.disk_limit * 100:.0f}%"),
        ("ready", not metrics["ready"], f"API not ready: {metrics['ready_detail']}"),
    )
    for name, failed, message in checks:
        if failed:
            result.append(f"{name}: {message}")
    if "db_connections_percent" in metrics and metrics["db_connections_percent"] >= config.db_limit * 100:
        result.append(f"database connections {metrics['db_connections_percent']:.1f}% >= {config.db_limit * 100:.0f}%")
    if "search_p95_ms" in metrics and metrics["search_p95_ms"] > config.search_p95_limit_ms:
        result.append(f"search p95 {metrics['search_p95_ms']:.1f} ms > {config.search_p95_limit_ms:.0f} ms")
    return result


def load_state(path: Path) -> dict[str, Any]:
    try:
        return json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return {"started_at": None, "last_alert_at": None, "active": False}


def save_state(path: Path, state: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(state, sort_keys=True) + "\n")
    os.replace(temporary, path)


def send_webhook(config: Config, event: str, metrics: dict[str, Any], reasons: list[str]) -> None:
    if not config.webhook_url or not config.webhook_secret:
        raise RuntimeError("CARPOOL_MONITOR_WEBHOOK_URL and CARPOOL_MONITOR_WEBHOOK_SECRET are required")
    now = datetime.now(timezone.utc).isoformat()
    body = {
        "event": event,
        "source": "carpool-monitor",
        "timestamp": now,
        "title": "Carpool pilot capacity alert" if event == "alert" else "Carpool pilot recovered",
        "body": "\n".join(reasons) if reasons else "All monitored signals returned to green.",
        "thread": {
            "action": "open" if event == "alert" else "update",
            "title": "Carpool pilot capacity alert",
            "checklist": ["Confirm the limit with five more minutes of measurements", "Check backups and database connections", "Propose the smallest expansion", "Run smoke and load checks"],
        },
        "metrics": metrics,
    }
    encoded = json.dumps(body, separators=(",", ":")).encode()
    signature = hmac.new(config.webhook_secret.encode(), encoded, hashlib.sha256).hexdigest()
    request = urllib.request.Request(config.webhook_url, data=encoded, method="POST", headers={
        "Content-Type": "application/json",
        "User-Agent": "carpool-monitor/1",
        "X-Carpool-Signature": f"sha256={signature}",
    })
    with urllib.request.urlopen(request, timeout=10) as response:
        if response.status < 200 or response.status >= 300:
            raise RuntimeError(f"webhook returned HTTP {response.status}")


def check_once(config: Config, now: float | None = None) -> tuple[dict[str, Any], list[str], bool]:
    now = time.time() if now is None else now
    metrics = collect(config)
    reasons = breaches(metrics, config)
    state = load_state(config.state_file)
    if reasons:
        if state.get("started_at") is None:
            state["started_at"] = now
        if now - float(state["started_at"]) >= config.grace_seconds and not state.get("active", False):
            if state.get("last_alert_at") is None or now - float(state["last_alert_at"]) >= config.cooldown_seconds:
                send_webhook(config, "alert", metrics, reasons)
                state["last_alert_at"] = now
                state["active"] = True
    else:
        if state.get("active", False):
            send_webhook(config, "recovery", metrics, [])
        state = {"started_at": None, "last_alert_at": state.get("last_alert_at"), "active": False}
    save_state(config.state_file, state)
    return metrics, reasons, bool(state.get("active", False))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once", action="store_true", help="sample once instead of running forever")
    args = parser.parse_args()
    config = Config()
    while True:
        try:
            metrics, reasons, active = check_once(config)
            print(json.dumps({"metrics": metrics, "breaches": reasons, "alert_active": active}, sort_keys=True), flush=True)
        except Exception as exc:
            print(f"monitor error: {exc}", file=sys.stderr, flush=True)
            if args.once:
                return 1
        if args.once:
            return 0
        time.sleep(config.interval_seconds)


if __name__ == "__main__":
    raise SystemExit(main())
