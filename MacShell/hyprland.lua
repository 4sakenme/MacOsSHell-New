-- Clean MacShell Hyprland Lua configuration (Hyprland 0.55+)
-- Generated as a customizable starter template so every setting can be adjusted cleanly.

-- Monitor setup (auto-detect preferred resolution & scale 1)
hl.monitor("", "preferred", "auto", 1)

-- Input defaults (also controllable via System Settings -> Keyboard / Mouse / Trackpad)
hl.config({
    input = {
        kb_layout = "us",
        repeat_rate = 35,
        repeat_delay = 250,
        follow_mouse = 1,
        touchpad = {
            natural_scroll = true,
            tap_to_click = true,
            disable_while_typing = true,
        },
    },
    general = {
        gaps_in = 6,
        gaps_out = 10,
        border_size = 1,
        layout = "dwindle",
    },
    decoration = {
        rounding = 12,
        blur = {
            enabled = true,
            size = 6,
            passes = 3,
        },
    },
    animations = {
        enabled = true,
    },
})

-- >>> MacShell (added by install.sh) >>>
-- Load the generated MacShell autostart, plugins, and keybind module.
require("macshell")
-- Liquid Glass: blur behind the shell surfaces
hl.layer_rule({ name = "macdock",  match = { namespace = "macdock"  }, blur = true, ignore_alpha = 0.2,  no_anim = true })
hl.layer_rule({ name = "macspot",  match = { namespace = "macspot"  }, blur = true, ignore_alpha = 0.05, no_anim = true })
hl.layer_rule({ name = "macbarbg", match = { namespace = "macbarbg" }, blur = true, ignore_alpha = 0.05, no_anim = true })
hl.layer_rule({ name = "macshot",  match = { namespace = "macshot"  }, no_anim = true })
hl.layer_rule({ name = "macstage", match = { namespace = "macstage" }, no_anim = true })
-- <<< MacShell <<<
