import QtQuick
import Quickshell
import Quickshell.Io

Column {
    id: root
    spacing: 10

    property var t: null
    property var shortcuts: []
    property string searchQuery: ""
    property string activeCategory: "All"
    property int recordingIndex: -1
    property bool recordingNew: false
    property int editingCmdIndex: -1
    property string statusMsg: ""
    property bool showAddForm: false

    property string newLabel: ""
    property string newCategory: "Custom"
    property string newKeys: "SUPER + "
    property string newCmd: ""

    readonly property string managerScript: (Quickshell.env("HOME") || "") + "/.config/quickshell/MacShell/scripts/keybinds_manager.py"
    readonly property string luaPath: (Quickshell.env("XDG_CONFIG_HOME") || ((Quickshell.env("HOME") || "") + "/.config")) + "/hypr/macshell-keybinds.lua"
    readonly property var categories: ["All", "MacShell & AI", "Window & Genie", "Apps", "Workspaces", "Custom"]

    readonly property var filteredIndices: {
        var out = [];
        var q = searchQuery.trim().toLowerCase();
        for (var i = 0; i < shortcuts.length; i++) {
            var s = shortcuts[i];
            if (!s) continue;
            var catOk = (activeCategory === "All") || (s.category === activeCategory);
            var hay = ((s.label || "") + " " + (s.keys || "") + " " + (s.command || "") + " " + (s.category || "")).toLowerCase();
            var qOk = (q === "") || (hay.indexOf(q) >= 0);
            if (catOk && qOk) out.push(i);
        }
        return out;
    }

    function formatKeyEvent(event) {
        var k = event.key;
        if (k === Qt.Key_Super_L || k === Qt.Key_Super_R || k === Qt.Key_Meta ||
            k === Qt.Key_Shift || k === Qt.Key_Control || k === Qt.Key_Alt) {
            return "";
        }
        var mods = [];
        if (event.modifiers & Qt.MetaModifier) mods.push("SUPER");
        if (event.modifiers & Qt.ControlModifier) mods.push("CTRL");
        if (event.modifiers & Qt.AltModifier) mods.push("ALT");
        if (event.modifiers & Qt.ShiftModifier) mods.push("SHIFT");

        var keyName = "";
        if (k === Qt.Key_Space) keyName = "Space";
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) keyName = "TAB";
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) keyName = "Return";
        else if (k === Qt.Key_Print) keyName = "PRINT";
        else if (k === Qt.Key_Comma) keyName = "comma";
        else if (k === Qt.Key_Period) keyName = "period";
        else if (k === Qt.Key_Left) keyName = "left";
        else if (k === Qt.Key_Right) keyName = "right";
        else if (k === Qt.Key_Up) keyName = "up";
        else if (k === Qt.Key_Down) keyName = "down";
        else if (k >= Qt.Key_A && k <= Qt.Key_Z) keyName = String.fromCharCode(k);
        else if (k >= Qt.Key_0 && k <= Qt.Key_9) keyName = String.fromCharCode(k);
        else if (event.text && event.text.trim().length === 1) keyName = event.text.trim().toUpperCase();
        else return "";

        return mods.length > 0 ? (mods.join(" + ") + " + " + keyName) : keyName;
    }

    function loadShortcuts() {
        loadProc.buf = "";
        loadProc.command = ["python3", root.managerScript, "list"];
        loadProc.running = true;
    }

    function saveShortcuts() {
        var jsonStr = JSON.stringify(root.shortcuts);
        var b64 = Qt.btoa(unescape(encodeURIComponent(jsonStr)));
        root.statusMsg = "Saving & reloading Hyprland...";
        saveProc.command = ["python3", root.managerScript, "save", "--b64", b64];
        saveProc.running = true;
    }

    function resetShortcuts() {
        root.statusMsg = "Resetting defaults...";
        resetProc.buf = "";
        resetProc.command = ["python3", root.managerScript, "reset"];
        resetProc.running = true;
    }

    function setField(idx, field, val) {
        var copy = root.shortcuts.slice();
        var obj = Object.assign({}, copy[idx]);
        obj[field] = val;
        copy[idx] = obj;
        root.shortcuts = copy;
    }

    function removeShortcut(idx) {
        var copy = root.shortcuts.slice();
        copy.splice(idx, 1);
        root.shortcuts = copy;
        saveShortcuts();
    }

    function addCustomShortcut() {
        if (!newLabel.trim() || !newKeys.trim() || !newCmd.trim()) {
            root.statusMsg = "Please fill Label, Shortcut, and Command";
            return;
        }
        var copy = root.shortcuts.slice();
        copy.push({
            id: "custom_" + Date.now(),
            category: newCategory,
            label: newLabel.trim(),
            keys: newKeys.trim(),
            type: "exec",
            command: newCmd.trim(),
            enabled: true,
            custom: true
        });
        root.shortcuts = copy;
        root.newLabel = "";
        root.newKeys = "SUPER + ";
        root.newCmd = "";
        root.showAddForm = false;
        saveShortcuts();
    }

    Component.onCompleted: loadShortcuts()

    Process {
        id: loadProc
        property string buf: ""
        stdout: SplitParser { onRead: d => loadProc.buf += d }
        onExited: (code, status) => {
            if (code === 0 && buf.trim() !== "") {
                try { root.shortcuts = JSON.parse(buf); } catch (e) {}
            }
        }
    }

    Process {
        id: saveProc
        onExited: (code, status) => {
            root.statusMsg = (code === 0) ? "Saved & applied to Hyprland" : "Error saving keybinds";
        }
    }

    Process {
        id: resetProc
        property string buf: ""
        stdout: SplitParser { onRead: d => resetProc.buf += d }
        onExited: (code, status) => {
            if (code === 0 && buf.trim() !== "") {
                try { root.shortcuts = JSON.parse(buf); } catch (e) {}
                root.statusMsg = "Reset to defaults & reloaded Hyprland";
            } else {
                root.statusMsg = "Failed to reset defaults";
            }
        }
    }

    // Hidden key recorder
    Item {
        id: keyRecorder
        focus: root.recordingIndex >= 0 || root.recordingNew
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                root.recordingIndex = -1;
                root.recordingNew = false;
                event.accepted = true;
                return;
            }
            var combo = root.formatKeyEvent(event);
            if (combo !== "") {
                if (root.recordingNew) {
                    root.newKeys = combo;
                    root.recordingNew = false;
                } else if (root.recordingIndex >= 0) {
                    root.setField(root.recordingIndex, "keys", combo);
                    root.recordingIndex = -1;
                }
                event.accepted = true;
            }
        }
    }

    // Header row
    Row {
        width: parent.width
        spacing: 8
        Text {
            text: "Keyboard Shortcuts"
            color: t ? t.text : "#FFFFFF"
            font.family: t ? t.fam : "Open Runde"
            font.pixelSize: 13
            font.weight: Font.DemiBold
            anchors.verticalCenter: parent.verticalCenter
        }
        Item { width: Math.max(8, parent.width - 420); height: 1 }
        Rectangle {
            width: 82; height: 26; radius: 7
            color: openLuaMa.containsMouse ? (t ? t.hover : Qt.rgba(1,1,1,0.16)) : (t ? t.ctrl : Qt.rgba(1,1,1,0.08))
            border.width: 1; border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.12)
            Text { anchors.centerIn: parent; text: "Open Lua"; color: t ? t.text : "#FFF"; font.pixelSize: 11 }
            MouseArea { id: openLuaMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Quickshell.execDetached(["xdg-open", root.luaPath]) }
        }
        Rectangle {
            width: 98; height: 26; radius: 7
            color: resetMa.containsMouse ? (t ? t.hover : Qt.rgba(1,1,1,0.16)) : (t ? t.ctrl : Qt.rgba(1,1,1,0.08))
            border.width: 1; border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.12)
            Text { anchors.centerIn: parent; text: "Reset Defaults"; color: t ? t.text : "#FFF"; font.pixelSize: 11 }
            MouseArea { id: resetMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.resetShortcuts() }
        }
        Rectangle {
            width: 96; height: 26; radius: 7
            color: saveMa.containsMouse ? Qt.lighter(t ? t.accent : "#0A84FF", 1.12) : (t ? t.accent : "#0A84FF")
            Text { anchors.centerIn: parent; text: "Save & Apply"; color: "#FFFFFF"; font.pixelSize: 11; font.weight: Font.DemiBold }
            MouseArea { id: saveMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.saveShortcuts() }
        }
    }

    Text {
        visible: root.statusMsg !== ""
        text: root.statusMsg
        color: t ? t.accent : "#38BDF8"
        font.pixelSize: 11
    }

    // Search + Category pills
    Rectangle {
        width: parent.width
        height: 32
        radius: 8
        color: t ? t.field : Qt.rgba(1,1,1,0.08)
        border.width: 1
        border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.12)
        TextInput {
            anchors.fill: parent
            anchors.leftMargin: 10; anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            color: t ? t.text : "#FFF"
            font.pixelSize: 12
            text: root.searchQuery
            onTextChanged: root.searchQuery = text
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Search shortcuts (Spotlight, Siri, Genie, Terminal...)"
                color: t ? t.text3 : Qt.rgba(1,1,1,0.4)
                font.pixelSize: 12
                visible: parent.text === ""
            }
        }
    }

    Flow {
        width: parent.width
        spacing: 6
        Repeater {
            model: root.categories
            delegate: Rectangle {
                required property string modelData
                readonly property bool sel: root.activeCategory === modelData
                width: catTxt.implicitWidth + 18
                height: 24
                radius: 12
                color: sel ? (t ? t.accent : "#0A84FF") : (t ? t.ctrl : Qt.rgba(1,1,1,0.08))
                Text {
                    id: catTxt
                    anchors.centerIn: parent
                    text: modelData
                    color: sel ? "#FFFFFF" : (t ? t.text2 : "#CCC")
                    font.pixelSize: 11
                    font.weight: sel ? Font.DemiBold : Font.Normal
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.activeCategory = modelData
                }
            }
        }
    }

    // Shortcuts list card
    Rectangle {
        width: parent.width
        implicitHeight: listCol.implicitHeight + 12
        radius: 12
        color: t ? t.card : Qt.rgba(1,1,1,0.06)
        border.width: 1
        border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.12)

        Column {
            id: listCol
            x: 10; y: 6
            width: parent.width - 20
            spacing: 6

            Repeater {
                model: root.filteredIndices
                delegate: Item {
                    id: rowItem
                    required property int modelData
                    readonly property int idx: modelData
                    readonly property var itemObj: root.shortcuts[idx] || ({})
                    readonly property bool isEditingCmd: root.editingCmdIndex === idx
                    readonly property bool isRecording: root.recordingIndex === idx

                    width: listCol.width
                    height: isEditingCmd ? 74 : 42

                    Row {
                        width: parent.width
                        height: 36
                        spacing: 8

                        Column {
                            width: parent.width - 310
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: rowItem.itemObj.label || ""
                                color: t ? t.text : "#FFF"
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: (rowItem.itemObj.category || "") + " · " + (rowItem.itemObj.command || "")
                                color: t ? t.text3 : Qt.rgba(1,1,1,0.45)
                                font.pixelSize: 10
                            }
                        }

                        // Key combo input
                        Rectangle {
                            width: 145; height: 26; radius: 6
                            anchors.verticalCenter: parent.verticalCenter
                            color: rowItem.isRecording ? Qt.rgba(0.04, 0.52, 1.0, 0.25) : (t ? t.field : Qt.rgba(1,1,1,0.08))
                            border.width: 1
                            border.color: rowItem.isRecording ? (t ? t.accent : "#0A84FF") : (t ? t.cardBorder : Qt.rgba(1,1,1,0.15))
                            TextInput {
                                anchors.fill: parent
                                anchors.leftMargin: 7; anchors.rightMargin: 7
                                verticalAlignment: TextInput.AlignVCenter
                                color: t ? t.text : "#FFF"
                                font.pixelSize: 11
                                text: rowItem.isRecording ? "Press keys..." : (rowItem.itemObj.keys || "")
                                readOnly: rowItem.isRecording
                                onEditingFinished: if (!rowItem.isRecording) root.setField(rowItem.idx, "keys", text)
                            }
                        }

                        // Record button
                        Rectangle {
                            width: 48; height: 24; radius: 6
                            anchors.verticalCenter: parent.verticalCenter
                            color: rowItem.isRecording ? (t ? t.accent : "#0A84FF") : (t ? t.ctrl : Qt.rgba(1,1,1,0.1))
                            Text {
                                anchors.centerIn: parent
                                text: rowItem.isRecording ? "Esc" : "Rec"
                                color: rowItem.isRecording ? "#FFF" : (t ? t.text2 : "#DDD")
                                font.pixelSize: 10
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.recordingNew = false;
                                    root.recordingIndex = (root.recordingIndex === rowItem.idx) ? -1 : rowItem.idx;
                                }
                            }
                        }

                        // Edit command button
                        Rectangle {
                            width: 36; height: 24; radius: 6
                            anchors.verticalCenter: parent.verticalCenter
                            color: rowItem.isEditingCmd ? (t ? t.accent : "#0A84FF") : (t ? t.ctrl : Qt.rgba(1,1,1,0.1))
                            Text {
                                anchors.centerIn: parent
                                text: "Cmd"
                                color: rowItem.isEditingCmd ? "#FFF" : (t ? t.text2 : "#DDD")
                                font.pixelSize: 10
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.editingCmdIndex = (root.editingCmdIndex === rowItem.idx) ? -1 : rowItem.idx
                            }
                        }

                        // Enable toggle pill
                        Rectangle {
                            width: 34; height: 20; radius: 10
                            anchors.verticalCenter: parent.verticalCenter
                            color: (rowItem.itemObj.enabled !== false) ? "#30D158" : (t ? t.switchOff : Qt.rgba(1,1,1,0.2))
                            Rectangle {
                                x: (rowItem.itemObj.enabled !== false) ? 16 : 2
                                y: 2; width: 16; height: 16; radius: 8
                                color: "#FFFFFF"
                                Behavior on x { NumberAnimation { duration: 140 } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.setField(rowItem.idx, "enabled", rowItem.itemObj.enabled === false)
                            }
                        }

                        // Remove button (custom only)
                        Rectangle {
                            visible: !!rowItem.itemObj.custom
                            width: 22; height: 22; radius: 6
                            anchors.verticalCenter: parent.verticalCenter
                            color: Qt.rgba(1, 0.27, 0.23, 0.22)
                            Text { anchors.centerIn: parent; text: "✕"; color: "#FF453A"; font.pixelSize: 10 }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.removeShortcut(rowItem.idx)
                            }
                        }
                    }

                    // Expanded command editor
                    Rectangle {
                        visible: rowItem.isEditingCmd
                        y: 40
                        width: parent.width
                        height: 28
                        radius: 6
                        color: t ? t.field : Qt.rgba(1,1,1,0.08)
                        border.width: 1; border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.15)
                        TextInput {
                            anchors.fill: parent
                            anchors.leftMargin: 8; anchors.rightMargin: 8
                            verticalAlignment: TextInput.AlignVCenter
                            color: t ? t.text : "#FFF"
                            font.pixelSize: 11
                            text: rowItem.itemObj.command || ""
                            onEditingFinished: root.setField(rowItem.idx, "command", text)
                        }
                    }
                }
            }
        }
    }

    // Add Custom Shortcut card
    Rectangle {
        width: parent.width
        height: root.showAddForm ? 132 : 36
        radius: 12
        color: t ? t.card : Qt.rgba(1,1,1,0.06)
        border.width: 1
        border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.12)

        Row {
            x: 12; y: 8
            spacing: 8
            Text {
                text: root.showAddForm ? "− Add Custom Shortcut" : "+ Add Custom Shortcut"
                color: t ? t.accent : "#0A84FF"
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showAddForm = !root.showAddForm
            }
        }

        Column {
            visible: root.showAddForm
            x: 12; y: 36
            width: parent.width - 24
            spacing: 8

            Row {
                width: parent.width
                spacing: 8
                Rectangle {
                    width: (parent.width - 8) * 0.55; height: 28; radius: 6
                    color: t ? t.field : Qt.rgba(1,1,1,0.08)
                    border.width: 1; border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.15)
                    TextInput {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: t ? t.text : "#FFF"; font.pixelSize: 11
                        text: root.newLabel; onTextChanged: root.newLabel = text
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Label (e.g. Open Discord)"; color: t ? t.text3 : "#888"; font.pixelSize: 11; visible: parent.text === "" }
                    }
                }
                Rectangle {
                    width: (parent.width - 8) * 0.45 - 54; height: 28; radius: 6
                    color: root.recordingNew ? Qt.rgba(0.04, 0.52, 1.0, 0.25) : (t ? t.field : Qt.rgba(1,1,1,0.08))
                    border.width: 1; border.color: root.recordingNew ? (t ? t.accent : "#0A84FF") : (t ? t.cardBorder : Qt.rgba(1,1,1,0.15))
                    TextInput {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: t ? t.text : "#FFF"; font.pixelSize: 11
                        text: root.recordingNew ? "Press keys..." : root.newKeys
                        readOnly: root.recordingNew
                        onTextChanged: if (!root.recordingNew) root.newKeys = text
                    }
                }
                Rectangle {
                    width: 46; height: 28; radius: 6
                    color: root.recordingNew ? (t ? t.accent : "#0A84FF") : (t ? t.ctrl : Qt.rgba(1,1,1,0.1))
                    Text { anchors.centerIn: parent; text: root.recordingNew ? "Esc" : "Rec"; color: "#FFF"; font.pixelSize: 11 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { root.recordingIndex = -1; root.recordingNew = !root.recordingNew; }
                    }
                }
            }

            Row {
                width: parent.width
                spacing: 8
                Rectangle {
                    width: parent.width - 96; height: 28; radius: 6
                    color: t ? t.field : Qt.rgba(1,1,1,0.08)
                    border.width: 1; border.color: t ? t.cardBorder : Qt.rgba(1,1,1,0.15)
                    TextInput {
                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: t ? t.text : "#FFF"; font.pixelSize: 11
                        text: root.newCmd; onTextChanged: root.newCmd = text
                        Text { anchors.verticalCenter: parent.verticalCenter; text: "Command (e.g. vesktop)"; color: t ? t.text3 : "#888"; font.pixelSize: 11; visible: parent.text === "" }
                    }
                }
                Rectangle {
                    width: 88; height: 28; radius: 6
                    color: t ? t.accent : "#0A84FF"
                    Text { anchors.centerIn: parent; text: "Add & Save"; color: "#FFF"; font.pixelSize: 11; font.weight: Font.DemiBold }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.addCustomShortcut() }
                }
            }
        }
    }
}
