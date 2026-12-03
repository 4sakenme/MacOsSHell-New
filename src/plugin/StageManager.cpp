#include "StageManager.hpp"
#include "StageRenderer.hpp"

#include <algorithm>
#include <cctype>
#include <format>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/workspace/HLWorkspace.hpp>

namespace MacNux {

namespace {

std::string lowercase(std::string s) {
    for (char& c : s)
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

std::string jsonEscape(const std::string& s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (char c : s) {
        if (c == '"' || c == '\\') {
            out.push_back('\\');
            out.push_back(c);
        } else if (static_cast<unsigned char>(c) >= 0x20) {
            out.push_back(c);
        }
    }
    return out;
}

void dispatchCmd(const std::string& lua, const std::string& legacy) {
    const auto res = HyprlandAPI::invokeHyprctlCommand("dispatch", lua);
    if (!res.starts_with("ok"))
        HyprlandAPI::invokeHyprctlCommand("dispatch", legacy);
}

PHLWORKSPACE activeNormalWorkspace() {
    if (auto mon = Desktop::focusState()->monitor()) {
        if (mon->m_activeWorkspace && !mon->m_activeWorkspace->addressableName().starts_with("special:"))
            return mon->m_activeWorkspace;
    }
    if (auto w = Desktop::focusState()->window()) {
        if (w->m_workspace && !w->onSpecialWorkspace())
            return w->m_workspace;
    }
    for (const auto& m : State::monitorState()->monitors()) {
        if (m && m->m_activeWorkspace && !m->m_activeWorkspace->addressableName().starts_with("special:"))
            return m->m_activeWorkspace;
    }
    return nullptr;
}

PHLWORKSPACE findWorkspaceByName(const std::string& name) {
    for (const auto& m : State::monitorState()->monitors()) {
        if (m && m->m_activeWorkspace && m->m_activeWorkspace->addressableName() == name)
            return m->m_activeWorkspace;
    }
    if (Desktop::windowState()) {
        for (const auto& w : Desktop::windowState()->windows()) {
            if (w && w->m_workspace && w->m_workspace->addressableName() == name)
                return w->m_workspace;
        }
    }
    return activeNormalWorkspace();
}

void positionInStageArea(const PHLWINDOW& w, int cascadeIndex) {
    if (!w || !w->mapped())
        return;
    auto mon = w->m_monitor.lock();
    if (!mon)
        mon = Desktop::focusState()->monitor();
    if (!mon)
        return;

    std::string a = std::format("0x{:x}", reinterpret_cast<uintptr_t>(w.get()));
    if (!w->isFloating()) {
        dispatchCmd(
            std::format("hl.dsp.window.float({{ action = \"set\", window = \"address:{}\" }})", a),
            std::format("setfloating address:{}", a));
    }

    double stageL = mon->m_position.x + 178.0;
    double stageT = mon->m_position.y + 38.0;
    double stageW = std::max(400.0, mon->m_size.x - 194.0);
    double stageH = std::max(300.0, mon->m_size.y - 126.0);

    CBox   cur = w->getWindowMainSurfaceBox();
    double ww  = cur.w > 120.0 ? std::min(cur.w, stageW) : std::min(1260.0, stageW * 0.85);
    double wh  = cur.h > 100.0 ? std::min(cur.h, stageH) : std::min(820.0, stageH * 0.88);
    double wx  = stageL + std::max(0.0, (stageW - ww) * 0.5) + static_cast<double>(cascadeIndex) * 28.0;
    double wy  = stageT + std::max(0.0, (stageH - wh) * 0.5) + static_cast<double>(cascadeIndex) * 28.0;
    wx         = std::min(wx, stageL + stageW - ww);
    wy         = std::min(wy, stageT + stageH - wh);

    dispatchCmd(
        std::format("hl.dsp.window.resize({{ x = {}, y = {}, \"exact\", window = \"address:{}\" }})",
                    static_cast<int>(ww), static_cast<int>(wh), a),
        std::format("resizewindowpixel exact {} {},address:{}",
                    static_cast<int>(ww), static_cast<int>(wh), a));
    dispatchCmd(
        std::format("hl.dsp.window.move({{ x = {}, y = {}, \"exact\", window = \"address:{}\" }})",
                    static_cast<int>(wx), static_cast<int>(wy), a),
        std::format("movewindowpixel exact {} {},address:{}",
                    static_cast<int>(wx), static_cast<int>(wy), a));
}

} // namespace

std::string CStageManager::currentNormalWs() {
    if (auto ws = activeNormalWorkspace()) {
        s_currentWs = ws->addressableName();
    }
    return s_currentWs;
}

void CStageManager::init(CIpcServer* ipc) {
    s_ipc = ipc;
    s_groups.clear();
    s_activeGroupByWs.clear();
    s_lastCenterGeo.clear();
    s_nextGroupId = 1;
    currentNormalWs();

    if (Desktop::windowState()) {
        auto activeW = Desktop::focusState()->window();
        for (const auto& w : Desktop::windowState()->windows()) {
            if (!isManagedWindow(w))
                continue;
            std::string wsKey = (w->m_workspace && !w->onSpecialWorkspace())
                                    ? w->m_workspace->addressableName()
                                    : s_currentWs;
            SStageGroup* target = nullptr;
            for (auto& g : s_groups) {
                if (g.homeWs == wsKey) {
                    target = &g;
                    break;
                }
            }
            if (!target) {
                SStageGroup g;
                g.groupId   = s_nextGroupId++;
                g.homeWs    = wsKey;
                g.specialWs = std::format("special:stage_{}", g.groupId);
                g.appClass  = w->metadata().appID();
                g.title     = w->metadata().title();
                s_groups.push_back(std::move(g));
                target = &s_groups.back();
            }
            target->windows.emplace_back(w);
            s_lastCenterGeo[reinterpret_cast<uintptr_t>(w.get())] = w->getFullWindowBoundingBox();
            if (w == activeW || !s_activeGroupByWs.contains(wsKey))
                s_activeGroupByWs[wsKey] = target->groupId;
        }
    }

    s_openListener   = Event::bus()->m_events.window.openLate.listen([](PHLWINDOW w) { onWindowOpen(w); });
    s_closeListener  = Event::bus()->m_events.window.close.listen([](PHLWINDOW w) { onWindowClose(w); });
    s_activeListener = Event::bus()->m_events.window.active.listen([](PHLWINDOW w, Desktop::eFocusReason) { onWindowActive(w); });
    s_wsListener       = Event::bus()->m_events.workspace.active.listen([](PHLWORKSPACE ws) { onWorkspaceActive(ws); });
    s_mouseListener    = Event::bus()->m_events.input.mouse.move.listen([](Vector2D pos, Event::SCallbackInfo&) { onMouseMove(pos); });
    s_mouseBtnListener = Event::bus()->m_events.input.mouse.button.listen([](const IPointer::SButtonEvent& ev, Event::SCallbackInfo&) {
        onMouseButton(ev.button, static_cast<uint32_t>(ev.state));
    });
}

void CStageManager::shutdown() {
    s_openListener.reset();
    s_closeListener.reset();
    s_activeListener.reset();
    s_wsListener.reset();
    s_mouseListener.reset();
    s_mouseBtnListener.reset();

    s_groups.clear();
    s_activeGroupByWs.clear();
    s_lastCenterGeo.clear();
    s_ipc = nullptr;
}

bool CStageManager::isManagedWindow(const PHLWINDOW& w) {
    if (!w || !w->mapped() || w->isHidden())
        return false;
    const auto cls = lowercase(w->metadata().appID());
    if (cls == "org.quickshell" || cls == "quickshell" || cls.empty())
        return false;
    if (cls.find("xdg-desktop-portal") != std::string::npos || cls.find("portal") != std::string::npos ||
        cls.find("polkit") != std::string::npos || cls.find("pinentry") != std::string::npos ||
        cls == "zenity" || cls == "kdialog" || cls.find("gcr-prompter") != std::string::npos ||
        cls == "nm-connection-editor" || cls.find("filechooser") != std::string::npos ||
        cls == "yad" || cls == "rofi" || cls == "wofi" || cls == "fuzzel" ||
        cls.find("pavucontrol") != std::string::npos || cls.find("blueman") != std::string::npos ||
        cls.find("nm-") != std::string::npos || cls.find("hyprpolkit") != std::string::npos ||
        cls.find("xdg-") != std::string::npos ||
        (cls.find("wine") != std::string::npos && w->isFloating()))
        return false;
    if (cls.find("robloxstudio") != std::string::npos) {
        const auto title = w->metadata().title();
        if (title.empty() || title == "RobloxStudio")
            return false;
    }
    if (w->isFloating()) {
        CBox sb = w->getWindowMainSurfaceBox();
        if (sb.w > 0 && sb.w < 560.0 && sb.h > 0 && sb.h < 400.0)
            return false;
    }
    if (w->m_workspace && w->m_workspace->addressableName() == "special:minimized")
        return false;
    return true;
}

std::string CStageManager::addrOf(const PHLWINDOW& w) {
    return std::format("0x{:x}", reinterpret_cast<uintptr_t>(w.get()));
}

CBox CStageManager::stripSlotFor(const PHLMONITOR& mon, size_t visualIndex) {
    double mx     = mon ? mon->m_position.x : 0.0;
    double my     = mon ? mon->m_position.y : 0.0;
    double mh     = mon ? mon->m_size.y : 1080.0;
    double cardW  = 148.0;
    double cardH  = 96.0;
    double gap    = 20.0;
    double startY = my + std::max(60.0, (mh - 4 * (cardH + gap)) * 0.5);
    return CBox{mx + 16.0, startY + static_cast<double>(visualIndex) * (cardH + gap), cardW, cardH};
}

void CStageManager::unparkGroup(const SStageGroup& grp, PHLWORKSPACE targetWs) {
    if (!targetWs)
        return;
    std::string wsName = targetWs->addressableName();
    for (const auto& wr : grp.windows) {
        auto w = wr.lock();
        if (!w || !w->mapped())
            continue;
        std::string a = addrOf(w);
        dispatchCmd(
            std::format("hl.dsp.window.move({{ workspace = \"{}\", follow = false, window = \"address:{}\" }})", wsName, a),
            std::format("movetoworkspacesilent {},address:{}", wsName, a));
        w->alpha()[Desktop::View::WINDOW_ALPHA_FADE]->setValueAndWarp(1.0f);
    }
}

void CStageManager::pruneDead() {
    for (auto& g : s_groups) {
        std::erase_if(g.windows, [](const PHLWINDOWREF& wr) {
            auto w = wr.lock();
            return !w || !w->mapped();
        });
    }
    std::erase_if(s_groups, [](const SStageGroup& g) { return g.windows.empty(); });
}

void CStageManager::setEnabled(bool enabled) {
    if (s_enabled == enabled)
        return;
    s_enabled = enabled;
    if (!s_enabled) {
        for (const auto& g : s_groups) {
            int activeForWs = s_activeGroupByWs.contains(g.homeWs) ? s_activeGroupByWs[g.homeWs] : 0;
            if (g.groupId != activeForWs)
                unparkGroup(g, findWorkspaceByName(g.homeWs));
        }
    }
    if (s_ipc)
        s_ipc->broadcast(std::format("{{\"event\":\"stage_toggled\",\"enabled\":{}}}", s_enabled ? "true" : "false"));
}

bool CStageManager::activateGroup(int groupId, std::optional<CBox> clickedSlot) {
    pruneDead();
    auto targetIt = std::find_if(s_groups.begin(), s_groups.end(), [groupId](const SStageGroup& g) { return g.groupId == groupId; });
    if (targetIt == s_groups.end())
        return false;

    if (s_desktopRevealed)
        s_desktopRevealed = false;

    const std::string wsKey = targetIt->homeWs;
    int               curActiveId = s_activeGroupByWs.contains(wsKey) ? s_activeGroupByWs[wsKey] : 0;
    bool              anyParked = false;
    for (const auto& wr : targetIt->windows) {
        if (auto w = wr.lock(); w && w->mapped() && w->onSpecialWorkspace()) {
            anyParked = true;
            break;
        }
    }
    if (targetIt->groupId == curActiveId && !anyParked) {
        for (const auto& wr : targetIt->windows) {
            if (auto w = wr.lock(); w && w->mapped()) {
                std::string a = addrOf(w);
                dispatchCmd(
                    std::format("hl.dsp.focus({{ window = \"address:{}\" }})", a),
                    std::format("focuswindow address:{}", a));
                dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
                break;
            }
        }
        return true;
    }

    auto ws = findWorkspaceByName(wsKey);
    if (!ws)
        return false;

    SStageGroup incoming = *targetIt;
    auto        mon      = Desktop::focusState()->monitor();
    CBox        slot     = clickedSlot.value_or(stripSlotFor(mon, 0));

    s_switching = true;

    // 1. Fly out current active group on THIS workspace into the exact clicked slot, then park
    auto curIt = std::find_if(s_groups.begin(), s_groups.end(), [curActiveId, &wsKey](const SStageGroup& g) {
        return g.groupId == curActiveId && g.homeWs == wsKey;
    });
    if (curIt != s_groups.end()) {
        SStageGroup outgoing = *curIt;
        for (const auto& wr : outgoing.windows) {
            auto w = wr.lock();
            if (!w || !w->mapped())
                continue;
            CStageRenderer::flushAndCancelFor(w);
            s_lastCenterGeo[reinterpret_cast<uintptr_t>(w.get())] = w->getFullWindowBoundingBox();
            std::string special = outgoing.specialWs;
            CStageRenderer::flyOutToStrip(w, slot, [special](PHLWINDOW win) {
                if (!win || !win->mapped())
                    return;
                std::string a = std::format("0x{:x}", reinterpret_cast<uintptr_t>(win.get()));
                dispatchCmd(
                    std::format("hl.dsp.window.move({{ workspace = \"{}\", follow = false, window = \"address:{}\" }})", special, a),
                    std::format("movetoworkspacesilent {},address:{}", special, a));
            });
        }
    }

    // 2. Unpark incoming group onto its home workspace, raise Z-order above outgoing, and glide in
    unparkGroup(incoming, ws);
    PHLWINDOW primaryWin;
    for (const auto& wr : incoming.windows) {
        if (auto w = wr.lock()) {
            if (!primaryWin)
                primaryWin = w;
        }
    }
    if (primaryWin) {
        std::string a = addrOf(primaryWin);
        dispatchCmd(
            std::format("hl.dsp.focus({{ window = \"address:{}\" }})", a),
            std::format("focuswindow address:{}", a));
        dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
    }
    for (const auto& wr : incoming.windows) {
        if (auto w = wr.lock())
            CStageRenderer::flyInFromStrip(w, slot);
    }

    s_activeGroupByWs[wsKey] = groupId;

    auto curIt2 = std::find_if(s_groups.begin(), s_groups.end(), [curActiveId, &wsKey](const SStageGroup& g) {
        return g.groupId == curActiveId && g.homeWs == wsKey;
    });
    auto it = std::find_if(s_groups.begin(), s_groups.end(), [groupId](const SStageGroup& g) { return g.groupId == groupId; });
    if (curIt2 != s_groups.end() && it != s_groups.end() && curIt2 != it)
        std::iter_swap(curIt2, it);

    s_switching = false;
    updateAutoHide();
    broadcastGroups();
    if (s_ipc)
        s_ipc->broadcast(std::format("{{\"event\":\"active_group_changed\",\"groupId\":{}}}", groupId));
    return true;
}

bool CStageManager::activateByAddress(const std::string& addrHex) {
    pruneDead();
    std::string needle = lowercase(addrHex);
    if (!needle.starts_with("0x"))
        needle = "0x" + needle;

    for (const auto& g : s_groups) {
        for (const auto& wr : g.windows) {
            if (auto w = wr.lock(); w && lowercase(addrOf(w)) == needle) {
                if (g.homeWs != currentNormalWs()) {
                    dispatchCmd(
                        std::format("hl.dsp.focus({{ workspace = \"{}\" }})", g.homeWs),
                        std::format("workspace {}", g.homeWs));
                }
                return activateGroup(g.groupId);
            }
        }
    }

    // Rescue orphaned/parked windows not currently tracked in s_groups
    if (Desktop::windowState()) {
        for (const auto& w : Desktop::windowState()->windows()) {
            if (!w || !w->mapped())
                continue;
            if (lowercase(addrOf(w)) == needle) {
                std::string wsName = currentNormalWs();
                std::string a = addrOf(w);
                if (w->onSpecialWorkspace()) {
                    dispatchCmd(
                        std::format("hl.dsp.window.move({{ workspace = \"{}\", follow = false, window = \"address:{}\" }})", wsName, a),
                        std::format("movetoworkspacesilent {},address:{}", wsName, a));
                    w->alpha()[Desktop::View::WINDOW_ALPHA_FADE]->setValueAndWarp(1.0f);
                }
                dispatchCmd(
                    std::format("hl.dsp.focus({{ window = \"address:{}\" }})", a),
                    std::format("focuswindow address:{}", a));
                dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
                return true;
            }
        }
    }
    return false;
}

bool CStageManager::groupIntoActive(const std::string& addrHex) {
    pruneDead();
    const std::string wsKey = currentNormalWs();
    auto              ws    = findWorkspaceByName(wsKey);
    if (!ws)
        return false;

    std::string needle = lowercase(addrHex);
    if (!needle.starts_with("0x"))
        needle = "0x" + needle;

    PHLWINDOW found;
    int       srcGroupIdx = -1;
    for (size_t gi = 0; gi < s_groups.size(); ++gi) {
        for (const auto& wr : s_groups[gi].windows) {
            if (auto w = wr.lock(); w && lowercase(addrOf(w)) == needle) {
                found       = w;
                srcGroupIdx = static_cast<int>(gi);
                break;
            }
        }
        if (found)
            break;
    }
    if (!found)
        return false;

    int  curActiveId = s_activeGroupByWs.contains(wsKey) ? s_activeGroupByWs[wsKey] : 0;
    auto actIt       = std::find_if(s_groups.begin(), s_groups.end(), [curActiveId, &wsKey](const SStageGroup& g) {
        return g.groupId == curActiveId && g.homeWs == wsKey;
    });
    if (actIt == s_groups.end())
        return false;
    if (srcGroupIdx >= 0 && s_groups[srcGroupIdx].groupId == curActiveId)
        return true;

    if (srcGroupIdx >= 0) {
        auto& sw = s_groups[srcGroupIdx].windows;
        std::erase_if(sw, [&](const PHLWINDOWREF& wr) { return wr.lock() == found; });
    }

    actIt->windows.emplace_back(found);
    std::string a      = addrOf(found);
    std::string wsName = ws->addressableName();
    dispatchCmd(
        std::format("hl.dsp.window.move({{ workspace = \"{}\", follow = false, window = \"address:{}\" }})", wsName, a),
        std::format("movetoworkspacesilent {},address:{}", wsName, a));

    CStageRenderer::flyInFromStrip(found, stripSlotFor(found->m_monitor.lock(), 0));
    pruneDead();
    broadcastGroups();
    return true;
}

void CStageManager::onWindowOpen(PHLWINDOW w) {
    if (!isManagedWindow(w))
        return;
    pruneDead();

    std::string wsKey = (w->m_workspace && !w->onSpecialWorkspace())
                            ? w->m_workspace->addressableName()
                            : currentNormalWs();

    int curActiveId = s_activeGroupByWs.contains(wsKey) ? s_activeGroupByWs[wsKey] : 0;
    if (s_enabled && curActiveId != 0) {
        auto curIt = std::find_if(s_groups.begin(), s_groups.end(), [curActiveId, &wsKey](const SStageGroup& grp) {
            return grp.groupId == curActiveId && grp.homeWs == wsKey;
        });
        if (curIt != s_groups.end()) {
            // Same appClass -> group into current Stage with macOS cascade offset
            if (lowercase(curIt->appClass) == lowercase(w->metadata().appID())) {
                int cascadeIdx = static_cast<int>(curIt->windows.size());
                positionInStageArea(w, cascadeIdx);
                curIt->windows.emplace_back(w);
                s_lastCenterGeo[reinterpret_cast<uintptr_t>(w.get())] = w->getFullWindowBoundingBox();
                updateAutoHide();
                broadcastGroups();
                return;
            }
            // Different app -> center new app cleanly and fly out + park previous Stage
            positionInStageArea(w, 0);
            auto mon  = w->m_monitor.lock();
            CBox slot = stripSlotFor(mon, 0);
            for (const auto& wr : curIt->windows) {
                if (auto cw = wr.lock(); cw && cw != w) {
                    CStageRenderer::flushAndCancelFor(cw);
                    s_lastCenterGeo[reinterpret_cast<uintptr_t>(cw.get())] = cw->getFullWindowBoundingBox();
                    std::string special = curIt->specialWs;
                    CStageRenderer::flyOutToStrip(cw, slot, [special](PHLWINDOW win) {
                        if (!win || !win->mapped())
                            return;
                        std::string a = std::format("0x{:x}", reinterpret_cast<uintptr_t>(win.get()));
                        dispatchCmd(
                            std::format("hl.dsp.window.move({{ workspace = \"{}\", follow = false, window = \"address:{}\" }})", special, a),
                            std::format("movetoworkspacesilent {},address:{}", special, a));
                    });
                }
            }
        }
    } else if (s_enabled) {
        positionInStageArea(w, 0);
    }

    SStageGroup g;
    g.groupId   = s_nextGroupId++;
    g.homeWs    = wsKey;
    g.specialWs = std::format("special:stage_{}", g.groupId);
    g.appClass  = w->metadata().appID();
    g.title     = w->metadata().title();
    g.windows.emplace_back(w);
    s_lastCenterGeo[reinterpret_cast<uintptr_t>(w.get())] = w->getFullWindowBoundingBox();

    s_groups.insert(s_groups.begin(), std::move(g));
    s_activeGroupByWs[wsKey] = s_groups.front().groupId;
    updateAutoHide();
    broadcastGroups();
}

void CStageManager::onWindowClose(PHLWINDOW w) {
    if (!w)
        return;
    CStageRenderer::cancelFor(w);
    s_lastCenterGeo.erase(reinterpret_cast<uintptr_t>(w.get()));
    for (auto& g : s_groups) {
        std::erase_if(g.windows, [&](const PHLWINDOWREF& wr) { return wr.lock() == w; });
    }
    pruneDead();
    for (auto it = s_activeGroupByWs.begin(); it != s_activeGroupByWs.end();) {
        const std::string& wsKey = it->first;
        int                gid   = it->second;
        bool               exists = std::any_of(s_groups.begin(), s_groups.end(), [gid, &wsKey](const SStageGroup& g) {
            return g.groupId == gid && g.homeWs == wsKey;
        });
        if (!exists) {
            auto rep = std::find_if(s_groups.begin(), s_groups.end(), [&wsKey](const SStageGroup& g) { return g.homeWs == wsKey; });
            if (rep != s_groups.end()) {
                it->second = rep->groupId;
                auto ws    = findWorkspaceByName(wsKey);
                unparkGroup(*rep, ws);
                if (!rep->windows.empty()) {
                    if (auto rw = rep->windows.front().lock()) {
                        std::string a = addrOf(rw);
                        dispatchCmd(
                            std::format("hl.dsp.focus({{ window = \"address:{}\" }})", a),
                            std::format("focuswindow address:{}", a));
                        dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
                    }
                }
                ++it;
            } else {
                it = s_activeGroupByWs.erase(it);
            }
        } else {
            ++it;
        }
    }
    updateAutoHide();
    broadcastGroups();
}

void CStageManager::onWindowActive(PHLWINDOW w) {
    if (s_switching || !w)
        return;
    bool inGroup = false;
    for (const auto& g : s_groups) {
        for (const auto& wr : g.windows) {
            if (wr.lock() == w) {
                inGroup = true;
                if (w->m_workspace && w->m_workspace->addressableName().starts_with("special:stage_")) {
                    activateGroup(g.groupId);
                    return;
                }
                if (!s_activeGroupByWs.contains(g.homeWs) || s_activeGroupByWs[g.homeWs] != g.groupId) {
                    s_activeGroupByWs[g.homeWs] = g.groupId;
                    if (s_ipc)
                        s_ipc->broadcast(std::format("{{\"event\":\"active_group_changed\",\"groupId\":{}}}", g.groupId));
                }
                break;
            }
        }
    }
    // Always unpark orphaned special:stage_* windows on Alt+Tab / Super+Tab / focus
    if (!inGroup && w->m_workspace && w->m_workspace->addressableName().starts_with("special:stage_")) {
        std::string wsName = currentNormalWs();
        std::string a = addrOf(w);
        dispatchCmd(
            std::format("hl.dsp.window.move({{ workspace = \"{}\", follow = false, window = \"address:{}\" }})", wsName, a),
            std::format("movetoworkspacesilent {},address:{}", wsName, a));
        w->alpha()[Desktop::View::WINDOW_ALPHA_FADE]->setValueAndWarp(1.0f);
        dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
    }
    updateAutoHide();
}

void CStageManager::onWorkspaceActive(PHLWORKSPACE ws) {
    if (!ws)
        return;
    std::string name = ws->addressableName();
    if (name.starts_with("special:"))
        return;
    if (name != s_currentWs) {
        s_currentWs = name;
        updateAutoHide();
        broadcastGroups();
    }
}

void CStageManager::onMouseMove(const Vector2D& pos) {
    if (!s_enabled)
        return;
    auto   mon = Desktop::focusState()->monitor();
    double mx  = mon ? mon->m_position.x : 0.0;
    if (pos.x <= mx + 4.0 && s_autoHidden) {
        s_autoHidden = false;
        if (s_ipc)
            s_ipc->broadcast("{\"event\":\"auto_hide_changed\",\"hidden\":false}");
    } else if (pos.x > mx + 170.0) {
        updateAutoHide();
    }
}

void CStageManager::toggleDesktopReveal() {
    if (!s_enabled)
        return;
    pruneDead();
    const std::string wsKey       = currentNormalWs();
    int               curActiveId = s_activeGroupByWs.contains(wsKey) ? s_activeGroupByWs[wsKey] : 0;
    auto              actIt       = std::find_if(s_groups.begin(), s_groups.end(), [curActiveId, &wsKey](const SStageGroup& g) {
        return g.groupId == curActiveId && g.homeWs == wsKey;
    });
    if (actIt == s_groups.end())
        return;

    s_desktopRevealed = !s_desktopRevealed;
    if (s_desktopRevealed) {
        for (const auto& wr : actIt->windows) {
            if (auto w = wr.lock(); w && w->mapped()) {
                CStageRenderer::flushAndCancelFor(w);
                CStageRenderer::flyDesktopReveal(w, true, [](PHLWINDOW win) {
                    if (!win || !win->mapped())
                        return;
                    std::string a = std::format("0x{:x}", reinterpret_cast<uintptr_t>(win.get()));
                    dispatchCmd(
                        std::format("hl.dsp.window.move({{ workspace = \"special:stage_desktop\", follow = false, window = \"address:{}\" }})", a),
                        std::format("movetoworkspacesilent special:stage_desktop,address:{}", a));
                });
            }
        }
    } else {
        auto ws = findWorkspaceByName(wsKey);
        unparkGroup(*actIt, ws);
        for (const auto& wr : actIt->windows) {
            if (auto w = wr.lock(); w && w->mapped())
                CStageRenderer::flyDesktopReveal(w, false, nullptr);
        }
        if (!actIt->windows.empty()) {
            if (auto pw = actIt->windows.front().lock()) {
                std::string a = addrOf(pw);
                dispatchCmd(std::format("hl.dsp.focus({{ window = \"address:{}\" }})", a),
                            std::format("focuswindow address:{}", a));
                dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
            }
        }
    }
    if (s_ipc)
        s_ipc->broadcast(std::format("{{\"event\":\"desktop_revealed\",\"revealed\":{}}}", s_desktopRevealed ? "true" : "false"));
}

void CStageManager::onMouseButton(uint32_t button, uint32_t state) {
    // Left click press (BTN_LEFT = 272, WL_POINTER_BUTTON_STATE_PRESSED = 1)
    if (!s_enabled || button != 272 || state != 1 || !g_pInputManager)
        return;

    auto mon = Desktop::focusState()->monitor();
    if (!mon)
        return;
    Vector2D pos = g_pInputManager->getMouseCoordsInternal();
    // Ignore top Menu Bar, bottom Dock, and left Stage strip
    if (pos.x <= mon->m_position.x + 175.0 ||
        pos.y <= mon->m_position.y + 34.0 ||
        pos.y >= mon->m_position.y + mon->m_size.y - 84.0)
        return;

    // Check if click landed on any mapped window on current workspace
    if (!s_desktopRevealed && Desktop::windowState()) {
        std::string wsKey = currentNormalWs();
        for (const auto& w : Desktop::windowState()->windows()) {
            if (!w || !w->mapped() || w->isHidden())
                continue;
            if (w->m_workspace && w->m_workspace->addressableName() != wsKey)
                continue;
            CBox b = w->getWindowMainSurfaceBox();
            if (pos.x >= b.x && pos.x <= b.x + b.w && pos.y >= b.y && pos.y <= b.y + b.h)
                return;
        }
    }

    toggleDesktopReveal();
}

void CStageManager::updateAutoHide() {
    auto w    = Desktop::focusState()->window();
    auto mon  = Desktop::focusState()->monitor();
    bool hide = false;
    if (w && w->mapped() && mon) {
        CBox b = w->getFullWindowBoundingBox();
        if (b.x < mon->m_position.x + 150.0)
            hide = true;
    }
    if (hide != s_autoHidden) {
        s_autoHidden = hide;
        if (s_ipc)
            s_ipc->broadcast(std::format("{{\"event\":\"auto_hide_changed\",\"hidden\":{}}}", s_autoHidden ? "true" : "false"));
    }
}

void CStageManager::broadcastGroups() {
    if (s_ipc)
        s_ipc->broadcast(stateJson());
}

std::string CStageManager::stateJson() {
    pruneDead();
    const std::string wsKey       = currentNormalWs();
    int               curActiveId = s_activeGroupByWs.contains(wsKey) ? s_activeGroupByWs[wsKey] : 0;

    std::string out = std::format("{{\"event\":\"groups_updated\",\"enabled\":{},\"autoHidden\":{},\"currentWs\":\"{}\",\"activeGroup\":{},\"groups\":[",
                                  s_enabled ? "true" : "false",
                                  s_autoHidden ? "true" : "false",
                                  jsonEscape(wsKey),
                                  curActiveId);
    bool firstG = true;
    for (const auto& g : s_groups) {
        if (g.homeWs != wsKey)
            continue;
        if (!firstG)
            out += ",";
        firstG = false;
        out += std::format("{{\"groupId\":{},\"homeWs\":\"{}\",\"specialWs\":\"{}\",\"appClass\":\"{}\",\"title\":\"{}\",\"windows\":[",
                           g.groupId, jsonEscape(g.homeWs), jsonEscape(g.specialWs), jsonEscape(g.appClass), jsonEscape(g.title));
        bool firstW = true;
        for (const auto& wr : g.windows) {
            if (auto w = wr.lock()) {
                if (!firstW)
                    out += ",";
                firstW = false;
                out += std::format("\"{}\"", addrOf(w));
            }
        }
        out += "]}";
    }
    out += "]}";
    return out;
}

} // namespace MacNux
