#!/usr/bin/env bash
# Starts sccache, the Rust compiler cache, for the rest of the job. A server that cannot start costs the
# job its cache and not its build: Cargo then compiles without it. Run inside `in-shell`.
#
# Direct mode is off, since it can miss a new C header. The server never stops when idle, so its
# statistics at the end count every build, and the variables are the job's too: a Cargo call that finds
# no server starts one with them.
set -euo pipefail

export SCCACHE_DIR=$HOME/.cache/sccache SCCACHE_CACHE_SIZE=3G SCCACHE_DIRECT=false SCCACHE_IDLE_TIMEOUT=0
sccache=$(command -v sccache)
if "$sccache" --start-server; then
  for name in SCCACHE_DIR SCCACHE_CACHE_SIZE SCCACHE_DIRECT SCCACHE_IDLE_TIMEOUT; do
    echo "$name=${!name}" >> "$GITHUB_ENV"
  done
  echo "RUSTC_WRAPPER=$sccache" >> "$GITHUB_ENV"
else
  echo "::warning::Rust compiles without sccache in this job, so it builds every crate"
fi
