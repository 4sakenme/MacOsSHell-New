import QtQuick
import "../I18n.js" as I18n

GlassWidgetCard {
    id: root
    width: 170
    height: 170

    property string noteText: "Tap to write a quick note..."
    signal noteEdited(string newText)

    Column {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 8

        Row {
            width: parent.width
            spacing: 6
            Rectangle {
                width: 8; height: 8; radius: 4
                anchors.verticalCenter: parent.verticalCenter
                color: root.dimmed ? Qt.rgba(1, 1, 1, 0.5) : "#FFD60A"
            }
            Text {
                text: I18n.tr("Sticky Note")
                font.family: "Open Runde"; font.pixelSize: 12; font.weight: Font.DemiBold
                color: Qt.rgba(1, 1, 1, 0.88)
            }
        }

        TextEdit {
            id: editor
            width: parent.width
            height: parent.height - 26
            text: root.noteText
            wrapMode: TextEdit.Wrap
            font.family: "Open Runde"
            font.pixelSize: 12
            color: Qt.rgba(1, 1, 1, 0.92)
            selectionColor: root.accentColor
            clip: true
            onEditingFinished: root.noteEdited(text)
            onTextChanged: if (activeFocus) root.noteEdited(text)
        }
    }
}
