#!/usr/bin/env python3
"""
snap_daemon.py — Lightweight Hyprland (Hyprlua) drag-and-drop window snap daemon
for MacShell (macOS Sequoia / Rectangle style).

Modes:
  1. Daemon (default): polls Hyprland UNIX socket every 50ms, detects floating
     window drags, computes magnetic edge/corner snap zones, emits JSON lines
     for SnapManager.qml's Liquid Glass preview overlay, and commits resize+move
     on drag release.
  2. One-shot: `snap_daemon.py snap <left|right|max|tl|tr|bl|br|center>`
     snaps the currently focused window immediately.
"""

import json
import os
import socket
import sys
import time

BAR_H = 30
DOCK_H = 78
GAP = 10
EDGE_THRESH = 28
CORNER_THRESH = 52
TOP_THRESH = 20
RELEASE_TICKS = 4  # 4 * 50ms = 200ms steady position -> drag released


def get_socket_path():
    runtime = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    his = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    if his:
        p = os.path.join(runtime, "hypr", his, ".socket.sock")
        if os.path.exists(p):
            return p
    hypr_dir = os.path.join(runtime, "hypr")
    if os.path.isdir(hypr_dir):
        for entry in sorted(os.listdir(hypr_dir)):
            p = os.path.join(hypr_dir, entry, ".socket.sock")
            if os.path.exists(p):
                return p
    return ""


def ipc_send(sock_path, cmd):
    if not sock_path:
        return ""
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(0.5)
            s.connect(sock_path)
            s.sendall(cmd.encode("utf-8"))
            chunks = []
            while True:
                data = s.recv(65536)
                if not data:
                    break
                chunks.append(data)
            return b"".join(chunks).decode("utf-8", errors="replace")
    except Exception:
        return ""


def ipc_json(sock_path, cmd):
    raw = ipc_send(sock_path, cmd)
    if not raw:
        return None
    try:
        return json.loads(raw)
    except Exception:
        return None


def is_ignored_window(aw):
    if not aw or not aw.get("address"):
        return True
    if not aw.get("mapped", False) or aw.get("hidden", False):
        return True
    if aw.get("fullscreen", 0) != 0:
        return True
    cls = str(aw.get("class", "") or "")
    lcls = cls.lower()
    if lcls in ("org.quickshell", "quickshell", ""):
        return True
    # Preserve Roblox Studio internal WebViews/toolbars
    if "robloxstudio" in lcls:
        title = str(aw.get("title", "") or "")
        if title == "" or title == "RobloxStudio":
            return True
    return False


def monitor_workarea(mon):
    mx = int(mon.get("x", 0))
    my = int(mon.get("y", 0))
    mw = int(mon.get("width", 1920))
    mh = int(mon.get("height", 1080))
    scale = float(mon.get("scale", 1.0) or 1.0)
    if scale > 0 and scale != 1.0:
        mw = int(round(mw / scale))
        mh = int(round(mh / scale))
    # Workarea leaving top menu bar and bottom dock margins intact
    wx = mx + GAP
    wy = my + BAR_H + GAP
    ww = max(320, mw - 2 * GAP)
    wh = max(240, mh - BAR_H - DOCK_H - 2 * GAP)
    return mx, my, mw, mh, wx, wy, ww, wh


def zone_rect(zone, mon):
    _, _, _, _, wx, wy, ww, wh = monitor_workarea(mon)
    half_w = (ww - GAP) // 2
    half_h = (wh - GAP) // 2
    if zone == "left":
        return wx, wy, half_w, wh
    if zone == "right":
        return wx + half_w + GAP, wy, ww - half_w - GAP, wh
    if zone == "max":
        return wx, wy, ww, wh
    if zone == "tl":
        return wx, wy, half_w, half_h
    if zone == "tr":
        return wx + half_w + GAP, wy, ww - half_w - GAP, half_h
    if zone == "bl":
        return wx, wy + half_h + GAP, half_w, wh - half_h - GAP
    if zone == "br":
        return wx + half_w + GAP, wy + half_h + GAP, ww - half_w - GAP, wh - half_h - GAP
    if zone == "center":
        cw = min(1360, int(ww * 0.78))
        ch = min(840, int(wh * 0.86))
        return wx + (ww - cw) // 2, wy + (wh - ch) // 2, cw, ch
    return None


def detect_zone(cx, cy, mon):
    mx, my, mw, mh, _, _, _, _ = monitor_workarea(mon)
    near_left = cx <= mx + EDGE_THRESH
    near_right = cx >= mx + mw - EDGE_THRESH
    near_top = cy <= my + BAR_H + TOP_THRESH
    near_bottom = cy >= my + mh - EDGE_THRESH

    c_left = cx <= mx + CORNER_THRESH
    c_right = cx >= mx + mw - CORNER_THRESH
    c_top = cy <= my + BAR_H + CORNER_THRESH
    c_bottom = cy >= my + mh - CORNER_THRESH

    if c_left and c_top:
        return "tl"
    if c_right and c_top:
        return "tr"
    if c_left and c_bottom:
        return "bl"
    if c_right and c_bottom:
        return "br"
    if near_left:
        return "left"
    if near_right:
        return "right"
    if near_top:
        return "max"
    return ""


