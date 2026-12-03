#include "StageManager.hpp"
#include "StageRenderer.hpp"

#include <algorithm>
#include <cctype>
#include <format>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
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

PHLWORKSPACE activeWorkspace() {
    if (auto w = Desktop::focusState()->window()) {
        if (w->m_workspace && !w->onSpecialWorkspace())
            return w->m_workspace;
    }
    if (auto mon = Desktop::focusState()->monitor()) {
        if (mon->m_activeWorkspace)
            return mon->m_activeWorkspace;
    }
    for (const auto& m : State::monitorState()->monitors()) {
        if (m && m->m_activeWorkspace)
            return m->m_activeWorkspace;
    }
    return nullptr;
}

} // namespace

void CStageManager::init(CIpcServer* ipc) {
    s_ipc = ipc;
    s_groups.clear();
    s_nextGroupId = 1;
    s_activeGroup = 0;

    // Seed existing mapped windows into MRU groups by workspace
    if (Desktop::windowState()) {
        auto activeW = Desktop::focusState()->window();
        for (const auto& w : Desktop::windowState()->windows()) {
            if (!isManagedWindow(w))
                continue;
            SStageGroup* target = nullptr;
            if (w->m_workspace) {
                for (auto& g : s_groups) {
                    if (!g.windows.empty()) {
                        if (auto gw = g.windows.front().lock(); gw && gw->m_workspace == w->m_workspace) {
                            target = &g;
                            break;
                        }
                    }
                }
            }
            if (!target) {
                SStageGroup g;
                g.groupId   = s_nextGroupId++;
                g.specialWs = std::format("special:stage_{}", g.groupId);
                g.appClass  = w->metadata().appID();
                g.title     = w->metadata().title();
                s_groups.push_back(std::move(g));
                target = &s_groups.back();
            }
            target->windows.emplace_back(w);
            if (w == activeW)
                s_activeGroup = target->groupId;
        }
        if (s_activeGroup == 0 && !s_groups.empty())
            s_activeGroup = s_groups.front().groupId;
    }

    s_openListener = Event::bus()->m_events.window.openLate.listen([](PHLWINDOW w) { onWindowOpen(w); });
    s_closeListener = Event::bus()->m_events.window.close.listen([](PHLWINDOW w) { onWindowClose(w); });
    s_activeListener = Event::bus()->m_events.window.active.listen([](PHLWINDOW w, Desktop::eFocusReason) { onWindowActive(w); });
    s_mouseListener = Event::bus()->m_events.input.mouse.move.listen([](Vector2D pos, Event::SCallbackInfo&) { onMouseMove(pos); });
}

void CStageManager::shutdown() {
    s_openListener.reset();
    s_closeListener.reset();
    s_activeListener.reset();
    s_mouseListener.reset();

    // Restore any parked windows back to active workspace before unloading
    auto ws = activeWorkspace();
    for (const auto& g : s_groups) {
        if (g.groupId != s_activeGroup)
            unparkGroup(g, ws);
    }
    s_groups.clear();
    s_ipc = nullptr;
}

bool CStageManager::isManagedWindow(const PHLWINDOW& w) {
    if (!w || !w->mapped() || w->isHidden())
        return false;
    const auto cls = lowercase(w->metadata().appID());
    if (cls == "org.quickshell" || cls == "quickshell" || cls.empty())
        return false;
    // Preserve Roblox Studio internal WebViews/toolbars
    if (cls.find("robloxstudio") != std::string::npos) {
        const auto title = w->metadata().title();
        if (title.empty() || title == "RobloxStudio")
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
    double mx = mon ? mon->m_position.x : 0.0;
    double my = mon ? mon->m_position.y : 0.0;
    double mh = mon ? mon->m_size.y : 1080.0;
    double cardW = 130.0;
    double cardH = 84.0;
    double gap   = 16.0;
    double startY = my + std::max(60.0, (mh - 4 * (cardH + gap)) * 0.5);
    return CBox{mx + 14.0, startY + static_cast<double>(visualIndex) * (cardH + gap), cardW, cardH};
}

void CStageManager::parkGroup(const SStageGroup& grp) {
    for (const auto& wr : grp.windows) {
        auto w = wr.lock();
        if (!w || !w->mapped())
            continue;
        std::string a = addrOf(w);
        dispatchCmd(
            std::format("hl.dsp.window.move({{ workspace = \"{}\", silent = true, window = \"address:{}\" }})", grp.specialWs, a),
            std::format("movetoworkspacesilent {},address:{}", grp.specialWs, a));
    }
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
            std::format("hl.dsp.window.move({{ workspace = {}, silent = true, window = \"address:{}\" }})", wsName, a),
            std::format("movetoworkspacesilent {},address:{}", wsName, a));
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
        auto ws = activeWorkspace();
        for (const auto& g : s_groups) {
            if (g.groupId != s_activeGroup)
                unparkGroup(g, ws);
        }
    }
    if (s_ipc)
        s_ipc->broadcast(std::format("{{\"event\":\"stage_toggled\",\"enabled\":{}}}", s_enabled ? "true" : "false"));
}

