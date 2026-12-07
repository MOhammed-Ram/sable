#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT_DIR/scripts/sable"
chmod +x "$SRC"

if [[ -w /usr/local/bin ]]; then
    TARGET="/usr/local/bin/sable"
else
    mkdir -p "$HOME/.local/bin"
    TARGET="$HOME/.local/bin/sable"
fi

ln -sf "$SRC" "$TARGET"
echo "Installed 'sable' CLI at: $TARGET"
if [[ "$TARGET" == "$HOME/.local/bin/sable" && ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
    echo "Add ~/.local/bin to your PATH if not already present: export PATH=\"\$HOME/.local/bin:\$PATH\""
fi
