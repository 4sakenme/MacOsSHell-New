import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../I18n.js" as I18n
import "../modules"

Scope {
    id: root

    property var spotlightBar: null

    // Public state & IPC properties
    property bool isOpen: false
    property string prompt: ""
    property string response: ""
    property bool isThinking: false
    property string siriState: "idle"
    property real audioLevel: 0.0
    property bool voiceActive: false
    property bool isExpandedWide: false

    readonly property int uiMode: (root.response !== "") ? 2 : (root.isThinking ? 1 : 0)

    // Spring-like open/close progress
    property real animProgress: 0.0
    Behavior on animProgress {
        NumberAnimation {
            duration: root.isOpen ? 380 : 220
            easing.type: root.isOpen ? Easing.OutBack : Easing.InCubic
            easing.overshoot: 0.7
        }
    }

    // Running clock only while open or animating
    property real animTime: 0.0
    FrameAnimation {
        running: root.isOpen || root.animProgress > 0.001
        onTriggered: {
            root.animTime += 0.016;
            if (root.animTime > 10000.0) root.animTime = 0.0;
        }
    }

    function open() {
        isOpen = true;
        if (siriState === "idle") siriState = "listening";
    }

    function close() {
        isOpen = false;
        prompt = "";
        response = "";
        isThinking = false;
        isExpandedWide = false;
        siriState = "idle";
    }

    function dismiss() {
        close();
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
        siriState = "thinking";
        isOpen = true;

        queryProc.command = [
            "/home/kuro/.config/quickshell/MacShell/venv/bin/python",
            "/home/kuro/.config/quickshell/MacShell/scripts/siri_daemon.py",
            "--query", cleanPrompt
        ];
        queryProc.running = true;
    }

    Process {
        id: queryProc
        running: false
        onExited: {
            root.isThinking = false;
            if (root.response === "") {
                root.siriState = "idle";
            }
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win
            required property var modelData
            screen: modelData

            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "siri-floating-card"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            visible: root.isOpen || root.animProgress > 0.001

            mask: Region {
                item: root.isOpen ? interactionMask : emptyMask
            }
            Item { id: emptyMask; width: 0; height: 0 }

            // Click outside to dismiss
            MouseArea {
                anchors.fill: parent
                z: 0
                onClicked: root.close()
            }

            QtObject {
                id: dragOffset
                property real x: 0
                property real y: 0
            }

            Connections {
                target: root
                function onIsOpenChanged() {
                    root.animProgress = root.isOpen ? 1.0 : 0.0;
                    if (!root.isOpen) {
                        root.isThinking = false;
                        dragOffset.x = 0;
                        dragOffset.y = 0;
                    }
                }
            }

            // Mask wrapper covering the card + "Show Results" pill below it
            Item {
                id: interactionMask
                x: cardContainer.x
                y: cardContainer.y
                width: cardContainer.width
                height: cardContainer.height + (showResultsPill.visible ? 42 : 0)
            }

            // ── MACOS LIQUID GLASS FLOATING CONTAINER ──────────────────
            Item {
                id: cardContainer
                z: 10

                property real targetWidth: root.uiMode === 2
                    ? (root.isExpandedWide ? 540 : 420)
                    : (root.uiMode === 1 ? 196 : 480)

                property real targetHeight: root.uiMode === 2
                    ? Math.min(460, Math.max(210, responseText.implicitHeight + 132))
                    : (root.uiMode === 1 ? 54 : 56)

                property real targetRadius: root.uiMode === 1 ? 27 : 28

                width: targetWidth
                height: targetHeight

                Behavior on width {
                    NumberAnimation { duration: 340; easing.type: Easing.OutQuint }
                }
                Behavior on height {
                    NumberAnimation { duration: 340; easing.type: Easing.OutQuint }
                }

                property real cardRadius: targetRadius
                Behavior on cardRadius {
                    NumberAnimation { duration: 300; easing.type: Easing.OutQuint }
                }

                readonly property real p: Math.max(0.0, root.animProgress)

                x: (win.width - width) / 2 + dragOffset.x
                y: 30 + 14 * p + dragOffset.y

                scale: 0.90 + 0.10 * p
                opacity: Math.max(0.0, Math.min(1.0, root.animProgress * 2.2))

                // Soft ambient shadow
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -5
                    anchors.topMargin: 2
                    anchors.bottomMargin: -12
                    radius: cardContainer.cardRadius + 5
                    color: Qt.rgba(0, 0, 0, 0.36)
                    z: 0
                }

                // Obsidian-to-smoked-glass body
                Rectangle {
                    id: glassShell
                    anchors.fill: parent
                    radius: cardContainer.cardRadius
                    clip: true
                    z: 1

                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0.012, 0.012, 0.020, 0.94) }
                        GradientStop { position: 0.55; color: Qt.rgba(0.08, 0.085, 0.105, 0.84) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.135, 0.142, 0.172, 0.78) }
                    }

                    // Subtle top inner glass highlight
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 1
                        height: 24
                        radius: cardContainer.cardRadius
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.09) }
                            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.00) }
                        }
                    }
                }

                // Card-hugging Apple Intelligence rim + 1px inner border
                AppleIntelligenceBorder {
                    anchors.fill: parent
                    z: 2
                    radius: cardContainer.cardRadius
                    active: root.isOpen || root.animProgress > 0.001
                    thinking: root.isThinking
                    animTime: root.animTime
                    borderThickness: root.isThinking ? 1.6 : 1.2
                }

                // Drag handler
                MouseArea {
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

                // ── STATE 1: COMPACT "SEARCH OR ASK" CAPSULE ───────────
                Item {
                    id: compactInputView
                    anchors.fill: parent
                    z: 10
                    visible: root.uiMode === 0

                    TextMetrics {
                        id: promptMetrics
                        font.family: "Open Runde"
                        font.pixelSize: 16
                        text: mainInput.text
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 16
                        spacing: 10

                        Item {
                            width: parent.width - micBtn.width - 10
                            height: parent.height

                            // Glowing vertical cursor halo when focused
                            Rectangle {
                                id: cursorGlow
                                visible: mainInput.activeFocus
                                x: Math.min(parent.width - 4, mainInput.cursorRectangle.x)
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 22
                                radius: 2
                                color: Qt.rgba(0.78, 0.92, 1.0, 0.42)
                                z: 1
                            }

                            TextInput {
                                id: mainInput
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                clip: true
                                z: 2

                                font.family: "Open Runde"
                                font.pixelSize: 16
                                color: "white"
                                selectionColor: "#38BDF8"
                                selectedTextColor: "#000000"

                                Connections {
                                    target: root
                                    function onPromptChanged() {
                                        if (root.prompt !== "" && root.uiMode === 0) {
                                            mainInput.text = root.prompt;
                                            mainInput.cursorPosition = mainInput.text.length;
                                        }
                                    }
                                    function onIsOpenChanged() {
                                        if (root.isOpen) {
                                            inputFocusTimer.restart();
                                        } else {
                                            mainInput.text = "";
                                        }
                                    }
                                }

                                Timer {
                                    id: inputFocusTimer
                                    interval: 70
                                    repeat: false
                                    onTriggered: mainInput.forceActiveFocus()
                                }

                                // Placeholder "Search or Ask"
                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: I18n.tr("Search or Ask")
                                    font.family: "Open Runde"
                                    font.pixelSize: 16
                                    color: Qt.rgba(1, 1, 1, 0.58)
                                    visible: mainInput.text.length === 0 && !mainInput.inputMethodComposing
                                }

                                // Inline " — Ask Siri" hint right after typed text
                                Text {
                                    x: Math.min(parent.width - width, promptMetrics.advanceWidth + 6)
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "— " + I18n.tr("Ask Siri")
                                    font.family: "Open Runde"
                                    font.pixelSize: 16
                                    color: Qt.rgba(1, 1, 1, 0.44)
                                    visible: mainInput.text.length > 0 && promptMetrics.advanceWidth < parent.width - 96
                                }

                                Keys.onReturnPressed: {
                                    if (mainInput.text.trim() !== "") {
                                        var q = mainInput.text;
                                        mainInput.text = "";
                                        root.ask(q);
                                    }
                                }

                                Keys.onEscapePressed: root.close()
                            }
                        }

                        // Minimal Mic / Send button on the right
                        Item {
                            id: micBtn
                            width: 30
                            height: 30
                            anchors.verticalCenter: parent.verticalCenter

                            Rectangle {
                                anchors.fill: parent
                                radius: 15
                                color: micHover.hovered ? Qt.rgba(1, 1, 1, 0.14) : "transparent"
                            }

                            Text {
                                anchors.centerIn: parent
                                text: mainInput.text.trim().length > 0 ? "↑" : "🎙"
                                font.family: "Open Runde"
                                font.pixelSize: mainInput.text.trim().length > 0 ? 15 : 14
                                font.weight: Font.DemiBold
                                color: mainInput.text.trim().length > 0 ? "white" : Qt.rgba(1, 1, 1, 0.78)
                            }

                            HoverHandler { id: micHover }
                            TapHandler {
                                onTapped: {
                                    if (mainInput.text.trim().length > 0) {
                                        var q = mainInput.text;
                                        mainInput.text = "";
                                        root.ask(q);
                                    } else {
                                        mainInput.forceActiveFocus();
                                    }
                                }
                            }
                        }
                    }
                }

                // ── STATE 2: COMPACT "WORKING" PILL WITH 8-DOT SPINNER ─
                Row {
                    id: workingView
                    anchors.centerIn: parent
                    spacing: 14
                    z: 10
                    visible: root.uiMode === 1

                    Item {
                        width: 24
                        height: 24
                        anchors.verticalCenter: parent.verticalCenter

                        Repeater {
                            model: 8
                            delegate: Rectangle {
                                required property int index
                                readonly property real angle: (index / 8.0) * Math.PI * 2.0 + root.animTime * 5.2
                                readonly property real phase: ((index / 8.0) - (root.animTime * 0.85) % 1.0 + 1.0) % 1.0
                                readonly property real dotSize: 3 + phase * 2.5

                                width: dotSize
                                height: dotSize
                                radius: dotSize * 0.5
                                color: "white"
                                opacity: 0.25 + phase * 0.75
                                x: 12 + Math.cos(angle) * 8.0 - width * 0.5
                                y: 12 + Math.sin(angle) * 8.0 - height * 0.5
                            }
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: I18n.tr("Working")
                        font.family: "Open Runde"
                        font.pixelSize: 17
                        font.weight: Font.Medium
                        color: "white"
                    }
                }

                // ── STATE 3: EXPANDED LIQUID GLASS RESPONSE CARD ───────
                Item {
                    id: responseCardView
                    anchors.fill: parent
                    anchors.margins: 16
                    z: 10
                    visible: root.uiMode === 2

                    // Top Bar: Close (top-left) + Expand (top-right)
                    Item {
                        id: cardHeader
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 36

                        Rectangle {
                            width: 32
                            height: 32
                            radius: 16
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            color: closeHover.hovered ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.10)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.14)

                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                font.family: "Open Runde"
                                font.pixelSize: 13
                                color: Qt.rgba(1, 1, 1, 0.88)
                            }

                            HoverHandler { id: closeHover }
                            TapHandler { onTapped: root.close() }
                        }

                        Rectangle {
                            width: 32
                            height: 32
                            radius: 16
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            color: expandHover.hovered ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.10)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.14)

                            Text {
                                anchors.centerIn: parent
                                text: root.isExpandedWide ? "⤡" : "⤢"
                                font.family: "Open Runde"
                                font.pixelSize: 14
                                color: Qt.rgba(1, 1, 1, 0.88)
                            }

                            HoverHandler { id: expandHover }
                            TapHandler { onTapped: root.isExpandedWide = !root.isExpandedWide }
                        }
                    }

                    // Body: Scrollable response text + Apple Intelligence source badge
                    Flickable {
                        id: responseScroll
                        anchors.top: cardHeader.bottom
                        anchors.topMargin: 12
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: cardFooter.top
                        anchors.bottomMargin: 12
                        contentWidth: width
                        contentHeight: bodyColumn.implicitHeight
                        clip: true

                        Column {
                            id: bodyColumn
                            width: parent.width
                            spacing: 12

                            Text {
                                id: responseText
                                width: parent.width
                                text: root.response
                                font.family: "Open Runde"
                                font.pixelSize: 14
                                lineHeight: 1.45
                                color: "white"
                                wrapMode: Text.WordWrap
                            }

                            Rectangle {
                                width: badgeRow.implicitWidth + 18
                                height: 24
                                radius: 12
                                color: Qt.rgba(1, 1, 1, 0.09)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.12)

                                Row {
                                    id: badgeRow
                                    anchors.centerIn: parent
                                    spacing: 6

                                    Text {
                                        text: "✦"
                                        font.pixelSize: 11
                                        color: "#8ED5FF"
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: "Apple Intelligence"
                                        font.family: "Open Runde"
                                        font.pixelSize: 11
                                        font.weight: Font.Medium
                                        color: Qt.rgba(1, 1, 1, 0.78)
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }
                    }

                    // Footer: [+] [Ask Siri] [Mic / Send]
                    Item {
                        id: cardFooter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 38

                        Row {
                            anchors.fill: parent
                            spacing: 8

                            // "+" button to start fresh query
                            Rectangle {
                                width: 36
                                height: 36
                                radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: plusHover.hovered ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.10)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.14)

                                Text {
                                    anchors.centerIn: parent
                                    text: "+"
                                    font.family: "Open Runde"
                                    font.pixelSize: 18
                                    color: "white"
                                }

                                HoverHandler { id: plusHover }
                                TapHandler {
                                    onTapped: {
                                        root.response = "";
                                        root.prompt = "";
                                        root.isThinking = false;
                                        inputFocusTimer.restart();
                                    }
                                }
                            }

                            // Follow-up "Ask Siri" pill
                            Rectangle {
                                width: parent.width - 88
                                height: 36
                                radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: Qt.rgba(0.03, 0.035, 0.05, 0.75)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.14)

                                TextInput {
                                    id: followUpInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    verticalAlignment: TextInput.AlignVCenter
                                    clip: true

                                    font.family: "Open Runde"
                                    font.pixelSize: 14
                                    color: "white"
                                    selectionColor: "#38BDF8"
                                    selectedTextColor: "#000000"

                                    Text {
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: I18n.tr("Ask Siri")
                                        font.family: "Open Runde"
                                        font.pixelSize: 14
                                        color: Qt.rgba(1, 1, 1, 0.50)
                                        visible: followUpInput.text.length === 0 && !followUpInput.inputMethodComposing
                                    }

                                    Keys.onReturnPressed: {
                                        if (followUpInput.text.trim() !== "") {
                                            var q = followUpInput.text;
                                            followUpInput.text = "";
                                            root.ask(q);
                                        }
                                    }
                                    Keys.onEscapePressed: root.close()
                                }
                            }

                            // Right Mic / Send button
                            Rectangle {
                                width: 36
                                height: 36
                                radius: 18
                                anchors.verticalCenter: parent.verticalCenter
                                color: followUpInput.text.trim().length > 0
                                    ? (footerBtnHover.hovered ? Qt.rgba(0.22, 0.58, 1.0, 0.95) : Qt.rgba(0.14, 0.48, 0.98, 0.85))
                                    : (footerBtnHover.hovered ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.10))
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.14)

                                Text {
                                    anchors.centerIn: parent
                                    text: followUpInput.text.trim().length > 0 ? "↑" : "🎙"
                                    font.family: "Open Runde"
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    color: "white"
                                }

                                HoverHandler { id: footerBtnHover }
                                TapHandler {
                                    onTapped: {
                                        if (followUpInput.text.trim().length > 0) {
                                            var q = followUpInput.text;
                                            followUpInput.text = "";
                                            root.ask(q);
                                        } else {
                                            followUpInput.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── "SHOW RESULTS" FROSTED PILL BELOW COMPACT INPUT ────────
            Rectangle {
                id: showResultsPill
                z: 10
                visible: root.uiMode === 0 && mainInput.text.trim().length > 0 && root.animProgress > 0.35
                width: showResultsRow.implicitWidth + 28
                height: 32
                radius: 16
                x: cardContainer.x + (cardContainer.width - width) / 2
                y: cardContainer.y + cardContainer.height + 10
                opacity: Math.max(0.0, Math.min(1.0, root.animProgress))

                color: showResHover.hovered ? Qt.rgba(0.22, 0.23, 0.28, 0.82) : Qt.rgba(0.16, 0.17, 0.21, 0.72)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.18)

                Row {
                    id: showResultsRow
                    anchors.centerIn: parent
                    spacing: 7

                    Text {
                        text: "⌘"
                        font.family: "Open Runde"
                        font.pixelSize: 12
                        color: "#8ED5FF"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: I18n.tr("Show Results")
                        font.family: "Open Runde"
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        color: "white"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                HoverHandler { id: showResHover }
                TapHandler {
                    onTapped: {
                        var q = mainInput.text.trim();
                        root.close();
                        if (root.spotlightBar) {
                            root.spotlightBar.openWithQuery(q);
                        }
                    }
                }
            }
        }
    }
}
