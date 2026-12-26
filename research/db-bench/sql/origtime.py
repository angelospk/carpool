#!/usr/bin/env python3
"""Times the app's own search query (no bench additions) against the fixed
rewrite, on each data size, in a 2 CPU container. Run from research/db-bench."""
import json, subprocess, sys, time
sys.path.insert(0, ".")
import run

TYPES = "geography,geography,timestamptz,timestamptz,int,float8,uuid,int,luggage_size,int,uuid,uuid,timestamptz"

def args(n):
    for a, b, km in [("25.874 40.845", "26.529 41.503", 92), ("25.404 41.122", "24.886 41.134", 44), ("26.529 41.503", "26.494 41.348", 18)]:
        yield (f"'SRID=4326;POINT({a})','SRID=4326;POINT({b})','2027-01-05 06:30Z','2027-01-05 08:30Z',1,{km},"
               f"'00000001-0000-4000-8000-{n // 2:012d}',20,'cabin',1,NULL,NULL,'2027-01-02Z'")

for n in [1000, 10000]:
    for name in ["gross_app", "gross_app_fixed"]:
        subprocess.run(["docker", "rm", "-f", "dbbench-srv"], capture_output=True)
        subprocess.run(["docker", "volume", "rm", "-f", "dbbench-run"], capture_output=True)
        run.sh("docker", "run", "--rm", "-v", f"dbbench-tmpl-{n}:/from:ro", "-v", "dbbench-run:/to", "--entrypoint", "cp", run.PG, "-a", "/from/.", "/to/")
        run.sh("docker", "run", "-d", "--name", "dbbench-srv", "--cpus", "2", "--memory", "8g", "-v", "dbbench-run:/var/lib/postgresql/data", run.PG)
        time.sleep(5)
        sql = f"PREPARE s({TYPES}) AS {open(f'sql/{name}.sql').read()};\nSET statement_timeout='120s';\n"
        if name.endswith("fixed"):
            sql += "SET jit=off;\n"
        sql += "".join(f"EXPLAIN (ANALYZE, SUMMARY, COSTS OFF, TIMING OFF) EXECUTE s({a});\n" for a in args(n))
        p = subprocess.run(["docker", "exec", "-i", "dbbench-srv", "psql", "-U", "postgres"], input=sql, text=True, capture_output=True)
        times = [float(l.split()[2]) for l in p.stdout.splitlines() if "Execution Time" in l]
        run.record(kind="app_sql", n=n, query=name, ms=times, timeouts=p.stderr.count("statement timeout"), other_errors=p.stderr.count("ERROR") - p.stderr.count("statement timeout"))
subprocess.run(["docker", "rm", "-f", "dbbench-srv"], capture_output=True)
