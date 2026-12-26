#!/usr/bin/env python3
"""Runs one server option in a CPU/RAM-limited container and measures it.

  run.py prep  N [--city]
  run.py check OPT SERVER N [--city]
  run.py perf  OPT SERVER N [--city]      rate search + 3 repeats, per operation
  extra.py                                idle connections, kill -9, backup/restore

OPT: asis sqlfix tuned rust blood stdb.  SERVER: micro (0.125 CPU, 500 MB) or a1 (2 CPU, 8 GB).
Raw results are appended to results/raw.jsonl.
"""
import json, os, subprocess, sys, time, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE)
PG = "postgis/postgis:16-3.4"
SERVERS = {"micro": dict(cpus="0.125", mem="500m", swap="1g", set="0"),
           "a1": dict(cpus="2", mem="8g", swap="8g", set="0,1")}
LOADSET = "2,3"
NAME = os.environ.get("BENCH_NAME", "dbbench-srv")  # override to run a second server beside a perf run
RUNVOL = NAME.replace("-srv", "-run")
PORT = os.environ.get("BENCH_PORT", "55680")
URL = "http://127.0.0.1:" + PORT
STDB = "clockworklabs/spacetime:v2.19.0"
APPS = {"asis": ("srvgo", "asis"), "sqlfix": ("srvgo", "asis"), "tuned": ("srvgo", "tuned"), "rust": ("srvrust", "tuned"), "blood": ("srvblood", "tuned")}

def sh(*a, check=True, **kw):
    return subprocess.run(a, check=check, capture_output=True, text=True, **kw).stdout

def tag(n, city): return f"{n}{'c' if city else ''}"

def record(**kw):
    kw["at"] = time.strftime("%F %T")
    kw["host_load1"] = os.getloadavg()[0]
    os.makedirs("results", exist_ok=True)
    with open("results/raw.jsonl", "a") as f:
        f.write(json.dumps(kw) + "\n")
    print(json.dumps(kw), flush=True)

def quiet(limit=9.0):
    for _ in range(40):
        if os.getloadavg()[0] < limit:
            return
        time.sleep(15)

def load(*a, check=True):
    p = subprocess.run(["taskset", "-c", LOADSET, "bin/load", *a], capture_output=True, text=True)
    if p.returncode and check:
        sys.exit(p.stderr[-3000:])
    if p.stderr:
        print(p.stderr[:600], file=sys.stderr)
    return p.stdout

