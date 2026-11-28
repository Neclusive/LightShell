import QtQuick
import qs.modules

Item {
    id: slider

    implicitWidth: 150
    height: 20

    // Parent-controlled value, from 0.0 to 1.0.
    property real value: 1.0
    property real minWidth: (height * 0.5) + 13

    // Temporary value used while dragging or scrolling, so the visuals
    // respond immediately without overwriting the parent's value binding.
    property real previewValue: value
    property bool interacting: false
    readonly property real displayValue: interacting ? previewValue : value

    signal moved(real newValue)

    Rectangle {
        id: track
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        height: 20
        radius: Settings.disableCornerRounding ? 0 : 10
        color: Qt.alpha(Settings.accentColor, 0.5)

        Rectangle {
            id: filledTrack
            height: parent.height
            radius: Settings.disableCornerRounding ? 0 : parent.radius
            width: slider.minWidth
                   + slider.displayValue * (track.width - slider.minWidth)
            color: Settings.accentColor
        }

        Rectangle {
            id: knob
            anchors.verticalCenter: parent.verticalCenter
            width: parent.height * 0.5
            height: parent.height * 0.5
            radius: Settings.disableCornerRounding ? 0 : width / 2
            color: Settings.bgColor
            x: Math.max(
                   4,
                   Math.min(
                       filledTrack.width - width - 4,
                       filledTrack.width - width - 5
                   )
               )
        }
    }

    MouseArea {
        id: mouse
        anchors.left: track.left
        anchors.right: track.right
        height: parent.height
        hoverEnabled: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

        onPressed: function(mouseEvent) {
            slider.interacting = true
            updateValue(mouseEvent.x)
        }

        onPositionChanged: function(mouseEvent) {
            if (pressed)
                updateValue(mouseEvent.x)
        }

        onReleased: {
            slider.interacting = false
        }

        onCanceled: {
            slider.interacting = false
        }

        onWheel: function(wheel) {
            const step = 0.05
            const delta = wheel.angleDelta.y > 0 ? step : -step
            const newValue = Math.max(
                0.0,
                Math.min(1.0, slider.displayValue + delta)
            )

            slider.interacting = true
            slider.previewValue = newValue
            slider.moved(newValue)

            // Return the display to the parent-controlled value after the
            // parent has had a chance to update it.
            Qt.callLater(function() {
                slider.interacting = false
            })
        }

        function updateValue(x) {
            const newValue = Math.max(
                0.0,
                Math.min(1.0, x / track.width)
            )

            slider.previewValue = newValue
            slider.moved(newValue)
        }
    }
}
