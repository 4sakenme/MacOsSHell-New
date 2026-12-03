#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

# Ensure HYPRLAND_INSTANCE_SIGNATURE points to the active socket if Hyprland restarted
RUNTIME_HYPR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"
if [ -d "$RUNTIME_HYPR" ]; then
    LATEST_HIS="$(ls -t "$RUNTIME_HYPR" | head -n 1 || true)"
    if [ -n "$LATEST_HIS" ]; then
        export HYPRLAND_INSTANCE_SIGNATURE="$LATEST_HIS"
    fi
fi

make -j"$(nproc)"

mkdir -p "$HOME/.local/lib"
hyprctl plugin unload "$HOME/.local/lib/libmacnux_stage.so" >/dev/null 2>&1 || true
install -m 755 libmacnux_stage.so "$HOME/.local/lib/libmacnux_stage.so"

hyprctl plugin load "$HOME/.local/lib/libmacnux_stage.so"
hyprctl plugin list
