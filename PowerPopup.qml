import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: popup

    property var shellState

    anchors {
        bottom: true
        top: true
        left: true
        right: true
    }

    color: "transparent"

    WlrLayershell.namespace: "quickshell-power-menu"
    WlrLayershell.exclusionMode: ExclusionMode.Normal
    WlrLayershell.keyboardFocus: popup.shellState.powerMenuOpen
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    mask: Region {
        item: popup.shellState.powerMenuOpen ? outsideClickArea : osd
    }

    MouseArea {
        id: outsideClickArea
        anchors.fill: parent
        enabled: popup.shellState.powerMenuOpen
        z: 0
        onPressed: popup.shellState.togglePowerMenu()
    }

    Process {
        id: sysProc
    }

    Item {
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: {
            popup.shellState.togglePowerMenu()
        }
    }

    Rectangle {
        id: osd

        anchors {
            right: parent.right
            verticalCenter: parent.verticalCenter
        }

        width: popup.shellState.powerMenuOpen ? 150 : 0
        height: 600

        topLeftRadius: Settings.disableCornerRounding ? 0 : 22
        bottomLeftRadius: Settings.disableCornerRounding ? 0 : 22
        color: Settings.bgColor
        clip: true

        Behavior on width {
            NumberAnimation {
                duration: Settings.animationDuration
                easing.type: Easing.OutCubic
            }
        }

        // Fixed-width content so it slides in instead of squishing while the panel animates
        Item {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 150

            Rectangle {
                anchors.fill: parent
                anchors.margins: 12
                radius: Settings.disableCornerRounding ? 0 : 16
                color: Qt.alpha(Settings.accentColor, 0.25)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    Repeater {
                        model: [
                            { icon: "lock",               label: "Lock" },
                            { icon: "pause",              label: "Sleep",     command: ["systemctl", "suspend"] },
                            { icon: "logout",             label: "Log out",   command: ["hyprctl", "dispatch", "hl.dsp.exit()"] },
                            { icon: "restart_alt",        label: "Restart",   command: ["systemctl", "reboot"] },
                            { icon: "power_settings_new", label: "Shut down", command: ["systemctl", "poweroff"] }
                        ]

                        delegate: Rectangle {
                            required property var modelData

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredHeight: 1

                            radius: Settings.disableCornerRounding ? 0 : 14
                            color: powerMouse.containsMouse
                                ? Qt.alpha(Settings.accentColor, 0.5)
                                : "transparent"

                            Behavior on color {
                                ColorAnimation {
                                    duration: Settings.animationDuration
                                }
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 6

                                Text {
                                    Layout.alignment: Qt.AlignHCenter

                                    text: modelData.icon
                                    font.family: "Material Symbols Rounded"
                                    font.features: ({ "liga": true })
                                    font.variableAxes: ({
                                        "FILL": 1,
                                        "GRAD": 200
                                    })
                                    font.pixelSize: 30
                                    renderType: Text.NativeRendering
                                    color: Settings.textColor
                                }

                                Text {
                                    Layout.alignment: Qt.AlignHCenter

                                    text: modelData.label
                                    color: Settings.textColor
                                    font.family: Settings.fontName
                                    font.pixelSize: 13
                                }
                            }

                            MouseArea {
                                id: powerMouse

                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: {
                                    if (modelData.icon === "lock") {
                                        popup.shellState.lockScreen()
                                    } else {
                                        sysProc.command = modelData.command
                                        sysProc.running = true
                                    }

                                    popup.shellState.togglePowerMenu()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