def find_monitor(monitors, mon_id, cx, cy):
    if not monitors:
        return {"id": 0, "name": "", "x": 0, "y": 0, "width": 1920, "height": 1080, "scale": 1.0}
    for m in monitors:
        mx = int(m.get("x", 0))
        my = int(m.get("y", 0))
        mw = int(m.get("width", 1920))
        mh = int(m.get("height", 1080))
        scale = float(m.get("scale", 1.0) or 1.0)
        if scale > 0 and scale != 1.0:
            mw = int(round(mw / scale))
            mh = int(round(mh / scale))
        if mx <= cx < mx + mw and my <= cy < my + mh:
            return m
    for m in monitors:
        if m.get("id") == mon_id:
            return m
    return monitors[0]


def commit_snap(sock_path, addr, x, y, w, h):
    if not addr:
        return
    clean = addr if addr.startswith("0x") else f"0x{addr}"
    sel = f'window = "address:{clean}"'
    ipc_send(sock_path, f'dispatch hl.dsp.window.resize({{ x = {int(w)}, y = {int(h)}, "exact", {sel} }})')
    ipc_send(sock_path, f'dispatch hl.dsp.window.move({{ x = {int(x)}, y = {int(y)}, "exact", {sel} }})')


def run_oneshot(zone):
    sock_path = get_socket_path()
    aw = ipc_json(sock_path, "j/activewindow")
    if is_ignored_window(aw):
        return 1
    if not aw.get("floating", False):
        addr = aw.get("address", "")
        ipc_send(sock_path, f'dispatch hl.dsp.window.float({{ action = "set", window = "address:{addr}" }})')
    monitors = ipc_json(sock_path, "j/monitors") or []
    cur = ipc_json(sock_path, "j/cursorpos") or {"x": 0, "y": 0}
    mon = find_monitor(monitors, aw.get("monitor", 0), cur.get("x", 0), cur.get("y", 0))
    rect = zone_rect(zone, mon)
    if not rect:
        return 1
    x, y, w, h = rect
    commit_snap(sock_path, aw.get("address", ""), x, y, w, h)
    return 0


def emit(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def run_daemon():
    sock_path = get_socket_path()
    last_addr = ""
    last_at = None
    last_size = None
    dragging = False
    steady_ticks = 0
    active_zone = ""
    active_rect = None
    active_mon = ""
    last_emitted_sig = "idle"

    while True:
        time.sleep(0.05)
        if not sock_path or not os.path.exists(sock_path):
            sock_path = get_socket_path()
            if not sock_path:
                time.sleep(0.4)
                continue

        aw = ipc_json(sock_path, "j/activewindow")
        if is_ignored_window(aw) or not aw.get("floating", False):
            if dragging or last_emitted_sig != "idle":
                dragging = False
                steady_ticks = 0
                active_zone = ""
                active_rect = None
                last_emitted_sig = "idle"
                emit({"state": "idle"})
            last_addr = ""
            last_at = None
            last_size = None
            continue

        addr = aw.get("address", "")
        at = aw.get("at", [0, 0])
        size = aw.get("size", [0, 0])

        if addr != last_addr:
            last_addr = addr
            last_at = at
            last_size = size
            dragging = False
            steady_ticks = 0
            active_zone = ""
            if last_emitted_sig != "idle":
                last_emitted_sig = "idle"
                emit({"state": "idle"})
            continue

        # Ignore pure resize drags (size changed while at stayed or moved)
        size_changed = (last_size is not None and (abs(size[0] - last_size[0]) > 2 or abs(size[1] - last_size[1]) > 2))
        pos_changed = (last_at is not None and (abs(at[0] - last_at[0]) > 2 or abs(at[1] - last_at[1]) > 2))

        if pos_changed and not size_changed:
            dragging = True
            steady_ticks = 0
        elif dragging:
            steady_ticks += 1

        last_at = at
        last_size = size

        if dragging:
            cur = ipc_json(sock_path, "j/cursorpos")
            monitors = ipc_json(sock_path, "j/monitors")
            if cur and monitors:
                cx = int(cur.get("x", 0))
                cy = int(cur.get("y", 0))
                mon = find_monitor(monitors, aw.get("monitor", 0), cx, cy)
                zone = detect_zone(cx, cy, mon)
                if zone:
                    rect = zone_rect(zone, mon)
                    active_zone = zone
                    active_rect = rect
                    active_mon = mon.get("name", "")
                    rx, ry, rw, rh = rect
                    sig = f"preview:{active_mon}:{zone}:{rx}:{ry}:{rw}:{rh}"
                    if sig != last_emitted_sig:
                        last_emitted_sig = sig
                        emit({
                            "state": "preview",
                            "zone": zone,
                            "mon": active_mon,
                            "x": rx, "y": ry, "w": rw, "h": rh
                        })
                else:
                    active_zone = ""
                    active_rect = None
                    if last_emitted_sig != "idle":
                        last_emitted_sig = "idle"
                        emit({"state": "idle"})

            if steady_ticks >= RELEASE_TICKS:
                if active_zone and active_rect:
                    rx, ry, rw, rh = active_rect
                    emit({
                        "state": "commit",
                        "zone": active_zone,
                        "mon": active_mon,
                        "x": rx, "y": ry, "w": rw, "h": rh
                    })
                    commit_snap(sock_path, addr, rx, ry, rw, rh)
                dragging = False
                steady_ticks = 0
                active_zone = ""
                active_rect = None
                last_emitted_sig = "idle"
                emit({"state": "idle"})


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "snap":
        sys.exit(run_oneshot(sys.argv[2]))
    try:
        run_daemon()
    except KeyboardInterrupt:
        pass
