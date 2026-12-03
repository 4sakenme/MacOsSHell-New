import QtQuick
import "../I18n.js" as I18n

GlassWidgetCard {
    id: root
    width: 170
    height: 170

    property string eventTitle: "New Year 2027"
    property int daysLeft: {
        var now = new Date();
        var target = new Date(now.getFullYear() + 1, 0, 1);
        return Math.max(0, Math.ceil((target.getTime() - now.getTime()) / 86400000));
    }

    Column {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 6

        Rectangle {
            width: badgeTxt.implicitWidth + 14
            height: 20
            radius: 10
            color: root.dimmed ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.30)
            border.width: 1
            border.color: root.dimmed ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55)

            Text {
                id: badgeTxt
                anchors.centerIn: parent
                text: I18n.tr("COUNTDOWN")
                font.family: "Open Runde"; font.pixelSize: 9; font.weight: Font.Bold; color: "white"
            }
        }

        Item { width: 1; height: 4 }

        Row {
            spacing: 4
            Text {
                text: String(root.daysLeft)
                font.family: "Open Runde"; font.pixelSize: 42; font.weight: Font.Bold; color: "white"
            }
            Text {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                text: I18n.tr("days")
                font.family: "Open Runde"; font.pixelSize: 13; color: Qt.rgba(1, 1, 1, 0.72)
            }
        }

        Text {
            width: parent.width
            text: root.eventTitle
            font.family: "Open Runde"; font.pixelSize: 13; font.weight: Font.Medium
            color: Qt.rgba(1, 1, 1, 0.88)
            elide: Text.ElideRight
        }
    }
}
