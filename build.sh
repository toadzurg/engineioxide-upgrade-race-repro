#!/usr/bin/env bash
# Builds the repro server against one engineioxide 0.17.9 variant, into bin/server-<variant>:
#   crates-io      the published crate, unchanged
#   delay-unfixed  published crate + a stall between the upgrade check and try_lock (delay-unfixed.patch)
#   delay-fixed    the proposed fix + the same stall just before try_lock (delay-fixed.patch)
set -euo pipefail
cd "$(dirname "$0")"
variant=${1:?usage: build.sh crates-io|delay-unfixed|delay-fixed}
(cd server && cargo fetch -q)
src=$(ls -d "${CARGO_HOME:-$HOME/.cargo}"/registry/src/*/engineioxide-0.17.9 | head -1)
case "$variant" in
  crates-io) patch_args=() ;;
  delay-unfixed | delay-fixed)
    dir=$PWD/crates/engineioxide-$variant
    rm -rf "$dir" && mkdir -p crates && cp -r "$src" "$dir" && rm -f "$dir/.cargo-ok"
    patch -s -d "$dir" -p1 <"$variant.patch"
    patch_args=(--config "patch.crates-io.engineioxide.path=\"$dir\"")
    ;;
  *) echo "unknown variant $variant" >&2; exit 1 ;;
esac
(cd server && cargo build -q --release --target-dir "target/$variant" "${patch_args[@]}")
mkdir -p bin && cp "server/target/$variant/release/upgrade-race-repro" "bin/server-$variant"
echo "built bin/server-$variant"
