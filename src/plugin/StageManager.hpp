#pragma once

#include "IpcServer.hpp"

#include <hyprland/src/defines.hpp>
#include <hyprland/src/desktop/DesktopTypes.hpp>
#include <hyprland/src/helpers/signal/Signal.hpp>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

namespace MacNux {

struct SStageGroup {
    int                       groupId = 0;
    std::string               homeWs;    // normal workspace name, e.g. "1", "2"
    std::string               specialWs; // e.g. "special:stage_1"
    std::vector<PHLWINDOWREF> windows;
    std::string               title;
    std::string               appClass;
};

class CStageManager {
  public:
    static void init(CIpcServer* ipc);
    static void shutdown();

    static bool isEnabled() { return s_enabled; }
    static void setEnabled(bool enabled);
    static void toggle() { setEnabled(!s_enabled); }

    static bool activateGroup(int groupId, std::optional<CBox> clickedSlot = std::nullopt);
    static bool activateByAddress(const std::string& addrHex);
    static bool groupIntoActive(const std::string& addrHex);
    static void toggleDesktopReveal();
    static std::string stateJson();

  private:
    static void onWindowOpen(PHLWINDOW w);
    static void onWindowClose(PHLWINDOW w);
    static void onWindowActive(PHLWINDOW w);
    static void onWorkspaceActive(PHLWORKSPACE ws);
    static void onMouseMove(const Vector2D& pos);
    static void onMouseButton(uint32_t button, uint32_t state);

    static bool        isManagedWindow(const PHLWINDOW& w);
    static std::string addrOf(const PHLWINDOW& w);
    static std::string currentNormalWs();
    static CBox        stripSlotFor(const PHLMONITOR& mon, size_t visualIndex);
    static void        unparkGroup(const SStageGroup& grp, PHLWORKSPACE targetWs);
    static void        pruneDead();
    static void        broadcastGroups();
    static void        updateAutoHide();

    static inline bool                                   s_enabled          = true;
    static inline bool                                   s_autoHidden       = false;
    static inline bool                                   s_switching        = false;
    static inline bool                                   s_desktopRevealed  = false;
    static inline int                                    s_nextGroupId      = 1;
    static inline std::string                            s_currentWs   = "1";
    static inline CIpcServer*                            s_ipc         = nullptr;
    static inline std::vector<SStageGroup>               s_groups;
    static inline std::unordered_map<std::string, int>   s_activeGroupByWs;
    static inline std::unordered_map<uintptr_t, CBox>    s_lastCenterGeo;

    static inline CHyprSignalListener s_openListener;
    static inline CHyprSignalListener s_closeListener;
    static inline CHyprSignalListener s_activeListener;
    static inline CHyprSignalListener s_wsListener;
    static inline CHyprSignalListener s_mouseListener;
    static inline CHyprSignalListener s_mouseBtnListener;
};

} // namespace MacNux