bool CStageManager::activateGroup(int groupId) {
    pruneDead();
    auto targetIt = std::find_if(s_groups.begin(), s_groups.end(), [groupId](const SStageGroup& g) { return g.groupId == groupId; });
    if (targetIt == s_groups.end())
        return false;

    if (targetIt->groupId == s_activeGroup)
        return true;

    auto ws = activeWorkspace();
    if (!ws)
        return false;

    SStageGroup incoming = *targetIt;
    auto        mon      = Desktop::focusState()->monitor();

    s_switching = true;

    // 1. Fly out current active group to its strip slot and park in special:stage_N
    auto curIt = std::find_if(s_groups.begin(), s_groups.end(), [](const SStageGroup& g) { return g.groupId == s_activeGroup; });
    if (curIt != s_groups.end()) {
        SStageGroup outgoing = *curIt;
        CBox        slot     = stripSlotFor(mon, 0);
        for (const auto& wr : outgoing.windows) {
            auto w = wr.lock();
            if (!w || !w->mapped())
                continue;
            std::string special = outgoing.specialWs;
            CStageRenderer::flyOutToStrip(w, slot, [special](PHLWINDOW win) {
                if (!win || !win->mapped())
                    return;
                std::string a = std::format("0x{:x}", reinterpret_cast<uintptr_t>(win.get()));
                dispatchCmd(
                    std::format("hl.dsp.window.move({{ workspace = \"{}\", silent = true, window = \"address:{}\" }})", special, a),
                    std::format("movetoworkspacesilent {},address:{}", special, a));
            });
        }
    }

    // 2. Unpark incoming group onto active workspace and fly it in smoothly from left strip
    unparkGroup(incoming, ws);
    CBox inSlot = stripSlotFor(mon, 0);
    PHLWINDOW primaryWin;
    for (const auto& wr : incoming.windows) {
        if (auto w = wr.lock()) {
            if (!primaryWin)
                primaryWin = w;
            CStageRenderer::flyInFromStrip(w, inSlot);
        }
    }
    if (primaryWin) {
        std::string a = addrOf(primaryWin);
        dispatchCmd(
            std::format("hl.dsp.focus({{ window = \"address:{}\" }})", a),
            std::format("focuswindow address:{}", a));
        dispatchCmd("hl.dsp.window.bring_to_top()", "bringactivetotop");
    }

    s_activeGroup = groupId;

    // Move activated group to front of MRU
    auto it = std::find_if(s_groups.begin(), s_groups.end(), [groupId](const SStageGroup& g) { return g.groupId == groupId; });
    if (it != s_groups.end() && it != s_groups.begin())
        std::rotate(s_groups.begin(), it, it + 1);

    s_switching = false;
    updateAutoHide();
    broadcastGroups();
    if (s_ipc)
        s_ipc->broadcast(std::format("{{\"event\":\"active_group_changed\",\"groupId\":{}}}", s_activeGroup));
    return true;
}

