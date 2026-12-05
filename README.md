<div align="center">

# MacShell — macOS Tahoe Desktop Experience for Hyprland

**A complete, GPU-accelerated macOS Tahoe shell for Linux (Hyprland 0.55+ & Quickshell) featuring real-time Apple Liquid Glass, native C++ compositor animations (Stage Manager, Genie, Wobbly Drag), Apple Intelligence & Siri, and a zero-config graphical installer.**

[![Hyprland](https://img.shields.io/badge/Hyprland-0.55%2B-00B4D8?style=for-the-badge&logo=hyprland&logoColor=white)](https://hyprland.org/)
[![Quickshell](https://img.shields.io/badge/Quickshell-Qt6%20%2F%20QML-41CD52?style=for-the-badge&logo=qt&logoColor=white)](https://quickshell.outfoxxed.me/)
[![C++23](https://img.shields.io/badge/Native%20Plugin-C%2B%2B23%20%2B%20GLESv2-00599C?style=for-the-badge&logo=cplusplus&logoColor=white)](#native-c-animations--performance)
[![Arch Linux](https://img.shields.io/badge/Arch%20Linux-Wayland-1793D1?style=for-the-badge&logo=archlinux&logoColor=white)](https://archlinux.org/)

<br/>

![MacShell Desktop Hero](<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/84c5ce5e-0102-4726-b16a-36c7066a3452" />
)

</div>

---

## Native C++ Animations & Performance

MacShell ships a dedicated C++23 Hyprland plugin (`libmacnux_stage.so`) alongside `hyprglass.so` to deliver hardware-accelerated, zero-lag window choreography directly inside the compositor:

<div align="center">

![MacShell C++ Animations Demo](docs/media/animations-demo.gif)

</div>

- **3D Stage Manager (`libmacnux_stage.so`):** Native C++ workspace grouping (`special:stage_*`), GPU 3D perspective left strip with live Wayland `wlr-screencopy` previews, Shift+Click multi-window grouping, and `preWindowRender` blur/shadow suppression so there are never ghost artifacts.
- **macOS Genie Minimize & Restore (`hyprglass.so` + `macshell-genie`):** Real magic-lamp warp shader that animates windows directly into and out of their exact Dock icon rectangle (`~/.cache/macshell-dock-rects.json`).
- **Wobbly Window Drag Shader & Tile Snapper (`TileSnapper.cpp`):** Physics-driven jelly/wobbly deformation that activates **only** when a window is actively dragged (`>= 4px` delta) + zero-latency edge/corner window snapping.

---

## Key Features

### 1. Apple Liquid Glass UI
- Real-time GLSL refraction shader (`liquidglass.frag`) compiled with `qsb` across the **Dock**, **Menu Bar**, **Control Center**, **Spotlight**, **System Settings**, and **Desktop Widgets**.
- Supports **Normal Blur** and **Apple Liquid Glass** styles with live Blur, Liquid Strength, Accent Color, and Light/Dark/Auto themes.

### 2. Spotlight & Apple Intelligence / Siri
<div align="center">

![Spotlight Search](docs/media/spotlight.png)

<br/>

![Apple Intelligence & Siri](docs/media/apple-intelligence-siri.png)

</div>

- **Spotlight Search (`SUPER + Space`):** Fast app launcher, file/command runner, **Clipboard History** (`SUPER + V`), and **Emoji Picker** (`SUPER + .`).
- **Apple Intelligence & Siri (`SUPER + SHIFT + Space`):** Integrated Google Gemini AI (`gemini-2.5-flash`), optional offline wake-word listener, **Type to Siri**, edge glow animations, and Edge Neural TTS voice output.

### 3. System Settings & Visual Keyboard Shortcuts Customizer
<div align="center">

![System Settings](docs/media/settings-keyboard.png)

</div>

- Full macOS-style **System Settings** covering Wi-Fi, Bluetooth, Appearance, Displays (Mirror/Extend), Battery, Desktop & Dock, Widgets, Sound, Focus, Lock Screen, and Input.
- **Visual Keyboard Shortcuts (`Settings → Keyboard`):** Powered by [`keybinds_manager.py`](MacShell/scripts/keybinds_manager.py) (`~/.config/macshell/keybinds.json` ↔ `~/.config/hypr/macshell-keybinds.lua`):
  - Search & filter by category (`MacShell & AI`, `Window & Genie`, `Apps`, `Workspaces`, `Custom`).
  - Live key-combo **Record** (`Rec`), inline command editor (`Cmd`), enable/disable toggles, **+ Add Custom Shortcut**, **Reset Defaults**, and one-click **Save & Apply** with instant `hyprctl reload`.

### 4. Graphical Installer ("hello / hola") & Optional Companion Apps
<div align="center">
<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/media/installer-hello.png" alt="MacInstaller Hello Intro" /><br/>
      <sub><b>Apple "hello / hola" Handwriting Intro</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/media/installer-install.png" alt="MacInstaller Options" /><br/>
      <sub><b>MacNux Features & Clean Setup</b></sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/media/installer-apps.png" alt="MacInstaller Optional Apps" /><br/>
      <sub><b>Optional Apps: iPhone Mirroring & NuxCode</b></sub>
    </td>
  </tr>
</table>
</div>

- **Clean First-Time Setup (`--fresh-defaults`):** Ships zero personal user data or hardcoded paths (`$HOME`-relative everywhere), initializing clean starter configs for `hyprland.lua`, `macshell.lua`, `genie.lua`, `macshell-keybinds.lua`, `gemini_config.json`, and `siri_settings.json`.
- **Optional Companion Apps (`Apps` pane):**
  - **iPhone Mirroring:** Wireless AirPlay screen mirroring & optional USB mouse/keyboard control for iPhone.
  - **NuxCode:** Liquid Glass Multi-Language & Real iOS Simulator IDE built in Rust + Slint.

### 5. MacLock & MacGreeter
- **MacLock:** macOS Tahoe lock screen with live media album art, synced lyrics, customizable clock depth cutout, and `hypridle` sleep-lock integration.
- **MacGreeter:** Optional `greetd` display manager integration (`./install.sh --login-screen`) that mirrors your MacLock wallpaper, avatar, and clock at boot.

---

## Performance & Optimization Highlights

- **Zero-copy Wayland `ScreencopyView`:** Stage Manager and Dock previews stream directly via `wlr-screencopy` with quiet-capture gating during transitions.
- **FBO-free UI & Lean Effects:** Avoids expensive offscreen `MultiEffect` allocations during active motion; **Low-Power Mode** (`--low-power`) disables live capture & Dock magnification on older GPUs.
- **Single-Reload Atomic Sync:** `install.sh` uses `rsync --delay-updates` so Quickshell never reloads half-copied QML trees.
- **Non-destructive Hyprland Integration:** Existing `hyprland.lua` / `macshell.lua` files are automatically backed up (`*.macshell-backup`) before writing clean templates.

---

## Quick Installation

```bash
git clone https://github.com/4sakenme/MacOsSHell-New.git MacShell
cd MacShell
./install.sh --gui
```

Or run a full clean headless/CLI installation with all MacNux features enabled:

```bash
./install.sh --yes --stage-manager --genie --ai --fresh-defaults
```

### Installer CLI Options

| Flag | Description |
| --- | --- |
| `--gui` | Launch the graphical **MacShell Installer** (`MacInstaller`) |
| `--stage-manager` / `--no-stage-manager` | Build & install native C++ Stage Manager (`libmacnux_stage.so`) *(default: on)* |
| `--genie` / `--no-genie` | Install Genie (`hyprglass.so`, `macshell-genie`, `genie.lua`) *(default: on)* |
| `--ai` / `--no-ai` | Initialize Apple Intelligence & Siri defaults *(default: on)* |
| `--siri-mode <voice\|type\|manual>` | Set default Siri activation mode *(default: `type`)* |
| `--fresh-defaults` | Write clean customizable defaults & starter `hyprland.lua` (backs up existing config) |
| `--reset-hyprland` | Replace `~/.config/hypr/hyprland.lua` with the clean MacShell Lua template |
| `--install-app <nuxcode\|iphone-mirror>` | Install optional companion apps |
| `--login-screen` / `--remove-login-screen` | Enable or revert `greetd` + `MacGreeter` login screen |
| `--doctor` | Diagnose Wayland, QML modules, shaders, services, and Hyprland config |
| `--low-power` | Disable live window capture and Dock magnification for lower-end hardware |

---

## Default Keybinds

All keybinds are customizable visually in **System Settings → Keyboard** or in `~/.config/macshell/keybinds.json`:

| Shortcut | Action |
| --- | --- |
| `SUPER + Space` | Toggle Spotlight Search |
| `SUPER + SHIFT + Space` | Summon Apple Intelligence & Siri |
| `SUPER + ,` (`comma`) | Toggle System Settings |
| `SUPER + V` | Clipboard History |
| `SUPER + .` (`period`) | Emoji Picker |
| `SUPER + ALT + W` | Wallpaper Picker |
| `PRINT` / `SUPER + SHIFT + S` | Region Screenshot |
| `SUPER + L` | Lock Screen (`MacLock`) |
| `SUPER + Q` / `SUPER + SHIFT + Q` | Close Window (Genie) / Force Close |
| `SUPER + M` / `SUPER + SHIFT + M` | Minimize / Restore Window (Genie) |
| `SUPER + H` | Minimize Active Window to Dock |
| `ALT + TAB` / `SUPER + TAB` | macOS App Switcher |
| `SUPER + O` / `SUPER + J` | Toggle Floating / Toggle Split |
| `SUPER + T` / `E` / `W` / `C` | Terminal (`kitty`) / Files (`nautilus`) / Browser (`firefox`) / Code |
| `SUPER + 1..9, 0` | Switch Workspace (`SHIFT` moves active window) |

---

## Credits & License

- Upstream base: [0-ss/MacShell](https://github.com/0-ss/MacShell)
- Genie & Liquid Glass compositor plugin: [shlok-shinde/hyprglass](https://github.com/shlok-shinde/hyprglass)
- Built on [Hyprland](https://hyprland.org/) & [Quickshell](https://quickshell.outfoxxed.me/)

Licensed under the terms in [LICENSE](LICENSE).
