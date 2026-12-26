#!/bin/sh
# Every performance run, in order of importance. About four hours in total.
# Safe to stop and start again: a finished operation is not measured twice.
#   ./all.sh 2>&1 | tee -a work/perf.log
cd "$(dirname "$0")"
run() { # OPT SERVER N OPS [--city]
  ops=$(python3 - "$@" <<'P'
import json, sys
opt, srv, n, ops = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
city = "--city" in sys.argv
done = set()
for line in open("results/raw.jsonl"):
    r = json.loads(line)
    if r["kind"] == "best" and (r["opt"], r["server"], r["n"], r["city"]) == (opt, srv, n, city):
        done.add(r["op"])
print(",".join(o for o in ops.split(",") if o not in done))
P
)
  [ -z "$ops" ] || python3 run.py perf "$1" "$2" "$3" "$ops" $5
}
for srv in a1 micro; do
  for opt in sqlfix tuned rust stdb blood; do run $opt $srv 10000 search,pos,mixed; done
done
for srv in a1 micro; do
  run asis $srv 10000 search,pos
  run asis $srv 1000 search,mixed
  for opt in sqlfix tuned blood; do run $opt $srv 1000 mixed; done
  for opt in sqlfix tuned rust blood stdb; do run $opt $srv 100000 search,mixed; done
  for opt in sqlfix tuned rust blood stdb; do run $opt $srv 10000 search,mixed --city; done
done
echo ALL DONE
