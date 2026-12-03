// SnapManager.qml — macOS Sequoia / Rectangle style Drag-and-Drop Window Snap Manager
//
// Listens to scripts/snap_daemon.py over stdout JSON lines, shows a frosted Liquid Glass
// Snap Preview Overlay on the target monitor when dragging near screen edges/corners,
// and exposes `ipc call snap <apply|toggle>` for keyboard shortcuts and Control Center.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    property var hub: null
    property bool enabled: (hub && hub.bar && hub.bar.windowSnap !== undefined) ? hub.bar.windowSnap : true

    property bool previewVisible: false
    property string previewMon: ""
    property string previewZone: ""
    property real previewX: 0
    property real previewY: 0
    property real previewW: 0
    property real previewH: 0

    readonly property string daemonScript: Qt.resolvedUrl("scripts/snap_daemon.py").toString().replace("file://", "")
    readonly property string stageIpcScript: Qt.resolvedUrl("scripts/stage_ipc.py").toString().replace("file://", "")
    property bool nativePluginActive: false

    Process {
        id: probeNative
        command: ["test", "-S", "/tmp/macnux_stage.sock"]
        running: true
        onExited: function (code) { root.nativePluginActive = (code === 0); }
    }
    Timer {
        id: probeNativeRetry
        interval: 2000
        repeat: true
        running: root.enabled && !root.nativePluginActive
        onTriggered: probeNative.running = true
    }
    readonly property color accentColor: (hub && hub.bar && hub.bar.accent) ? hub.bar.accent : "#0A84FF"
    readonly property bool darkMode: (hub && hub.dock && hub.dock.darkMode !== undefined) ? hub.dock.darkMode : true

    onEnabledChanged: {
        if (!enabled) {
            previewVisible = false;
            previewZone = "";
        }
    }

    Process {
        id: snapDaemon
        command: ["python3", "-u", root.daemonScript]
        running: root.enabled && !root.nativePluginActive

        stdout: SplitParser {
            onRead: function (line) {
                if (!line || !line.trim()) return;
                try {
                    var msg = JSON.parse(line);
                    if (msg.state === "preview") {
                        root.previewMon = String(msg.mon || "");
                        root.previewZone = String(msg.zone || "");
                        root.previewX = Number(msg.x || 0);
                        root.previewY = Number(msg.y || 0);
                        root.previewW = Number(msg.w || 0);
                        root.previewH = Number(msg.h || 0);
                        root.previewVisible = (root.previewW > 0 && root.previewH > 0);
                    } else {
                        root.previewVisible = false;
                        root.previewZone = "";
                    }
                } catch (e) {}
            }
        }
    }

    IpcHandler {
        target: "snap"
        function apply(zone: string) {
            if (!zone) return;
            if (root.nativePluginActive) {
                Quickshell.execDetached(["python3", root.stageIpcScript, "snap", zone]);
            } else {
                Quickshell.execDetached(["python3", root.daemonScript, "snap", zone]);
            }
        }
        function toggle() {
            if (root.hub && root.hub.bar) {
                root.hub.bar.windowSnap = !root.hub.bar.windowSnap;
                if (root.nativePluginActive) {
                    Quickshell.execDetached(["python3", root.stageIpcScript, "set_tile_snapper", root.hub.bar.windowSnap ? "1" : "0"]);
                }
            }
        }
    }

    Variants {
        model: root.enabled ? Quickshell.screens : []

        PanelWindow {
            id: overlayWin
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            WlrLayershell.namespace: "macsnap"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {}

            readonly property bool onThisMon: root.previewVisible && (root.previewMon === "" || root.previewMon === modelData.name)
            readonly property real localX: root.previewX - modelData.x
            readonly property real localY: root.previewY - modelData.y

            Rectangle {
                id: previewGlass
                visible: opacity > 0.01
                opacity: overlayWin.onThisMon ? 1.0 : 0.0
                x: overlayWin.localX
                y: overlayWin.localY
                width: Math.max(40, root.previewW)
                height: Math.max(40, root.previewH)
                radius: 18

                color: root.darkMode
                    ? Qt.rgba(0.16, 0.19, 0.25, 0.34)
                    : Qt.rgba(1.0, 1.0, 1.0, 0.36)
                border.width: 1.5
                border.color: Qt.rgba(1, 1, 1, 0.38)

                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                // Subtle Liquid Glass accent glow + top specular sheen
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 1.5
                    radius: 16.5
                    color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.10)
                    border.width: 1
                    border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.28)
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: Math.min(parent.height * 0.45, 140)
                    radius: 18
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.16) }
                        GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
                    }
                }
            }
        }
    }
}
