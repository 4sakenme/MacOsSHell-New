import QtQuick

Item {
    id: root

    property real radius: 28
    property bool active: false
    property bool thinking: false
    property real animTime: 0.0
    property real borderThickness: 1.0

    // Ultra-subtle 1px Liquid Glass rim
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)
    }
}
