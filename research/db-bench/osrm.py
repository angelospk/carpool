#!/usr/bin/env python3
"""CPU cost of one OSRM route, the call the app makes twice per candidate."""
import json, random, sys, time, urllib.request
import run

DATA = sys.argv[1]
EXTRACT = sys.argv[2] if len(sys.argv) > 2 else "evros-buffered"
N = "dbbench-osrm"
run.sh("docker", "rm", "-f", N, check=False)
cid = run.sh("docker", "run", "-d", "--name", N, "--cpuset-cpus", "0", "--cpus", "1", "-p", "127.0.0.1:55682:5000",
             "-v", f"{DATA}:/data:ro", "ghcr.io/project-osrm/osrm-backend:latest",
             "osrm-routed", "--algorithm", "mld", f"/data/{EXTRACT}.osrm").strip()
try:
    d = f"/sys/fs/cgroup/system.slice/docker-{cid}.scope"
    usec = lambda: int(dict(l.split() for l in open(f"{d}/cpu.stat"))["usage_usec"])
    r = random.Random(42)
    def pt():  # Alexandroupoli to Orestiada
        return f"{r.uniform(25.85, 26.55):.5f},{r.uniform(40.85, 41.50):.5f}"
    def route():
        urllib.request.urlopen(f"http://127.0.0.1:55682/route/v1/driving/{pt()};{pt()};{pt()};{pt()}?overview=false", timeout=5).read()
    for _ in range(300):
        try:
            route(); break
        except urllib.error.HTTPError:
            break
        except Exception:
            time.sleep(0.2)
    def one():
        try:
            route(); return 1
        except urllib.error.HTTPError:
            return 0
    for _ in range(200): one()
    a, t, ok = usec(), time.time(), 0
    for _ in range(2000): ok += one()
    run.record(kind="osrm", extract=EXTRACT, calls=2000, ok=ok, cpu_ms_per_call=round((usec() - a) / 2000 / 1000, 2),
               wall_ms_per_call=round((time.time() - t) / 2, 2),
               ram_mb=round(int(open(f"{d}/memory.current").read()) / 1e6))
finally:
    run.sh("docker", "rm", "-f", N, check=False)
