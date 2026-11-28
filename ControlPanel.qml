import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Notifications
import Quickshell.Services.Mpris
import Quickshell.Widgets
import Quickshell.Networking
import Quickshell.Bluetooth
import Qt.labs.folderlistmodel
import "modules"

Scope {
    id: island

    property var shellState
    property real displayBrightness: 0.5
    property bool hasBrightness: false // Tracks if brightnessctl exists
    property bool darkModeEnabled: false
    property int currentTab: 0

    PanelWindow {
        screen: Quickshell.screens.find(screen => screen.primary)
            || Quickshell.screens[0]

        anchors {
            bottom: true
            top: true
            left: true
            right: true
        }

        color: "transparent"

        WlrLayershell.namespace: "quickshell-control-panel"
        WlrLayershell.exclusionMode: ExclusionMode.Normal
        WlrLayershell.keyboardFocus: island.shellState.controlPanelOpen
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        mask: Region {
            item: island.shellState.controlPanelOpen
                ? outsideClickArea
                : centerIsland
        }

        MouseArea {
            id: outsideClickArea
            anchors.fill: parent
            enabled: island.shellState.controlPanelOpen

            onPressed: event => {
                const point = mapToItem(centerIsland, event.x, event.y)
                const insidePanel =
                    point.x >= 0 && point.x < centerIsland.width &&
                    point.y >= 0 && point.y < centerIsland.height

                if (!insidePanel)
                    island.shellState.closeCenterOverlay()
            }
        }

        // Process for running generic system actions
        Process {
            id: sysProc
        }

        // Check if brightnessctl is installed on the system
        Process {
            id: checkBrightnessCtl
            command: ["which", "brightnessctl"]
            stdout: SplitParser {
                onRead: data => {
                    if (data.trim().length > 0) {
                        island.hasBrightness = true;
                        getBrightnessProc.running = true;
                    }
                }
            }
        }

        // Process to query current brightness on startup
        Process {
            id: getBrightnessProc
            command: ["brightnessctl", "get"]
            stdout: SplitParser {
                onRead: data => {
                    let current = parseFloat(data.trim());
                    if (!isNaN(current)) {
                        maxBrightnessProc.running = true;
                    }
                }
            }
        }

        // Helper process to get max brightness for ratio calculations
        Process {
            id: maxBrightnessProc
            property real maxVal: 100
            command: ["brightnessctl", "max"]
            stdout: SplitParser {
                onRead: data => {
                    let max = parseFloat(data.trim());
                    if (!isNaN(max) && max > 0) {
                        maxBrightnessProc.maxVal = max;
                    }
                }
            }
            onRunningChanged: {
                if (!running && maxBrightnessProc.maxVal > 0) {
                    let curProc = Qt.createQmlObject('import Quickshell.Io; Process { command: ["brightnessctl", "get"]; stdout: SplitParser { onRead: data => { island.displayBrightness = parseFloat(data.trim()) / ' + maxBrightnessProc.maxVal + '; } } }', island);
                    curProc.running = true;
                }
            }
        }

        // Dedicated process to update brightness instantly on slider move
        Process {
            id: setBrightnessProc
        }

        PwObjectTracker {
            objects: [Pipewire.defaultAudioSink]
        }

        Rectangle {
            id: centerIsland

            property int cpuUsage: 0
            property int ramUsage: 0
            property int ssdUsage: 0

            property double previousCpuTotal: -1
            property double previousCpuIdle: -1

            readonly property int tabCount: 3

            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
            }

            width: 720
            height: island.shellState.controlPanelOpen ? controlPanelContent.implicitHeight + 32 : 0
            color: Settings.bgColor
            clip: true
            topLeftRadius: Settings.disableCornerRounding ? 0 : 22
            topRightRadius: Settings.disableCornerRounding ? 0 : 22

            Behavior on height {
                NumberAnimation {
                    duration: Settings.animationDuration
                    easing.type: Easing.InOutCubic
                }
            }

            Item {
                id: keyHandler
                anchors.fill: parent
                focus: island.shellState.controlPanelOpen

                Keys.onEscapePressed: event => {
                    island.shellState.closeCenterOverlay()
                    event.accepted = true
                }
                Keys.onLeftPressed: event => {
                    island.currentTab = Math.max(0, island.currentTab - 1)
                    event.accepted = true
                }
                Keys.onRightPressed: event => {
                    island.currentTab = Math.min(centerIsland.tabCount - 1, island.currentTab + 1)
                    event.accepted = true
                }
            }

            Process {
                id: statsProc

                // Output format: CPU_TOTAL CPU_IDLE RAM_PERCENT DISK_PERCENT
                command: [
                    "sh", "-c",
                    `cpu=$(awk '/^cpu / {
                        total=0
                        for (i=2; i<=NF; i++) total += $i
                        idle=$5+$6
                        printf "%.0f %.0f", total, idle
                    }' /proc/stat)
                    ram=$(free -b | awk '/^Mem:/ {
                        if ($2 > 0) printf "%.0f", 100 * ($2 - $7) / $2
                    }')
                    disk=$(df -P / | awk 'NR==2 {
                        gsub("%", "", $5)
                        printf "%s", $5
                    }')
                    printf "%s %s %s\\n" "$cpu" "$ram" "$disk"`
                ]

                stdout: SplitParser {
                    onRead: data => {
                        const values = data.trim().split(/\s+/).map(Number)
                        if (values.length < 4 || values.some(value => !Number.isFinite(value)))
                            return

                        const total = values[0]
                        const idle = values[1]

                        if (centerIsland.previousCpuTotal >= 0) {
                            const totalDelta = total - centerIsland.previousCpuTotal
                            const idleDelta = idle - centerIsland.previousCpuIdle

                            if (totalDelta > 0) {
                                centerIsland.cpuUsage = Math.max(0, Math.min(100,
                                    Math.round(100 * (1 - idleDelta / totalDelta))))
                            }
                        }

                        centerIsland.previousCpuTotal = total
                        centerIsland.previousCpuIdle = idle
                        centerIsland.ramUsage = Math.max(0, Math.min(100, values[2]))
                        centerIsland.ssdUsage = Math.max(0, Math.min(100, values[3]))
                    }
                }
            }

            Timer {
                interval: 2000
                running: true
                repeat: true
                onTriggered: {
                    if (!statsProc.running)
                        statsProc.running = true
                }
            }

            Component.onCompleted: statsProc.running = true

            Process {
                id: darkModeProcess
                command: [
                    "gsettings", "set",
                    "org.gnome.desktop.interface",
                    "color-scheme",
                    island.darkModeEnabled ? "prefer-dark" : "prefer-light"
                ]

                stderr: StdioCollector {
                    id: darkModeError
                }

                onExited: (exitCode, exitStatus) => {
                    if (exitCode !== 0)
                        console.warn("Dark-mode command failed:", darkModeError.text)
                }
            }

            // ───────────────────────── Layout ─────────────────────────

            ColumnLayout {
                id: controlPanelContent
                anchors.fill: parent
                anchors.margins: 16
                spacing: 14

                // ── Tab bar (segmented control) ──
                Rectangle {
                    id: tabBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 44
                    radius: Settings.disableCornerRounding ? 0 : 16
                    color: Qt.alpha(Settings.accentColor, 0.2)

                    readonly property var tabs: [
                        { icon: "dashboard",     label: "Overview"    },
                        { icon: "monitor_heart", label: "Performance" },
                        { icon: "wallpaper",     label: "Wallpaper"       }
                    ]

                    Rectangle {
                        y: 4
                        height: parent.height - 8
                        width: (tabBar.width - 8) / centerIsland.tabCount
                        x: 4 + island.currentTab * width
                        radius: Settings.disableCornerRounding ? 0 : 12
                        color: Settings.accentColor

                        Behavior on x {
                            NumberAnimation {
                                duration: Settings.animationDuration * 2
                                easing.type: Easing.OutCubic
                            }
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 0

                        Repeater {
                            model: tabBar.tabs

                            delegate: Item {
                                required property int index
                                required property var modelData

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 8

                                    Text {
                                        color: Settings.textColor
                                        font.family: "Material Symbols Rounded"
                                        font.features: ({"liga": true})
                                        renderType: Text.NativeRendering
                                        font.variableAxes: ({"FILL": 1, "GRAD": 200})
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.icon
                                        font.pixelSize: 20
                                        opacity: island.currentTab === index ? 1 : 0.7
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.label
                                        color: Settings.textColor
                                        font.family: Settings.fontName
                                        font.pixelSize: 14
                                        opacity: island.currentTab === index ? 1 : 0.7
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: island.currentTab = index
                                }
                            }
                        }
                    }
                }

                // ── Tab pages ──
                StackLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 270
                    currentIndex: island.currentTab

                    // ═════════════ Overview ═════════════
                    RowLayout {
                        spacing: 14

                        Rectangle {
                            radius: Settings.disableCornerRounding ? 0 : 16
                            color: Qt.alpha(Settings.accentColor, 0.2)
                            Layout.preferredWidth: 280
                            Layout.fillHeight: true

                            GridLayout {
                                anchors.fill: parent
                                anchors.margins: 12
                                columns: 2
                                rowSpacing: 10
                                columnSpacing: 10

                                Repeater {
                                    model: [
                                        { icon: "wifi",      label: "Wi-Fi",     id: "wifi" },
                                        { icon: "bluetooth", label: "Bluetooth", id: "bt" },
                                        { icon: "screenshot_monitor", label: "Screenshot", id: "screenshot" },
                                        { icon: "contrast",  label: "Dark Mode", id: "dark" }
                                    ]

                                    delegate: Rectangle {
                                        id: tile
                                        required property var modelData

                                        // Use your proven Networking.devices pattern
                                        readonly property var networkDevices: Networking.devices ? Networking.devices.values : []
                                        
                                        readonly property bool active: {
                                            if (modelData.id === "dark") {
                                                return island.darkModeEnabled;
                                            } 
                                            else if (modelData.id === "wifi") {
                                                for (const device of networkDevices) {
                                                    if (device.connected && device.type === DeviceType.Wifi)
                                                        return true;
                                                }
                                                return false;
                                            } 
                                            else if (modelData.id === "bt") {
                                                return Bluetooth.devices && Bluetooth.devices.values.length > 0;
                                            }
                                            return false;
                                        }

                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.preferredWidth: 1
                                        Layout.preferredHeight: 1
                                        radius: Settings.disableCornerRounding ? 0 : 14
                                        color: active
                                            ? Settings.accentColor
                                            : tileArea.containsMouse
                                                ? Qt.alpha(Settings.accentColor, 0.5)
                                                : "transparent"

                                        Behavior on color {
                                            ColorAnimation { duration: Settings.animationDuration }
                                        }

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 6

                                            Text {
                                                color: Settings.textColor
                                                font.family: "Material Symbols Rounded"
                                                font.features: ({"liga": true})
                                                renderType: Text.NativeRendering
                                                font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                                Layout.alignment: Qt.AlignHCenter
                                                text: tile.modelData.icon
                                                font.pixelSize: 26
                                            }

                                            Text {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: tile.modelData.label
                                                color: Settings.textColor
                                                font.family: Settings.fontName
                                                font.pixelSize: 13
                                            }
                                        }

                                        MouseArea {
                                            id: tileArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (tile.modelData.id === "wifi")
                                                    wifiMenu.visible = true
                                                else if (tile.modelData.id === "bt")
                                                    bluetoothMenu.visible = true
                                                else if (tile.modelData.id === "screenshot")
                                                    island.shellState.toggleScreenshotTool()
                                                else if (tile.modelData.id === "dark") {
                                                    island.darkModeEnabled = !island.darkModeEnabled
                                                    darkModeProcess.running = true
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        
                        ColumnLayout {
                            spacing: 14
                            // ═════════════ Controls (Volume, Brightness, Battery) ═════════════
                            Rectangle {
                                radius: Settings.disableCornerRounding ? 0 : 16
                                color: Qt.alpha(Settings.accentColor, 0.2)
                                Layout.fillWidth: true
                                Layout.fillHeight: false

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 20
                                    anchors.rightMargin: 20
                                    anchors.topMargin: 12
                                    anchors.bottomMargin: 12
                                    spacing: 12

                                    // Volume
                                    RowLayout {
                                        id: volumeRow
                                        Layout.fillWidth: true
                                        spacing: 12

                                        readonly property var sink: Pipewire.defaultAudioSink
                                        readonly property bool muted: sink && sink.audio ? sink.audio.muted : false

                                        Item {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24

                                            Text {
                                                color: Settings.textColor
                                                font.family: "Material Symbols Rounded"
                                                font.features: ({"liga": true})
                                                renderType: Text.NativeRendering
                                                font.variableAxes: ({"FILL": 1, "GRAD": 100})
                                                font.pixelSize: 20
                                                anchors.centerIn: parent
                                                text: volumeRow.muted ? "volume_off" : "volume_up"
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (volumeRow.sink && volumeRow.sink.audio)
                                                        volumeRow.sink.audio.muted = !volumeRow.sink.audio.muted
                                                }
                                            }
                                        }

                                        Slider {
                                            Layout.fillWidth: true
                                            implicitHeight: 14
                                            value: volumeRow.sink && volumeRow.sink.audio
                                                ? volumeRow.sink.audio.volume
                                                : 0.5

                                            onMoved: function(newValue) {
                                                const v = (newValue !== undefined) ? newValue : value
                                                if (volumeRow.sink && volumeRow.sink.audio)
                                                    volumeRow.sink.audio.volume = v
                                            }
                                        }

                                        Text {
                                            Layout.preferredWidth: 44
                                            horizontalAlignment: Text.AlignRight
                                            color: Settings.textColor
                                            font.family: Settings.fontName
                                            font.pixelSize: 14
                                            text: volumeRow.sink && volumeRow.sink.audio
                                                ? Math.round(volumeRow.sink.audio.volume * 100) + "%"
                                                : "50%"
                                        }
                                    }

                                    // Brightness
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        visible: island.hasBrightness

                                        Item {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            Text {
                                                color: Settings.textColor
                                                font.family: "Material Symbols Rounded"
                                                font.features: ({"liga": true})
                                                renderType: Text.NativeRendering
                                                font.variableAxes: ({"FILL": 1, "GRAD": 100})
                                                font.pixelSize: 20
                                                anchors.centerIn: parent
                                                text: "light_mode"
                                            }
                                        }

                                        Slider {
                                            Layout.fillWidth: true
                                            implicitHeight: 14
                                            value: island.displayBrightness

                                            onMoved: function(newValue) {
                                                const v = (newValue !== undefined) ? newValue : value
                                                island.displayBrightness = v
                                                setBrightnessProc.command = [
                                                    "brightnessctl",
                                                    "set",
                                                    Math.round(v * 100) + "%"
                                                ]
                                                setBrightnessProc.running = true
                                            }
                                        }

                                        Text {
                                            Layout.preferredWidth: 44
                                            horizontalAlignment: Text.AlignRight
                                            color: Settings.textColor
                                            font.family: Settings.fontName
                                            font.pixelSize: 14
                                            text: Math.round(island.displayBrightness * 100) + "%"
                                        }
                                    }

                                    // Battery
                                    RowLayout {
                                        id: batteryRow
                                        Layout.fillWidth: true
                                        spacing: 12

                                        readonly property var battery: UPower.displayDevice
                                        readonly property real batteryVal: battery ? battery.percentage : 0.0

                                        visible: battery && battery.ready && battery.isLaptopBattery

                                        Item {
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 24
                                            Text {
                                                color: Settings.textColor
                                                font.family: "Material Symbols Rounded"
                                                font.features: ({"liga": true})
                                                renderType: Text.NativeRendering
                                                font.variableAxes: ({"FILL": 1, "GRAD": 100})
                                                font.pixelSize: 20
                                                anchors.centerIn: parent
                                                text: "battery_android_full"
                                            }
                                        }

                                        ProgressBar {
                                            Layout.fillWidth: true
                                            implicitHeight: 14
                                            value: batteryRow.batteryVal
                                        }

                                        Text {
                                            Layout.preferredWidth: 44
                                            horizontalAlignment: Text.AlignRight
                                            color: Settings.textColor
                                            font.family: Settings.fontName
                                            font.pixelSize: 14
                                            text: Math.round(batteryRow.batteryVal * 100) + "%"
                                        }
                                    }
                                }

                                height: children[0].implicitHeight + 24
                            }

                            // ═════════════ Media ═════════════
                            Rectangle {
                                id: mediaTab
                                radius: Settings.disableCornerRounding ? 0 : 16
                                color: Qt.alpha(Settings.accentColor, 0.2)
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                function pickPlayer() {
                                    const list = Mpris.players.values
                                    let first = null
                                    for (let i = 0; i < list.length; i++) {
                                        if (list[i].isPlaying)
                                            return list[i]
                                        if (!first)
                                            first = list[i]
                                    }
                                    return first
                                }

                                function fmt(seconds) {
                                    if (!Number.isFinite(seconds) || seconds < 0)
                                        return "0:00"
                                    const s = Math.floor(seconds)
                                    const m = Math.floor(s / 60)
                                    return m + ":" + String(s % 60).padStart(2, "0")
                                }

                                readonly property var player: pickPlayer()

                                Timer {
                                    interval: 1000
                                    repeat: true
                                    running: mediaTab.player !== null
                                        && mediaTab.player.isPlaying
                                        && island.currentTab === 1
                                        && island.shellState.controlPanelOpen
                                    onTriggered: mediaTab.player.positionChanged()
                                }

                                // Empty state
                                Rectangle {
                                    radius: Settings.disableCornerRounding ? 0 : 16
                                    color: "transparent"
                                    anchors.fill: parent
                                    visible: mediaTab.player === null

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: 8

                                        Text {
                                            color: Settings.textColor
                                            font.family: "Material Symbols Rounded"
                                            font.features: ({"liga": true})
                                            renderType: Text.NativeRendering
                                            font.variableAxes: ({"FILL": 1, "GRAD": 200})
                                            Layout.alignment: Qt.AlignHCenter
                                            text: "music_off"
                                            font.pixelSize: 42
                                            opacity: 0.6
                                        }

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: "Nothing playing"
                                            color: Settings.textColor
                                            opacity: 0.7
                                            font.family: Settings.fontName
                                            font.pixelSize: 15
                                        }
                                    }
                                }

                                // Cover Art
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Settings.disableCornerRounding ? 0 : 12
                                    color: Qt.alpha(Settings.accentColor, 0.2)
                                    clip: true
                                    visible: mediaTab.player !== null

                                    Text {
                                        color: Settings.textColor
                                        font.family: "Material Symbols Rounded"
                                        font.features: ({"liga": true})
                                        renderType: Text.NativeRendering
                                        font.variableAxes: ({"FILL": 1, "GRAD": 200})
                                        anchors.centerIn: parent
                                        text: "music_note"
                                        font.pixelSize: 28
                                        opacity: 0.4
                                        visible: art.status !== Image.Ready
                                    }

                                    ClippingRectangle {
                                        anchors.fill: parent
                                        radius: Settings.disableCornerRounding ? 0 : 12
                                        color: "transparent"

                                        Image {
                                            id: art
                                            anchors.fill: parent
                                            source: mediaTab.player ? mediaTab.player.trackArtUrl : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            smooth: true

                                            Rectangle {
                                                anchors.fill: parent
                                                color: "#AA000000"
                                            }
                                        }
                                    }
                                }

                                // Main Player Layout
                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    visible: mediaTab.player !== null
                                    spacing: 12                                    

                                    // Top: Title/Artist side-by-side
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12

                                        // Title and Artist Details
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            anchors.verticalCenter: parent.verticalCenter

                                            Text {
                                                Layout.fillWidth: true
                                                text: mediaTab.player ? mediaTab.player.identity : ""
                                                elide: Text.ElideRight
                                                color: Settings.textColor
                                                opacity: 0.6
                                                font.family: Settings.fontName
                                                font.pixelSize: 11
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: mediaTab.player && mediaTab.player.trackTitle
                                                    ? mediaTab.player.trackTitle
                                                    : "Unknown title"
                                                elide: Text.ElideRight
                                                color: Settings.textColor
                                                font.family: Settings.fontName
                                                font.pixelSize: 16
                                                font.bold: true
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: mediaTab.player && mediaTab.player.trackArtist
                                                    ? mediaTab.player.trackArtist
                                                    : "Unknown artist"
                                                elide: Text.ElideRight
                                                color: Settings.textColor
                                                opacity: 0.75
                                                font.family: Settings.fontName
                                                font.pixelSize: 13
                                            }
                                        }

                                        // Controls on bottom
                                        RowLayout {
                                            Layout.alignment: Qt.AlignHCenter
                                            spacing: 14

                                            Repeater {
                                                model: ["prev", "toggle", "next"]

                                                delegate: Rectangle {
                                                    id: mediaBtn
                                                    required property string modelData
                                                    readonly property var p: mediaTab.player
                                                    readonly property bool primary: modelData === "toggle"
                                                    readonly property bool can: !p ? false
                                                        : modelData === "prev" ? p.canGoPrevious
                                                        : modelData === "next" ? p.canGoNext
                                                        : p.canTogglePlaying

                                                    implicitWidth: primary ? 44 : 36
                                                    implicitHeight: implicitWidth
                                                    radius: Settings.disableCornerRounding ? 0 : width / 3
                                                    opacity: can ? 1 : 0.4
                                                    color: primary
                                                        ? Settings.accentColor
                                                        : mediaBtnArea.containsMouse
                                                            ? Qt.alpha(Settings.accentColor, 1)
                                                            : Qt.alpha(Settings.accentColor, 0.5)

                                                    Behavior on color {
                                                        ColorAnimation { duration: Settings.animationDuration }
                                                    }

                                                    Text {
                                                        color: Settings.textColor
                                                        font.family: "Material Symbols Rounded"
                                                        font.features: ({"liga": true})
                                                        renderType: Text.NativeRendering
                                                        font.variableAxes: ({"FILL": 1, "GRAD": 200})
                                                        anchors.centerIn: parent
                                                        text: mediaBtn.modelData === "prev" ? "skip_previous"
                                                            : mediaBtn.modelData === "next" ? "skip_next"
                                                            : (mediaBtn.p && mediaBtn.p.isPlaying ? "pause" : "play_arrow")
                                                        font.pixelSize: mediaBtn.primary ? 22 : 18
                                                    }

                                                    MouseArea {
                                                        id: mediaBtnArea
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        enabled: mediaBtn.can
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (mediaBtn.modelData === "prev") mediaBtn.p.previous()
                                                            else if (mediaBtn.modelData === "next") mediaBtn.p.next()
                                                            else mediaBtn.p.togglePlaying()
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Item { Layout.fillHeight: true }

                                    // Bar near bottom (ProgressBar & Timestamps)
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4

                                        ProgressBar {
                                            Layout.fillWidth: true
                                            implicitHeight: 8
                                            value: mediaTab.player && mediaTab.player.length > 0
                                                ? Math.min(1, mediaTab.player.position / mediaTab.player.length)
                                                : 0
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true

                                            Text {
                                                text: mediaTab.player ? mediaTab.fmt(mediaTab.player.position) : "0:00"
                                                color: Settings.textColor
                                                opacity: 0.7
                                                font.family: Settings.fontName
                                                font.pixelSize: 11
                                            }

                                            Item { Layout.fillWidth: true }

                                            Text {
                                                text: mediaTab.player ? mediaTab.fmt(mediaTab.player.length) : "0:00"
                                                color: Settings.textColor
                                                opacity: 0.7
                                                font.family: Settings.fontName
                                                font.pixelSize: 11
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ═════════════ Performance ═════════════
                    RowLayout {
                        spacing: 14

                        Repeater {
                            model: [
                                { icon: "memory",     label: "CPU",     fill: 1 },
                                { icon: "memory_alt", label: "Memory",  fill: 0 },
                                { icon: "database",   label: "Storage", fill: 0 }
                            ]

                            delegate: Rectangle {
                                id: statCard
                                required property int index
                                required property var modelData
                                readonly property int usage: index === 0 ? centerIsland.cpuUsage
                                    : index === 1 ? centerIsland.ramUsage
                                    : centerIsland.ssdUsage

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                radius: Settings.disableCornerRounding ? 0 : 16
                                color: Qt.alpha(Settings.accentColor, 0.2)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    spacing: 10

                                    Text {
                                        color: Settings.textColor
                                        font.family: "Material Symbols Rounded"
                                        font.features: ({"liga": true})
                                        renderType: Text.NativeRendering
                                        font.variableAxes: ({"FILL": statCard.modelData.fill, "GRAD": 200})
                                        Layout.alignment: Qt.AlignHCenter
                                        text: statCard.modelData.icon
                                        font.pixelSize: 30
                                    }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: statCard.modelData.label
                                        color: Settings.textColor
                                        opacity: 0.8
                                        font.family: Settings.fontName
                                        font.pixelSize: 14
                                    }

                                    Item { Layout.fillHeight: true }

                                    Text {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: statCard.usage + "%"
                                        color: Settings.textColor
                                        font.family: Settings.fontName
                                        font.pixelSize: 40
                                    }

                                    Item { Layout.fillHeight: true }

                                    ProgressBar {
                                        Layout.fillWidth: true
                                        implicitHeight: 14
                                        value: statCard.usage / 100
                                    }
                                }
                            }
                        }
                    }

                                        // ═════════════ Wallpaper ═════════════
                    Item {
                        id: wallpaperPage

                        readonly property string stateFile:
                            Quickshell.env("HOME") + "/.local/state/quickshell/wallpaper"

                        function applyWallpaper(path) {
                            Settings.wallpaper = path
                            wallpaperSaveProc.command = [
                                "sh", "-c",
                                'mkdir -p "$(dirname "$1")" && printf %s "$2" > "$1"',
                                "sh", wallpaperPage.stateFile, path
                            ]
                            wallpaperSaveProc.running = true
                        }

                        function shuffleWallpaper() {
                            if (wallpaperModel.count === 0) return
                            const i = Math.floor(Math.random() * wallpaperModel.count)
                            wallpaperGrid.currentIndex = i
                            wallpaperPage.applyWallpaper(wallpaperModel.get(i, "filePath"))
                        }

                        // Scroll to the active wallpaper whenever this tab is shown
                        onVisibleChanged: {
                            if (!visible) return
                            const idx = wallpaperModel.indexOf("file://" + Settings.wallpaper)
                            if (idx >= 0) wallpaperGrid.positionViewAtIndex(idx, GridView.Center)
                        }

                        // Remember the choice across restarts
                        Process { id: wallpaperSaveProc }

                        FileView {
                            path: wallpaperPage.stateFile
                            onLoaded: {
                                const p = text().trim()
                                if (p.length > 0) Settings.wallpaper = p
                            }
                        }

                        // ── Header ──
                        RowLayout {
                            id: wallpaperHeader
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 32
                            spacing: 10

                            Text {
                                Layout.fillWidth: true
                                text: wallpaperModel.count + " wallpapers · " + Settings.backgroundsDirectory
                                elide: Text.ElideMiddle
                                font.family: Settings.fontName
                                font.pixelSize: 13
                                color: Qt.alpha(Settings.textColor, 0.7)
                            }

                            Rectangle {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 32
                                radius: Settings.disableCornerRounding ? 0 : 16
                                color: shuffleArea.containsMouse
                                    ? Qt.alpha(Settings.accentColor, 0.5)
                                    : Qt.alpha(Settings.accentColor, 0.25)

                                Behavior on color {
                                    ColorAnimation { duration: Settings.animationDuration }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: "shuffle"
                                    font.family: "Material Symbols Rounded"
                                    font.features: ({ "liga": true })
                                    font.variableAxes: ({ "FILL": 1, "GRAD": 200 })
                                    font.pixelSize: 18
                                    renderType: Text.NativeRendering
                                    color: Settings.textColor
                                }

                                MouseArea {
                                    id: shuffleArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: wallpaperPage.shuffleWallpaper()
                                }
                            }
                        }

                        // ── Thumbnails ──
                        GridView {
                            id: wallpaperGrid

                            anchors.top: wallpaperHeader.bottom
                            anchors.topMargin: 8
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom

                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            cellWidth: Math.floor(width / 4)
                            cellHeight: 100

                            model: FolderListModel {
                                id: wallpaperModel
                                folder: "file://" + Settings.backgroundsDirectory
                                nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp"]
                                caseSensitive: false
                                showDirs: false
                                sortField: FolderListModel.Name
                            }

                            delegate: Item {
                                id: wallpaperCell

                                required property int index
                                required property string filePath
                                required property string fileName

                                readonly property bool applied: filePath === Settings.wallpaper

                                width: wallpaperGrid.cellWidth
                                height: wallpaperGrid.cellHeight

                                ClippingRectangle {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: Settings.disableCornerRounding ? 0 : 12
                                    color: Qt.alpha(Settings.accentColor, 0.2)
                                    border.width: wallpaperCell.applied ? 3 : 0
                                    border.color: Settings.accentColor

                                    Image {
                                        anchors.fill: parent
                                        source: "file://" + wallpaperCell.filePath
                                        sourceSize.width: 360
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: true
                                        opacity: status === Image.Ready ? 1 : 0

                                        Behavior on opacity {
                                            NumberAnimation { duration: Settings.animationDuration * 2 }
                                        }
                                    }

                                    // hover tint
                                    Rectangle {
                                        anchors.fill: parent
                                        color: Qt.alpha(Settings.accentColor, 0.25)
                                        opacity: cellArea.containsMouse ? 1 : 0

                                        Behavior on opacity {
                                            NumberAnimation { duration: Settings.animationDuration }
                                        }
                                    }

                                    // filename on hover
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        height: 22
                                        color: Qt.alpha("#000000", 0.55)
                                        opacity: cellArea.containsMouse ? 1 : 0

                                        Behavior on opacity {
                                            NumberAnimation { duration: Settings.animationDuration }
                                        }

                                        Text {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            verticalAlignment: Text.AlignVCenter
                                            text: wallpaperCell.fileName
                                            elide: Text.ElideRight
                                            font.family: Settings.fontName
                                            font.pixelSize: 11
                                            color: "#ffffff"
                                        }
                                    }

                                    // applied marker
                                    Text {
                                        visible: wallpaperCell.applied
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 6
                                        text: "check_circle"
                                        font.family: "Material Symbols Rounded"
                                        font.features: ({ "liga": true })
                                        font.variableAxes: ({ "FILL": 1, "GRAD": 200 })
                                        font.pixelSize: 20
                                        renderType: Text.NativeRendering
                                        color: Settings.accentColor
                                    }

                                    MouseArea {
                                        id: cellArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            wallpaperGrid.currentIndex = wallpaperCell.index
                                            wallpaperPage.applyWallpaper(wallpaperCell.filePath)
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: wallpaperModel.count === 0
                            anchors.centerIn: parent
                            text: "No images found in " + Settings.backgroundsDirectory
                            font.family: Settings.fontName
                            font.pixelSize: 14
                            color: Qt.alpha(Settings.textColor, 0.6)
                        }
                    }
                }
            }
        }

        Connections {
            target: island.shellState

            function onControlPanelOpenChanged() {
                if (island.shellState.controlPanelOpen)
                    Qt.callLater(() => keyHandler.forceActiveFocus())
            }
        }

        Connections {
            target: Hyprland

            function onFocusedMonitorChanged() {
                if (island.shellState.controlPanelOpen)
                    island.shellState.closeCenterOverlay()
            }
        }
    }
}
