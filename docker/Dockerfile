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

# 2. Configure + build ponyc and the six tools.
#    MUST use x86-64-release, NOT release: the release preset inherits
#    "native" (-march=native) for local dev speed — a compiler built that
#    way SIGILLs on any other CPU, i.e. every GitHub runner that isn't the
#    exact build VM (proven: CI run 50540577788, 0/12, signal 4 in
#    ponyc-compiler). x86-64-release bakes the generic baseline; LLVM's
#    own build already uses the portable "libs" preset (verified in
#    lib/CMakePresets.json — no -march there).
RUN cmake --preset x86-64-release \
    && cmake --build --preset x86-64-release -j ${JOBS}

# Locate the actual output dir (binaryDir = build/build_<preset>, but we
# resolve it from the linked binary instead of trusting naming conventions).
RUN TD=$(dirname "$(find /src/ponyc/build -name ponylink -type f -print | head -1)") \
    && echo "toolchain dir: $TD" && test -x "$TD/ponyc-compiler"

# 3. Put the toolchain on PATH via SYMLINKS, not copies. ponyc resolves its
#    stdlib at <real-binary-dir>/../packages and shells out to ponylink +
#    ponyc-compiler beside itself. Copying `ponyc` alone to /usr/local/bin
#    orphans it from ../packages and those helpers -> compiles fail. Symlinking
#    keeps /proc/self/exe resolving into the build tree, so the whole tree
#    (packages/, lib/, helpers) stays reachable.
RUN TD=$(dirname "$(find /src/ponyc/build -name ponylink -type f -print | head -1)") \
    && for b in ponyc ponyc-compiler ponylink \
             pony-lsp pony-lint pony-mutate pony-doc pony-dep pony-agent-server; do \
        ln -sf "$TD/$b" /usr/local/bin/$b; \
    done

# Image gate: a REAL compile + run. `ponyc --version` passes even on a toolchain
# missing ponylink/packages, so it would let a broken image ship as "latest".
# A successful compile proves the tree is complete and correctly rooted.
RUN mkdir -p /tmp/smoke \
    && printf 'actor Main\n  new create(env: Env) => env.out.print("toolchain-ok")\n' \
         > /tmp/smoke/main.pony \
    && cd /tmp/smoke \
    && (ponyc -o . . && ./smoke && echo "toolchain smoke compile OK") \
       || { echo "TOOLCHAIN SMOKE FAILED"; find /src/ponyc/build -maxdepth 2 \
             \( -name 'ponyc*' -o -name 'ponylink' \) 2>/dev/null; exit 1; }

WORKDIR /src