def pg_ready(name):
    while "PostgreSQL init process complete" not in subprocess.run(["docker", "logs", name], capture_output=True, text=True).stdout:
        time.sleep(1)
    while subprocess.run(["docker", "exec", name, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"], capture_output=True).returncode:
        time.sleep(1)

def prep(n, city):
    vol, name = f"dbbench-tmpl-{tag(n, city)}", "dbbench-prep"
    sh("docker", "rm", "-f", name, check=False)
    sh("docker", "volume", "rm", "-f", vol)
    sh("docker", "run", "-d", "--name", name, "-e", "POSTGRES_HOST_AUTH_METHOD=trust", "-v", f"{vol}:/var/lib/postgresql/data", PG)
    pg_ready(name)
    psql = ["docker", "exec", "-i", name, "psql", "-q", "-U", "postgres", "-v", "ON_ERROR_STOP=1"]
    mig = "../../internal/store/migrations"
    for f in sorted(os.listdir(mig)):
        sql = open(f"{mig}/{f}").read().split("-- +goose Down")[0]
        subprocess.run(psql + ["-1"], input=sql, text=True, check=True, capture_output=True)
    data = load("gen", "-n", str(n), *(["-city"] if city else []))
    subprocess.run(psql, input=data, text=True, check=True, capture_output=True)
    size = sh("docker", "exec", name, "psql", "-U", "postgres", "-Atc", "select pg_database_size('postgres'), (select count(*) from trip_occurrences)").strip()
    sh("docker", "stop", "-t", "60", name)
    sh("docker", "rm", name)
    record(kind="prep", n=n, city=city, db_bytes_and_trips=size)

def prep_stdb(n, city):
    vol, name = f"dbbench-stdb-{tag(n, city)}", "dbbench-prep"
    sh("docker", "rm", "-f", name, check=False)
    sh("docker", "volume", "rm", "-f", vol, check=False)
    sh("docker", "volume", "create", vol)
    sh("docker", "run", "--rm", "-u", "0", "-v", f"{vol}:/stdb", "--entrypoint", "chown", STDB, "1000:1000", "/stdb")
    sh("docker", "run", "-d", "--name", name, "-p", "127.0.0.1:55680:3000", "-v", f"{vol}:/stdb", "-v", f"{HERE}/work:/w:ro",
       STDB, "start", "--data-dir", "/stdb", "--listen-addr", "0.0.0.0:3000")
    for _ in range(100):
        try:
            urllib.request.urlopen(URL + "/v1/ping", timeout=1); break
        except Exception:
            time.sleep(0.2)
    sh("docker", "exec", name, "spacetime", "publish", "--anonymous", "--server", "http://127.0.0.1:3000",
       "--bin-path", "/w/stdb-target/wasm32-unknown-unknown/release/stdbmod.wasm", "dbbench")
    t = time.time()
    load("loadstdb", "-n", str(n), "-url", URL, "-backend", "stdb", *(["-city"] if city else []))
    secs = round(time.time() - t, 1)
    stats = sh("docker", "stats", "--no-stream", "--format", "{{.MemUsage}}", name).strip()
    size = sh("docker", "exec", name, "du", "-sm", "/stdb").split()[0]
    sh("docker", "stop", "-t", "60", name)
    sh("docker", "rm", name)
    record(kind="prep_stdb", n=n, city=city, load_s=secs, ram=stats, disk_mb=int(size))

class Server:
    def __init__(self, opt, server, n, city, env=()):
        self.opt, self.server, self.n, self.city, self.env = opt, server, n, city, list(env)

    def start(self):
        s = SERVERS[self.server]
        if self.opt == "stdb":
            return self.start_stdb(s)
        sh("docker", "rm", "-f", NAME, check=False)
        sh("docker", "volume", "rm", "-f", RUNVOL)
        sh("docker", "run", "--rm", "-v", f"dbbench-tmpl-{tag(self.n, self.city)}:/from:ro", "-v", f"{RUNVOL}:/to",
           "--entrypoint", "cp", PG, "-a", "/from/.", "/to/")
        app, mode = APPS[self.opt]
        pg = ["shared_buffers=64MB", "work_mem=4MB", "maintenance_work_mem=32MB", "max_connections=20"]
        if self.opt == "sqlfix":
            pg.append("jit=off")
        elif self.opt != "asis":
            big = self.server == "a1"
            pg = [f"shared_buffers={'2GB' if big else '96MB'}", f"effective_cache_size={'5GB' if big else '256MB'}",
                  "work_mem=4MB", "max_connections=20", "random_page_cost=1.1", "jit=off"]
        conns = 4 if self.opt in ("asis", "sqlfix") else 8
        script = ('docker-entrypoint.sh postgres "$@" & until pg_isready -q -h 127.0.0.1 -U postgres; do sleep 0.2; done; '
                  f'exec /srv/{app}')
        args = ["docker", "run", "-d", "--name", NAME, "--cpus", s["cpus"], "--cpuset-cpus", s["set"],
                "--memory", s["mem"], "--memory-swap", s["swap"], "--ulimit", "nofile=65536:65536",
                "-p", f"127.0.0.1:{PORT}:8080", "-v", f"{RUNVOL}:/var/lib/postgresql/data", "-v", f"{HERE}/bin:/srv:ro",
                "-e", "POSTGRES_HOST_AUTH_METHOD=trust", "-e", f"MODE={mode}", "-e", "GOMAXPROCS=2", "-e", "TOKIO_WORKER_THREADS=2",
                "-e", f"DATABASE_URL=postgres://postgres@127.0.0.1:5432/postgres?sslmode=disable&pool_max_conns={conns}",
                "-e", f"POOL={conns}", "-e", f"SQLFIX={int(self.opt == 'sqlfix')}"]
        if self.opt == "blood":  # pg.Config rejects pgx's pool_max_conns
            args += ["-e", "DATABASE_URL=postgres://postgres@127.0.0.1:5432/postgres?sslmode=disable"]
        for e in self.env:
            args += ["-e", e]
        args += ["--entrypoint", "bash", PG, "-c", script, "bash"]
        for c in pg:
            args += ["-c", c]
        t = time.time()
        self.id = sh(*args).strip()
        self.wait()
        return round(time.time() - t, 1)

    def start_stdb(self, s):
        sh("docker", "rm", "-f", NAME, check=False)
        sh("docker", "volume", "rm", "-f", RUNVOL)
        sh("docker", "run", "--rm", "-u", "0", "-v", f"dbbench-stdb-{tag(self.n, self.city)}:/from:ro", "-v", f"{RUNVOL}:/to",
           "--entrypoint", "cp", STDB, "-a", "/from/.", "/to/")
        t = time.time()
        self.id = sh("docker", "run", "-d", "--name", NAME, "--cpus", s["cpus"], "--cpuset-cpus", s["set"],
                     "--memory", s["mem"], "--memory-swap", s["swap"], "--ulimit", "nofile=65536:65536",
                     "-p", f"127.0.0.1:{PORT}:3000", "-v", f"{RUNVOL}:/stdb", STDB,
                     "start", "--data-dir", "/stdb", "--listen-addr", "0.0.0.0:3000").strip()
        self.wait("/v1/database/dbbench/schema?version=9")
        return round(time.time() - t, 1)

    def wait(self, path="/health"):
        for _ in range(6000):
            try:
                urllib.request.urlopen(URL + path, timeout=1)
                return
            except Exception:
                time.sleep(0.1)
        sys.exit("server did not start:\n" + sh("docker", "logs", "--tail", "30", NAME))

    def stats(self):
        d = f"/sys/fs/cgroup/system.slice/docker-{self.id}.scope"
        kv = lambda f: dict(l.split()[:2] for l in open(f"{d}/{f}"))
        io = sum(int(x.split("=")[1]) for l in open(f"{d}/io.stat") for x in l.split() if x.startswith("wbytes="))
        return dict(cpu_usec=int(kv("cpu.stat")["usage_usec"]), anon=int(kv("memory.stat")["anon"]),
                    shmem=int(kv("memory.stat")["shmem"]), peak=int(open(f"{d}/memory.peak").read()), wbytes=io,
                    oom=int(kv("memory.events")["oom_kill"]))

    def stop(self):
        sh("docker", "rm", "-f", NAME, check=False)
        sh("docker", "volume", "rm", "-f", RUNVOL, check=False)

def args_for(srv):
    a = ["-n", str(srv.n), "-url", URL]
    if srv.city:
        a.append("-city")
    if srv.opt == "stdb":
        a += ["-backend", "stdb"]
    if srv.opt == "blood":
        a += ["-backend", "sse"]
    return a

def idle(srv):
    """Waits until the last step's backlog is done."""
    for _ in range(60):
        a = srv.stats()["cpu_usec"]
        time.sleep(1)
        if srv.stats()["cpu_usec"] - a < float(SERVERS[srv.server]["cpus"]) * 3e5:
            return

def step(srv, op, rate, secs):
    quiet(12.0)
    idle(srv)
    a = srv.stats()
    r = json.loads(load("run", *args_for(srv), "-op", op, "-rate", str(rate), "-dur", f"{secs}s").strip().splitlines()[-1])
    try:
        b = srv.stats()
    except FileNotFoundError:  # the container died under this load
        state = sh("docker", "inspect", "--format", "{{.State.ExitCode}} {{.State.OOMKilled}}", NAME).strip()
        r.update(ok=False, crashed=state)
        srv.start()
        return r
    r.update(cpu_pct=round((b["cpu_usec"] - a["cpu_usec"]) / 1e4 / (secs + 3), 1), ram_mb=round((b["anon"] + b["shmem"]) / 1e6),
             peak_mb=round(b["peak"] / 1e6), write_mb=round((b["wbytes"] - a["wbytes"]) / 1e6, 1), oom=b["oom"])
    return r

def find(srv, op, start_rate):
    """Highest rate that meets the targets: double until it fails, then two bisections."""
    best, bad, rate = 0, None, start_rate
    while bad is None and rate <= 6000:
        r = step(srv, op, rate, 8)
        record(kind="step", opt=srv.opt, server=srv.server, **r)
        if r["ok"]:
            best, rate = rate, rate * 2
        else:
            bad = rate
    if best == 0:
        rate = start_rate / 2
        while rate >= 0.5 and best == 0:
            r = step(srv, op, rate, 10)
            record(kind="step", opt=srv.opt, server=srv.server, **r)
            if r["ok"]:
                best = rate
            else:
                bad, rate = rate, rate / 2
    if bad and best:
        for _ in range(2):
            mid = round((best + bad) / 2, 1)
            r = step(srv, op, mid, 8)
            record(kind="step", opt=srv.opt, server=srv.server, **r)
            best, bad = (mid, bad) if r["ok"] else (best, mid)
    return best

def main():
    cmd = sys.argv[1]
    city = "--city" in sys.argv
    argv = [a for a in sys.argv[2:] if a != "--city"]
    if cmd == "prep":
        return prep(int(argv[0]), city)
    if cmd == "prepstdb":
        return prep_stdb(int(argv[0]), city)
    opt, server, n = argv[0], argv[1], int(argv[2])
    srv = Server(opt, server, n, city)
    try:
        cold = srv.start()
        base = srv.stats()
        record(kind="start", opt=opt, server=server, n=n, city=city, cold_start_s=cold, ram_mb=round((base["anon"] + base["shmem"]) / 1e6))
        if cmd == "check":
            out = load("check", *args_for(srv))
            record(kind="check", opt=opt, server=server, **json.loads(out.strip().splitlines()[-1]))
        elif cmd == "perf":
            ops = argv[3].split(",") if len(argv) > 3 else ["search", "pos", "mixed"]
            start = {"search": 4 if server == "micro" else 64, "pos": 16 if server == "micro" else 250, "mixed": 8 if server == "micro" else 125}
            for op in ops:
                srv.start()
                step(srv, op, start[op] / 2, 5)  # warm up
                best = find(srv, op, start[op])
                runs = []
                if best:
                    srv.start()
                    step(srv, op, best / 2, 5)
                    for _ in range(3):
                        r = step(srv, op, round(best * 0.85, 1), 12)
                        record(kind="repeat", opt=opt, server=server, **r)
                        runs.append(r)
                record(kind="best", opt=opt, server=server, n=n, city=city, op=op, max_rate=best, ok_repeats=sum(r["ok"] for r in runs))
    finally:
        if os.environ.get("KEEP") != "1":
            srv.stop()

if __name__ == "__main__":
    main()
