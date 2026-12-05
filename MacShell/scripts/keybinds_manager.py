#!/usr/bin/env python3
"""MacShell Keybind Manager: manages ~/.config/macshell/keybinds.json
and generates ~/.config/hypr/macshell-keybinds.lua for Hyprland 0.55+ (Lua).
"""
import argparse
import base64
import json
import os
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
CONFIG_HOME = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
KEYBINDS_JSON = CONFIG_HOME / "macshell" / "keybinds.json"
KEYBINDS_LUA = CONFIG_HOME / "hypr" / "macshell-keybinds.lua"

DEFAULT_SHORTCUTS = [
    # MacShell & AI
    {
        "id": "spotlight",
        "category": "MacShell & AI",
        "label": "Spotlight Search",
        "keys": "SUPER + Space",
        "type": "exec",
        "command": "qs -c MacShell ipc call spotlight toggle",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "siri",
        "category": "MacShell & AI",
        "label": "Apple Intelligence & Siri",
        "keys": "SUPER + SHIFT + Space",
        "type": "exec",
        "command": "bash ~/.config/quickshell/MacShell/scripts/awake_siri.sh",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "settings",
        "category": "MacShell & AI",
        "label": "System Settings",
        "keys": "SUPER + comma",
        "type": "exec",
        "command": "qs -c MacShell ipc call settings toggle",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "clipboard",
        "category": "MacShell & AI",
        "label": "Clipboard History",
        "keys": "SUPER + V",
        "type": "exec",
        "command": "qs -c MacShell ipc call spotlight clipboard",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "emoji",
        "category": "MacShell & AI",
        "label": "Emoji Picker",
        "keys": "SUPER + period",
        "type": "exec",
        "command": "qs -c MacShell ipc call spotlight emoji",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "wallpapers",
        "category": "MacShell & AI",
        "label": "Wallpaper Picker",
        "keys": "SUPER + ALT + W",
        "type": "exec",
        "command": "qs -c MacShell ipc call wallpapers toggle",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "screenshot_region",
        "category": "MacShell & AI",
        "label": "Region Screenshot",
        "keys": "PRINT",
        "type": "exec",
        "command": "qs -c MacShell ipc call screenshot region",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "screenshot_region_alt",
        "category": "MacShell & AI",
        "label": "Region Screenshot (Alt)",
        "keys": "SUPER + SHIFT + S",
        "type": "exec",
        "command": "qs -c MacShell ipc call screenshot region",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "lockscreen",
        "category": "MacShell & AI",
        "label": "Lock Screen (MacLock)",
        "keys": "SUPER + L",
        "type": "exec",
        "command": "sh ~/.config/quickshell/MacLock/lock-via-ipc.sh",
        "enabled": True,
        "custom": False,
    },
    # Window & Genie
    {
        "id": "genie_close",
        "category": "Window & Genie",
        "label": "Close Window (Genie)",
        "keys": "SUPER + Q",
        "type": "exec",
        "command": "~/.local/bin/macshell-genie close",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "force_close",
        "category": "Window & Genie",
        "label": "Force Close Window",
        "keys": "SUPER + SHIFT + Q",
        "type": "lua",
        "command": "hl.dsp.window.close()",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "genie_min",
        "category": "Window & Genie",
        "label": "Minimize Window (Genie)",
        "keys": "SUPER + M",
        "type": "exec",
        "command": "~/.local/bin/macshell-genie min",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "genie_restore",
        "category": "Window & Genie",
        "label": "Restore Window (Genie)",
        "keys": "SUPER + SHIFT + M",
        "type": "exec",
        "command": "~/.local/bin/macshell-genie restore",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "dock_minimize",
        "category": "Window & Genie",
        "label": "Minimize to Dock",
        "keys": "SUPER + H",
        "type": "exec",
        "command": "qs -c MacShell ipc call dock minimizeActive",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "toggle_float",
        "category": "Window & Genie",
        "label": "Toggle Floating Window",
        "keys": "SUPER + O",
        "type": "lua",
        "command": 'hl.dsp.window.float({ action = "toggle" })',
        "enabled": True,
        "custom": False,
    },
    {
        "id": "toggle_split",
        "category": "Window & Genie",
        "label": "Toggle Split Layout",
        "keys": "SUPER + J",
        "type": "lua",
        "command": 'hl.dsp.layout("togglesplit")',
        "enabled": True,
        "custom": False,
    },
    {
        "id": "switcher_alt",
        "category": "Window & Genie",
        "label": "App Switcher (Alt+Tab)",
        "keys": "ALT + TAB",
        "type": "exec",
        "command": "qs -c MacShell ipc call switcher next",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "switcher_super",
        "category": "Window & Genie",
        "label": "App Switcher (Super+Tab)",
        "keys": "SUPER + TAB",
        "type": "exec",
        "command": "qs -c MacShell ipc call switcher next",
        "enabled": True,
        "custom": False,
    },
    # Apps
    {
        "id": "terminal",
        "category": "Apps",
        "label": "Terminal (Kitty)",
        "keys": "SUPER + T",
        "type": "exec",
        "command": "kitty",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "file_manager",
        "category": "Apps",
        "label": "File Manager (Files)",
        "keys": "SUPER + E",
        "type": "exec",
        "command": "nautilus",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "browser",
        "category": "Apps",
        "label": "Web Browser (Firefox)",
        "keys": "SUPER + W",
        "type": "exec",
        "command": "firefox",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "code_editor",
        "category": "Apps",
        "label": "Code Editor (VS Code)",
        "keys": "SUPER + C",
        "type": "exec",
        "command": "code",
        "enabled": True,
        "custom": False,
    },
    {
        "id": "screen_record",
        "category": "Apps",
        "label": "Screen Recorder Toggle",
        "keys": "SUPER + Y",
        "type": "exec",
        "command": "pkill wf-recorder || wf-recorder --audio -f ~/Videos/recording_$(date +'%Y%m%d_%H%M%S').mp4",
        "enabled": True,
        "custom": False,
    },
    # Workspaces & Focus
    {
        "id": "focus_left",
        "category": "Workspaces",
        "label": "Focus Window Left",
        "keys": "SUPER + left",
        "type": "lua",
        "command": 'hl.dsp.focus({ direction = "left" })',
        "enabled": True,
        "custom": False,
    },
    {
        "id": "focus_right",
        "category": "Workspaces",
        "label": "Focus Window Right",
        "keys": "SUPER + right",
        "type": "lua",
        "command": 'hl.dsp.focus({ direction = "right" })',
        "enabled": True,
        "custom": False,
    },
    {
        "id": "focus_up",
        "category": "Workspaces",
        "label": "Focus Window Up",
        "keys": "SUPER + up",
        "type": "lua",
        "command": 'hl.dsp.focus({ direction = "up" })',
        "enabled": True,
        "custom": False,
    },
    {
        "id": "focus_down",
        "category": "Workspaces",
        "label": "Focus Window Down",
        "keys": "SUPER + down",
        "type": "lua",
        "command": 'hl.dsp.focus({ direction = "down" })',
        "enabled": True,
        "custom": False,
    },
    {
        "id": "scratchpad",
        "category": "Workspaces",
        "label": "Toggle Scratchpad",
        "keys": "SUPER + S",
        "type": "lua",
        "command": 'hl.dsp.workspace.toggle_special("magic")',
        "enabled": True,
        "custom": False,
    },
]


