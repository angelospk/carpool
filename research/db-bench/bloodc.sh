#!/bin/sh
# Run the pinned Blood toolchain in Docker: ./bloodc.sh check | test | build app.main --release -o /out/srvblood
cd "$(dirname "$0")"; mkdir -p work/bloodhome bin
exec docker run --rm --cpuset-cpus 3 --cpus 1 --user "$(id -u):$(id -g)" -e HOME=/bh \
  -v "$PWD/work/bloodhome:/bh" -v "$PWD/srvblood:/srv" -v "$PWD/bin:/out" -w /srv dbbench-blood blood "$@"
