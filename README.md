# rattle-hands-on

Hands-on notes and a free build of [Anthropic's Rattle](https://github.com/anthropics/rattle), for a Medium article planned for Wednesday, Dec 23, 2026.

Rattle is an Apache-2.0 research-preview language: Rust-like, with dependent types and its own proof assistant. Anthropic ships no prebuilt compiler, and its README asks for 32 GiB of RAM for the bootstrap. This repository builds the compiler from source on a free GitHub-hosted runner (4 cores, about 15 GiB of RAM) with 24 GiB of swap on `/mnt`.

Unofficial. Not affiliated with Anthropic.

## Build

1. Open **Actions**, choose **Build Rattle**, and click **Run workflow**.
2. The job pins upstream commit `3237c1496bb7566637d2bacf51c67d8c984d4e56` (the initial release), clones it into `/mnt/work/src`, and runs upstream's own bootstrap steps one stage at a time.
3. Expect about 4 hours. A community run of the same recipe on a free runner took 239 minutes ([CS21B043/rattle-bench run](https://github.com/CS21B043/rattle-bench/actions/runs/50370021049)). The job limit is 360 minutes.
4. When it finishes, download the artifact `rattle-compiler-<run id>`. It holds:
   - `dist/`: the compiler binary, the packaged archive with upstream's LICENSE and NOTICE files, and `BUILD-INFO.txt`
   - `toolchain-sources/`: upstream's sources at the pinned commit (Bazel module, standard library and proofs), without build output
   - `logs/`: the bootstrap log, `timings.txt` (wall-clock time and stage times), and memory/swap samples

## Hash check

The build prints the SHA-256 of `rattle/build/rattle` and compares it with the hash that several independent bootstraps of this commit reported in [anthropics/rattle#13](https://github.com/anthropics/rattle/issues/13):

```
f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0
```

The job fails if the hash differs. The bootstrap also fails unless stages 4 and 5 are byte-for-byte equal, which is upstream's own check.

## Credits

The build scripts are adapted from [CS21B043/rattle-bench](https://github.com/CS21B043/rattle-bench) (Apache-2.0). `scripts/bootstrap-resumable.sh` runs upstream's `rattle/bootstrap.sh` steps stage by stage.
