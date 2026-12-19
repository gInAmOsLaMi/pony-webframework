# pony-webframework toolchain image — Debian 13 (glibc), our ponyc + tools
# built FROM SOURCE out of our fork (which carries the six tools under tools/).
#
# Why not a prebuilt image: every ghcr.io/ponylang image (ponyc, shared-docker
# standard-builder) is Alpine/musl. Our framework is developed and shipped on
# Debian 13 glibc; musl changes test-binary teardown and made webapp/hotreload
# hang at exit. This image matches the dev box exactly.
#
# Heavy step: `cmake -P lib/build-libs.cmake` builds the pinned LLVM from
# source (~30-90 min). Layer caching (buildx + GHA cache) keeps rebuilds cheap;
# build on tag / dispatch only, never per framework push.
FROM debian:13

LABEL org.opencontainers.image.source="https://github.com/gInAmOsLaMi/pony-webframework"
LABEL org.opencontainers.image.description="Debian 13 glibc toolchain: our source-built ponyc + pony-lsp/lint/mutate/doc/dep/agent-server, plus framework link deps (libssl, libpq) and python3."

ENV DEBIAN_FRONTEND=noninteractive

# Build deps mirror ponylang's own .ci-dockerfiles/debian13-builder, plus the
# framework's link-time deps (libssl-dev, libpq-dev) and python3 (test_all.py).
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential \
      clang \
      cmake \
      ninja-build \
      git \
      make \
      xz-utils \
      curl \
      wget \
      ca-certificates \
      zlib1g-dev \
      libssl-dev \
      libpq-dev \
      libclang-rt-dev \
      systemtap-sdt-dev \
      python3 \
    && rm -rf /var/lib/apt/lists/* \
    && apt-get -y autoremove --purge && apt-get -y clean

ARG PONYC_REPO=https://github.com/gInAmOsLaMi/ponyc.git
ARG PONYC_REF=main
ARG JOBS=4

# Our fork is public; clone anonymously (no secrets in this build).
RUN git clone --depth 1 --branch ${PONYC_REF} ${PONYC_REPO} /src/ponyc

WORKDIR /src/ponyc

# 1. Vendored LLVM from source (pinned archive + Pony patches). JOBS must
#    precede -P per BUILD.md.
RUN cmake -DJOBS=${JOBS} -P lib/build-libs.cmake

# 2. Configure + build ponyc and the six tools (release preset).
RUN cmake --preset release \
    && cmake --build --preset release -j ${JOBS}

# 3. Install compiler + tools. Source build drops them flat in build/release/.
RUN install -m 0755 build/release/ponyc            /usr/local/bin/ponyc \
    && install -m 0755 build/release/pony-lsp        /usr/local/bin/pony-lsp \
    && install -m 0755 build/release/pony-lint       /usr/local/bin/pony-lint \
    && install -m 0755 build/release/pony-mutate     /usr/local/bin/pony-mutate \
    && install -m 0755 build/release/pony-doc        /usr/local/bin/pony-doc \
    && install -m 0755 build/release/pony-dep        /usr/local/bin/pony-dep \
    && install -m 0755 build/release/pony-agent-server /usr/local/bin/pony-agent-server \
    && ponyc --version

ENV PATH="/usr/local/bin:${PATH}"
WORKDIR /src
