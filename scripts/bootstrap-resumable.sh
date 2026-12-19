#!/usr/bin/env bash
# Runs upstream's rattle/bootstrap.sh one stage at a time, using upstream's own steps, and records
# each finished stage, so that a run that is stopped (for example by a CI time limit) can go on in
# a later run with the same build/ folder at the same path.
#
#   scripts/bootstrap-resumable.sh PATH/TO/rattle-checkout/rattle
#
# Stage 1 also resumes part-way: upstream's reference/stage0/stage0.sh goes on from where the last
# run with the same work folder stopped. Stages 2 to 5 start over if they were stopped part-way.
# The result is the same check as upstream's: stages 4 and 5 must be equal, byte for byte.

set -euo pipefail
cd "$1"
# shellcheck disable=SC1091
source bootstrap/steps.sh
export ANTT_CACHE_DIR=$PWD/build/stage1/antt-cache

say() { echo "[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*"; }
finished() { [ -f "build/.stage$1.done" ]; }
finish() { touch "build/.stage$1.done"; say "Stage $1 done"; }
fresh() { rm -rf "build/stage$1"; mkdir -p "build/stage$1"; }

mkdir -p build/stage1

if ! finished 0; then
  say "Stage 0"
  build_antt
  generate_sources
  bootstrap/mounts/generate.sh
  finish 0
fi

if ! finished 1; then
  say "Stage 1"
  compile_with_antt build/stage1/bootstrap
  finish 1
fi

if ! finished 2; then
  say "Stage 2"
  fresh 2
  compile_with_prover build/stage1/bootstrap build/stage2
  build_image
  link build/stage1/bootstrap build/stage2 rattle --image "$image"
  finish 2
fi

if ! finished 3; then
  say "Stage 3"
  fresh 3
  optimize build/stage2/rattle build/stage3
  link build/stage2/rattle build/stage3 rattle --image "$image"
  finish 3
fi

for stage in 4 5; do
  if ! finished $stage; then
    say "Stage $stage"
    fresh $stage
    optimize build/stage$((stage - 1))/rattle build/stage$stage -O3 --profile compiler/cli/rattle/profile.txt
    link build/stage$((stage - 1))/rattle build/stage$stage rattle --image "$image"
    finish $stage
  fi
done

diff --recursive --brief build/stage4 build/stage5
install build/stage5/rattle build/rattle
say "Stages 4 and 5 are equal. The compiler is build/rattle, and no theorem covers it."
sha256sum build/rattle
