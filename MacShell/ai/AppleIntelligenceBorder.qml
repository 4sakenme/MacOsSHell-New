import QtQuick

Item {
    id: root

    property real radius: 28
    property bool active: false
    property bool thinking: false
    property real animTime: 0.0
    property real borderThickness: 1.3

    // Subtle card-hugging Apple Intelligence gradient border
    ShaderEffect {
        id: aiRim
        anchors.fill: parent
        anchors.margins: -1.2
        visible: root.active
        opacity: root.thinking ? 0.85 : 0.35

        Behavior on opacity {
            NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
        }

        fragmentShader: Qt.resolvedUrl("../modules/flowingborder.frag.qsb")

        property vector2d itemSize: Qt.vector2d(width, height)
        property real u_time: root.animTime
        property real borderWidth: root.borderThickness
        property real borderRadius: root.radius + 1.2
        property real isThinking: root.thinking ? 1.0 : 0.0
    }

    // Crisp 1px Liquid Glass specular inner rim
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.18)
    }
}
