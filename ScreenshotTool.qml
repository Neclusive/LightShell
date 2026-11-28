import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Quickshell.Wayland

// Pure-Quickshell screenshots: ScreencopyView freezes the screen, an overlay
// handles region / window picking, and grabToImage() crops and saves the PNG.
// No external programs. (No clipboard support.)
Scope {
    id: root

    property var shellState

    readonly property bool open: shellState.screenshotToolOpen
    property int delaySeconds: 0
    property string pendingMode: ""     // "region" | "window" | "screen"

    property bool capturing: false      // frozen-frame overlay active
    property var targetScreen: null     // monitor being captured
    property int remaining: 0           // countdown seconds

    property bool toastVisible: false
    property string toastText: ""
    property string toastImage: ""

    onOpenChanged: if (open) Hyprland.refreshToplevels()

    // ── Flow: panel click → (hide panel) → countdown → freeze → pick → save ──

    function capture(mode) {
        pendingMode = mode
        shellState.screenshotToolOpen = false
        startTimer.restart()
    }

    function showToast(text, image, ms) {
        toastText = text
        toastImage = image || ""
        toastVisible = true
        toastTimer.interval = ms
        toastTimer.restart()
    }

    function beginFreeze() {
        toastTimer.stop()
        toastVisible = false
        settleTimer.restart()
    }

    function freeze() {
        const mon = Hyprland.focusedMonitor
        targetScreen = Quickshell.screens.find(s => mon && s.name === mon.name)
            || Quickshell.screens.find(s => s.primary)
            || Quickshell.screens[0]
        if (pendingMode === "window") Hyprland.refreshToplevels()
        capturing = true
    }

    function cancel() {
        capturing = false
    }

    function done(ok, path, dir) {
        capturing = false
        if (ok)
            showToast("Screenshot saved", "file://" + path, 3500)
        else
            showToast("Couldn't save — does " + dir + " exist?", "", 5000)
    }

    Timer {
        id: startTimer
        interval: 250   // let the panel slide away first
        onTriggered: {
            if (root.delaySeconds > 0) {
                root.remaining = root.delaySeconds
                root.showToast("Capturing in " + root.remaining + "…", "", 60000)
                tickTimer.start()
            } else {
                root.beginFreeze()
            }
        }
    }

    Timer {
        id: tickTimer
        interval: 1000
        repeat: true
        onTriggered: {
            root.remaining--
            if (root.remaining <= 0) {
                stop()
                root.beginFreeze()
            } else {
                root.toastText = "Capturing in " + root.remaining + "…"
            }
        }
    }

    Timer {
        id: settleTimer
        interval: 200   // let the toast disappear before grabbing the screen
        onTriggered: root.freeze()
    }

    Timer {
        id: toastTimer
        onTriggered: root.toastVisible = false
    }

    // ═════════════ Capture overlay (one transparent window per screen) ═════════════

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win

            required property var modelData
            screen: modelData

            readonly property bool active: root.capturing && root.targetScreen === modelData

            property bool picking: false      // frozen frame ready, waiting for the user
            property bool grabbing: false
            property bool dragging: false
            property real anchorX: 0
            property real anchorY: 0
            property rect sel: Qt.rect(0, 0, 0, 0)
            property var hoverRect: null

            // crop window used while saving
            property real cropX: 0
            property real cropY: 0
            property real cropW: content.width
            property real cropH: content.height

            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-screenshot-capture"
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: active
                ? WlrKeyboardFocus.Exclusive
                : WlrKeyboardFocus.None

            mask: Region { item: win.active ? content : nothing }

            Item { id: nothing; width: 0; height: 0 }

            onActiveChanged: {
                if (active) return
                picking = false
                grabbing = false
                dragging = false
                sel = Qt.rect(0, 0, 0, 0)
                hoverRect = null
                cropX = 0
                cropY = 0
                cropW = Qt.binding(() => content.width)
                cropH = Qt.binding(() => content.height)
            }

            function rectFrom(x1, y1, x2, y2) {
                return Qt.rect(Math.min(x1, x2), Math.min(y1, y2),
                               Math.abs(x2 - x1), Math.abs(y2 - y1))
            }

            // Topmost visible window under (px, py), in screen-local coordinates
            function windowRectAt(px, py) {
                const mon = Hyprland.monitorFor(win.screen)
                if (!mon || !mon.activeWorkspace) return null

                let best = null
                for (const t of Hyprland.toplevels.values) {
                    const o = t.lastIpcObject
                    if (!o || !o.at || !o.size || !o.mapped || o.hidden) continue
                    if (!o.workspace || o.workspace.id !== mon.activeWorkspace.id) continue

                    const x = o.at[0] - mon.x
                    const y = o.at[1] - mon.y
                    const w = o.size[0]
                    const h = o.size[1]
                    if (px < x || py < y || px >= x + w || py >= y + h) continue

                    // floating windows first, then most recently focused
                    const score = (o.floating ? -1000 : 0) + (o.focusHistoryID ?? 0)
                    if (!best || score < best.score)
                        best = { x: x, y: y, w: w, h: h, score: score }
                }
                return best ? Qt.rect(best.x, best.y, best.w, best.h) : null
            }

            function finish(r) {
                if (grabbing) return
                grabbing = true

                // Render at the source's native resolution (HiDPI-safe)
                const scale = (frozen.sourceSize.width > 0 && frozen.width > 0)
                    ? frozen.sourceSize.width / frozen.width : 1
                const target = Qt.size(Math.max(1, Math.round(r.width * scale)),
                                       Math.max(1, Math.round(r.height * scale)))

                const dir = Settings.screenshotsDirectory
                const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd_hh-mm-ss")
                const path = dir + "/screenshot_" + stamp + ".png"

                // Shrink the clipping item onto the selection and slide the frame under it
                cropX = r.x
                cropY = r.y
                cropW = r.width
                cropH = r.height

                const scheduled = cropper.grabToImage(result => {
                    root.done(result.saveToFile(path), path, dir)
                }, target)

                if (!scheduled)
                    root.done(false, path, dir)
            }

            Item {
                id: content
                anchors.fill: parent
                focus: win.active

                Keys.onEscapePressed: root.cancel()

                // Crops whatever is inside it; this is what gets grabbed and saved
                Item {
                    id: cropper
                    width: win.cropW
                    height: win.cropH
                    clip: true

                    ScreencopyView {
                        id: frozen
                        x: -win.cropX
                        y: -win.cropY
                        width: content.width
                        height: content.height

                        captureSource: win.active ? win.modelData : null
                        live: false
                        paintCursor: false

                        onHasContentChanged: {
                            if (!hasContent || !win.active) return
                            if (root.pendingMode === "screen") {
                                fullTimer.start()
                            } else {
                                win.picking = true
                                content.forceActiveFocus()
                            }
                        }
                    }
                }

                Timer {
                    id: fullTimer
                    interval: 100   // make sure the frame has been rendered once
                    onTriggered: win.finish(Qt.rect(0, 0, content.width, content.height))
                }

                // ── Selection UI ──
                Item {
                    anchors.fill: parent
                    visible: win.picking && !win.grabbing

                    // dimmed area around the selection
                    Rectangle {
                        x: 0; y: 0
                        width: parent.width
                        height: win.sel.y
                        color: Qt.rgba(0, 0, 0, 0.45)
                    }
                    Rectangle {
                        x: 0; y: win.sel.y + win.sel.height
                        width: parent.width
                        height: parent.height - (win.sel.y + win.sel.height)
                        color: Qt.rgba(0, 0, 0, 0.45)
                    }
                    Rectangle {
                        x: 0; y: win.sel.y
                        width: win.sel.x
                        height: win.sel.height
                        color: Qt.rgba(0, 0, 0, 0.45)
                    }
                    Rectangle {
                        x: win.sel.x + win.sel.width; y: win.sel.y
                        width: parent.width - (win.sel.x + win.sel.width)
                        height: win.sel.height
                        color: Qt.rgba(0, 0, 0, 0.45)
                    }

                    Rectangle {
                        visible: win.sel.width > 0 && win.sel.height > 0
                        x: win.sel.x
                        y: win.sel.y
                        width: win.sel.width
                        height: win.sel.height
                        color: "transparent"
                        border.width: 2
                        border.color: Settings.accentColor
                    }

                    // size readout while dragging a region
                    Rectangle {
                        visible: root.pendingMode === "region" && win.sel.width > 0
                        x: Math.min(win.sel.x + win.sel.width - width,
                                    parent.width - width - 8)
                        y: Math.min(win.sel.y + win.sel.height + 8,
                                    parent.height - height - 8)
                        width: sizeText.implicitWidth + 16
                        height: 24
                        radius: 12
                        color: Settings.bgColor

                        Text {
                            id: sizeText
                            anchors.centerIn: parent
                            text: Math.round(win.sel.width) + " × " + Math.round(win.sel.height)
                            font.family: Settings.fontName
                            font.pixelSize: 12
                            color: Settings.textColor
                        }
                    }

                    // hint
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 40
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: hintText.implicitWidth + 28
                        height: 32
                        radius: 16
                        color: Settings.bgColor

                        Text {
                            id: hintText
                            anchors.centerIn: parent
                            text: root.pendingMode === "window"
                                ? "Click a window  ·  Esc to cancel"
                                : "Drag to select an area  ·  Esc to cancel"
                            font.family: Settings.fontName
                            font.pixelSize: 13
                            color: Settings.textColor
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.CrossCursor

                        onPressed: event => {
                            if (event.button === Qt.RightButton) {
                                root.cancel()
                                return
                            }
                            if (root.pendingMode === "region") {
                                win.dragging = true
                                win.anchorX = event.x
                                win.anchorY = event.y
                                win.sel = Qt.rect(event.x, event.y, 0, 0)
                            }
                        }

                        onPositionChanged: event => {
                            if (root.pendingMode === "region") {
                                if (win.dragging)
                                    win.sel = win.rectFrom(win.anchorX, win.anchorY, event.x, event.y)
                            } else {
                                win.hoverRect = win.windowRectAt(event.x, event.y)
                                win.sel = win.hoverRect || Qt.rect(0, 0, 0, 0)
                            }
                        }

                        onReleased: event => {
                            if (event.button !== Qt.LeftButton) return

                            if (root.pendingMode === "region") {
                                if (!win.dragging) return
                                win.dragging = false
                                if (win.sel.width >= 4 && win.sel.height >= 4)
                                    win.finish(win.sel)
                                else
                                    win.sel = Qt.rect(0, 0, 0, 0)
                            } else if (win.hoverRect) {
                                win.finish(win.hoverRect)
                            }
                        }
                    }
                }
            }
        }
    }

    // ═════════════ Toast (countdown / saved / error) ═════════════

    PanelWindow {
        screen: Quickshell.screens.find(s => s.primary) || Quickshell.screens[0]
        visible: root.toastVisible

        anchors { bottom: true }
        margins { bottom: 24 }
        implicitWidth: toast.width
        implicitHeight: toast.height
        color: "transparent"

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-screenshot-toast"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore

        Rectangle {
            id: toast
            width: toastRow.implicitWidth + 24
            height: toastRow.implicitHeight + 20
            radius: 16
            color: Settings.bgColor

            RowLayout {
                id: toastRow
                anchors.centerIn: parent
                spacing: 12

                ClippingRectangle {
                    visible: root.toastImage !== ""
                    Layout.preferredWidth: 96
                    Layout.preferredHeight: 54
                    radius: 8
                    color: Qt.alpha(Settings.accentColor, 0.25)

                    Image {
                        anchors.fill: parent
                        source: root.toastImage
                        sourceSize.height: 108
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }

                Text {
                    text: root.toastText
                    font.family: Settings.fontName
                    font.pixelSize: 14
                    color: Settings.textColor
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: root.toastVisible = false
            }
        }
    }

    // ═════════════ Mode picker panel ═════════════

    PanelWindow {
        screen: Quickshell.screens.find(s => s.primary) || Quickshell.screens[0]

        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"

        WlrLayershell.namespace: "quickshell-screenshot"
        WlrLayershell.exclusionMode: ExclusionMode.Normal
        WlrLayershell.keyboardFocus: root.open
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        mask: Region {
            item: root.open ? outsideClickArea : island
        }

        MouseArea {
            id: outsideClickArea
            anchors.fill: parent
            enabled: root.open

            onPressed: event => {
                const p = mapToItem(island, event.x, event.y)
                const inside = p.x >= 0 && p.x < island.width
                            && p.y >= 0 && p.y < island.height
                if (!inside)
                    root.shellState.screenshotToolOpen = false
            }
        }

        Item {
            anchors.fill: parent
            focus: root.open

            Keys.onEscapePressed: root.shellState.screenshotToolOpen = false
            Keys.onPressed: event => {
                if (event.key === Qt.Key_R)      root.capture("region")
                else if (event.key === Qt.Key_W) root.capture("window")
                else if (event.key === Qt.Key_S) root.capture("screen")
            }
        }

        Rectangle {
            id: island

            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
            }

            width: 400
            height: root.open ? 190 : 0
            color: Settings.bgColor
            clip: true
            topLeftRadius: 22
            topRightRadius: 22

            Behavior on height {
                NumberAnimation {
                    duration: Settings.animationDuration
                    easing.type: Easing.InOutCubic
                }
            }

            Item {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 190

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 12
                    radius: 16
                    color: Qt.alpha(Settings.accentColor, 0.25)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        // ── Capture modes ──
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 10

                            Repeater {
                                model: [
                                    { icon: "screenshot_region",  label: "Region (R)", mode: "region" },
                                    { icon: "web_asset",          label: "Window (W)", mode: "window" },
                                    { icon: "screenshot_monitor", label: "Screen (S)", mode: "screen" }
                                ]

                                delegate: Rectangle {
                                    id: modeBtn
                                    required property var modelData

                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 1

                                    radius: 14
                                    color: modeArea.containsMouse
                                        ? Qt.alpha(Settings.accentColor, 0.5)
                                        : "transparent"

                                    Behavior on color {
                                        ColorAnimation { duration: Settings.animationDuration }
                                    }

                                    ColumnLayout {
                                        anchors.centerIn: parent
                                        spacing: 6

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: modeBtn.modelData.icon
                                            font.family: "Material Symbols Rounded"
                                            font.features: ({ "liga": true })
                                            font.variableAxes: ({ "FILL": 1, "GRAD": 200 })
                                            font.pixelSize: 30
                                            renderType: Text.NativeRendering
                                            color: Settings.textColor
                                        }

                                        Text {
                                            Layout.alignment: Qt.AlignHCenter
                                            text: modeBtn.modelData.label
                                            color: Settings.textColor
                                            font.family: Settings.fontName
                                            font.pixelSize: 13
                                        }
                                    }

                                    MouseArea {
                                        id: modeArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.capture(modeBtn.modelData.mode)
                                    }
                                }
                            }
                        }

                        // ── Delay ──
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28
                            spacing: 6

                            Text {
                                text: "timer"
                                font.family: "Material Symbols Rounded"
                                font.features: ({ "liga": true })
                                font.variableAxes: ({ "FILL": 0, "GRAD": 200 })
                                font.pixelSize: 18
                                renderType: Text.NativeRendering
                                color: Settings.textColor
                            }

                            Text {
                                text: "Delay"
                                font.family: Settings.fontName
                                font.pixelSize: 13
                                color: Settings.textColor
                            }

                            Item { Layout.fillWidth: true }

                            Repeater {
                                model: [
                                    { label: "Off", value: 0 },
                                    { label: "3s",  value: 3 },
                                    { label: "5s",  value: 5 },
                                    { label: "10s", value: 10 }
                                ]

                                delegate: Rectangle {
                                    id: chip
                                    required property var modelData
                                    readonly property bool selected: root.delaySeconds === modelData.value

                                    Layout.preferredWidth: 44
                                    Layout.preferredHeight: 26
                                    radius: 13
                                    color: selected
                                        ? Settings.accentColor
                                        : chipArea.containsMouse
                                            ? Qt.alpha(Settings.accentColor, 0.5)
                                            : "transparent"

                                    Behavior on color {
                                        ColorAnimation { duration: Settings.animationDuration }
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: chip.modelData.label
                                        font.family: Settings.fontName
                                        font.pixelSize: 12
                                        color: Settings.textColor
                                    }

                                    MouseArea {
                                        id: chipArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.delaySeconds = chip.modelData.value
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