def lua_escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ")


def generate_lua(shortcuts: list) -> None:
    KEYBINDS_LUA.parent.mkdir(parents=True, exist_ok=True)
    lines = [
        "-- Generated by MacShell Keybind Manager (~/.config/macshell/keybinds.json)",
        "-- Edit visually in System Settings -> Keyboard, or run keybinds_manager.py",
        "",
        "local qs = \"qs -c MacShell ipc call \"",
        "",
    ]
    for item in shortcuts:
        if not item.get("enabled", True):
            continue
        keys = str(item.get("keys", "")).strip()
        cmd = str(item.get("command", "")).strip()
        label = str(item.get("label", item.get("id", ""))).strip()
        kind = str(item.get("type", "exec")).strip()
        if not keys or not cmd:
            continue
        lines.append(f"-- {label}")
        lines.append(f'pcall(hl.unbind, "{lua_escape(keys)}")')
        if kind == "lua":
            lines.append(f'hl.bind("{lua_escape(keys)}", {cmd})')
        else:
            lines.append(f'hl.bind("{lua_escape(keys)}", hl.dsp.exec_cmd("{lua_escape(cmd)}"))')

    lines.extend([
        "",
        "-- Workspaces 1..9, 0",
        "for i = 1, 9 do",
        '    hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = i }))',
        '    hl.bind("SUPER + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))',
        "end",
        'hl.bind("SUPER + 0", hl.dsp.focus({ workspace = 10 }))',
        'hl.bind("SUPER + SHIFT + 0", hl.dsp.window.move({ workspace = 10 }))',
        "",
        "-- Mouse move / resize",
        'hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })',
        'hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })',
        "",
        "-- Hardware & media keys (work on lock screen too)",
        "local function hw(action, fallback)",
        "    return \"sh -c '\" .. qs .. \"hardware \" .. action .. \" >/dev/null 2>&1 || \" .. fallback .. \"'\"",
        "end",
        "local hwkeys = {",
        '    { "XF86AudioRaiseVolume",  hw("volumeUp",       "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"),  true  },',
        '    { "XF86AudioLowerVolume",  hw("volumeDown",     "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),       true  },',
        '    { "XF86AudioMute",         hw("mute",           "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),      false },',
        '    { "XF86AudioMicMute",      hw("micMute",        "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),    false },',
        '    { "XF86MonBrightnessUp",   hw("brightnessUp",   "brightnessctl -q -c backlight set 5%+ 2>/dev/null || ddcutil setvcp 10 + 5"), true },',
        '    { "XF86MonBrightnessDown", hw("brightnessDown", "brightnessctl -q -n1 -c backlight set 5%- 2>/dev/null || ddcutil setvcp 10 - 5"), true },',
        '    { "XF86KbdBrightnessUp",   "brightnessctl -q -d \'*kbd_backlight*\' set 10%+", true },',
        '    { "XF86KbdBrightnessDown", "brightnessctl -q -d \'*kbd_backlight*\' set 10%-", true },',
        '    { "XF86AudioPlay",         "playerctl play-pause", false },',
        '    { "XF86AudioPause",        "playerctl pause",      false },',
        '    { "XF86AudioNext",         "playerctl next",       false },',
        '    { "XF86AudioPrev",         "playerctl previous",   false },',
        "}",
        "for _, k in ipairs(hwkeys) do",
        "    pcall(hl.unbind, k[1])",
        "    hl.bind(k[1], hl.dsp.exec_cmd(k[2]), { locked = true, repeating = k[3] })",
        "end",
        "",
    ])
    KEYBINDS_LUA.write_text("\n".join(lines), encoding="utf-8")


