import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../I18n.js" as I18n

Scope {
    id: root

    // Reference to SiriEdgeGlow component
    property var edgeGlow: null

    // State properties
    property bool isOpen: false
    property string prompt: ""
    property string response: ""
    property bool isThinking: false

    readonly property bool showExpanded: root.response !== "" || root.isThinking

    // Dynamic Island spring morph progress
    property real animProgress: 0.0
    Behavior on animProgress {
        NumberAnimation {
            duration: root.isOpen ? 460 : 260
            easing.type: root.isOpen ? Easing.OutBack : Easing.InCubic
            easing.overshoot: 0.9
        }
    }

    // Running clock for GLSL flowing border animation (only runs when open or animating)
    property real animTime: 0.0
    FrameAnimation {
        running: root.isOpen || root.animProgress > 0.001
        onTriggered: {
            root.animTime += 0.016;
            if (root.animTime > 10000.0) root.animTime = 0.0;
        }
    }

    // Public functions
    function open() {
        isOpen = true;
    }

    function close() {
        isOpen = false;
        prompt = "";
        response = "";
        isThinking = false;
        if (edgeGlow) edgeGlow.dismiss();
    }

    function toggle() {
        if (isOpen) close();
        else open();
    }

    function ask(text: string) {
        if (!text || text.trim() === "") return;
        var cleanPrompt = text.trim();
        prompt = cleanPrompt;
        response = "";
        isThinking = true;
        isOpen = true;

        if (edgeGlow) {
            edgeGlow.active = true;
            edgeGlow.siriState = "thinking";
            edgeGlow.userPrompt = cleanPrompt;
            edgeGlow.siriResponse = "";
        }

        queryProc.command = [
            "/home/kuro/.config/quickshell/MacShell/venv/bin/python",
            "/home/kuro/.config/quickshell/MacShell/scripts/siri_daemon.py",
            "--query", cleanPrompt
        ];
        queryProc.running = true;
    }

    // Background Process to execute query via siri_daemon.py
    Process {
        id: queryProc
        running: false
        onExited: {
            root.isThinking = false;
        }
    }

    // ══════════════════════════════════════════════════════════════════
    // FULLSCREEN OVERLAY ON EVERY SCREEN
    // ══════════════════════════════════════════════════════════════════
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "type-to-siri"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            visible: root.isOpen || root.animProgress > 0.001

            // Click-through everywhere EXCEPT the Dynamic Island container
            mask: Region {
                item: root.isOpen ? pillContainer : emptyMask
            }
            Item { id: emptyMask; width: 0; height: 0 }

            // Click outside island to dismiss
            MouseArea {
                anchors.fill: parent
                z: 0
                onClicked: root.close()
            }

            // Drag offset tracking (reset on close)
            QtObject {
                id: dragOffset
                property real x: 0
                property real y: 0
            }

            Connections {
                target: root
                function onIsOpenChanged() {
                    root.animProgress = root.isOpen ? 1.0 : 0.0;
                    if (root.isOpen) {
                        if (root.edgeGlow) {
                            root.edgeGlow.active = true;
                            if (root.edgeGlow.siriState === "idle") {
                                root.edgeGlow.siriState = "listening";
                            }
                        }
                    } else {
                        root.isThinking = false;
                        dragOffset.x = 0;
                        dragOffset.y = 0;
                    }
                }
            }

            // ── TOP-CENTERED DYNAMIC ISLAND CONTAINER ──────────────────
            Item {
                id: pillContainer
                z: 10

                property real targetWidth: root.showExpanded ? 460 : 420
                property real expandedBodyHeight: root.showExpanded
                    ? (root.response !== ""
                        ? Math.min(240, Math.max(76, responseContent.implicitHeight + 52))
                        : 88)
                    : 0
                property real targetHeight: 48 + (root.showExpanded ? expandedBodyHeight + 1 : 0)

                property real morphedWidth: targetWidth
                Behavior on morphedWidth {
                    NumberAnimation { duration: 360; easing.type: Easing.OutQuint }
                }

                property real morphedHeight: targetHeight
                Behavior on morphedHeight {
                    NumberAnimation { duration: 360; easing.type: Easing.OutQuint }
                }

                readonly property real clampedProgress: Math.max(0.0, root.animProgress)

                width: 120 + (morphedWidth - 120) * clampedProgress
                height: 30 + (morphedHeight - 30) * clampedProgress

                x: (win.width - width) / 2 + dragOffset.x
                y: 4 + 32 * clampedProgress + dragOffset.y

                opacity: Math.max(0.0, Math.min(1.0, root.animProgress * 2.4))

                // ── UNIFIED DARK LIQUID GLASS ISLAND SHELL ─────────────
                Item {
                    id: islandShell
                    anchors.fill: parent

                    property real islandRadius: root.showExpanded ? 26 : Math.min(24, height * 0.5)
                    Behavior on islandRadius {
                        NumberAnimation { duration: 320; easing.type: Easing.OutQuint }
                    }

                    // Lightweight soft ambient shadow (zero FBO overhead)
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -4
                        anchors.topMargin: 2
                        anchors.bottomMargin: -10
                        radius: islandShell.islandRadius + 4
                        color: Qt.rgba(0, 0, 0, 0.34)
                        z: 0
                    }

                    // Apple Intelligence flowing gradient border
                    ShaderEffect {
                        id: flowingBorder
                        anchors.fill: parent
                        anchors.margins: -1.5
                        z: 1

                        fragmentShader: Qt.resolvedUrl("flowingborder.frag.qsb")

                        property vector2d itemSize: Qt.vector2d(width, height)
                        property real u_time: root.animTime
                        property real borderWidth: root.isThinking ? 1.8 : 1.3
                        property real borderRadius: islandShell.islandRadius + 1.5
                        property real isThinking: root.isThinking ? 1.0 : 0.0
                    }

                    // Deep obsidian Liquid Glass body
                    Rectangle {
                        id: glassBody
                        anchors.fill: parent
                        radius: islandShell.islandRadius
                        color: Qt.rgba(0.04, 0.045, 0.065, 0.94)
                        border.color: Qt.rgba(1, 1, 1, 0.16)
                        border.width: 1
                        z: 2

                        // Top inner glass specular highlight
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 1
                            height: 22
                            radius: islandShell.islandRadius
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.11) }
                                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.00) }
                            }
                        }
                    }

                    // Drag handler for repositioning the island
                    MouseArea {
                        id: dragHandler
                        anchors.fill: parent
                        z: 3

                        property real startMouseX: 0
                        property real startMouseY: 0
                        property real startOffsetX: 0
                        property real startOffsetY: 0
                        property bool isDragging: false

                        onPressed: mouse => {
                            isDragging = true;
                            startMouseX = mouse.x;
                            startMouseY = mouse.y;
                            startOffsetX = dragOffset.x;
                            startOffsetY = dragOffset.y;
                        }

                        onPositionChanged: mouse => {
                            if (isDragging) {
                                dragOffset.x = startOffsetX + (mouse.x - startMouseX);
                                dragOffset.y = startOffsetY + (mouse.y - startMouseY);
                            }
                        }

                        onReleased: isDragging = false
                        onCanceled: isDragging = false
                    }

                    // ── UNIFIED INNER CONTENT ──────────────────────────
                    Item {
                        id: contentWrapper
                        anchors.fill: parent
                        z: 10
                        opacity: Math.max(0.0, Math.min(1.0, (root.animProgress - 0.30) / 0.55))

                        // ── 1. TOP EXPANDED REGION (THINKING / RESPONSE) ──
                        Item {
                            id: expandedArea
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: dividerLine.top
                            clip: true
                            visible: root.showExpanded

                            // Thinking / Listening Orb View
                            Row {
                                anchors.centerIn: parent
                                spacing: 12
                                visible: root.isThinking && root.response === ""

                                SiriOrb {
                                    active: root.isOpen || root.animProgress > 0.001
                                    width: 44
                                    height: 44
                                    anchors.verticalCenter: parent.verticalCenter
                                    isProcessing: true
                                    audioLevel: root.edgeGlow ? root.edgeGlow.effectiveAudioLevel : 0.35
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: I18n.tr("Thinking and analyzing...")
                                    font.family: "Open Runde"
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    color: Qt.rgba(1, 1, 1, 0.78)
                                }
                            }

                            // Response Card View
                            Column {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                anchors.topMargin: 12
                                anchors.bottomMargin: 10
                                spacing: 8
                                visible: root.response !== ""

                                // Header row
                                Item {
                                    width: parent.width
                                    height: 18

                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6

                                        Text {
                                            text: "✨"
                                            font.pixelSize: 12
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        Text {
                                            text: "Apple Intelligence"
                                            color: "#7CE8FF"
                                            font.family: "Open Runde"
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }

                                    Rectangle {
                                        width: 20
                                        height: 20
                                        radius: 10
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: clearHover.hovered ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.07)

                                        Text {
                                            anchors.centerIn: parent
                                            text: "✕"
                                            color: Qt.rgba(1, 1, 1, 0.65)
                                            font.pixelSize: 11
                                        }

                                        HoverHandler { id: clearHover }
                                        TapHandler {
                                            onTapped: root.response = ""
                                        }
                                    }
                                }

                                // Scrollable response text
                                Flickable {
                                    width: parent.width
                                    height: Math.max(24, parent.height - 26)
                                    contentWidth: width
                                    contentHeight: responseContent.implicitHeight
                                    clip: true

                                    Text {
                                        id: responseContent
                                        width: parent.width
                                        text: root.response
                                        color: "white"
                                        font.family: "Open Runde"
                                        font.pixelSize: 14
                                        lineHeight: 1.38
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }
                        }

                        // ── 2. HAIRLINE DIVIDER ────────────────────────
                        Rectangle {
                            id: dividerLine
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 16
                            anchors.rightMargin: 16
                            anchors.bottom: inputRow.top
                            height: root.showExpanded ? 1 : 0
                            visible: root.showExpanded
                            color: Qt.rgba(1, 1, 1, 0.09)
                        }

                        // ── 3. BOTTOM "ASK SIRI" INPUT ROW (48px) ──────
                        Item {
                            id: inputRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 48

                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                // Dynamic SiriOrb (28x28)
                                SiriOrb {
                                    id: siriOrbIcon
                                    active: root.isOpen || root.animProgress > 0.001
                                    width: 28
                                    height: 28
                                    anchors.verticalCenter: parent.verticalCenter
                                    isProcessing: root.isThinking || (root.edgeGlow && root.edgeGlow.siriState === "speaking")
                                    audioLevel: root.edgeGlow ? root.edgeGlow.effectiveAudioLevel : 0.0
                                }

                                // Text Input Field
                                Item {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - siriOrbIcon.width - actionBtn.width - 20
                                    height: parent.height

                                    TextInput {
                                        id: mainInput
                                        anchors.fill: parent
                                        verticalAlignment: TextInput.AlignVCenter
                                        clip: true

                                        font.family: "Open Runde"
                                        font.pixelSize: 14
                                        font.weight: Font.Normal
                                        color: "white"
                                        selectionColor: "#00F0FF"
                                        selectedTextColor: "#000000"

                                        Connections {
                                            target: root
                                            function onPromptChanged() {
                                                if (root.prompt !== "") {
                                                    mainInput.text = root.prompt;
                                                    mainInput.cursorPosition = mainInput.text.length;
                                                }
                                            }
                                            function onIsOpenChanged() {
                                                if (root.isOpen) {
                                                    inputFocusTimer.restart();
                                                }
                                            }
                                        }

                                        Timer {
                                            id: inputFocusTimer
                                            interval: 90
                                            repeat: false
                                            onTriggered: mainInput.forceActiveFocus()
                                        }

                                        Text {
                                            anchors.fill: parent
                                            verticalAlignment: Text.AlignVCenter
                                            text: I18n.tr("Ask Siri")
                                            font.family: "Open Runde"
                                            font.pixelSize: 14
                                            color: Qt.rgba(1, 1, 1, 0.45)
                                            visible: mainInput.text.length === 0 && !mainInput.inputMethodComposing
                                        }

                                        Keys.onReturnPressed: {
                                            if (mainInput.text.trim() !== "") {
                                                var q = mainInput.text;
                                                mainInput.text = "";
                                                root.ask(q);
                                            }
                                        }

                                        Keys.onEscapePressed: {
                                            root.close();
                                        }
                                    }
                                }

                                // Circular Glass Action Button (Send / Thinking / Close)
                                Rectangle {
                                    id: actionBtn
                                    width: 28
                                    height: 28
                                    radius: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: mainInput.text.length > 0
                                        ? (btnHover.hovered ? Qt.rgba(0.22, 0.58, 1.0, 0.95) : Qt.rgba(0.14, 0.48, 0.98, 0.85))
                                        : (btnHover.hovered ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.10))
                                    border.color: mainInput.text.length > 0
                                        ? Qt.rgba(0.55, 0.82, 1.0, 0.65)
                                        : Qt.rgba(1, 1, 1, 0.14)
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: root.isThinking ? "⋯" : (mainInput.text.length > 0 ? "↑" : "✕")
                                        color: "white"
                                        font.family: "Open Runde"
                                        font.pixelSize: 13
                                        font.weight: Font.Bold
                                    }

                                    HoverHandler { id: btnHover }

                                    TapHandler {
                                        onTapped: {
                                            if (mainInput.text.length > 0) {
                                                var q = mainInput.text;
                                                mainInput.text = "";
                                                root.ask(q);
                                            } else {
                                                root.close();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
