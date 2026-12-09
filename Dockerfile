# Reproducible contract build image: the toolchain only, no source (the package source is mounted at /oter).
# Every input below is pinned: the base by its multi-arch index digest, the apt packages by a
# snapshot.debian.org date, the Rust toolchain by version, the scrypto CLI by commit. See README.md.

# rust:1.95.0-slim-bookworm, multi-arch index digest (linux/amd64 and linux/arm64).
FROM rust:1.95.0-slim-bookworm@sha256:d7482085ff5b415f84dba5647ae71606650bdef00db7aeb69f4b3d170c3e4082

# The scrypto CLI: radixdlt-scrypto v1.4.0 (Eagle Ray), the commit the operator's local CLI was built
# from (radix-clis and scrypto-compiler are byte-identical to it).
ARG SCRYPTO_REPO=https://github.com/radixdlt/radixdlt-scrypto
ARG SCRYPTO_REV=25e5fff46a7037d460f4f135647a8233e2360195

LABEL org.opencontainers.image.title="oter-build-image" \
      org.opencontainers.image.source="https://github.com/OTER-Labs/oter-build-image" \
      org.opencontainers.image.licenses="Apache-2.0" \
      io.oter.scrypto.repo="${SCRYPTO_REPO}" \
      io.oter.scrypto.rev="${SCRYPTO_REV}" \
      io.oter.rust.toolchain="1.95.0" \
      io.oter.rust.targets="wasm32-unknown-unknown" \
      io.oter.apt.snapshot="20261201T000000Z"

# apt packages from a fixed Debian snapshot, so a rebuild years later installs the same versions.
RUN printf 'Types: deb\nURIs: https://snapshot.debian.org/archive/debian/20261201T000000Z\nSuites: bookworm\nComponents: main\nSigned-By: /usr/share/keyrings/debian-archive-keyring.gpg\n' > /etc/apt/sources.list.d/debian.sources \
 && printf 'Acquire::Check-Valid-Until "false";\nAcquire::Retries "5";\n' > /etc/apt/apt.conf.d/99snapshot \
 && apt-get update \
 && apt-get install -y --no-install-recommends clang libclang-dev cmake make pkg-config git ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# The base image keeps rustup under /usr/local; the build script remaps /cargo and /rustup, so move it there.
ENV CARGO_HOME=/cargo RUSTUP_HOME=/rustup PATH=/cargo/bin:${PATH}
RUN mv /usr/local/cargo /cargo && mv /usr/local/rustup /rustup \
 && rustup toolchain list \
 && rustup target add wasm32-unknown-unknown --toolchain 1.95.0 \
 && rustup component add rust-src --toolchain 1.95.0 \
 && rustup default 1.95.0

# Built from a checkout of the commit, as the operator's CLI was (cargo install --git cannot open this
# repository: its nested test workspaces are refused).
RUN git init -q /tmp/scrypto-src \
 && git -C /tmp/scrypto-src fetch -q --depth 1 "${SCRYPTO_REPO}" "${SCRYPTO_REV}" \
 && git -C /tmp/scrypto-src checkout -q FETCH_HEAD \
 && test "$(git -C /tmp/scrypto-src rev-parse HEAD)" = "${SCRYPTO_REV}" \
 && cargo install --locked --path /tmp/scrypto-src/radix-clis --root /cargo --bin scrypto \
 && rm -rf /cargo/registry /cargo/git /tmp/scrypto-src \
 && scrypto --version

# Host independence. A wasm's bytes depend on the build host in three ways, all removed here so that
# an arm64 or amd64 Linux container reproduces the hashes that were locked on an aarch64 macOS host
# (measured on 2026-12-09, see README.md):
#  1. cargo hashes `rustc -vV` (its host: line) into every crate's -C metadata, which orders the data
#     segment. The wrapper prints the locked host line to cargo.
#  2. cargo picks the host units' (proc-macros, build scripts) target-specific dependencies by the
#     host's cfg: an x86_64 host adds curve25519-dalek-derive and a different cpufeatures to the
#     proc-macro graph, which changes the metadata hash of scrypto, radix-engine-interface and the
#     packages above them. The wrapper makes an x86_64 host report an aarch64 host's cfg.
#  3. The panic locations in the wasm name the std source path, which carries the toolchain directory,
#     host triple included. The toolchain directory carries the locked name.
COPY rustc-wrapper.sh /usr/local/bin/oter-rustc-wrapper
ENV LOCK_HOST=aarch64-apple-darwin
RUN chmod +x /usr/local/bin/oter-rustc-wrapper \
 && mv /rustup/toolchains/1.95.0-* /rustup/toolchains/1.95.0-${LOCK_HOST}
ENV RUSTC_WRAPPER=/usr/local/bin/oter-rustc-wrapper RUSTUP_TOOLCHAIN=1.95.0-aarch64-apple-darwin

WORKDIR /oter