def reload_hyprland() -> None:
    runtime_hypr = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "hypr"
    env = os.environ.copy()
    if runtime_hypr.is_dir():
        dirs = sorted(runtime_hypr.iterdir(), key=lambda p: p.stat().st_mtime, reverse=True)
        for d in dirs:
            test_env = env.copy()
            test_env["HYPRLAND_INSTANCE_SIGNATURE"] = d.name
            res = subprocess.run(["hyprctl", "version"], env=test_env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if res.returncode == 0:
                env = test_env
                break
    subprocess.run(["hyprctl", "reload"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def ensure_initialized(force: bool = False) -> list:
    KEYBINDS_JSON.parent.mkdir(parents=True, exist_ok=True)
    if force or not KEYBINDS_JSON.exists():
        KEYBINDS_JSON.write_text(json.dumps(DEFAULT_SHORTCUTS, indent=2), encoding="utf-8")
        data = DEFAULT_SHORTCUTS
    else:
        try:
            data = json.loads(KEYBINDS_JSON.read_text(encoding="utf-8"))
            if not isinstance(data, list):
                data = DEFAULT_SHORTCUTS
        except Exception:
            data = DEFAULT_SHORTCUTS
    if force or not KEYBINDS_LUA.exists():
        generate_lua(data)
    return data


def main() -> int:
    parser = argparse.ArgumentParser(description="MacShell Hyprland Keybind Manager")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_init = sub.add_parser("init")
    p_init.add_argument("--force", action="store_true")

    sub.add_parser("list")

    p_save = sub.add_parser("save")
    p_save.add_argument("--b64", default="")
    p_save.add_argument("--no-reload", action="store_true")

    p_reset = sub.add_parser("reset")
    p_reset.add_argument("--no-reload", action="store_true")

    args = parser.parse_args()

    if args.cmd == "init":
        ensure_initialized(force=args.force)
        return 0

    if args.cmd == "list":
        data = ensure_initialized(force=False)
        print(json.dumps(data))
        return 0

    if args.cmd == "save":
        raw = base64.b64decode(args.b64).decode("utf-8") if args.b64 else sys.stdin.read()
        data = json.loads(raw)
        if not isinstance(data, list):
            print("Expected JSON array", file=sys.stderr)
            return 1
        KEYBINDS_JSON.parent.mkdir(parents=True, exist_ok=True)
        KEYBINDS_JSON.write_text(json.dumps(data, indent=2), encoding="utf-8")
        generate_lua(data)
        if not args.no_reload:
            reload_hyprland()
        print(json.dumps({"ok": True, "count": len(data)}))
        return 0

    if args.cmd == "reset":
        data = ensure_initialized(force=True)
        if not args.no_reload:
            reload_hyprland()
        print(json.dumps(data))
        return 0

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
