import QtQuick

Item {
    id: root

    property real radius: 28
    property bool active: false
    property bool thinking: false
    property real animTime: 0.0
    property real borderThickness: 1.0

    // Crisp 1px macOS 27 Liquid Glass specular rim (no rainbow border)
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: 1
        border.color: root.thinking ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(1, 1, 1, 0.22)
    }

    // Subtle bottom luminous specular edge
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 1
        height: Math.min(18, parent.height * 0.35)
        radius: root.radius
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.00) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.10) }
        }
    }
}
