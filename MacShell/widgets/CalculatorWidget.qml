import QtQuick

GlassWidgetCard {
    id: root
    width: 356
    height: 170

    property string display: "0"
    property real storedVal: 0
    property string pendingOp: ""
    property bool clearOnNext: false

    function pressKey(k) {
        if (k === "C") {
            display = "0";
            storedVal = 0;
            pendingOp = "";
            clearOnNext = false;
            return;
        }
        if (k === "±") {
            if (display !== "0") {
                display = display.startsWith("-") ? display.slice(1) : "-" + display;
            }
            return;
        }
        if (k === "+" || k === "-" || k === "×" || k === "÷") {
            computePending();
            storedVal = parseFloat(display) || 0;
            pendingOp = k;
            clearOnNext = true;
            return;
        }
        if (k === "=") {
            computePending();
            pendingOp = "";
            clearOnNext = true;
            return;
        }
        if (clearOnNext) {
            display = (k === ".") ? "0." : k;
            clearOnNext = false;
            return;
        }
        if (k === "." && display.indexOf(".") !== -1) return;
        if (display === "0" && k !== ".") display = k;
        else if (display.length < 11) display += k;
    }

    function computePending() {
        if (pendingOp === "") return;
        var cur = parseFloat(display) || 0;
        var res = cur;
        if (pendingOp === "+") res = storedVal + cur;
        else if (pendingOp === "-") res = storedVal - cur;
        else if (pendingOp === "×") res = storedVal * cur;
        else if (pendingOp === "÷") res = cur !== 0 ? storedVal / cur : 0;
        display = String(Math.round(res * 100000) / 100000);
    }

    Row {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 10

        // Left display panel (120px)
        Rectangle {
            width: 118
            height: parent.height
            radius: 14
            color: Qt.rgba(0.03, 0.04, 0.06, 0.62)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)

            Column {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 4

                Text {
                    text: root.pendingOp !== "" ? (root.storedVal + " " + root.pendingOp) : "Calculator"
                    font.family: "Open Runde"; font.pixelSize: 11
                    color: Qt.rgba(1, 1, 1, 0.50)
                    elide: Text.ElideRight
                    width: parent.width
                }

                Item { width: 1; height: parent.height - 62 }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: root.display
                    font.family: "Open Runde"
                    font.pixelSize: 26
                    font.weight: Font.Bold
                    color: "white"
                    elide: Text.ElideLeft
                }
            }
        }

        // Right 4x4 Keypad
        Grid {
            width: parent.width - 128
            height: parent.height
            columns: 4
            rowSpacing: 6
            columnSpacing: 6

            Repeater {
                model: ["7","8","9","÷","4","5","6","×","1","2","3","-","C","0","=","+"]
                delegate: Rectangle {
                    required property string modelData
                    readonly property bool isOp: modelData === "+" || modelData === "-" || modelData === "×" || modelData === "÷" || modelData === "="
                    width: Math.floor((parent.width - 18) / 4)
                    height: Math.floor((parent.height - 18) / 4)
                    radius: 8
                    color: isOp
                        ? (root.dimmed ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, keyHover.hovered ? 0.90 : 0.72))
                        : (keyHover.hovered ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.12))

                    Text {
                        anchors.centerIn: parent
                        text: modelData
                        font.family: "Open Runde"
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: "white"
                    }

                    HoverHandler { id: keyHover }
                    TapHandler { onTapped: root.pressKey(modelData) }
                }
            }
        }
    }
}
