#include "IpcServer.hpp"
#include "StageManager.hpp"
#include "StageRenderer.hpp"
#include "TileSnapper.hpp"

#include <hyprland/src/plugins/PluginAPI.hpp>
#include <memory>
#include <optional>
#include <sstream>
#include <string>

inline HANDLE PHANDLE = nullptr;

namespace {
std::unique_ptr<MacNux::CIpcServer> g_ipc;

std::string handleIpcCommand(const std::string& line) {
    if (line.starts_with("{")) {
        if (line.find("\"toggle_desktop_reveal\"") != std::string::npos) {
            MacNux::CStageManager::toggleDesktopReveal();
            return MacNux::CStageManager::stateJson();
        }
        if (line.find("\"toggle\"") != std::string::npos) {
            MacNux::CStageManager::toggle();
            return MacNux::CStageManager::stateJson();
        }
        if (line.find("\"focus_group\"") != std::string::npos) {
            auto p = line.find("\"id\"");
            if (p != std::string::npos) {
                auto c = line.find(':', p);
                if (c != std::string::npos) {
                    std::string rest = line.substr(c + 1);
                    std::string digits;
                    for (char ch : rest) {
                        if (ch >= '0' && ch <= '9')
                            digits.push_back(ch);
                        else if (!digits.empty())
                            break;
                    }
                    if (!digits.empty()) {
                        int gid = std::stoi(digits);
                        bool ok = MacNux::CStageManager::activateGroup(gid);
                        return ok ? "{\"ok\":true}" : "{\"ok\":false}";
                    }
                }
            }
            return "{\"ok\":false}";
        }
    }
    if (line == "toggle_stage_manager") {
        MacNux::CStageManager::toggle();
        return MacNux::CStageManager::stateJson();
    }
    if (line.starts_with("set_stage_manager ")) {
        bool en = (line.substr(18) == "1" || line.substr(18) == "true");
        MacNux::CStageManager::setEnabled(en);
        return MacNux::CStageManager::stateJson();
    }
    if (line == "toggle_tile_snapper") {
        MacNux::CTileSnapper::toggle();
        return std::string("{\"ok\":true,\"tileSnapper\":") + (MacNux::CTileSnapper::isEnabled() ? "true}" : "false}");
    }
    if (line.starts_with("set_tile_snapper ")) {
        bool en = (line.substr(17) == "1" || line.substr(17) == "true");
        MacNux::CTileSnapper::setEnabled(en);
        return std::string("{\"ok\":true,\"tileSnapper\":") + (MacNux::CTileSnapper::isEnabled() ? "true}" : "false}");
    }
    if (line.starts_with("activate_group ")) {
        std::istringstream iss(line.substr(15));
        int gid = 0;
        iss >> gid;
        std::optional<CBox> slot;
        double sx = 0, sy = 0, sw = 0, sh = 0;
        if (iss >> sx >> sy >> sw >> sh && sw > 10 && sh > 10) {
            slot = CBox{sx, sy, sw, sh};
        }
        bool ok = MacNux::CStageManager::activateGroup(gid, slot);
        return ok ? "{\"ok\":true}" : "{\"ok\":false}";
    }
    if (line.starts_with("activate_addr ")) {
        bool ok = MacNux::CStageManager::activateByAddress(line.substr(14));
        return ok ? "{\"ok\":true}" : "{\"ok\":false}";
    }
    if (line.starts_with("group_into_active ")) {
        bool ok = MacNux::CStageManager::groupIntoActive(line.substr(18));
        return ok ? "{\"ok\":true}" : "{\"ok\":false}";
    }
    if (line.starts_with("snap ")) {
        bool ok = MacNux::CTileSnapper::snapActive(line.substr(5));
        return ok ? "{\"ok\":true}" : "{\"ok\":false}";
    }
    if (line == "get_state") {
        return MacNux::CStageManager::stateJson();
    }
    return "{\"ok\":false,\"error\":\"unknown_command\"}";
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    g_ipc = std::make_unique<MacNux::CIpcServer>();
    g_ipc->start("/tmp/macnux_stage.sock", handleIpcCommand);

    MacNux::CStageRenderer::init();
    MacNux::CStageManager::init(g_ipc.get());
    MacNux::CTileSnapper::init();

    HyprlandAPI::addDispatcherV2(PHANDLE, "macnux:stage_toggle", [](std::string) {
        MacNux::CStageManager::toggle();
        return SDispatchResult{};
    });
    HyprlandAPI::addDispatcherV2(PHANDLE, "macnux:snap", [](std::string arg) {
        MacNux::CTileSnapper::snapActive(arg);
        return SDispatchResult{};
    });

    return {
        "macnux-stage",
        "Native C++ Stage Manager, GPU 3D Fly Animations & Zero-Latency Tile Snapper for MacNux",
        "MacNux",
        "1.0.0"
    };
}

APICALL EXPORT void PLUGIN_EXIT() {
    MacNux::CTileSnapper::shutdown();
    MacNux::CStageManager::shutdown();
    MacNux::CStageRenderer::shutdown();
    if (g_ipc) {
        g_ipc->stop();
        g_ipc.reset();
    }
}
