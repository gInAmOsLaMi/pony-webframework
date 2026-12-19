#!/usr/bin/env bash
#
# build.sh — build the standalone Pony web framework demos.
#
# Builds the example apps into ./build/ using the framework packages in
# ./packages/. No Corral, no external fetch — everything is local.
#
# Usage:
#   ./build.sh                 # build all demos
#   ./build.sh hello-world     # build one demo
#   SSL_FLAG=-Dopenssl_1.1.x ./build.sh   # override the SSL backend
#
# Requirements:
#   - ponyc 0.78.0 or later (the Pony compiler)
#   - OpenSSL development headers (version auto-detected; override with SSL_FLAG)
#
# The SSL backend flag (-Dopenssl_X.Y.x) selects which OpenSSL the net package
# links against. It is auto-detected from the installed OpenSSL; set SSL_FLAG to
# override (e.g. -Dopenssl_1.1.x, -Dopenssl_3.0.x, -Dopenssl_4.0.x, -Dlibressl).
#
# Linux only.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGES="$HERE/packages"
BUILD="$HERE/build"
export PONYPATH="$PACKAGES"

# --- Check for ponyc ---
if ! command -v ponyc >/dev/null 2>&1; then
  echo "error: ponyc not found. Install it from https://github.com/ponylang/ponyc" >&2
  exit 1
fi

# --- Determine the SSL backend flag ---
# Allow an explicit override via the SSL_FLAG environment variable.
if [ -n "${SSL_FLAG:-}" ]; then
  : # use the provided SSL_FLAG
else
  # Auto-detect the installed OpenSSL major version and pick the matching flag.
  # pony's net package supports: openssl_1.1.x, openssl_3.0.x, openssl_4.0.x,
  # libressl. Default to openssl_3.0.x (the current mainstream) when detection
  # is inconclusive.
  SSL_FLAG="-Dopenssl_3.0.x"
  if command -v openssl >/dev/null 2>&1; then
    ossl_ver="$(openssl version 2>/dev/null | awk '{print $2}')"
    ossl_major="${ossl_ver%%.*}"
    case "$ossl_major" in
      1) SSL_FLAG="-Dopenssl_1.1.x" ;;
      3) SSL_FLAG="-Dopenssl_3.0.x" ;;
      4) SSL_FLAG="-Dopenssl_4.0.x" ;;
      *) SSL_FLAG="-Dopenssl_3.0.x" ;;
    esac
  fi
fi

mkdir -p "$BUILD"

build_demo() {
  local name="$1"
  local src="$HERE/examples/$name"
  local out="$BUILD/$name"
  if [ ! -d "$src" ]; then
    echo "error: no such example: $name" >&2
    return 1
  fi
  echo "building $name ... (SSL: $SSL_FLAG)"
  # shellcheck disable=SC2086
  ponyc --debug --thin-lto $SSL_FLAG -o "$out" "$src" -p "$PACKAGES"
  echo "  -> $out/$name"
}

if [ $# -gt 0 ]; then
  for name in "$@"; do
    build_demo "$name"
  done
else
  # Build all examples.
  for src in "$HERE"/examples/*/; do
    name="$(basename "$src")"
    build_demo "$name"
  done
fi

echo ""
echo "done. binaries are in $BUILD/"