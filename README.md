# oter-build-image

A pinned toolchain image that reproduces the OTER Scrypto packages bit for bit. Rebuild a package from its source tree
inside this image and the `.wasm` you get is byte-identical to the one that was published, so its hash can be compared
with the code hash the package has on the ledger.

The image holds the toolchain only. No OTER source is inside it: the source tree you want to verify is mounted at `/oter`.

```
ghcr.io/oter-labs/oter-build-image
```

Pull by digest, not by tag. The workflow prints the index digest of each release and attests its build provenance.

## What is pinned, and why

| Input | Pin | Why |
|---|---|---|
| Base image | `rust:1.95.0-slim-bookworm`, multi-arch index digest `sha256:d7482085ff5b415f84dba5647ae71606650bdef00db7aeb69f4b3d170c3e4082` | a tag can move, a digest cannot; the index digest covers both platforms |
| apt packages (clang, libclang-dev, cmake, make, pkg-config, git) | Debian snapshot `20261201T000000Z` | a rebuild years later installs the same versions |
| Rust toolchain | 1.95.0 with the `wasm32-unknown-unknown` target and `rust-src` | the compiler decides the bytes |
| scrypto CLI | radixdlt-scrypto v1.4.0 (Eagle Ray), commit `25e5fff46a7037d460f4f135647a8233e2360195`, `cargo install --locked` | the CLI drives the wasm build |
| Host line, host cfg, toolchain directory name | `RUSTC_WRAPPER` (`rustc-wrapper.sh`) and a fixed toolchain directory name | see below |

The pins are also image labels (`io.oter.scrypto.rev`, `io.oter.rust.toolchain`, `io.oter.apt.snapshot`, ...).
Dependencies of the package itself come from the source tree's own `Cargo.lock`, built with `--locked`.

## Why the image names its host as aarch64-apple-darwin

The hashes were locked on an aarch64 macOS machine. Three things in a wasm depend on the host that built it, and the image
removes all three, so that a linux/arm64 and a linux/amd64 container both produce the locked bytes:

1. Cargo hashes the output of `rustc -vV`, including its `host:` line, into each crate's `-C metadata`, which changes
   symbol hashes and the order of the data segment. The wrapper prints `host: aarch64-apple-darwin` for `rustc -vV`
   and passes every other call through.
2. Cargo picks the target-specific dependencies of host units (proc-macros, build scripts) by the host's cfg. On an x86_64
   host the proc-macro graph gains a crate and a different `cpufeatures`, which changes the metadata hash of every crate
   above them. For `rustc --print=cfg` the wrapper makes an x86_64 host report the cfg of an aarch64 Linux host. An
   aarch64 host's answer and the wasm32 target's are passed through unchanged. Compilation itself is not touched.
3. Panic locations embedded in the wasm name the std source path, which contains the toolchain directory, host triple
   included. The image names its toolchain directory `1.95.0-aarch64-apple-darwin`.

Without these, a Linux build is deterministic but differs from the locked hashes in the data segment and function order.

## Platforms

`linux/amd64` and `linux/arm64`. Both produce identical wasm for the packages measured (14 launch packages, 2026-12-09).
An emulated amd64 build on an Apple silicon host is slow, about 36 minutes against about 30 for native arm64.

## Rebuild a package and compare its hash

You need Docker and a checkout of the package source at the commit to verify.

```bash
IMAGE=ghcr.io/oter-labs/oter-build-image@sha256:<index digest of the release>
docker pull "$IMAGE"
docker run --rm -v "$PWD:/oter" -v /oter/target "$IMAGE" bash -c '
  scripts/scrypto-build.sh build --path <crate>/contract &&
  sha256sum target/wasm32-unknown-unknown/release/<crate>.wasm'
```

The checkout provides the build script (`scripts/scrypto-build.sh`), which sets the compiler flags and remaps `/oter`,
`/cargo` and `/rustup` out of the wasm's paths. The container needs network access for `cargo fetch --locked`. Mount a
copy of the tracked tree (`git archive HEAD`) so no untracked file reaches the build. The `-v /oter/target` volume keeps
the target directory inside the container.

To compare with the ledger: the code hash of a package is the Blake2b-256 of its wasm, and the Gateway returns it as
`code_hash_hex` in the package's entity details.

```bash
b2sum -l 256 target/wasm32-unknown-unknown/release/<crate>.wasm
```

The two values are the same when the package on the ledger was built from your source tree. The `.rpd` next to the wasm
is the package definition; its sha256 is locked as well. If a package shows a DIFF, run `strings` on both wasm files and
look for absolute paths, then `wasm-objdump -h` and `wasm-objdump -s -j Data`. A different scrypto CLI commit, a different
toolchain or a build outside the image are the usual causes.

## How the image itself is built

Pushing a tag `v*` runs `.github/workflows/publish.yml`. It builds `linux/amd64` on `ubuntu-24.04` and `linux/arm64` on
`ubuntu-24.04-arm`, natively, pushes each by digest, and a merge job creates the multi-arch manifest tagged with the
version and prints the index digest. The image carries a build provenance attestation
(`gh attestation verify oci://ghcr.io/oter-labs/oter-build-image@sha256:<digest> --owner OTER-Labs`). Every action is pinned by
full commit SHA and the job permissions are the minimum each job needs.

## License

Apache-2.0, see `LICENSE`.

## Releases

| Version | Index digest (linux/amd64, linux/arm64) |
|---|---|
| v1.0.0 | `sha256:32d0235fd48dd9d7b89ec5bf156fbd29770ed59ceee9fbbd5ec33346e80d8f49` |

```bash
docker pull ghcr.io/oter-labs/oter-build-image@sha256:32d0235fd48dd9d7b89ec5bf156fbd29770ed59ceee9fbbd5ec33346e80d8f49
```
