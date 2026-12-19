#!/usr/bin/env bash
# Builds Anthropic's Rattle compiler from source at a pinned commit, on x86-64 Linux,
# and packages it with a record of how it was built.
#
# Adapted from CS21B043/rattle-bench scripts/build-rattle.sh (Apache-2.0),
# https://github.com/CS21B043/rattle-bench, which built this same commit on a free
# GitHub-hosted runner in 239 minutes.
#
# Upstream asks for x86-64 Linux with AVX2, 32 GiB of memory, rustup, gcc, Bash 4.4+
# and GNU coreutils 8.31+. A free runner has 4 cores and about 15 GiB, so the workflow
# adds 24 GiB of swap on /mnt first.
set -euo pipefail

RATTLE_REPO=${RATTLE_REPO:-https://github.com/anthropics/rattle.git}
RATTLE_COMMIT=${RATTLE_COMMIT:-3237c1496bb7566637d2bacf51c67d8c984d4e56}
EXPECTED_SHA256=${EXPECTED_SHA256:-f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0}
SRC=${SRC:-/mnt/work/src}
OUT=${OUT:-/mnt/work/dist}
LOGS=${LOGS:-/mnt/work/logs}

stamp() { date -u +%Y-%m-%dT%H:%M:%SZ; }
say() { echo "[$(stamp)] $*"; }
mkdir -p "$SRC" "$OUT" "$LOGS"

grep -qw avx2 /proc/cpuinfo || { echo "This machine has no AVX2, which Rattle needs." >&2; exit 1; }
mem_gib=$(awk '/^MemTotal/ { print int($2 / 1048576) }' /proc/meminfo)
[ "$mem_gib" -ge 30 ] || echo "Warning: ${mem_gib} GiB of memory; upstream asks for 32 GiB. Swap makes up the rest." >&2

say "Installing system packages"
sudo apt-get update -qq
sudo apt-get install -y -qq build-essential musl-tools zstd curl git >/dev/null

if ! command -v rustup >/dev/null && [ ! -x "$HOME/.cargo/bin/rustup" ]; then
  say "Installing rustup"
  curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain none
fi
# shellcheck disable=SC1091
source "$HOME/.cargo/env"

say "Fetching rattle at $RATTLE_COMMIT"
if [ ! -d "$SRC/.git" ]; then
  git init -q "$SRC"
  git -C "$SRC" remote add origin "$RATTLE_REPO"
fi
git -C "$SRC" fetch -q --depth 1 origin "$RATTLE_COMMIT"
git -C "$SRC" checkout -q --detach FETCH_HEAD
git -C "$SRC" log -1 --format='checked out %H %cI %s'
df -h / /mnt

(cd "$SRC/antt" && rustup target add x86_64-unknown-linux-musl)

say "Bootstrapping (this is the long part)"
here=$(cd "$(dirname "$0")" && pwd)
start=$(date +%s)
echo "$start" > "$LOGS/bootstrap-start-epoch"
status=0
"$here/bootstrap-resumable.sh" "$SRC/rattle" 2>&1 | tee "$LOGS/bootstrap.log" || status=${PIPESTATUS[0]}
end=$(date +%s)
wall=$(( end - start ))
{
  echo "bootstrap start:  $(date -u -d "@$start" +%Y-%m-%dT%H:%M:%SZ)"
  echo "bootstrap end:    $(date -u -d "@$end" +%Y-%m-%dT%H:%M:%SZ)"
  echo "bootstrap wall:   $wall seconds ($(( wall / 60 )) minutes)"
  echo "bootstrap status: $status"
} | tee "$LOGS/timings.txt"
[ "$status" = 0 ] || { say "Bootstrap failed (status $status)"; exit "$status"; }
say "Bootstrap finished after $(( wall / 60 )) minutes"

say "Checking the compiler hash"
actual=$(sha256sum "$SRC/rattle/build/rattle" | cut -d' ' -f1)
echo "expected: $EXPECTED_SHA256"
echo "actual:   $actual"
if [ "$actual" = "$EXPECTED_SHA256" ]; then
  match="yes (matches the hash reported by independent bootstraps in anthropics/rattle#13)"
else
  match="NO (differs from the hash reported in anthropics/rattle#13)"
fi
echo "hash match: $match" | tee -a "$LOGS/timings.txt"

say "Packaging"
short=${RATTLE_COMMIT:0:9}
name=rattle-$short-x86_64-linux
rm -rf "$OUT/$name"
mkdir -p "$OUT/$name"
install -m 755 "$SRC/rattle/build/rattle" "$OUT/$name/rattle"
cp "$SRC/LICENSE" "$SRC/NOTICE" "$OUT/$name/"
# Every license and notice file upstream, at its path there.
(cd "$SRC" && git ls-files | grep -E '(^|/)(NOTICE[^/]*|LICENSE[^/]*|COPYING[^/]*)$' | tar -cf - -T -) \
  | (mkdir -p "$OUT/$name/notices" && tar -xf - -C "$OUT/$name/notices")
{
  echo "rattle commit:   $RATTLE_COMMIT"
  echo "built:           $(stamp)"
  echo "bootstrap time:  $(( wall / 60 )) minutes"
  echo "cpu:             $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2- | xargs)"
  echo "cores:           $(nproc)"
  echo "memory:          ${mem_gib} GiB RAM"
  free -m | awk '/^Swap:/ { printf "swap:            %d MiB\n", $2 }'
  echo "kernel:          $(uname -sr)"
  echo "rustc (antt):    $(cd "$SRC/antt" && rustc --version)"
  echo "stage 4 = stage 5: yes (bootstrap fails otherwise)"
  echo "sha256:          $actual"
  echo "hash match:      $match"
} > "$OUT/$name/BUILD-INFO.txt"
(cd "$OUT/$name" && sha256sum rattle > SHA256SUMS)
tar -C "$OUT" -cf - "$name" | zstd -19 -T0 -q -f -o "$OUT/$name.tar.zst"
(cd "$OUT" && sha256sum "$name.tar.zst" > "$name.tar.zst.sha256")
cat "$OUT/$name/BUILD-INFO.txt" "$OUT/$name/SHA256SUMS"
ls -lh "$OUT"
say "Done: $OUT/$name.tar.zst"
[ "$actual" = "$EXPECTED_SHA256" ]
