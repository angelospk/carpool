#!/bin/sh
# Builds every server and the load generator into bin/.
set -e
cd "$(dirname "$0")"
CGO_ENABLED=0 go build -buildvcs=false -o bin/srvgo ./srvgo
go build -buildvcs=false -o bin/load ./load
docker run --rm --cpus 3 -v "$PWD":/w -w /w/srvrust -v dbbench-cargo:/usr/local/cargo/registry \
  -e CARGO_TARGET_DIR=/w/work/rust-target rust:1-bullseye cargo build --release
cp work/rust-target/release/srvrust bin/
docker run --rm -u 0 -v "$PWD":/w -w /w/stdb -e CARGO_TARGET_DIR=/w/work/stdb-target -v dbbench-cargo-stdb:/usr/local/cargo/registry \
  --cpus 3 --entrypoint cargo clockworklabs/spacetime:v2.19.0 build --release --target wasm32-unknown-unknown
# Blood: docker build -t dbbench-blood srvblood && ./bloodc.sh build app.main -o /out/srvblood
