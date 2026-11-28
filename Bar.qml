import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import Quickshell.Bluetooth
import Quickshell.Services.Notifications
import "modules"

Scope {
    id: root
    property var shellState

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    PanelWindow {
        id: barWindow
        screen: Quickshell.screens.find(s => s.primary) || Quickshell.screens[0]
        anchors { top: true; left: true; right: true }
        implicitHeight: 30
        color: "transparent"
        WlrLayershell.namespace: "quickshell-bar"
        WlrLayershell.exclusionMode: ExclusionMode.Normal
        exclusiveZone: 30

        NotificationServer {
        id: notif_server
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        keepOnReload: false

        onNotification: function(notification) {
            notification.tracked = true;
            //root.activeToasts.push(notification);
            //root.activeToasts = root.activeToasts.slice();
        }
    }

        Item {
            anchors.fill: parent
            Rectangle {
                anchors.fill: parent
                color: Settings.islandMode ? "transparent" : Settings.bgColor
            }

            // --- Left Island ---
            Row {
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    id: leftIsland
                    width: leftIslandContents.implicitWidth + 24
                    height: 22
                    color: Settings.islandMode ? Settings.bgColor : "transparent"
                    radius: Settings.disableCornerRounding ? 0 : height / 2

                    Row {
                        id: leftIslandContents
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        // Launcher Icon Button
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12
                            height: 12

                            visible: Settings.showLauncherIcon
                
                            Text {
                                id: launcherIcon
                                anchors.centerIn: parent
                                text: "apps"
                                font.pixelSize: 18
                                font.family: "Material Symbols Rounded"
                                font.features: {"liga": true}
                                color: shellState.launcherOpen ? Settings.accentColor : Settings.textColor
                            }
                
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: shellState.toggleLauncher()
                            }
                        }
                        

                        // --- Workspaces ---
                        Item {
                            width: workspaceRow.implicitWidth
                            height: 20

                            Row {
                                id: workspaceRow
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4

                                Repeater {
                                    model: Settings.workspacesCount

                                    delegate: Rectangle {
                                        required property int index
                                        property bool isActive: (index + 1) === (Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1)

                                        width: isActive ? 35 : 20
                                        height: isActive ? 12 : 10
                                        radius: Settings.disableCornerRounding ? 0 : 6
                                        color: isActive ? Settings.accentColor : Qt.alpha(Settings.accentColor, 0.5)
                                        anchors.verticalCenter: parent.verticalCenter

                                        Behavior on width { NumberAnimation { duration: Settings.animationDuration } }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                let wsNum = index + 1;
                                                Hyprland.dispatch(`hl.dsp.focus( { workspace = ${wsNum} } )`);
                                            }
                                            onWheel: function(wheel) {
                                                const count = Settings.workspacesCount;
                                                if (count <= 0 || wheel.angleDelta.y === 0)
                                                    return;

                                                const current = Hyprland.focusedWorkspace
                                                        ? Hyprland.focusedWorkspace.id
                                                        : 1;
                                                const step = wheel.angleDelta.y > 0 ? -1 : 1;
                                                const next = ((current - 1 + step + count) % count) + 1;

                                                Hyprland.dispatch(`hl.dsp.focus( { workspace = ${next} } )`);
                                                wheel.accepted = true;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // --- Center Clock ---
            Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.horizontalCenter

                Rectangle {
                    id: centerIsland
                    width: clockText.implicitWidth + 40
                    height: 29
                    color: Settings.islandMode ? Settings.bgColor : "transparent"
                    bottomLeftRadius: Settings.disableCornerRounding ? 0 : 12
                    bottomRightRadius: Settings.disableCornerRounding ? 0 : 12

                    HoverHandler {
                        id: islandHover
                    }
                    
                    Behavior on width {
                        NumberAnimation {
                            duration: Settings.animationDuration
                            easing.type: Easing.InOutCubic
                        }
                    }

                    Text {
                        id: clockText
                        property date now: new Date()

                        anchors.centerIn: parent
                        color: Settings.textColor
                        font.pixelSize: 16
                        font.bold: Settings.boldClock
                        font.family: Settings.fontName

                        text: islandHover.hovered
                            ? Qt.formatDateTime(now, Settings.dateFormat)
                            : Qt.formatDateTime(now, Settings.timeFormat)

                        Timer {
                            interval: 1000
                            running: true
                            repeat: true
                            onTriggered: clockText.now = new Date()
                        }
                    }
                }
            }


            // --- Right Island ---
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
            
                Rectangle {
                    id: rightIsland
                    width: rightIslandContents.implicitWidth + 16
                    height: 22
                    color: Settings.islandMode ? Settings.bgColor : "transparent"
                    radius: Settings.disableCornerRounding ? 0 : height / 2
            
                    Row {
                        id: rightIslandContents
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        
                        MprisModule {
                            anchors.verticalCenter: parent.verticalCenter
                            onOpenPlayerWindow: {
                                shellState.openPlayerWindow?.(); 
                            }
                        }
            
                        // --- Volume ---
                        Item {
                            id: volumeControl

                            implicitWidth: volumeText.implicitWidth
                            implicitHeight: volumeText.implicitHeight

                            anchors.verticalCenter: parent.verticalCenter

                            readonly property var sink: Pipewire.defaultAudioSink

                            PwObjectTracker {
                                objects: volumeControl.sink ? [volumeControl.sink] : []
                            }

                            Text {
                                id: volumeText
                                anchors.centerIn: parent

                                readonly property real volume: volumeControl.sink?.audio?.volume ?? 0
                                readonly property bool isMuted: volumeControl.sink?.audio?.muted ?? false

                                text: isMuted ? "volume_off"
                                    : volume <= 0 ? "volume_mute"
                                    : volume < 0.5 ? "volume_down"
                                    : "volume_up"

                                color: Settings.textColor
                                font.pixelSize: 16
                                font.family: "Material Symbols Rounded"
                                font.features: ({ "liga": true })
                                renderType: Text.NativeRendering
                                font.variableAxes: ({ "FILL": 1, "GRAD": 100 })
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onWheel: (event) => {
                                    const audio = volumeControl.sink?.audio
                                    const delta = event.angleDelta.y
                                    if (!audio || delta === 0) return

                                    audio.volume = Math.max(
                                        0,
                                        Math.min(1, audio.volume + (delta > 0 ? 0.05 : -0.05))
                                    )
                                    event.accepted = true
                                }

                                onClicked: {
                                    const audio = volumeControl.sink?.audio
                                    if (audio)
                                        audio.muted = !audio.muted
                                }
                            }
                        }

                        // --- Bluetooth ---
                        Text {
                            text: Bluetooth.devices && Bluetooth.devices.values.length > 0 ? "bluetooth_connected" : "bluetooth_disabled"
                            color: Settings.textColor
                            font.pixelSize: 18
                            font.family: "Material Symbols Rounded"
                            font.features: ({ "liga": true })
                            renderType: Text.NativeRendering
                            font.variableAxes: ({ "FILL": 1, "GRAD": 100 })
                        }
                        
                        // --- Network ---
                        Text {
                            id: networkText
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property var devices: Networking.devices ? Networking.devices.values : []
                            readonly property var connectedDevice: {
                                for (const device of devices) {
                                    if (device.connected)
                                        return device;
                                }
                                return null;
                            }
            
                            text: {
                                if (!connectedDevice) return "signal_wifi_bad";
                                if (connectedDevice.type === DeviceType.Wired) return "cable";
                                return "signal_wifi_4_bar";
                            }
                            color: Settings.textColor
                            font.pixelSize: 18
                            font.family: "Material Symbols Rounded"
                            font.features: {"liga": true}
                            renderType: Text.NativeRendering
                            font.variableAxes: ({
                                "FILL": 1,
                                "GRAD": 100
                            })
                        }

                        //--- Notificaions ---
                        Item {
                            implicitWidth: notificationText.implicitWidth
                            implicitHeight: notificationText.implicitHeight

                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                id: notificationText
                                anchors.centerIn: parent

                                readonly property real volume: volumeControl.sink?.audio?.volume ?? 0
                                readonly property bool isMuted: volumeControl.sink?.audio?.muted ?? false

                                text: notif_server.trackedNotifications.values.length > 0 ? "Notifications_unread" : "Notifications"

                                color: Settings.textColor
                                font.pixelSize: 16
                                font.family: "Material Symbols Rounded"
                                font.features: ({ "liga": true })
                                renderType: Text.NativeRendering
                                font.variableAxes: ({ "FILL": 1, "GRAD": 100 })
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: {
                                    toggleNotificationMenu()
                                }
                            }
                        }
            
                        // --- Battery & Percentage ---
                        Row {
                            id: batteryRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            readonly property var battery: UPower.displayDevice
                            readonly property bool hasBattery: battery && battery.ready && battery.isLaptopBattery
                            readonly property int percentage: hasBattery ? Math.round(battery.percentage * 100) : 0

                            visible: hasBattery

                            Text {
                                id: batteryText
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    if (batteryRow.battery?.state === UPowerDeviceState.Charging) {
                                        return "battery_android_bolt"
                                    }
                                    let p = batteryRow.percentage;
                                    if (p >= 90) return "battery_android_full"
                                    if (p >= 80) return "battery_android_6"
                                    if (p >= 60) return "battery_android_5"
                                    if (p >= 50) return "battery_android_4"
                                    if (p >= 40) return "battery_android_3"
                                    if (p >= 20) return "battery_android_2"
                                    if (p > 10)  return "battery_android_1"
                                    if (p < 5)   return "battery_android_alert"
                                    return "battery_android_question"
                                }
                                color: Settings.textColor
                                font.pixelSize: 18
                                font.family: "Material Symbols Rounded"
                                font.features: {"liga": true}
                                renderType: Text.NativeRendering
                                font.variableAxes: ({
                                    "FILL": 0,
                                    "GRAD": 100
                                })
                            }

                            Text {
                                id: batteryPercentageText
                                anchors.verticalCenter: parent.verticalCenter
                                visible: Settings.showBatteryPercentage
                                text: batteryRow.percentage + "%"
                                color: Settings.textColor
                                font.pixelSize: 14
                                font.family: Settings.fontFamily || "sans-serif"
                                renderType: Text.NativeRendering
                            }
                        }

                        // --- Control ---
                        Item {
                            id: controlPanelButton

                            signal togglePowerMenu()

                            implicitWidth: powerText.implicitWidth
                            implicitHeight: powerText.implicitHeight

                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                id: controlText
                                anchors.centerIn: parent

                                text: "dehaze"

                                color: Settings.textColor
                                font.pixelSize: 16
                                font.family: "Material Symbols Rounded"
                                font.features: ({ "liga": true })
                                renderType: Text.NativeRendering
                                font.variableAxes: ({ "FILL": 1, "GRAD": 100 })
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: toggleControlPanel()
                            }
                        }

                        // --- Power ---
                        Item {
                            id: powerMenuButton

                            signal togglePowerMenu()

                            implicitWidth: powerText.implicitWidth
                            implicitHeight: powerText.implicitHeight

                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                id: powerText
                                anchors.centerIn: parent

                                text: "power_settings_new"

                                color: Settings.textColor
                                font.pixelSize: 16
                                font.family: "Material Symbols Rounded"
                                font.features: ({ "liga": true })
                                renderType: Text.NativeRendering
                                font.variableAxes: ({ "FILL": 1, "GRAD": 100 })
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: togglePowerMenu()
                            }
                        }
                    }
                }
            }
        }
    }

    function formatTime(microseconds) {
        if (!microseconds) return "0:00";
        let seconds = Math.floor(microseconds / 1000000);
        let mins = Math.floor(seconds / 60);
        let secs = seconds % 60;
        return mins + ":" + (secs < 10 ? "0" : "") + secs;
    }
}
