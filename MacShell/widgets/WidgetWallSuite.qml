import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../I18n.js" as I18n

Scope {
    id: root
    property var hub: null

    property bool galleryOpen: false
    property string themeMode: "liquid"     // "liquid" | "gradient" | "dark"
    property color accentColor: "#0A84FF"
    property int cornerRadius: 22
    property bool autoDimOnFocus: true
    property string stickyText: "Welcome to MacShell WidgetWall!"
    property string activeCategory: "All"

    // Automatic macOS monochrome/frosted dimming when a window is focused
    readonly property bool windowFocused: autoDimOnFocus && (Hyprland.activeToplevel !== null)

    ListModel { id: placedModel }

    readonly property string configPath: Quickshell.env("HOME") + "/.config/macshell/widgets.json"
    property bool loaded: false

    readonly property var catalog: [
        { kind: "pomodoro", title: "Pomodoro Focus", cat: "Productivity", desc: "25:00 circular focus timer", w: 170, h: 170 },
        { kind: "countdown", title: "Event Countdown", cat: "Clock & Weather", desc: "Days until New Year 2027", w: 170, h: 170 },
        { kind: "sticky", title: "Sticky Note", cat: "Productivity", desc: "Editable quick desktop note", w: 170, h: 170 },
        { kind: "calculator", title: "Calculator", cat: "Productivity", desc: "Interactive Liquid Glass keypad", w: 356, h: 170 },
        { kind: "sysstats", title: "System Stats", cat: "System Stats", desc: "Live CPU, RAM & Battery", w: 356, h: 170 }
    ]

    function openGallery() { galleryOpen = true; }
    function closeGallery() { galleryOpen = false; }
    function toggleGallery() { galleryOpen = !galleryOpen; }

    function addWidget(kind) {
        var idx = placedModel.count;
        var col = idx % 2;
        var row = Math.floor(idx / 2);
        var x = 1480 - col * 190;
        var y = 64 + row * 190;
        if (kind === "calculator" || kind === "sysstats") x = 1480;
        placedModel.append({ kind: kind, wx: x, wy: y });
        saveState();
    }

    function removeWidget(index) {
        if (index >= 0 && index < placedModel.count) {
            placedModel.remove(index);
            saveState();
        }
    }

    function saveState() {
        var list = [];
        for (var i = 0; i < placedModel.count; i++) {
            var it = placedModel.get(i);
            list.push({ kind: it.kind, wx: it.wx, wy: it.wy });
        }
        var payload = {
            themeMode: themeMode,
            accentColor: String(accentColor),
            cornerRadius: cornerRadius,
            autoDimOnFocus: autoDimOnFocus,
            stickyText: stickyText,
            widgets: list
        };
        storeView.setText(JSON.stringify(payload, null, 2));
    }

    FileView {
        id: storeView
        path: root.configPath
        printErrors: false
        onLoaded: {
            try {
                var o = JSON.parse(text());
                if (o.themeMode) root.themeMode = o.themeMode;
                if (o.accentColor) root.accentColor = o.accentColor;
                if (o.cornerRadius !== undefined) root.cornerRadius = o.cornerRadius;
                if (o.autoDimOnFocus !== undefined) root.autoDimOnFocus = o.autoDimOnFocus;
                if (o.stickyText !== undefined) root.stickyText = o.stickyText;
                if (Array.isArray(o.widgets)) {
                    placedModel.clear();
                    for (var i = 0; i < o.widgets.length; i++) {
                        placedModel.append(o.widgets[i]);
                    }
                }
            } catch (err) { }
            root.loaded = true;
        }
        onLoadFailed: {
            root.loaded = true;
        }
    }

    // ── DESKTOP WIDGETS CANVAS (BELOW NORMAL WINDOWS) ──────────────────
    Variants {
        model: Quickshell.screens.length > 0 ? [Quickshell.screens[0]] : []

        PanelWindow {
            id: suiteWin
            required property var modelData
            screen: modelData
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "macwidgets-suite"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            visible: placedModel.count > 0

            mask: Region { item: widgetMaskRoot }

            Item {
                id: widgetMaskRoot
                anchors.fill: parent

                Repeater {
                    model: placedModel
                    delegate: Item {
                        id: wWrap
                        required property string kind
                        required property real wx
                        required property real wy
                        required property int index

                        x: wx
                        y: wy
                        width: (kind === "calculator" || kind === "sysstats") ? 356 : 170
                        height: 170

                        Loader {
                            anchors.fill: parent
                            sourceComponent: {
                                if (wWrap.kind === "pomodoro") return compPomodoro;
                                if (wWrap.kind === "countdown") return compCountdown;
                                if (wWrap.kind === "sticky") return compSticky;
                                if (wWrap.kind === "calculator") return compCalc;
                                if (wWrap.kind === "sysstats") return compSysStats;
                                return null;
                            }
                            onLoaded: {
                                if (!item) return;
                                item.themeMode = Qt.binding(() => root.themeMode);
                                item.accentColor = Qt.binding(() => root.accentColor);
                                item.cornerRadius = Qt.binding(() => root.cornerRadius);
                                item.dimmed = Qt.binding(() => root.windowFocused);
                                if (wWrap.kind === "sticky") {
                                    item.noteText = root.stickyText;
                                    item.noteEdited.connect(function(txt) {
                                        root.stickyText = txt;
                                        root.saveState();
                                    });
                                }
                            }
                        }

                        // Drag handle (top edge) + Remove badge in Gallery mode
                        MouseArea {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: 24
                            cursorShape: Qt.OpenHandCursor
                            property real sx: 0
                            property real sy: 0
                            property real ox: 0
                            property real oy: 0
                            onPressed: m => {
                                sx = m.x; sy = m.y; ox = wWrap.x; oy = wWrap.y;
                            }
                            onPositionChanged: m => {
                                if (!pressed) return;
                                var nx = Math.max(16, Math.min(suiteWin.width - wWrap.width - 16, ox + (m.x - sx)));
                                var ny = Math.max(40, Math.min(suiteWin.height - wWrap.height - 96, oy + (m.y - sy)));
                                placedModel.setProperty(wWrap.index, "wx", Math.round(nx));
                                placedModel.setProperty(wWrap.index, "wy", Math.round(ny));
                            }
                            onReleased: root.saveState()
                        }

                        Rectangle {
                            visible: root.galleryOpen
                            width: 22; height: 22; radius: 11
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: -6
                            color: "#FF453A"
                            border.width: 1; border.color: "white"
                            Text { anchors.centerIn: parent; text: "−"; font.pixelSize: 14; font.weight: Font.Bold; color: "white" }
                            TapHandler { onTapped: root.removeWidget(wWrap.index) }
                        }
                    }
                }
            }
        }
    }

    Component { id: compPomodoro; PomodoroWidget {} }
    Component { id: compCountdown; CountdownWidget {} }
    Component { id: compSticky; StickyNoteWidget {} }
    Component { id: compCalc; CalculatorWidget {} }
    Component { id: compSysStats; SystemStatsWidget {} }

    // ── WIDGETWALL GALLERY & LIVE CUSTOMIZER MODAL (780x500) ───────────
    Variants {
        model: Quickshell.screens.length > 0 ? [Quickshell.screens[0]] : []

        PanelWindow {
            id: galWin
            required property var modelData
            screen: modelData
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "macwidgets-gallery"
            WlrLayershell.keyboardFocus: root.galleryOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            visible: root.galleryOpen

            mask: Region { item: root.galleryOpen ? galCard : emptyGalMask }
            Item { id: emptyGalMask; width: 0; height: 0 }

            MouseArea {
                anchors.fill: parent
                onClicked: root.closeGallery()
            }

            Rectangle {
                id: galCard
                width: 780
                height: 500
                radius: 26
                anchors.centerIn: parent
                color: Qt.rgba(0.10, 0.11, 0.14, 0.84)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.22)
                focus: root.galleryOpen
                Keys.onEscapePressed: root.closeGallery()

                Row {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 16

                    // Left Category Sidebar (150px)
                    Column {
                        width: 150
                        height: parent.height
                        spacing: 6

                        Text {
                            text: I18n.tr("WidgetWall")
                            font.family: "Open Runde"; font.pixelSize: 18; font.weight: Font.Bold; color: "white"
                            bottomPadding: 8
                        }

                        Repeater {
                            model: ["All", "Productivity", "Clock & Weather", "System Stats"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool activeCat: root.activeCategory === modelData
                                width: parent.width
                                height: 34
                                radius: 10
                                color: activeCat ? root.accentColor : (catHover.hovered ? Qt.rgba(1,1,1,0.10) : "transparent")
                                Text {
                                    anchors.left: parent.left; anchors.leftMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                    text: I18n.tr(modelData)
                                    font.family: "Open Runde"; font.pixelSize: 13; font.weight: activeCat ? Font.DemiBold : Font.Normal
                                    color: "white"
                                }
                                HoverHandler { id: catHover }
                                TapHandler { onTapped: root.activeCategory = modelData }
                            }
                        }
                    }

                    Rectangle { width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.10) }

                    // Center Widget Catalog
                    Flickable {
                        width: 340
                        height: parent.height
                        contentWidth: width
                        contentHeight: catCol.implicitHeight
                        clip: true

                        Column {
                            id: catCol
                            width: parent.width
                            spacing: 10

                            Repeater {
                                model: root.catalog
                                delegate: Rectangle {
                                    required property var modelData
                                    visible: root.activeCategory === "All" || root.activeCategory === modelData.cat
                                    width: parent.width
                                    height: 112
                                    radius: 16
                                    color: Qt.rgba(1, 1, 1, 0.08)
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.12)

                                    // Live scaled widget preview thumbnail
                                    Item {
                                        id: thumbBox
                                        anchors.left: parent.left
                                        anchors.leftMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 96
                                        height: 90
                                        clip: true

                                        Loader {
                                            enabled: false
                                            scale: modelData.w > 200 ? 0.26 : 0.50
                                            transformOrigin: Item.TopLeft
                                            x: modelData.w > 200 ? 2 : 5
                                            y: modelData.w > 200 ? 22 : 2
                                            sourceComponent: {
                                                if (modelData.kind === "pomodoro") return compPomodoro;
                                                if (modelData.kind === "countdown") return compCountdown;
                                                if (modelData.kind === "sticky") return compSticky;
                                                if (modelData.kind === "calculator") return compCalc;
                                                if (modelData.kind === "sysstats") return compSysStats;
                                                return null;
                                            }
                                            onLoaded: {
                                                if (!item) return;
                                                item.themeMode = Qt.binding(() => root.themeMode);
                                                item.accentColor = Qt.binding(() => root.accentColor);
                                                item.cornerRadius = Qt.binding(() => root.cornerRadius);
                                            }
                                        }
                                    }

                                    Column {
                                        anchors.left: thumbBox.right; anchors.leftMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - thumbBox.width - 102
                                        spacing: 3
                                        Text { text: I18n.tr(modelData.title); font.family: "Open Runde"; font.pixelSize: 14; font.weight: Font.DemiBold; color: "white" }
                                        Text { text: I18n.tr(modelData.desc); font.family: "Open Runde"; font.pixelSize: 11; color: Qt.rgba(1,1,1,0.65); elide: Text.ElideRight; width: parent.width }
                                    }

                                    Rectangle {
                                        width: 64; height: 28; radius: 14
                                        anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                                        color: addHover.hovered ? root.accentColor : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.75)
                                        Text { anchors.centerIn: parent; text: "+ " + I18n.tr("Add"); font.family: "Open Runde"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "white" }
                                        HoverHandler { id: addHover }
                                        TapHandler { onTapped: root.addWidget(modelData.kind) }
                                    }
                                }
                            }
                        }
                    }

                    Rectangle { width: 1; height: parent.height; color: Qt.rgba(1, 1, 1, 0.10) }

                    // Right Live Customizer Panel
                    Column {
                        width: 210
                        height: parent.height
                        spacing: 14

                        Row {
                            width: parent.width
                            Text { text: I18n.tr("Theme"); font.family: "Open Runde"; font.pixelSize: 15; font.weight: Font.Bold; color: "white"; width: parent.width - 28 }
                            Rectangle {
                                width: 26; height: 26; radius: 13
                                color: Qt.rgba(1, 1, 1, 0.12)
                                Text { anchors.centerIn: parent; text: "✕"; font.pixelSize: 12; color: "white" }
                                TapHandler { onTapped: root.closeGallery() }
                            }
                        }

                        // Theme mode pills
                        Row {
                            spacing: 6
                            Repeater {
                                model: ["liquid", "gradient", "dark"]
                                delegate: Rectangle {
                                    required property string modelData
                                    readonly property bool activeT: root.themeMode === modelData
                                    width: 66; height: 28; radius: 14
                                    color: activeT ? root.accentColor : Qt.rgba(1, 1, 1, 0.10)
                                    Text { anchors.centerIn: parent; text: modelData; font.family: "Open Runde"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "white" }
                                    TapHandler { onTapped: { root.themeMode = modelData; root.saveState(); } }
                                }
                            }
                        }

                        // Accent color swatches
                        Text { text: I18n.tr("Accent Color"); font.family: "Open Runde"; font.pixelSize: 12; color: Qt.rgba(1,1,1,0.75) }
                        Row {
                            spacing: 8
                            Repeater {
                                model: ["#0A84FF", "#BF5AF2", "#FF375F", "#FF9F0A", "#30D158", "#64D2FF"]
                                delegate: Rectangle {
                                    required property string modelData
                                    width: 24; height: 24; radius: 12
                                    color: modelData
                                    border.width: String(root.accentColor).toLowerCase() === modelData.toLowerCase() ? 2 : 1
                                    border.color: "white"
                                    TapHandler { onTapped: { root.accentColor = modelData; root.saveState(); } }
                                }
                            }
                        }

                        // Corner Radius presets
                        Text { text: I18n.tr("Corner Radius") + ": " + root.cornerRadius + "px"; font.family: "Open Runde"; font.pixelSize: 12; color: Qt.rgba(1,1,1,0.75) }
                        Row {
                            spacing: 8
                            Repeater {
                                model: [14, 22, 28]
                                delegate: Rectangle {
                                    required property int modelData
                                    width: 58; height: 28; radius: 14
                                    color: root.cornerRadius === modelData ? root.accentColor : Qt.rgba(1, 1, 1, 0.10)
                                    Text { anchors.centerIn: parent; text: modelData + "px"; font.family: "Open Runde"; font.pixelSize: 11; color: "white" }
                                    TapHandler { onTapped: { root.cornerRadius = modelData; root.saveState(); } }
                                }
                            }
                        }

                        // Auto-Dim toggle
                        Rectangle {
                            width: parent.width
                            height: 36
                            radius: 12
                            color: root.autoDimOnFocus ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.35) : Qt.rgba(1,1,1,0.08)
                            border.width: 1; border.color: Qt.rgba(1,1,1,0.16)
                            Text {
                                anchors.centerIn: parent
                                text: root.autoDimOnFocus ? I18n.tr("Auto-Dim: ON") : I18n.tr("Auto-Dim: OFF")
                                font.family: "Open Runde"; font.pixelSize: 12; font.weight: Font.DemiBold; color: "white"
                            }
                            TapHandler { onTapped: { root.autoDimOnFocus = !root.autoDimOnFocus; root.saveState(); } }
                        }
                    }
                }
            }
        }
    }
}
