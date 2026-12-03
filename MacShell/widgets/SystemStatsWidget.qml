import QtQuick
import Quickshell.Io
import "../I18n.js" as I18n

GlassWidgetCard {
    id: root
    width: 356
    height: 170

    property int cpuPct: 0
    property int ramPct: 0
    property string ramText: "0 / 0 GB"
    property int batPct: 100
    property real prevTotal: 0
    property real prevIdle: 0

    Process {
        id: statsProc
        running: true
        command: ["sh", "-c",
            "head -n1 /proc/stat; "
            + "awk '/MemTotal|MemAvailable/{print $1,$2}' /proc/meminfo; "
            + "upower -i $(upower -e | grep -m1 BAT) 2>/dev/null | awk '/percentage:/{print $2}' || echo 100%"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.trim().split("\n");
                if (lines.length >= 1 && lines[0].startsWith("cpu ")) {
                    var parts = lines[0].trim().split(/\s+/);
                    var user = parseFloat(parts[1]) || 0;
                    var nice = parseFloat(parts[2]) || 0;
                    var sys = parseFloat(parts[3]) || 0;
                    var idle = parseFloat(parts[4]) || 0;
                    var iow = parseFloat(parts[5]) || 0;
                    var total = user + nice + sys + idle + iow;
                    if (root.prevTotal > 0 && total > root.prevTotal) {
                        var dt = total - root.prevTotal;
                        var di = (idle + iow) - root.prevIdle;
                        root.cpuPct = Math.max(0, Math.min(100, Math.round((1.0 - di / dt) * 100)));
                    }
                    root.prevTotal = total;
                    root.prevIdle = idle + iow;
                }
                var memTot = 0, memAvail = 0;
                for (var i = 1; i < lines.length; i++) {
                    if (lines[i].indexOf("MemTotal:") === 0) memTot = parseFloat(lines[i].split(/\s+/)[1]) || 0;
                    else if (lines[i].indexOf("MemAvailable:") === 0) memAvail = parseFloat(lines[i].split(/\s+/)[1]) || 0;
                    else if (lines[i].indexOf("%") !== -1) {
                        var bp = parseInt(lines[i].replace("%", ""));
                        if (!isNaN(bp)) root.batPct = bp;
                    }
                }
                if (memTot > 0) {
                    var used = memTot - memAvail;
                    root.ramPct = Math.max(0, Math.min(100, Math.round((used / memTot) * 100)));
                    root.ramText = (used / 1048576).toFixed(1) + " / " + (memTot / 1048576).toFixed(0) + " GB";
                }
            }
        }
    }

    Timer {
        interval: 2500
        repeat: true
        running: true
        onTriggered: if (!statsProc.running) statsProc.running = true
    }

    Column {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 12

        Text {
            text: I18n.tr("System Stats")
            font.family: "Open Runde"; font.pixelSize: 13; font.weight: Font.DemiBold
            color: Qt.rgba(1, 1, 1, 0.92)
        }

        // CPU Row
        Column {
            width: parent.width; spacing: 4
            Row {
                width: parent.width
                Text { text: "CPU"; font.family: "Open Runde"; font.pixelSize: 11; color: Qt.rgba(1,1,1,0.72); width: parent.width - 42 }
                Text { text: root.cpuPct + "%"; font.family: "Open Runde"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "white"; horizontalAlignment: Text.AlignRight; width: 42 }
            }
            Rectangle {
                width: parent.width; height: 7; radius: 4; color: Qt.rgba(1, 1, 1, 0.12)
                Rectangle {
                    width: Math.max(6, parent.width * (root.cpuPct / 100.0))
                    height: parent.height; radius: 4
                    color: root.dimmed ? Qt.rgba(1,1,1,0.7) : root.accentColor
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                }
            }
        }

        // RAM Row
        Column {
            width: parent.width; spacing: 4
            Row {
                width: parent.width
                Text { text: "RAM (" + root.ramText + ")"; font.family: "Open Runde"; font.pixelSize: 11; color: Qt.rgba(1,1,1,0.72); width: parent.width - 42 }
                Text { text: root.ramPct + "%"; font.family: "Open Runde"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "white"; horizontalAlignment: Text.AlignRight; width: 42 }
            }
            Rectangle {
                width: parent.width; height: 7; radius: 4; color: Qt.rgba(1, 1, 1, 0.12)
                Rectangle {
                    width: Math.max(6, parent.width * (root.ramPct / 100.0))
                    height: parent.height; radius: 4
                    color: root.dimmed ? Qt.rgba(1,1,1,0.7) : "#30D158"
                    Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
                }
            }
        }

        // Battery Row
        Column {
            width: parent.width; spacing: 4
            Row {
                width: parent.width
                Text { text: I18n.tr("Battery"); font.family: "Open Runde"; font.pixelSize: 11; color: Qt.rgba(1,1,1,0.72); width: parent.width - 42 }
                Text { text: root.batPct + "%"; font.family: "Open Runde"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "white"; horizontalAlignment: Text.AlignRight; width: 42 }
            }
            Rectangle {
                width: parent.width; height: 7; radius: 4; color: Qt.rgba(1, 1, 1, 0.12)
                Rectangle {
                    width: Math.max(6, parent.width * (root.batPct / 100.0))
                    height: parent.height; radius: 4
                    color: root.dimmed ? Qt.rgba(1,1,1,0.7) : "#FF9F0A"
                }
            }
        }
    }
}
