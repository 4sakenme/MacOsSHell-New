#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Token-optimized PC Skills & Screen Vision module for MacShell Siri.
"""

import io
import json
import os
import re
import shlex
import shutil
import subprocess
from pathlib import Path
from typing import Optional

from PIL import Image

REGISTRY_PATH = Path(__file__).resolve().parent / "skills_registry.json"

_DEFAULT_REGISTRY = {
    "app_aliases": {
        "finder": "org.gnome.Nautilus",
        "firefox": "firefox",
        "code": "code",
        "kitty": "kitty",
    },
    "folder_aliases": {
        "desktop": "~/Desktop",
        "downloads": "~/Downloads",
        "documents": "~/Documents",
    },
    "custom_skills": {},
}


def load_registry() -> dict:
    """Load skills_registry.json with safe fallback."""
    try:
        if REGISTRY_PATH.exists():
            with open(REGISTRY_PATH, "r", encoding="utf-8") as f:
                data = json.load(f)
                if isinstance(data, dict):
                    return data
    except Exception:
        pass
    return _DEFAULT_REGISTRY


def _get_hypr_sig() -> Optional[str]:
    """Detect the latest HYPRLAND_INSTANCE_SIGNATURE."""
    sig = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
    if sig:
        return sig
    hypr_dir = Path(f"/run/user/{os.getuid()}/hypr")
    if not hypr_dir.is_dir():
        return None
    try:
        entries = sorted(
            (p for p in hypr_dir.iterdir() if p.is_dir()),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        if entries:
            return entries[0].name
    except Exception:
        pass
    return None


def _hyprctl(args: list[str], timeout: float = 2.5) -> str:
    """Run hyprctl with auto-detected HYPRLAND_INSTANCE_SIGNATURE."""
    env = os.environ.copy()
    sig = _get_hypr_sig()
    if sig:
        env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
    try:
        res = subprocess.run(
            ["hyprctl"] + args,
            capture_output=True,
            text=True,
            env=env,
            timeout=timeout,
        )
        if res.returncode == 0:
            return res.stdout.strip()
    except Exception:
        pass
    return ""


def _spawn_detached(cmd: list[str]) -> None:
    """Spawn a detached background process without blocking."""
    env = os.environ.copy()
    sig = _get_hypr_sig()
    if sig:
        env["HYPRLAND_INSTANCE_SIGNATURE"] = sig
    subprocess.Popen(
        cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env=env,
        start_new_session=True,
    )


def _run_custom_skill(skill: dict, name: str) -> str:
    """Execute a custom skill entry from skills_registry.json."""
    stype = skill.get("type", "url")
    target = skill.get("target", "")
    if stype == "url" and target:
        _spawn_detached(["xdg-open", target])
        return skill.get("reply") or f"Đã mở {name}."
    if stype == "shell" and target:
        try:
            res = subprocess.run(
                shlex.split(target),
                capture_output=True,
                text=True,
                timeout=3.0,
            )
            out = (res.stdout or res.stderr or "").strip()
            lines = out.splitlines()[:8]
            prefix = skill.get("reply_prefix", "")
            return f"{prefix}" + ("\n".join(lines) if lines else "Đã chạy lệnh.")
        except Exception as e:
            return f"Lỗi chạy {name}: {e}"
    if stype == "cmd" and target:
        _spawn_detached(shlex.split(target))
        return skill.get("reply") or f"Đã thực thi {name}."
    return f"Skill '{name}' chưa cấu hình đúng."


def launch_app_smart(app_name: str) -> str:
    """
    Launch a Linux app, alias, or custom skill.
    Waterfall: registry -> Flatpak -> .desktop (gtk-launch) -> PATH -> Hyprland exec_cmd.
    """
    if not app_name or not app_name.strip():
        return "Vui lòng cho biết tên ứng dụng cần mở."

    raw = app_name.strip()
    clean = raw.lower()
    reg = load_registry()

    custom_skills = reg.get("custom_skills", {})
    if clean in custom_skills:
        return _run_custom_skill(custom_skills[clean], raw)

    aliases = reg.get("app_aliases", {})
    resolved = aliases.get(clean, raw)

    if resolved.startswith("qs "):
        _spawn_detached(shlex.split(resolved))
        return f"Đã mở {raw}."
    if resolved.startswith(("http://", "https://")):
        _spawn_detached(["xdg-open", resolved])
        return f"Đã mở {raw}."

    search_key = resolved.strip().lower()

    # 1. Flatpak
    try:
        res = subprocess.run(
            ["flatpak", "list", "--app", "--columns=application,name"],
            capture_output=True,
            text=True,
            timeout=2.0,
        )
        if res.returncode == 0:
            for line in res.stdout.strip().splitlines():
                parts = line.split("\t") if "\t" in line else line.split(None, 1)
                if not parts:
                    continue
                app_id = parts[0].strip()
                display = parts[1].strip() if len(parts) > 1 else app_id
                if (
                    search_key == app_id.lower()
                    or search_key in app_id.lower()
                    or search_key in display.lower()
                ):
                    _spawn_detached(["flatpak", "run", app_id])
                    return f"Đã mở {display}."
    except Exception:
        pass

    # 2. .desktop lookup + gtk-launch
    desktop_dirs = [
        os.path.expanduser("~/.local/share/applications"),
        "/usr/share/applications",
        "/var/lib/flatpak/exports/share/applications",
        os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
    ]
    matched_desktop = None
    for d in desktop_dirs:
        if not os.path.isdir(d):
            continue
        try:
            for entry in os.listdir(d):
                if not entry.endswith(".desktop"):
                    continue
                base = entry[:-8]
                if search_key == base.lower() or search_key in base.lower():
                    matched_desktop = base
                    break
                filepath = os.path.join(d, entry)
                try:
                    with open(filepath, "r", encoding="utf-8", errors="ignore") as f:
                        for fline in f:
                            if fline.startswith("Name=") and search_key in fline[5:].strip().lower():
                                matched_desktop = base
                                break
                    if matched_desktop:
                        break
                except Exception:
                    pass
            if matched_desktop:
                break
        except Exception:
            pass

    if matched_desktop:
        try:
            _spawn_detached(["gtk-launch", matched_desktop])
            return f"Đã mở {raw}."
        except Exception:
            pass

    # 3. Direct PATH binary
    bin_path = shutil.which(resolved.split()[0])
    if bin_path:
        _spawn_detached(shlex.split(resolved))
        return f"Đã mở {raw}."

    # 4. Hyprland 0.57.2 Hyprlua fallback
    if _get_hypr_sig():
        safe = resolved.replace('"', '\\"')
        _hyprctl(["dispatch", f'hl.dsp.exec_cmd("{safe}")'])
        return f"Đã chạy {raw}."

    return f"Không tìm thấy ứng dụng '{raw}' trên máy."


def open_path(target: str) -> str:
    """Open a folder or file by alias, path, or fuzzy search in ~."""
    if not target or not target.strip():
        return "Vui lòng cho biết tên file hoặc thư mục cần mở."

    raw = target.strip().strip('"\'')
    clean = raw.lower()
    reg = load_registry()

    folder_aliases = reg.get("folder_aliases", {})
    if clean in folder_aliases:
        expanded = os.path.expanduser(folder_aliases[clean])
        if os.path.isdir(expanded):
            _spawn_detached(["nautilus", expanded])
            return f"Đã mở thư mục {raw}."

    expanded = os.path.expanduser(raw)
    if os.path.exists(expanded):
        opener = "nautilus" if os.path.isdir(expanded) else "xdg-open"
        _spawn_detached([opener, expanded])
        return f"Đã mở {expanded}."

    # Fast fuzzy search in ~ (maxdepth 3, skip heavy directories)
    home = os.path.expanduser("~")
    skip_dirs = {".git", "node_modules", ".cache", "Trash", ".local", "venv", "__pycache__"}
    matches: list[str] = []
    home_depth = home.rstrip(os.sep).count(os.sep)

    for root_dir, dirs, files in os.walk(home):
        dirs[:] = [d for d in dirs if d not in skip_dirs and not d.startswith(".")]
        depth = root_dir.rstrip(os.sep).count(os.sep) - home_depth
        for d in dirs:
            if clean in d.lower():
                matches.append(os.path.join(root_dir, d))
                break
        for fn in files:
            if clean in fn.lower():
                matches.append(os.path.join(root_dir, fn))
                break
        if matches or depth >= 3:
            if depth >= 3:
                dirs[:] = []
        if matches:
            break

    if matches:
        found = matches[0]
        opener = "nautilus" if os.path.isdir(found) else "xdg-open"
        _spawn_detached([opener, found])
        return f"Đã mở {found}."

    return f"Không tìm thấy file hoặc thư mục '{raw}'."


def get_pc_state() -> str:
    """Return a compact (<60 tokens) summary of active window and open apps."""
    active_str = "None"
    open_apps: list[str] = []

    raw_active = _hyprctl(["activewindow", "-j"])
    if raw_active:
        try:
            aw = json.loads(raw_active)
            cls = aw.get("class") or aw.get("initialClass") or ""
            title = (aw.get("title") or "")[:45]
            if cls or title:
                active_str = f"{cls}: {title}".strip(": ")
        except Exception:
            pass

    raw_clients = _hyprctl(["clients", "-j"])
    if raw_clients:
        try:
            clients = json.loads(raw_clients)
            seen = set()
            for c in clients:
                cls = c.get("class") or c.get("initialClass") or ""
                if cls and cls not in seen:
                    seen.add(cls)
                    open_apps.append(cls)
                if len(open_apps) >= 8:
                    break
        except Exception:
            pass

    apps_str = ", ".join(open_apps) if open_apps else "none"
    return f"Active: {active_str} | Open: {apps_str}"


def control_pc(action: str, value: str = "") -> str:
    """Control system settings, audio, brightness, workspaces, Stage Manager, or theme."""
    act = (action or "").strip().lower()
    val = (value or "").strip()

    if act == "volume_up":
        _spawn_detached(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"])
        return "Đã tăng âm lượng."
    if act == "volume_down":
        _spawn_detached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"])
        return "Đã giảm âm lượng."
    if act == "mute":
        _spawn_detached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        return "Đã bật/tắt tiếng."
    if act == "brightness_up":
        _spawn_detached(["brightnessctl", "set", "+10%"])
        return "Đã tăng độ sáng màn hình."
    if act == "brightness_down":
        _spawn_detached(["brightnessctl", "set", "10%-"])
        return "Đã giảm độ sáng màn hình."
    if act == "workspace":
        ws = val if val.isdigit() else "1"
        _hyprctl(["dispatch", f"hl.dsp.workspace.switch({ws})"])
        return f"Đã chuyển sang workspace {ws}."
    if act == "focus_app" and val:
        safe = val.replace('"', '\\"')
        _hyprctl(["dispatch", f'hl.dsp.window.focus({{ class = "{safe}" }})'])
        return f"Đã chuyển sang {val}."
    if act == "toggle_stage_manager":
        _spawn_detached(["qs", "-c", "MacShell", "ipc", "call", "stagemanager", "toggle"])
        return "Đã bật/tắt Stage Manager."
    if act == "dark_mode":
        _spawn_detached(["qs", "-c", "MacShell", "ipc", "call", "appearance", "dark"])
        return "Đã chuyển sang chế độ tối."
    if act == "light_mode":
        _spawn_detached(["qs", "-c", "MacShell", "ipc", "call", "appearance", "light"])
        return "Đã chuyển sang chế độ sáng."
    if act == "media_play_pause":
        _spawn_detached(["playerctl", "play-pause"])
        return "Đã phát/tạm dừng nhạc."
    if act == "media_next":
        _spawn_detached(["playerctl", "next"])
        return "Đã chuyển bài tiếp theo."
    if act == "media_prev":
        _spawn_detached(["playerctl", "previous"])
        return "Đã quay lại bài trước."
    if act == "open_settings":
        _spawn_detached(["qs", "-c", "MacShell", "ipc", "call", "settings", "open"])
        return "Đã mở Cài đặt MacShell."

    return f"Chưa hỗ trợ thao tác '{action}'."


def capture_screen_for_vision(max_width: int = 1280) -> Optional[bytes]:
    """Capture screen via grim, resize to max_width, encode JPEG q=72, and return bytes."""
    tmp_path = "/tmp/siri_vision.png"
    try:
        res = subprocess.run(["grim", tmp_path], capture_output=True, timeout=3.0)
        if res.returncode != 0 or not os.path.exists(tmp_path):
            return None
        with Image.open(tmp_path) as img:
            rgb = img.convert("RGB")
            if rgb.width > max_width:
                new_h = max(1, int(rgb.height * (max_width / float(rgb.width))))
                rgb = rgb.resize((max_width, new_h), Image.Resampling.LANCZOS)
            buf = io.BytesIO()
            rgb.save(buf, format="JPEG", quality=72, optimize=True)
            return buf.getvalue()
    except Exception:
        return None
    finally:
        try:
            if os.path.exists(tmp_path):
                os.remove(tmp_path)
        except Exception:
            pass


def classify_intent(prompt: str) -> str:
    """Fast keyword classifier for dynamic tool pruning."""
    low = (prompt or "").strip().lower()

    vision_kw = (
        "xem màn hình", "nhìn màn hình", "trên màn hình", "màn hình đang",
        "hướng dẫn", "chỉ cách", "thao tác", "làm sao để", "screen",
        "what's on my screen", "look at my screen", "guide me",
    )
    if any(k in low for k in vision_kw):
        return "vision"

    pc_kw = (
        "đang mở", "app nào", "cửa sổ nào", "active window", "workspace",
        "âm lượng", "độ sáng", "stage manager", "dark mode", "light mode",
        "chế độ tối", "chế độ sáng", "tắt tiếng", "bật ", "tắt ", "chuyển sang",
    )
    if any(k in low for k in pc_kw):
        return "pc_control"

    app_file_kw = (
        "mở ", "khởi chạy", "chạy ", "tìm file", "tìm tệp", "thư mục",
        "folder", "open ", "launch ", "start ", "file ",
    )
    if any(k in low for k in app_file_kw):
        return "app_file"

    web_media_kw = (
        "thời tiết", "weather", "nhạc", "music", "spotify", "youtube",
        "http://", "https://", "trang web", "website",
    )
    if any(k in low for k in web_media_kw):
        return "web_media"

    return "chat"


def try_zero_token_local_skill(prompt: str) -> Optional[str]:
    """Handle direct PC skills, apps, folders, and custom skills with 0 Gemini tokens."""
    if not prompt or not prompt.strip():
        return None

    low = prompt.strip().lower()
    reg = load_registry()

    # 1. Exact custom skill match
    custom_skills = reg.get("custom_skills", {})
    for skill_name, skill_cfg in custom_skills.items():
        if low == skill_name or low in (f"mở {skill_name}", f"open {skill_name}", f"chạy {skill_name}"):
            return _run_custom_skill(skill_cfg, skill_name)

    # 2. Direct PC controls
    if any(k in low for k in ("tăng âm lượng", "volume up", "to lên")):
        return control_pc("volume_up")
    if any(k in low for k in ("giảm âm lượng", "volume down", "nhỏ xuống")):
        return control_pc("volume_down")
    if any(k in low for k in ("tắt tiếng", "mute", "im lặng")):
        return control_pc("mute")
    if any(k in low for k in ("tăng độ sáng", "brightness up", "sáng lên")):
        return control_pc("brightness_up")
    if any(k in low for k in ("giảm độ sáng", "brightness down", "tối bớt")):
        return control_pc("brightness_down")
    if "stage manager" in low:
        return control_pc("toggle_stage_manager")
    if any(k in low for k in ("chế độ tối", "dark mode")):
        return control_pc("dark_mode")
    if any(k in low for k in ("chế độ sáng", "light mode")):
        return control_pc("light_mode")
    if any(k in low for k in ("dừng nhạc", "phát nhạc", "tạm dừng nhạc", "pause music", "play music")):
        return control_pc("media_play_pause")
    if any(k in low for k in ("qua bài", "bài tiếp theo", "next song", "next track")):
        return control_pc("media_next")
    if any(k in low for k in ("bài trước", "previous song", "prev track")):
        return control_pc("media_prev")
    if low in ("mở cài đặt", "open settings", "cài đặt"):
        return control_pc("open_settings")

    m_ws = re.match(r"^(?:chuyển|sang|switch(?:\s+to)?)\s+workspace\s+(\d+)$", low)
    if m_ws:
        return control_pc("workspace", m_ws.group(1))

    # 3. Direct folder/file open
    m_folder = re.match(r"^(?:mở|open)\s+(?:thư mục|folder|file|tệp|tập tin)\s+(.+)$", low)
    if m_folder:
        target = m_folder.group(1).strip()
        if len(target.split()) <= 4:
            return open_path(target)

    # 4. Direct short app launch ("mở firefox", "open code")
    m_app = re.match(r"^(?:mở|khởi chạy|open|launch)\s+(.+)$", low)
    if m_app:
        target = m_app.group(1).strip()
        # Avoid intercepting complex questions like "mở file ... và hướng dẫn ..."
        if len(target.split()) <= 3 and not any(w in target for w in ("và", "giúp", "cách", "như thế nào", "how", "and", "?")):
            folder_aliases = reg.get("folder_aliases", {})
            if target in folder_aliases:
                return open_path(target)
            return launch_app_smart(target)

    return None
