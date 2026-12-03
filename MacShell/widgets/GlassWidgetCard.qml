import QtQuick

Item {
    id: root

    property string themeMode: "liquid"   // "liquid" | "gradient" | "dark"
    property color accentColor: "#0A84FF"
    property int cornerRadius: 22
    property bool dimmed: false

    // Smooth macOS monochrome/frosted dimming when an app window is focused
    opacity: dimmed ? 0.56 : 1.0
    Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }

    Rectangle {
        id: cardBg
        anchors.fill: parent
        radius: root.cornerRadius
        clip: true

        color: root.themeMode === "dark"
            ? Qt.rgba(0.08, 0.09, 0.11, 0.78)
            : (root.themeMode === "gradient"
                ? Qt.rgba(root.accentColor.r * 0.28 + 0.06, root.accentColor.g * 0.28 + 0.06, root.accentColor.b * 0.28 + 0.08, 0.72)
                : Qt.rgba(0.14, 0.15, 0.19, 0.50))

        border.width: 1
        border.color: root.dimmed ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.20)

        // Top Liquid Glass specular sheen
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 1
            height: Math.round(parent.height * 0.36)
            radius: root.cornerRadius
            gradient: Gradient {
                GradientStop { position: 0.0; color: root.themeMode === "dark" ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(1, 1, 1, 0.14) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.00) }
            }
        }
    }

    // Monochrome frosted wash when dimmed
    Rectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: Qt.rgba(0.12, 0.13, 0.15, root.dimmed ? 0.28 : 0.0)
        Behavior on color { ColorAnimation { duration: 280 } }
    }
}
