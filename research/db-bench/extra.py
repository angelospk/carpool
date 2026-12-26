#!/usr/bin/env python3
"""Tests that are not about request rate. Uses the containers from run.py.

  extra.py kill OPT N        acknowledged seats must survive `docker kill` (SIGKILL)
  extra.py idle OPT SERVER N CONNS   RAM for open live connections
  extra.py backup OPT N      back up, restore elsewhere, ask for the acked seats again
"""
import json, subprocess, sys, time

import run

def lines_of(p):
    return [l for l in p.splitlines() if "|" in l]

def acked(srv, dur):
    """Starts accepting seats in the background; returns the process."""
    return subprocess.Popen(["taskset", "-c", run.LOADSET, "bin/load", "acked", *run.args_for(srv), "-dur", f"{dur}s"],
                            stdout=subprocess.PIPE, text=True)

def reaccept(srv, pairs):
    out = subprocess.run(["taskset", "-c", run.LOADSET, "bin/load", "reaccept", *run.args_for(srv)],
                         input="\n".join(pairs) + "\n", capture_output=True, text=True, check=True).stdout
    return json.loads(out.strip().splitlines()[-1])

def restart(srv):
    run.sh("docker", "start", run.NAME)
    srv.wait(*(["/v1/database/dbbench/schema?version=9"] if srv.opt == "stdb" else []))

def psql(sql, db="postgres"):
    return run.sh("docker", "exec", "-i", run.NAME, "psql", "-U", "postgres", "-d", db, "-Atc", sql).strip()

def in_db(pairs, db="postgres"):
    have = set(psql("SELECT occurrence_id::text || '|' || passenger_id::text FROM bookings WHERE status='confirmed'", db).splitlines())
    return sum(p not in have for p in pairs)

def kill(srv):
    srv.start()
    load = acked(srv, 30)
    # micro does a few accepts a second, a1 hundreds: give both enough to lose
    time.sleep(2 if srv.server == "a1" else 10)
    run.sh("docker", "kill", "-s", "KILL", run.NAME)
    pairs = lines_of(load.communicate()[0])
    t = time.time()
    restart(srv)
    r = dict(acked=len(pairs), recovery_s=round(time.time() - t, 1), lost_asked_again=reaccept(srv, pairs[:500])["lost"])
    if srv.opt != "stdb":
        r["lost_in_db"] = in_db(pairs)
    return r

def idle(srv, conns):
    srv.start()
    time.sleep(3)
    before = srv.stats()
    p = subprocess.Popen(["taskset", "-c", run.LOADSET, "bin/load", "idle", *run.args_for(srv), "-conns", str(conns), "-dur", "20s"],
                         stdout=subprocess.PIPE, text=True)
    opened = json.loads(p.stdout.readline())["open"]
    time.sleep(10)
    a = srv.stats()
    time.sleep(5)
    b = srv.stats()
    p.wait()
    mb = lambda s: round((s["anon"] + s["shmem"]) / 1e6, 1)
    return dict(conns=conns, open=opened, ram_mb_before=mb(before), ram_mb_open=mb(b),
                idle_cpu_pct=round((b["cpu_usec"] - a["cpu_usec"]) / 1e4 / 5, 2), oom=b["oom"])

def backup(srv):
    srv.start()
    pairs = lines_of(acked(srv, 3).communicate()[0])[:300]
    if srv.opt != "stdb":
        t = time.time()
        run.sh("docker", "exec", run.NAME, "pg_dump", "-U", "postgres", "-Fc", "-f", "/tmp/b.dump", "postgres")
        dump_s = round(time.time() - t, 1)
        size = int(run.sh("docker", "exec", run.NAME, "stat", "-c", "%s", "/tmp/b.dump"))
        run.sh("docker", "exec", run.NAME, "createdb", "-U", "postgres", "restored")
        t = time.time()
        run.sh("docker", "exec", run.NAME, "pg_restore", "-U", "postgres", "-d", "restored", "--exit-on-error", "/tmp/b.dump")
        return dict(method="pg_dump -Fc / pg_restore", acked=len(pairs), lost=in_db(pairs, "restored"),
                    backup_s=dump_s, restore_s=round(time.time() - t, 1), backup_mb=round(size / 1e6, 1))
    # SpacetimeDB documents no online backup tool: stop it and copy the data directory.
    t = time.time()
    run.sh("docker", "stop", "-t", "60", run.NAME)
    copy = ["docker", "run", "--rm", "-u", "0", "--entrypoint", "sh", "-v", f"{run.RUNVOL}:/d", "-v", "dbbench-bak:/b", run.STDB, "-c"]
    run.sh(*copy, "cp -a /d/. /b/")
    down_s = round(time.time() - t, 1)
    run.sh(*copy, "rm -rf /d/* /d/.[!.]*; cp -a /b/. /d/")
    size = int(run.sh(*copy, "du -sm /b").split()[0])
    restart(srv)
    r = reaccept(srv, pairs)
    run.sh("docker", "volume", "rm", "-f", "dbbench-bak")
    return dict(method="stop, copy data dir, restore into wiped volume", acked=len(pairs), lost=r["lost"], errors=r["errors"], downtime_s=down_s, backup_mb=size)

if __name__ == "__main__":
    cmd, opt = sys.argv[1], sys.argv[2]
    server, n = (sys.argv[3], int(sys.argv[4])) if cmd == "idle" else ("a1", int(sys.argv[3]))
    if cmd == "kill" and len(sys.argv) > 4:
        server = sys.argv[4]
    srv = run.Server(opt, server, n, False)
    try:
        r = idle(srv, int(sys.argv[5])) if cmd == "idle" else {"kill": kill, "backup": backup}[cmd](srv)
        run.record(kind=cmd, opt=opt, server=server, n=n, **r)
    finally:
        srv.stop()
