import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import "modules"

PanelWindow {
    id: popup

    required property var shellState
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink ? sink.audio : null
    property bool shown: false

    anchors.bottom: true
    implicitWidth: 320
    implicitHeight: 90
    color: "transparent"

    WlrLayershell.namespace: "quickshell-volume-osd"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    PwObjectTracker {
        objects: popup.sink ? [popup.sink] : []
    }

    mask: Region {
        item: osd
    }

    function showOsd() {
        if (shellState.controlPanelOpen)
            return
        shown = true
        hideTimer.restart()
    }

    Timer {
        id: hideTimer
        interval: 1800
        onTriggered: popup.shown = false
    }

    Connections {
        target: popup.audio

        function onVolumeChanged() {
            popup.showOsd()
        }
    }

    Rectangle {
        id: osd

        width: 280
        height: popup.shown ? 40 : 0

        anchors {
            bottom: parent.bottom
            horizontalCenter: parent.horizontalCenter
        }

        topLeftRadius: 18
        topRightRadius: 18
        color: Settings.bgColor
        clip: true

        Behavior on height {
            NumberAnimation {
                duration: Settings.animationDuration
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            
            color: Settings.surfaceColor
            radius: height/2
            
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 10

                // Volume Slider
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    anchors.verticalCenter: parent.verticalCenter

                    Item {
                        width: 20

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: popup.audio?.muted ? "volume_off"
                                        : popup.audio?.volume <= 0 ? "volume_mute"
                                        : popup.audio?.volume < 0.5 ? "volume_down"
                                        : "volume_up"
                            color: Settings.textColor
                            font.pixelSize: 16
                            font.family: "Material Symbols Rounded"
                            font.features: {"liga": true}
                            renderType: Text.NativeRendering
                            font.variableAxes: ({
                                "FILL": 1,
                                "GRAD": 100
                            })
                        }
                    }

                    ProgressBar {
                        implicitHeight: 12
                        Layout.fillWidth: true
                        readonly property var sink: Pipewire.defaultAudioSink
                        value: sink && sink.audio ? sink.audio.volume : 0.5
                    }

                    Item {
                        width: 40

                        Text {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property var sink: Pipewire.defaultAudioSink
                            text: sink && sink.audio
                                ? Math.round(sink.audio.volume * 100) + "%"
                                : "50%"
                            color: Settings.textColor
                            font.family: Settings.fontName
                            font.pixelSize: 14
                        }
                    }
                }
            }
        }
    }
}
