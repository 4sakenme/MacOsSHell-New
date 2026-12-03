#pragma once

#include <hyprland/src/defines.hpp>
#include <hyprland/src/desktop/DesktopTypes.hpp>
#include <hyprland/src/helpers/signal/Signal.hpp>
#include <string>
#include <unordered_map>

namespace MacNux {

class CTileSnapper {
  public:
    static void init();
    static void shutdown();

    static bool isEnabled() { return s_enabled; }
    static void setEnabled(bool enabled);
    static void toggle() { setEnabled(!s_enabled); }

    static bool snapActive(const std::string& zone);

  private:
    static void onMouseMove(const Vector2D& pos);
    static void onMouseButton(uint32_t state);
    static void onRenderStage(int stage, const PHLMONITOR& mon);

    static std::string detectZone(const Vector2D& cursor, const PHLMONITOR& mon);
    static CBox        zoneRect(const std::string& zone, const PHLMONITOR& mon);
    static void        applyGeometry(const PHLWINDOW& w, const CBox& box);
    static bool        isIgnoredWindow(const PHLWINDOW& w);

    static inline bool        s_enabled = true;
    static inline bool        s_activePreview = false;
    static inline std::string s_previewZone;
    static inline CBox        s_previewBox;
    static inline PHLMONITORREF s_previewMon;
    static inline PHLWINDOWREF  s_draggedWindow;

    static inline std::unordered_map<uintptr_t, CBox> s_preTileGeo;

    static inline CHyprSignalListener s_mouseMoveListener;
    static inline CHyprSignalListener s_mouseBtnListener;
    static inline CHyprSignalListener s_renderListener;
};

} // namespace MacNux