bool CStageManager::groupIntoActive(const std::string& addrHex) {
    pruneDead();
    auto ws = activeWorkspace();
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

    auto actIt = std::find_if(s_groups.begin(), s_groups.end(), [](const SStageGroup& g) { return g.groupId == s_activeGroup; });
    if (actIt == s_groups.end())
        return false;
    if (srcGroupIdx >= 0 && s_groups[srcGroupIdx].groupId == s_activeGroup)
        return true;

    // Remove from source group
    if (srcGroupIdx >= 0) {
        auto& sw = s_groups[srcGroupIdx].windows;
        std::erase_if(sw, [&](const PHLWINDOWREF& wr) { return wr.lock() == found; });
    }

    // Add to active group and fly in onto active workspace
    actIt->windows.push_back(PHLWINDOWREF{found});
    std::string a      = addrOf(found);
    std::string wsName = ws->addressableName();
    dispatchCmd(
        std::format("hl.dsp.window.move({{ workspace = {}, silent = true, window = \"address:{}\" }})", wsName, a),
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

    SStageGroup g;
    g.groupId   = s_nextGroupId++;
    g.specialWs = std::format("special:stage_{}", g.groupId);
    g.appClass  = w->metadata().appID();
    g.title     = w->metadata().title();
    g.windows.push_back(PHLWINDOWREF{w});

    if (s_enabled && s_activeGroup != 0) {
        auto curIt = std::find_if(s_groups.begin(), s_groups.end(), [](const SStageGroup& grp) { return grp.groupId == s_activeGroup; });
        if (curIt != s_groups.end()) {
            // Check if same workspace & Shift isn't separating: push previous group smoothly to strip
            bool sameWs = false;
            for (const auto& wr : curIt->windows) {
                if (auto cw = wr.lock(); cw && cw->m_workspace == w->m_workspace) {
                    sameWs = true;
                    break;
                }
            }
            if (sameWs) {
                auto mon  = w->m_monitor.lock();
                CBox slot = stripSlotFor(mon, 0);
                for (const auto& wr : curIt->windows) {
                    if (auto cw = wr.lock(); cw && cw != w) {
                        std::string special = curIt->specialWs;
                        CStageRenderer::flyOutToStrip(cw, slot, [special](PHLWINDOW win) {
                            if (!win || !win->mapped())
                                return;
                            std::string a = std::format("0x{:x}", reinterpret_cast<uintptr_t>(win.get()));
                            dispatchCmd(
                                std::format("hl.dsp.window.move({{ workspace = \"{}\", silent = true, window = \"address:{}\" }})", special, a),
                                std::format("movetoworkspacesilent {},address:{}", special, a));
                        });
                    }
                }
            }
        }
    }

    s_groups.insert(s_groups.begin(), std::move(g));
    s_activeGroup = s_groups.front().groupId;
    updateAutoHide();
    broadcastGroups();
}

void CStageManager::onWindowClose(PHLWINDOW w) {
    if (!w)
        return;
    CStageRenderer::cancelFor(w);
    for (auto& g : s_groups) {
        std::erase_if(g.windows, [&](const PHLWINDOWREF& wr) { return wr.lock() == w; });
    }
    pruneDead();
    if (s_activeGroup != 0) {
        bool exists = std::any_of(s_groups.begin(), s_groups.end(), [](const SStageGroup& g) { return g.groupId == s_activeGroup; });
        if (!exists)
            s_activeGroup = s_groups.empty() ? 0 : s_groups.front().groupId;
    }
    updateAutoHide();
    broadcastGroups();
}

void CStageManager::onWindowActive(PHLWINDOW w) {
    if (s_switching || !w)
        return;
    for (const auto& g : s_groups) {
        for (const auto& wr : g.windows) {
            if (wr.lock() == w) {
                if (s_activeGroup != g.groupId) {
                    s_activeGroup = g.groupId;
                    if (s_ipc)
                        s_ipc->broadcast(std::format("{{\"event\":\"active_group_changed\",\"groupId\":{}}}", s_activeGroup));
                }
                break;
            }
        }
    }
    updateAutoHide();
}

void CStageManager::onMouseMove(const Vector2D& pos) {
    if (!s_enabled)
        return;
    auto mon = Desktop::focusState()->monitor();
    double mx = mon ? mon->m_position.x : 0.0;
    if (pos.x <= mx + 4.0 && s_autoHidden) {
        s_autoHidden = false;
        if (s_ipc)
            s_ipc->broadcast("{\"event\":\"auto_hide_changed\",\"hidden\":false}");
    } else if (pos.x > mx + 170.0) {
        updateAutoHide();
    }
}

void CStageManager::updateAutoHide() {
    auto w   = Desktop::focusState()->window();
    auto mon = Desktop::focusState()->monitor();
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
    std::string out = std::format("{{\"event\":\"groups_updated\",\"enabled\":{},\"autoHidden\":{},\"activeGroup\":{},\"groups\":[",
                                  s_enabled ? "true" : "false",
                                  s_autoHidden ? "true" : "false",
                                  s_activeGroup);
    bool firstG = true;
    for (const auto& g : s_groups) {
        if (!firstG)
            out += ",";
        firstG = false;
        out += std::format("{{\"groupId\":{},\"specialWs\":\"{}\",\"appClass\":\"{}\",\"title\":\"{}\",\"windows\":[",
                           g.groupId, jsonEscape(g.specialWs), jsonEscape(g.appClass), jsonEscape(g.title));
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
