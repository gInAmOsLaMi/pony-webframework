#!/usr/bin/env bash
#
# install.sh — install the pony-new generator as a CLI tool.
#
# Builds pony-new (if needed) and installs it to ~/.local/bin, adding that
# directory to your PATH if it is not already there. After installing, run
# `pony-new myapp` from anywhere to scaffold a new Pony web framework app.
#
# Usage:
#   ./tools/install.sh
#
# To uninstall:
#   rm ~/.local/bin/pony-new
#   (and remove the PATH line from ~/.bashrc if you added it)

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BIN_DIR="$HOME/.local/bin"
INSTALL_NAME="pony-new"

# Check for ponyc.
if ! command -v ponyc >/dev/null 2>&1; then
  echo "error: ponyc not found. Install it from https://github.com/gInAmOsLaMi/ponyc" >&2
  echo "       (the framework needs ponyc 0.78.0 or later)" >&2
  exit 1
fi

echo "installing $INSTALL_NAME ... (ponyc: $(ponyc --version 2>&1 | head -1))"

# Build pony-new if the binary is not already present.
if [ ! -x "$ROOT/build/pony-new/pony-new" ]; then
  echo "building $INSTALL_NAME ..."
  mkdir -p "$ROOT/build"
  ponyc --debug --thin-lto -o "$ROOT/build/pony-new" "$ROOT/tools/pony-new"
fi

# Install to ~/.local/bin.
mkdir -p "$BIN_DIR"
cp "$ROOT/build/pony-new/pony-new" "$BIN_DIR/$INSTALL_NAME"
chmod +x "$BIN_DIR/$INSTALL_NAME"
echo "installed to $BIN_DIR/$INSTALL_NAME"

# Add ~/.local/bin to PATH if it is not already there.
if [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
  echo ""
  echo "note: $BIN_DIR is not in your PATH."
  echo "add this line to your ~/.bashrc (or ~/.zshrc):"
  echo ""
  echo "    export PATH=\"\$HOME/.local/bin:\$PATH\""
  echo ""
  echo "then restart your shell, or run: export PATH=\"\$HOME/.local/bin:\$PATH\""
else
  echo "$BIN_DIR is already in your PATH."
fi

echo ""
echo "done. try it:"
echo "  pony-new myapp"
echo "  cd myapp && ./build.sh && ./bin/myapp"
