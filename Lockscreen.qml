import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pam
import QtQuick
import QtQuick.Controls
import QtQuick.Effects

Scope {
    id: lockscreen_root

    property var shellState

    WlSessionLock {
        id: sessionLock

        locked: shellState ? shellState.screenLocked : false

        surface: Component {
            WlSessionLockSurface {
                Rectangle {
                    id: root
                    anchors.fill: parent
                    color: "#000000"
                    focus: true

                    property string dateText: ""
                    property string timeText: ""
                    property bool authFailed: false

                    Behavior on color {
                        ColorAnimation {
                            duration: 500
                            easing.type: Easing.OutCubic
                        }
                    }

                    function updateClock() {
                        const now = new Date()
                        dateText = Qt.formatDateTime(now, Settings.dateFormat)
                        timeText = Qt.formatDateTime(now, Settings.timeFormat)
                    }

                    Item {
                        id: fadeContent
                        anchors.fill: parent
                        opacity: 0

                        Image {
                            id: wallpaper
                            anchors.fill: parent
                            source: Settings.wallpaper
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }

                        MultiEffect {
                            anchors.fill: wallpaper
                            source: wallpaper
                            blurEnabled: true
                            blur: 0.8
                            blurMax: 64
                        }

                        Rectangle {
                            anchors.fill: parent
                            color: "#80000000"
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 8

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.timeText
                                color: Settings.textColor
                                font.family: Settings.fontName
                                font.pixelSize: 95
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.dateText
                                color: Settings.textColor
                                font.family: Settings.fontName
                                font.pixelSize: 22
                            }
                        }

                        Column {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 45
                            spacing: 10

                            TextField {
                                id: passwordInput
                                width: 250
                                height: 60
                                font.pixelSize: 16
                                placeholderText: "Password..."
                                echoMode: TextInput.Password
                                color: Settings.textColor
                                placeholderTextColor: Settings.textColor
                                horizontalAlignment: TextInput.AlignHCenter
                                focus: true

                                background: Rectangle {
                                    color: Settings.bgColor
                                    radius: Settings.disableCornerRounding ? 0 : 20
                                    border.width: 2
                                    border.color: root.authFailed
                                        ? "#ff4444"
                                        : "transparent"

                                    Behavior on color {
                                        ColorAnimation {
                                            duration: 50
                                        }
                                    }

                                    Behavior on border.color {
                                        ColorAnimation {
                                            duration: 50
                                        }
                                    }
                                }

                                onAccepted: {
                                    if (!pam.active)
                                        pam.start()
                                }
                            }
                        }
                    }

                    NumberAnimation {
                        id: fadeIn
                        target: fadeContent
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: 500
                        easing.type: Easing.OutCubic
                    }

                    NumberAnimation {
                        id: fadeOut
                        target: fadeContent
                        property: "opacity"
                        to: 0
                        duration: 250
                        easing.type: Easing.InCubic

                        onFinished: unlockScreen()
                    }

                    Timer {
                        interval: 1000
                        running: true
                        repeat: true
                        onTriggered: root.updateClock()
                    }

                    Timer {
                        id: resetFailure
                        interval: 700
                        onTriggered: root.authFailed = false
                    }

                    PamContext {
                        id: pam
                        config: "login"

                        onPamMessage: {
                            if (responseRequired) {
                                passwordInput.forceActiveFocus()
                                pam.respond(passwordInput.text)
                                passwordInput.clear()
                            }
                        }

                        onCompleted: result => {
                            if (result === PamResult.Success) {
                                fadeOut.start()
                            } else {
                                root.authFailed = true
                                resetFailure.restart()
                                passwordInput.clear()
                                passwordInput.forceActiveFocus()
                            }
                        }
                    }

                    Component.onCompleted: {
                        updateClock()
                        passwordInput.forceActiveFocus()
                        root.color = "#101010"
                        fadeIn.start()
                    }
                }
            }
        }
    }
}
