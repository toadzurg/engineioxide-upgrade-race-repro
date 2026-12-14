#!/usr/bin/env bash
# Runs the server pinned to SERVER_CPUS with WORKERS tokio threads and HOGS busy loops on the
# same CPUs, then CLIENTS client processes (each TOTAL connections, CONCURRENCY at once) on
# CLIENT_CPUS. Prints each client's counts and the server's.
# Usage: [ENV=...] ./run.sh (variables below; TOTAL and CONCURRENCY go to client/stress.mjs)
set -euo pipefail
cd "$(dirname "$0")"
SERVER_CPUS=${SERVER_CPUS:-0}
CLIENT_CPUS=${CLIENT_CPUS:-1-3}
WORKERS=${WORKERS:-16}
HOGS=${HOGS:-2}
CLIENTS=${CLIENTS:-3}
LOG=${LOG:-server.log}

hogs=()
for _ in $(seq 1 "$HOGS"); do nice -n "${HOG_NICE:-0}" taskset -c "$SERVER_CPUS" sh -c 'while :; do :; done' & hogs+=($!); done
WORKERS=$WORKERS nice -n "${SERVER_NICE:-0}" taskset -c "$SERVER_CPUS" "${SERVER_BIN:-bin/server-crates-io}" >"$LOG" 2>&1 &
server=$!
sleep 1
# SLICE_NS: a shorter EEVDF slice (Linux 6.12+) for the server and the hogs, so the scheduler
# preempts the server's threads more often.
if [ -n "${SLICE_NS:-}" ]; then python3 slice.py "$SLICE_NS" "$server" "${hogs[@]}"; fi
clients=()
for _ in $(seq 1 "$CLIENTS"); do taskset -c "$CLIENT_CPUS" node client/stress.mjs & clients+=($!); done
wait "${clients[@]}"
kill "${hogs[@]}" 2>/dev/null || true
echo "server involuntary context switches: $(awk '/nonvoluntary/ {n += $2} END {print n}' /proc/"$server"/task/*/status)"
kill -INT "$server"; wait "$server" || true
grep -E '^server:' "$LOG"
