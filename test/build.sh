#!/usr/bin/env bash
#
# build.sh — build the test app.
#
# The framework packages are found at ../packages by default (when the app is
# inside the pony-webframework repo). For an app elsewhere, set PONYPATH to
# your pony-webframework/packages directory.
#
# The SSL backend is auto-detected from the installed OpenSSL; override with
# SSL_FLAG (e.g. SSL_FLAG=-Dopenssl_1.1.x ./build.sh).
#
# Usage:
#   ./build.sh                    # build into ./bin/
#   PONYPATH=/path/to/packages ./build.sh
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"

if ! command -v ponyc >/dev/null 2>&1; then
  echo "error: ponyc not found" >&2; exit 1
fi

# The framework packages.
PACKAGES="${PONYPATH:-$HERE/../packages}"

# The SSL backend flag, auto-detected from the installed OpenSSL.
if [ -z "${SSL_FLAG:-}" ]; then
  SSL_FLAG="-Dopenssl_3.0.x"
  if command -v openssl >/dev/null 2>&1; then
    case "$(openssl version 2>/dev/null | awk '{print $2}' | cut -d. -f1)" in
      1) SSL_FLAG="-Dopenssl_1.1.x" ;;
      3) SSL_FLAG="-Dopenssl_3.0.x" ;;
      4) SSL_FLAG="-Dopenssl_4.0.x" ;;
    esac
  fi
fi

mkdir -p bin
# shellcheck disable=SC2086
ponyc --debug $SSL_FLAG -o bin/ . -p "$PACKAGES"
echo "built. Run: ./bin/test"


