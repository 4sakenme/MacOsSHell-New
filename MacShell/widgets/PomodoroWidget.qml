import QtQuick
import "../I18n.js" as I18n

GlassWidgetCard {
    id: root
    width: 170
    height: 170

    property int totalSeconds: 1500
    property int remainingSeconds: 1500
    property bool running: false

    Timer {
        interval: 1000
        repeat: true
        running: root.running
        onTriggered: {
            if (root.remainingSeconds > 0) {
                root.remainingSeconds--;
                ringCanvas.requestPaint();
            } else {
                root.running = false;
            }
        }
    }

    onRemainingSecondsChanged: ringCanvas.requestPaint()
    onAccentColorChanged: ringCanvas.requestPaint()
    onDimmedChanged: ringCanvas.requestPaint()

    function fmt(s) {
        var m = Math.floor(s / 60);
        var sec = s % 60;
        return (m < 10 ? "0" : "") + m + ":" + (sec < 10 ? "0" : "") + sec;
    }

    Canvas {
        id: ringCanvas
        anchors.horizontalCenter: parent.horizontalCenter
        y: 16
        width: 108
        height: 108
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var cx = width / 2, cy = height / 2, r = 46;
            ctx.lineWidth = 7;
            ctx.lineCap = "round";

            ctx.beginPath();
            ctx.arc(cx, cy, r, 0, Math.PI * 2);
            ctx.strokeStyle = "rgba(255, 255, 255, 0.12)";
            ctx.stroke();

            var frac = root.remainingSeconds / Math.max(1, root.totalSeconds);
            if (frac > 0.001) {
                ctx.beginPath();
                ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * frac);
                ctx.strokeStyle = root.dimmed ? "rgba(210, 215, 225, 0.75)" : String(root.accentColor);
                ctx.stroke();
            }
        }
    }

    Column {
        anchors.centerIn: ringCanvas
        spacing: 2
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.fmt(root.remainingSeconds)
            font.family: "Open Runde"
            font.pixelSize: 22
            font.weight: Font.Bold
            color: "white"
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.running ? I18n.tr("Focus") : I18n.tr("Pomodoro")
            font.family: "Open Runde"
            font.pixelSize: 10
            color: Qt.rgba(1, 1, 1, 0.65)
        }
    }

    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        spacing: 8

        Rectangle {
            width: 58; height: 24; radius: 12
            color: playHover.hovered ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.14)
            Text {
                anchors.centerIn: parent
                text: root.running ? I18n.tr("Pause") : I18n.tr("Start")
                font.family: "Open Runde"; font.pixelSize: 11; font.weight: Font.DemiBold; color: "white"
            }
            HoverHandler { id: playHover }
            TapHandler { onTapped: root.running = !root.running }
        }

        Rectangle {
            width: 24; height: 24; radius: 12
            color: rstHover.hovered ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.12)
            Text {
                anchors.centerIn: parent
                text: "↺"
                font.family: "Open Runde"; font.pixelSize: 12; color: "white"
            }
            HoverHandler { id: rstHover }
            TapHandler {
                onTapped: {
                    root.running = false;
                    root.remainingSeconds = root.totalSeconds;
                }
            }
        }
    }
}
