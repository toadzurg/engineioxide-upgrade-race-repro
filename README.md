# Reproduction: a polling request racing a websocket upgrade closes the session

A minimal socketioxide 0.18.9 server (axum, default config, engineioxide 0.17.9 pinned by
`server/Cargo.lock`) and a socket.io-client 4.8.1 script that opens many connections with the
default transports (polling, then websocket upgrade) and counts the ones that fail.

The race window is a few instructions in `engineioxide::transport::polling::polling_req`, between
`socket.is_upgrading()` and `socket.internal_rx.try_lock()`. A worker thread has to be preempted
exactly there while another worker starts the upgrade of the same session. We could not hit it
with the published crate on our test machine (see "Results"), so the reproduction stalls the
worker at that point, as a preemption would, with a patched copy of the crate
(`delay-unfixed.patch`, a `std::thread::sleep` controlled by `EIO_RACE_DELAY_MS`). The
`delay-fixed.patch` build has the proposed fix and the same stall at the same place (after the
transport check, before `try_lock`).

## Requirements

Linux (`taskset`, `nice`), Rust 1.85 or later, Node 18 or later, `patch`.

## Run

```bash
cd client && npm ci && cd ..
./build.sh delay-unfixed   # published crate + stall before try_lock
./build.sh delay-fixed     # proposed fix + the same stall

# Unfixed: about 3 connections in 10 fail with "xhr poll error"
EIO_RACE_DELAY_MS=1 SERVER_BIN=bin/server-delay-unfixed SERVER_CPUS=0-3 CLIENT_CPUS=0-3 \
  WORKERS=4 HOGS=0 CLIENTS=1 TOTAL=10000 CONCURRENCY=50 ./run.sh

# Fixed: none fail
EIO_RACE_DELAY_MS=1 SERVER_BIN=bin/server-delay-fixed SERVER_CPUS=0-3 CLIENT_CPUS=0-3 \
  WORKERS=4 HOGS=0 CLIENTS=1 TOTAL=10000 CONCURRENCY=50 ./run.sh
```

`./build.sh crates-io` builds against the published crate, unchanged. `run.sh` with its defaults
runs that build pinned to CPU 0 with 16 tokio workers and two busy loops on the same CPU, and
three client processes on CPUs 1-3. Its variables are listed at the top of the script; `SLICE_NS`
sets a shorter EEVDF slice (Linux 6.12+, `slice.py`) on the server's threads and the busy loops.

Each client prints a JSON line: `ok` connections upgraded to websocket, `xhrPollError` ones that
failed with "xhr poll error" (a `connect_error` here, as the socket.io CONNECT reply was due on the
poll that failed), `otherError` anything else. The server prints how many namespace sockets
disconnected with `DisconnectReason::MultipleHttpPollingError`. That count can be a little lower
than the client's: when the session closes before the namespace connect, no disconnect handler
runs. `RUST_LOG=engineioxide=debug` on the server shows the engine.io side of each session.

## Results

Machine: 4 vCPU Intel Xeon @ 2.10GHz, 15 GiB RAM, Linux 6.18.44, rustc 1.100.1, Node 26.14.0,
socketioxide 0.18.9, engineioxide 0.17.9, socket.io-client 4.8.1.

With the stall (`TOTAL=10000 CONCURRENCY=50`, server on CPUs 0-3, 4 workers):

| Build           | `EIO_RACE_DELAY_MS` | Connections | xhr poll error | Server MultipleHttpPollingError |
| --------------- | ------------------- | ----------- | -------------- | ------------------------------- |
| `delay-unfixed` | 1                   | 10,000      | 2,868          | 2,866                           |
| `delay-fixed`   | 1                   | 10,000      | 0              | 0                               |
| `delay-unfixed` | 5                   | 10,000      | 2,669          | 2,668                           |
| `delay-fixed`   | 5                   | 10,000      | 0              | 0                               |

Published crate, no stall (`crates-io` build), every connection upgraded, none failed:

| Setup                                                                       | Connections |
| --------------------------------------------------------------------------- | ----------- |
| CPU 0, 16 workers, 2 busy loops, 3 clients x 5,000                          | 15,000      |
| CPU 0, 32 workers, 4 busy loops, 3 clients x 60,000, 300 at once per client | 180,000     |
| As above with `SLICE_NS=100000`, 3 clients x 20,000                         | 60,000      |
| CPUs 0-3, 4 workers, during a parallel `cargo test` build (load average 8)  | 60,000      |

So the published crate never failed in about 315,000 connections here. It failed several runs of
our own CI, where a loaded 4-core runner hosts several servers, databases and browsers next to
thousands of socket.io-client connections; one of those failures is logged in the issue.

The proposed fix itself has deterministic unit tests (`fix.patch` in the parent folder); they fail
on upstream main and pass with the fix.
