import QtQuick
import Quickshell
import Quickshell.Wayland
import "../I18n.js" as I18n

Scope {
    id: root

    property var siriCard: null

    property bool isOpen: false
    property string query: ""
    property string activeCategory: "All"
    property int selectedIndex: 0

    readonly property var categories: ["All", "Apps", "System Settings", "Ask Siri"]

    property real animProgress: 0.0
    Behavior on animProgress {
        NumberAnimation {
            duration: root.isOpen ? 300 : 180
            easing.type: root.isOpen ? Easing.OutBack : Easing.InCubic
            easing.overshoot: 0.65
        }
    }

    property real animTime: 0.0
    FrameAnimation {
        running: root.isOpen || root.animProgress > 0.001
        onTriggered: {
            root.animTime += 0.016;
            if (root.animTime > 10000.0) root.animTime = 0.0;
        }
    }

    function open() {
        selectedIndex = 0;
        isOpen = true;
    }

    function close() {
        isOpen = false;
        query = "";
        selectedIndex = 0;
    }

    function toggle() {
        if (isOpen) close();
        else open();
    }

    function openWithQuery(q: string) {
        query = q ? q : "";
        selectedIndex = 0;
        isOpen = true;
    }

    function filteredApps() {
        var list = [];
        var all = DesktopEntries.applications.values;
        if (!all) return list;

        var q = root.query.trim().toLowerCase();
        var cat = root.activeCategory;

        if (cat === "Ask Siri") return list;

        for (var i = 0; i < all.length; i++) {
            var e = all[i];
            if (!e || e.noDisplay) continue;
            var name = (e.name || "").toLowerCase();
            var comment = (e.comment || "").toLowerCase();

            if (cat === "System Settings") {
                if (name.indexOf("setting") === -1 && name.indexOf("system") === -1 &&
                    name.indexOf("config") === -1 && name.indexOf("control") === -1 &&
                    comment.indexOf("setting") === -1) {
                    continue;
                }
            }

            if (q === "" || name.indexOf(q) !== -1 || comment.indexOf(q) !== -1) {
                var score = (q !== "" && name.indexOf(q) === 0) ? 0 : 1;
                list.push({ entry: e, score: score, name: e.name || "" });
            }
        }

        list.sort(function(a, b) {
            if (a.score !== b.score) return a.score - b.score;
            return a.name.localeCompare(b.name);
        });

        var out = [];
        var limit = Math.min(7, list.length);
        for (var j = 0; j < limit; j++) {
            out.push(list[j].entry);
        }
        return out;
    }

    readonly property var results: root.filteredApps()

    function launchSelectedOrAskSiri() {
        if (root.activeCategory !== "Ask Siri" && root.results.length > 0) {
            var idx = Math.max(0, Math.min(root.selectedIndex, root.results.length - 1));
            var entry = root.results[idx];
            if (entry) {
                root.close();
                entry.execute();
                return;
            }
        }
        sendToSiri();
    }

    function sendToSiri() {
        var q = root.query.trim();
        root.close();
        if (root.siriCard) {
            if (q !== "") root.siriCard.ask(q);
            else root.siriCard.open();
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

            WlrLayershell.namespace: "spotlight-ai-bar"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            visible: root.isOpen || root.animProgress > 0.001

            mask: Region {
                item: root.isOpen ? paletteColumn : emptyMask
            }
            Item { id: emptyMask; width: 0; height: 0 }

            MouseArea {
                anchors.fill: parent
                z: 0
                onClicked: root.close()
            }

            Connections {
                target: root
                function onIsOpenChanged() {
                    root.animProgress = root.isOpen ? 1.0 : 0.0;
                    if (root.isOpen) {
                        spotInput.text = root.query;
                        spotFocusTimer.restart();
                    } else {
                        spotInput.text = "";
                    }
                }
            }

            Column {
                id: paletteColumn
                z: 10
                width: 580
                spacing: 10
                x: (win.width - width) / 2
                y: Math.round(win.height * 0.16)

                readonly property real p: Math.max(0.0, root.animProgress)
                scale: 0.94 + 0.06 * p
                opacity: Math.max(0.0, Math.min(1.0, root.animProgress * 2.3))

                // ── 1. TOP OBSIDIAN-TO-SMOKED-GLASS SEARCH CAPSULE ─────
                Item {
                    id: searchCapsule
                    width: parent.width
                    height: 60

                    // Ambient shadow
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -5
                        anchors.topMargin: 2
                        anchors.bottomMargin: -12
                        radius: 33
                        color: Qt.rgba(0, 0, 0, 0.38)
                        z: 0
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 28
                        clip: true
                        z: 1
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(0.015, 0.015, 0.025, 0.94) }
                            GradientStop { position: 1.0; color: Qt.rgba(0.145, 0.155, 0.188, 0.78) }
                        }
                    }

                    AppleIntelligenceBorder {
                        anchors.fill: parent
                        z: 2
                        radius: 28
                        active: root.isOpen || root.animProgress > 0.001
                        thinking: false
                        animTime: root.animTime
                        borderThickness: 1.15
                    }

                    TextMetrics {
                        id: spotMetrics
                        font.family: "Open Runde"
                        font.pixelSize: 18
                        text: spotInput.text
                    }

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 16
                        spacing: 12
                        z: 5

                        Item {
                            width: parent.width - matchedAppBadge.width - 12
                            height: parent.height

                            TextInput {
                                id: spotInput
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                clip: true

                                font.family: "Open Runde"
                                font.pixelSize: 18
                                color: "white"
                                selectionColor: "#38BDF8"
                                selectedTextColor: "#000000"

                                onTextChanged: {
                                    root.query = text;
                                    root.selectedIndex = 0;
                                }

                                Timer {
                                    id: spotFocusTimer
                                    interval: 60
                                    repeat: false
                                    onTriggered: {
                                        spotInput.forceActiveFocus();
                                        spotInput.cursorPosition = spotInput.text.length;
                                    }
                                }

                                Text {
                                    anchors.fill: parent
                                    verticalAlignment: Text.AlignVCenter
                                    text: I18n.tr("Search or Ask")
                                    font.family: "Open Runde"
                                    font.pixelSize: 18
                                    color: Qt.rgba(1, 1, 1, 0.52)
                                    visible: spotInput.text.length === 0 && !spotInput.inputMethodComposing
                                }

                                // Inline "— Open" frosted pill badge
                                Rectangle {
                                    visible: spotInput.text.length > 0 && root.results.length > 0 && spotMetrics.advanceWidth < parent.width - 80
                                    x: spotMetrics.advanceWidth + 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: openHintText.implicitWidth + 16
                                    height: 24
                                    radius: 12
                                    color: Qt.rgba(1, 1, 1, 0.12)
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.14)

                                    Text {
                                        id: openHintText
                                        anchors.centerIn: parent
                                        text: "— " + I18n.tr("Open")
                                        font.family: "Open Runde"
                                        font.pixelSize: 13
                                        color: Qt.rgba(1, 1, 1, 0.85)
                                    }
                                }

                                Keys.onUpPressed: {
                                    if (root.results.length > 0) {
                                        root.selectedIndex = (root.selectedIndex - 1 + root.results.length) % root.results.length;
                                    }
                                }
                                Keys.onDownPressed: {
                                    if (root.results.length > 0) {
                                        root.selectedIndex = (root.selectedIndex + 1) % root.results.length;
                                    }
                                }
                                Keys.onTabPressed: event => {
                                    event.accepted = true;
                                    root.sendToSiri();
                                }
                                Keys.onReturnPressed: root.launchSelectedOrAskSiri()
                                Keys.onEscapePressed: root.close()
                            }
                        }

                        // Matched top app icon on the right (32x32 rounded)
                        Rectangle {
                            id: matchedAppBadge
                            width: 34
                            height: 34
                            radius: 10
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(1, 1, 1, 0.10)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.14)

                            Image {
                                anchors.centerIn: parent
                                width: 26
                                height: 26
                                smooth: true
                                mipmap: true
                                visible: root.results.length > 0 && root.results[0].icon !== ""
                                source: (root.results.length > 0 && root.results[0].icon)
                                    ? Quickshell.iconPath(root.results[0].icon, "application-x-executable")
                                    : ""
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: root.results.length === 0 || !root.results[0].icon
                                text: "✦"
                                font.pixelSize: 15
                                color: "#8ED5FF"
                            }
                        }
                    }
                }

                // ── 2. FROSTED LIQUID GLASS RESULTS PANEL ──────────────
                Item {
                    id: resultsPanel
                    width: parent.width
                    height: resultsCol.implicitHeight + 24

                    // Ambient shadow
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -5
                        anchors.topMargin: 2
                        anchors.bottomMargin: -14
                        radius: 31
                        color: Qt.rgba(0, 0, 0, 0.34)
                        z: 0
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 26
                        color: Qt.rgba(0.125, 0.133, 0.165, 0.76)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.16)
                        z: 1
                    }

                    Column {
                        id: resultsCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 8
                        z: 5

                        // Category Filter Pills Row
                        Row {
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: root.categories
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool isActive: root.activeCategory === modelData

                                    width: catText.implicitWidth + 22
                                    height: 28
                                    radius: 14
                                    color: isActive
                                        ? Qt.rgba(1, 1, 1, 0.22)
                                        : (catHover.hovered ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.08))
                                    border.width: 1
                                    border.color: isActive ? Qt.rgba(1, 1, 1, 0.28) : Qt.rgba(1, 1, 1, 0.10)

                                    Text {
                                        id: catText
                                        anchors.centerIn: parent
                                        text: I18n.tr(modelData)
                                        font.family: "Open Runde"
                                        font.pixelSize: 12
                                        font.weight: isActive ? Font.DemiBold : Font.Medium
                                        color: isActive ? "white" : Qt.rgba(1, 1, 1, 0.78)
                                    }

                                    HoverHandler { id: catHover }
                                    TapHandler {
                                        onTapped: {
                                            root.activeCategory = modelData;
                                            root.selectedIndex = 0;
                                            if (modelData === "Ask Siri" && root.query.trim() !== "") {
                                                root.sendToSiri();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Matching Apps List
                        Column {
                            width: parent.width
                            spacing: 4
                            visible: root.results.length > 0

                            Repeater {
                                model: root.results
                                delegate: Rectangle {
                                    required property var modelData
                                    required property int index
                                    readonly property bool isSelected: index === root.selectedIndex

                                    width: parent.width
                                    height: 46
                                    radius: 14
                                    color: isSelected
                                        ? Qt.rgba(1, 1, 1, 0.15)
                                        : (rowHover.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent")
                                    border.width: isSelected ? 1 : 0
                                    border.color: Qt.rgba(1, 1, 1, 0.16)

                                    Row {
                                        anchors.left: parent.left
                                        anchors.right: tabHintBadge.visible ? tabHintBadge.left : parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        spacing: 12

                                        Rectangle {
                                            width: 30
                                            height: 30
                                            radius: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: Qt.rgba(1, 1, 1, 0.08)

                                            Image {
                                                anchors.centerIn: parent
                                                width: 24
                                                height: 24
                                                smooth: true
                                                mipmap: true
                                                source: modelData.icon
                                                    ? Quickshell.iconPath(modelData.icon, "application-x-executable")
                                                    : ""
                                            }
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.name || ""
                                            font.family: "Open Runde"
                                            font.pixelSize: 15
                                            font.weight: isSelected ? Font.Medium : Font.Normal
                                            color: "white"
                                            elide: Text.ElideRight
                                        }
                                    }

                                    // Right-aligned "Search Siri [tab]" badge on active row
                                    Row {
                                        id: tabHintBadge
                                        visible: isSelected
                                        anchors.right: parent.right
                                        anchors.rightMargin: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: I18n.tr("Search Siri")
                                            font.family: "Open Runde"
                                            font.pixelSize: 12
                                            color: Qt.rgba(1, 1, 1, 0.72)
                                        }

                                        Rectangle {
                                            width: tabKeyText.implicitWidth + 12
                                            height: 20
                                            radius: 6
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: Qt.rgba(1, 1, 1, 0.12)
                                            border.width: 1
                                            border.color: Qt.rgba(1, 1, 1, 0.16)

                                            Text {
                                                id: tabKeyText
                                                anchors.centerIn: parent
                                                text: "tab"
                                                font.family: "Open Runde"
                                                font.pixelSize: 11
                                                color: Qt.rgba(1, 1, 1, 0.88)
                                            }
                                        }
                                    }

                                    HoverHandler {
                                        id: rowHover
                                        onHoveredChanged: {
                                            if (hovered) root.selectedIndex = index;
                                        }
                                    }
                                    TapHandler {
                                        onTapped: {
                                            root.selectedIndex = index;
                                            root.launchSelectedOrAskSiri();
                                        }
                                    }
                                }
                            }
                        }

                        // Fallback "Ask Siri" Row when no apps match
                        Rectangle {
                            visible: root.results.length === 0
                            width: parent.width
                            height: 46
                            radius: 14
                            color: Qt.rgba(1, 1, 1, 0.14)
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.16)

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 10

                                Text {
                                    text: "✦"
                                    font.pixelSize: 16
                                    color: "#8ED5FF"
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: root.query.trim() !== ""
                                        ? I18n.tr("Ask Siri") + ": \"" + root.query.trim() + "\""
                                        : I18n.tr("Ask Siri anything...")
                                    font.family: "Open Runde"
                                    font.pixelSize: 15
                                    color: "white"
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            TapHandler {
                                onTapped: root.sendToSiri()
                            }
                        }
                    }
                }
            }
        }
    }
}
