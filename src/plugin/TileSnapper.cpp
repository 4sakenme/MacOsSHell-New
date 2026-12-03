#include "TileSnapper.hpp"
#include "StageRenderer.hpp"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <format>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/RectPassElement.hpp>
#include <hyprland/src/state/MonitorState.hpp>

namespace MacNux {

namespace {

constexpr double BAR_H          = 28.0;
constexpr double DOCK_H         = 78.0;
constexpr double GAP            = 8.0;
constexpr double EDGE_THRESH    = 14.0;
constexpr double TOP_THRESH     = 34.0;
constexpr double CORNER_THRESH  = 40.0;

std::string lowercase(std::string s) {
    for (char& c : s)
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

void dispatchCmd(const std::string& lua, const std::string& legacy) {
    const auto res = HyprlandAPI::invokeHyprctlCommand("dispatch", lua);
    if (!res.starts_with("ok"))
        HyprlandAPI::invokeHyprctlCommand("dispatch", legacy);
}

PHLMONITOR monitorAt(const Vector2D& pos) {
    if (State::monitorState()) {
        for (const auto& m : State::monitorState()->monitors()) {
            if (!m)
                continue;
            if (pos.x >= m->m_position.x && pos.x < m->m_position.x + m->m_size.x &&
                pos.y >= m->m_position.y && pos.y < m->m_position.y + m->m_size.y)
                return m;
        }
    }
    return Desktop::focusState()->monitor();
}

} // namespace

void CTileSnapper::init() {
    s_mouseMoveListener = Event::bus()->m_events.input.mouse.move.listen([](Vector2D pos, Event::SCallbackInfo&) { onMouseMove(pos); });
    s_mouseBtnListener  = Event::bus()->m_events.input.mouse.button.listen([](const IPointer::SButtonEvent& ev, Event::SCallbackInfo&) {
        onMouseButton(static_cast<uint32_t>(ev.state));
    });
    s_renderListener = Event::bus()->m_events.render.stage.listen([](const Event::SRenderStageEvent& ev) {
        if (!s_enabled || !s_activePreview || ev.stage != RENDER_POST_WINDOWS || !ev.monitor || !ev.context)
            return;
        if (!g_layoutManager || !g_layoutManager->dragController() || g_layoutManager->dragController()->mode() != MBIND_MOVE) {
            s_activePreview = false;
            s_previewZone.clear();
            return;
        }
        if (s_previewMon.lock() != ev.monitor)
            return;

        auto& ctx = ev.context->get();

        // Translucent frosted-glass snap preview
        CRectPassElement::SRectData glass;
        glass.box           = s_previewBox.copy().translate(-ev.monitor->m_position);
        glass.color         = CHyprColor{1.0, 1.0, 1.0, 0.20};
        glass.round         = 18;
        glass.roundingPower = 2.0f;
        glass.blur          = true;
        glass.blurA         = 0.85f;
        g_pHyprRenderer->draw(ctx, glass);

        // Crisp 1.5px inner rim highlight
        CRectPassElement::SRectData rim;
        rim.box           = glass.box.copy().expand(-1.5);
        rim.color         = CHyprColor{1.0, 1.0, 1.0, 0.14};
        rim.round         = 16;
        rim.roundingPower = 2.0f;
        g_pHyprRenderer->draw(ctx, rim);
    });
}

void CTileSnapper::shutdown() {
    s_mouseMoveListener.reset();
    s_mouseBtnListener.reset();
    s_renderListener.reset();
    s_activePreview = false;
    s_preTileGeo.clear();
}

void CTileSnapper::setEnabled(bool enabled) {
    s_enabled = enabled;
    if (!s_enabled) {
        if (s_activePreview) {
            s_activePreview = false;
            if (auto m = s_previewMon.lock())
                g_pHyprRenderer->damageMonitor(m);
        }
    }
}

bool CTileSnapper::isIgnoredWindow(const PHLWINDOW& w) {
    if (!w || !w->mapped() || w->isHidden())
        return true;
    const auto cls = lowercase(w->metadata().appID());
    if (cls == "org.quickshell" || cls == "quickshell" || cls.empty())
        return true;
    if (cls.find("robloxstudio") != std::string::npos) {
        const auto title = w->metadata().title();
        if (title.empty() || title == "RobloxStudio")
            return true;
    }
    return false;
}

std::string CTileSnapper::detectZone(const Vector2D& cursor, const PHLMONITOR& mon) {
    if (!mon)
        return "";
    double mx = mon->m_position.x;
    double my = mon->m_position.y;
    double mw = mon->m_size.x;
    double mh = mon->m_size.y;

    bool cLeft   = cursor.x <= mx + CORNER_THRESH;
    bool cRight  = cursor.x >= mx + mw - CORNER_THRESH;
    bool cTop    = cursor.y <= my + BAR_H + CORNER_THRESH;
    bool cBottom = cursor.y >= my + mh - CORNER_THRESH;

    if (cLeft && cTop)
        return "tl";
    if (cRight && cTop)
        return "tr";
    if (cLeft && cBottom)
        return "bl";
    if (cRight && cBottom)
        return "br";

    if (cursor.x <= mx + EDGE_THRESH)
        return "left";
    if (cursor.x >= mx + mw - EDGE_THRESH)
        return "right";
    if (cursor.y <= my + TOP_THRESH)
        return "max";

    return "";
}

CBox CTileSnapper::zoneRect(const std::string& zone, const PHLMONITOR& mon) {
    if (!mon)
        return {};
    double wx = mon->m_position.x + GAP;
    double wy = mon->m_position.y + BAR_H + GAP;
    double ww = std::max(320.0, mon->m_size.x - 2.0 * GAP);
    double wh = std::max(240.0, mon->m_size.y - BAR_H - DOCK_H - 2.0 * GAP);
    double hw = std::floor((ww - GAP) * 0.5);
    double hh = std::floor((wh - GAP) * 0.5);

    if (zone == "left")
        return CBox{wx, wy, hw, wh};
    if (zone == "right")
        return CBox{wx + hw + GAP, wy, ww - hw - GAP, wh};
    if (zone == "max")
        return CBox{wx, wy, ww, wh};
    if (zone == "tl")
        return CBox{wx, wy, hw, hh};
    if (zone == "tr")
        return CBox{wx + hw + GAP, wy, ww - hw - GAP, hh};
    if (zone == "bl")
        return CBox{wx, wy + hh + GAP, hw, wh - hh - GAP};
    if (zone == "br")
        return CBox{wx + hw + GAP, wy + hh + GAP, ww - hw - GAP, wh - hh - GAP};
    if (zone == "center") {
        double cw = std::min(1360.0, ww * 0.78);
        double ch = std::min(840.0, wh * 0.86);
        return CBox{wx + (ww - cw) * 0.5, wy + (wh - ch) * 0.5, cw, ch};
    }
    return {};
}

void CTileSnapper::applyGeometry(const PHLWINDOW& w, const CBox& box) {
    if (!w || box.empty())
        return;
    std::string addr = std::format("0x{:x}", reinterpret_cast<uintptr_t>(w.get()));
    if (!w->isFloating()) {
        dispatchCmd(
            std::format("hl.dsp.window.float({{ action = \"set\", window = \"address:{}\" }})", addr),
            std::format("setfloating address:{}", addr));
    }
    dispatchCmd(
        std::format("hl.dsp.window.resize({{ x = {}, y = {}, \"exact\", window = \"address:{}\" }})",
                    static_cast<int>(box.w), static_cast<int>(box.h), addr),
        std::format("resizewindowpixel exact {} {},address:{}",
                    static_cast<int>(box.w), static_cast<int>(box.h), addr));
    dispatchCmd(
        std::format("hl.dsp.window.move({{ x = {}, y = {}, \"exact\", window = \"address:{}\" }})",
                    static_cast<int>(box.x), static_cast<int>(box.y), addr),
        std::format("movewindowpixel exact {} {},address:{}",
                    static_cast<int>(box.x), static_cast<int>(box.y), addr));
}

void CTileSnapper::onMouseMove(const Vector2D& pos) {
    if (!s_enabled || !g_layoutManager || !g_layoutManager->dragController())
        return;

    static Vector2D s_dragStartPos{};
    static bool     s_wobblyActive = false;

    const auto& dc = g_layoutManager->dragController();
    if (dc->mode() != MBIND_MOVE || !dc->target()) {
        if (s_wobblyActive) {
            if (auto w = s_draggedWindow.lock())
                CStageRenderer::endWobblyDrag(w);
            s_wobblyActive = false;
        }
        if (s_activePreview) {
            s_activePreview = false;
            if (auto m = s_previewMon.lock())
                g_pHyprRenderer->damageBox(s_previewBox);
        }
        return;
    }

    auto win = dc->target()->window();
    if (isIgnoredWindow(win))
        return;

    // Remember original floating geometry before snapping
    uintptr_t key = reinterpret_cast<uintptr_t>(win.get());
    if (s_draggedWindow.lock() != win) {
        s_draggedWindow = win;
        s_dragStartPos  = pos;
        s_wobblyActive  = false;
        if (s_preTileGeo.contains(key)) {
            // Dragged away from a snapped tile -> restore original floating size
            CBox orig = s_preTileGeo[key];
            s_preTileGeo.erase(key);
            std::string addr = std::format("0x{:x}", key);
            dispatchCmd(
                std::format("hl.dsp.window.resize({{ x = {}, y = {}, \"exact\", window = \"address:{}\" }})",
                            static_cast<int>(orig.w), static_cast<int>(orig.h), addr),
                std::format("resizewindowpixel exact {} {},address:{}",
                            static_cast<int>(orig.w), static_cast<int>(orig.h), addr));
        }
    }
    if (s_wobblyActive || std::hypot(pos.x - s_dragStartPos.x, pos.y - s_dragStartPos.y) >= 4.0) {
        s_wobblyActive = true;
        CStageRenderer::updateWobblyDrag(win, pos);
    }

    auto mon = monitorAt(pos);
    std::string zone = detectZone(pos, mon);
    if (!zone.empty()) {
        CBox rect = zoneRect(zone, mon);
        if (!s_activePreview || s_previewZone != zone || s_previewMon.lock() != mon) {
            if (s_activePreview)
                g_pHyprRenderer->damageBox(s_previewBox);
            s_activePreview = true;
            s_previewZone   = zone;
            s_previewBox    = rect;
            s_previewMon    = mon;
            g_pHyprRenderer->damageBox(s_previewBox);
        }
    } else if (s_activePreview) {
        s_activePreview = false;
        s_previewZone.clear();
        g_pHyprRenderer->damageBox(s_previewBox);
        if (auto m = s_previewMon.lock())
            g_pHyprRenderer->damageMonitor(m);
    }
}

void CTileSnapper::onMouseButton(uint32_t state) {
    // WL_POINTER_BUTTON_STATE_RELEASED == 0
    if (state != 0)
        return;

    auto win = s_draggedWindow.lock();
    if (s_enabled && s_activePreview && win && !isIgnoredWindow(win)) {
        uintptr_t key = reinterpret_cast<uintptr_t>(win.get());
        if (!s_preTileGeo.contains(key))
            s_preTileGeo[key] = win->getFullWindowBoundingBox();
        applyGeometry(win, s_previewBox);
    }

    if (s_activePreview) {
        s_activePreview = false;
        s_previewZone.clear();
        g_pHyprRenderer->damageBox(s_previewBox);
        if (auto m = s_previewMon.lock())
            g_pHyprRenderer->damageMonitor(m);
    }
    if (win)
        CStageRenderer::endWobblyDrag(win);
    s_draggedWindow.reset();
}

bool CTileSnapper::snapActive(const std::string& zone) {
    auto win = Desktop::focusState()->window();
    if (isIgnoredWindow(win))
        return false;
    auto mon = win->m_monitor.lock();
    if (!mon)
        mon = Desktop::focusState()->monitor();
    CBox rect = zoneRect(zone, mon);
    if (rect.empty())
        return false;

    uintptr_t key = reinterpret_cast<uintptr_t>(win.get());
    if (zone != "center" && !s_preTileGeo.contains(key))
        s_preTileGeo[key] = win->getFullWindowBoundingBox();
    applyGeometry(win, rect);
    return true;
}

void CTileSnapper::onRenderStage(int, const PHLMONITOR&) {}

} // namespace MacNux
