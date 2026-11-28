import QtQuick
import qs.modules

Item {
    id: progressBar

    implicitWidth: 150
    implicitHeight: 20

    // Progress from 0.0 to 1.0
    property real value: 0.5

    readonly property real progress: Math.max(0, Math.min(1, value))

    Rectangle {
        id: track

        anchors.fill: parent
        radius: Settings.disableCornerRounding ? 0 : height / 2
        color: Qt.alpha(Settings.accentColor, 0.5)
        clip: true

        Rectangle {
            id: filledTrack

            width: track.width * progressBar.progress
            height: parent.height
            radius: Settings.disableCornerRounding ? 0 : parent.radius
            color: Settings.accentColor

            Behavior on width {
                NumberAnimation {
                    duration: 150
                    easing.type: Easing.OutCubic
                }
            }
        }
    }
}
