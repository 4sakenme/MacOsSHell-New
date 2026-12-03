#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

make -j"$(nproc)"

HIS="$(ls -t "/run/user/$(id -u)/hypr" 2>/dev/null | head -n 1 || true)"
if [ -n "$HIS" ]; then
    export HYPRLAND_INSTANCE_SIGNATURE="$HIS"
fi

hyprctl plugin unload "$HOME/.local/lib/libmacnux_stage.so" >/dev/null 2>&1 || true

mkdir -p "$HOME/.local/lib"
install -m 755 libmacnux_stage.so "$HOME/.local/lib/libmacnux_stage.so"

hyprctl plugin load "$HOME/.local/lib/libmacnux_stage.so"
hyprctl plugin list
