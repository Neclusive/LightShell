import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth

// Bluetooth window, built on Quickshell's native BlueZ integration.
//
// Usage:
//     BluetoothMenu { id: bluetoothMenu }
//     ...
//     onClicked: bluetoothMenu.toggle()     // or: bluetoothMenu.visible = true / false
FloatingWindow {
    id: root

    title: "Bluetooth"
    visible: false
    implicitWidth: 460
    implicitHeight: 600
    color: Settings.bgColor

    // Closing the window with the window manager (X button, Super+Q, ...) does not
    // reset FloatingWindow's requested visibility, so setting visible = true again
    // would be a no-op and it would never reopen. Sync it back here.
    onClosed: visible = false

    function open() {
        visible = true;
    }

    function toggle() {
        visible = !visible;
    }

    // ───────────────────────── State ─────────────────────────

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool adapterEnabled: adapter ? adapter.enabled : false
    readonly property bool discovering: adapter ? adapter.discovering : false

    property string filterText: ""
    property string expandedAddress: ""
    property bool showUnnamed: false

    // Pair / connect attempt tracking
    property var attemptDevice: null
    property string attemptAddress: ""
    property string attemptPhase: ""       // "pair" | "connect"
    property double attemptStart: 0
    property bool sawPairing: false
    property bool sawConnecting: false

    property string statusText: ""
    property bool statusIsError: false
    readonly property color errorColor: "#ff4444"

    // ───────────────────────── Helpers ─────────────────────────

    function displayName(d) {
        return d.name || d.deviceName || d.address;
    }

    function isUnnamed(d) {
        const n = d.name || "";
        return n === "" || /^([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}$/.test(n);
    }

    function isKnown(d) {
        return d.paired || d.bonded || d.connected;
    }

    // paired = true → "My devices", false → "Available devices"
    function deviceList(paired) {
        const a = adapter;
        if (!a)
            return [];
        const list = a.devices.values;
        const q = filterText.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const d = list[i];
            if (isKnown(d) !== paired)
                continue;
            if (!paired && !showUnnamed && isUnnamed(d))
                continue;
            if (q !== "" && displayName(d).toLowerCase().indexOf(q) === -1)
                continue;
            out.push(d);
        }
        out.sort((x, y) => (y.connected - x.connected)
                        || displayName(x).localeCompare(displayName(y)));
        return out;
    }

    function deviceIcon(icon) {
        const i = (icon || "").toLowerCase();
        if (i.indexOf("headphone") !== -1) return "headphones";
        if (i.indexOf("headset") !== -1) return "headset_mic";
        if (i.indexOf("audio") !== -1 || i.indexOf("speaker") !== -1) return "speaker";
        if (i.indexOf("keyboard") !== -1) return "keyboard";
        if (i.indexOf("mouse") !== -1) return "mouse";
        if (i.indexOf("gaming") !== -1 || i.indexOf("joystick") !== -1) return "sports_esports";
        if (i.indexOf("phone") !== -1) return "smartphone";
        if (i.indexOf("computer") !== -1 || i.indexOf("laptop") !== -1) return "computer";
        if (i.indexOf("display") !== -1 || i.indexOf("tv") !== -1) return "tv";
        if (i.indexOf("printer") !== -1) return "print";
        if (i.indexOf("watch") !== -1) return "watch";
        return "bluetooth";
    }

    function subtitle(d) {
        if (attemptAddress === d.address)
            return attemptPhase === "pair" ? "Pairing…" : "Connecting…";
        if (d.state === BluetoothDeviceState.Connecting)
            return "Connecting…";
        if (d.pairing)
            return "Pairing…";
        if (d.connected) {
            let s = "Connected";
            if (d.batteryAvailable)
                s += " · " + Math.round(d.battery * 100) + "% battery";
            return s;
        }
        if (d.paired || d.bonded)
            return "Paired";
        return "Available";
    }

    function setStatus(text, isError) {
        statusText = text;
        statusIsError = isError;
        statusClearTimer.restart();
    }

    // ───────────────────────── Actions ─────────────────────────

    function setEnabled(on) {
        if (adapter)
            adapter.enabled = on;
    }

    function toggleScan() {
        if (adapter && adapter.enabled)
            adapter.discovering = !adapter.discovering;
    }

    function clearAttempt() {
        attemptDevice = null;
        attemptAddress = "";
        attemptPhase = "";
    }

    function endAttempt(ok, message) {
        clearAttempt();
        setStatus(message, !ok);
    }

    function cancelAttempt() {
        const d = attemptDevice;
        const phase = attemptPhase;
        clearAttempt();
        try {
            if (d && phase === "pair")
                d.cancelPair();
        } catch (e) {}
    }

    function startPair(d) {
        if (attemptDevice)
            return;
        statusText = "";
        attemptDevice = d;
        attemptAddress = d.address;
        attemptPhase = "pair";
        attemptStart = Date.now();
        sawPairing = false;
        d.pair();
    }

    function startConnect(d) {
        if (attemptDevice)
            return;
        statusText = "";
        attemptDevice = d;
        attemptAddress = d.address;
        attemptPhase = "connect";
        attemptStart = Date.now();
        sawConnecting = false;
        d.connect();
    }

    function tickAttempt() {
        const d = attemptDevice;
        if (!d)
            return;
        try {
            const elapsed = Date.now() - attemptStart;

            if (attemptPhase === "pair") {
                if (d.pairing)
                    sawPairing = true;

                if (d.paired || d.bonded) {
                    d.trusted = true;
                    attemptPhase = "connect";
                    attemptStart = Date.now();
                    sawConnecting = false;
                    d.connect();
                } else if ((!d.pairing && (sawPairing || elapsed > 5000)) || elapsed > 45000) {
                    endAttempt(false, "Couldn't pair. PIN-based devices need bluetoothctl.");
                }
            } else {
                if (d.connected) {
                    endAttempt(true, "Connected to " + displayName(d));
                } else {
                    if (d.state === BluetoothDeviceState.Connecting)
                        sawConnecting = true;
                    const settled = sawConnecting && d.state !== BluetoothDeviceState.Connecting && elapsed > 1500;
                    if (settled || elapsed > 15000)
                        endAttempt(false, "Couldn't connect to " + displayName(d));
                }
            }
        } catch (e) {
            clearAttempt();
        }
    }

    function forgetDevice(d) {
        expandedAddress = "";
        const name = displayName(d);
        d.forget();
        setStatus("Forgot " + name, false);
    }

    // ───────────────────────── Timers / connections ─────────────────────────

    Timer {
        interval: 400
        repeat: true
        running: root.attemptDevice !== null
        onTriggered: root.tickAttempt()
    }

    Timer {
        id: statusClearTimer
        interval: 6000
        onTriggered: root.statusText = ""
    }

    Timer {
        id: focusTimer
        interval: 60
        onTriggered: searchField.forceActiveFocus()
    }

    onVisibleChanged: {
        if (visible) {
            filterText = "";
            searchField.text = "";
            expandedAddress = "";
            statusText = "";
            if (adapter && adapter.enabled)
                adapter.discovering = true;
            focusTimer.restart();
        } else {
            // Don't leave the radio scanning in the background
            if (adapter && adapter.discovering)
                adapter.discovering = false;
        }
    }

    // Start scanning when the adapter is switched on while the menu is open
    onAdapterEnabledChanged: {
        if (visible && adapterEnabled && adapter)
            adapter.discovering = true;
    }

    // ───────────────────────── Content ─────────────────────────

    Rectangle {
        id: panel
        anchors.fill: parent
        color: Settings.bgColor

            Item {
                anchors.fill: parent
                focus: root.visible
                Keys.onEscapePressed: root.visible = false
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                // ── Header ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: root.adapterEnabled ? "bluetooth" : "bluetooth_disabled"
                        color: Settings.textColor
                        font.pixelSize: 24
                        font.family: "Material Symbols Rounded"
                        font.features: ({"liga": true})
                        renderType: Text.NativeRendering
                        font.variableAxes: ({"FILL": 1, "GRAD": 200})
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Text {
                        text: "Bluetooth"
                        color: Settings.textColor
                        font.family: Settings.fontName
                        font.pixelSize: 17
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Item { Layout.fillWidth: true }

                    // Scan on / off
                    Rectangle {
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 34
                        radius: Settings.disableCornerRounding ? 0 : 12
                        opacity: root.adapterEnabled ? 1 : 0
                        color: root.discovering
                            ? Settings.accentColor
                            : scanArea.containsMouse
                                ? Settings.accentColor
                                : Qt.alpha(Settings.accentColor, 0.5)

                        Behavior on color {
                            ColorAnimation { duration: Settings.animationDuration }
                        }

                        Text {
                            text: "refresh"
                            color: Settings.textColor
                            font.pixelSize: 20
                            font.family: "Material Symbols Rounded"
                            font.features: ({"liga": true})
                            renderType: Text.NativeRendering
                            font.variableAxes: ({"FILL": 0, "GRAD": 200})
                            id: refreshIcon
                            anchors.centerIn: parent
                        }

                        MouseArea {
                            id: scanArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            enabled: root.adapterEnabled
                            onClicked: root.toggleScan()
                        }
                    }

                    // On / off switch
                    Rectangle {
                        Layout.preferredWidth: 48
                        Layout.preferredHeight: 28
                        radius: Settings.disableCornerRounding ? 0 : 14
                        opacity: root.adapter ? 1 : 0.4
                        color: root.adapterEnabled
                            ? Settings.accentColor
                            : Qt.alpha(Settings.accentColor, 0.2)

                        Behavior on color {
                            ColorAnimation { duration: Settings.animationDuration }
                        }

                        Rectangle {
                            width: 22
                            height: 22
                            radius: Settings.disableCornerRounding ? 0 : 11
                            anchors.verticalCenter: parent.verticalCenter
                            x: root.adapterEnabled ? parent.width - width - 3 : 3
                            color: Settings.textColor

                            Behavior on x {
                                NumberAnimation {
                                    duration: Settings.animationDuration
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            enabled: root.adapter !== null
                            onClicked: root.setEnabled(!root.adapterEnabled)
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 2
                    color: Qt.alpha(Settings.accentColor, 0.5)
                }

                // ── Search ──
                TextField {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    placeholderText: "Search devices"
                    color: Settings.textColor
                    placeholderTextColor: Settings.textColor
                    selectByMouse: true
                    leftPadding: 42
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Settings.fontName
                    font.pixelSize: 14
                    enabled: root.adapterEnabled

                    onTextChanged: root.filterText = text

                    Keys.onEscapePressed: {
                        if (text !== "")
                            text = "";
                        else
                            root.visible = false;
                    }

                    background: Rectangle {
                        radius: Settings.disableCornerRounding ? 0 : 14
                        color: Qt.alpha(Settings.accentColor, 0.5)

                        Text {
                            text: "search"
                            color: Settings.textColor
                            font.pixelSize: 20
                            font.family: "Material Symbols Rounded"
                            font.features: ({"liga": true})
                            renderType: Text.NativeRendering
                            font.variableAxes: ({"FILL": 0, "GRAD": 200})
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                // ── Device list ──
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Settings.disableCornerRounding ? 0 : 16
                    color: Qt.alpha(Settings.accentColor, 0.2)

                    // One delegate shared by both sections
                    Component {
                        id: devDelegate

                        Rectangle {
                            id: devRow

                            required property var modelData
                            readonly property var dev: modelData
                            readonly property bool busy: root.attemptAddress === dev.address
                            readonly property bool working: busy || dev.state === BluetoothDeviceState.Connecting || dev.pairing
                            readonly property bool known: dev.paired || dev.bonded || dev.connected
                            readonly property bool expanded: root.expandedAddress === dev.address

                            readonly property var actionList: {
                                const a = [];
                                if (dev.connected)
                                    a.push({ label: "Disconnect", kind: "disconnect" });
                                else
                                    a.push({ label: "Connect", kind: "connect" });
                                a.push({ label: "Forget", kind: "forget" });
                                a.push({ label: dev.trusted ? "Untrust" : "Trust", kind: "trust" });
                                return a;
                            }

                            width: col.width
                            height: rowCol.implicitHeight
                            radius: Settings.disableCornerRounding ? 0 : 12
                            clip: true
                            color: dev.connected
                                ? Settings.accentColor
                                : (expanded || headerArea.containsMouse)
                                    ? Qt.alpha(Settings.accentColor, 0.50)
                                    : "transparent"

                            Behavior on color {
                                ColorAnimation { duration: Settings.animationDuration }
                            }

                            Behavior on height {
                                NumberAnimation {
                                    duration: Settings.animationDuration * 1.5
                                    easing.type: Easing.OutCubic
                                }
                            }

                            ColumnLayout {
                                id: rowCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                spacing: 0

                                Item {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 52

                                    MouseArea {
                                        id: headerArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (devRow.busy) {
                                                root.cancelAttempt();
                                                return;
                                            }
                                            if (root.attemptDevice)
                                                return;
                                            if (devRow.dev.connected)
                                                root.expandedAddress = devRow.expanded ? "" : devRow.dev.address;
                                            else if (devRow.known)
                                                root.startConnect(devRow.dev);
                                            else
                                                root.startPair(devRow.dev);
                                        }
                                    }

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 10
                                        spacing: 12

                                        Text {
                                            text: root.deviceIcon(devRow.dev.icon)
                                            color: Settings.textColor
                                            font.pixelSize: 22
                                            font.family: "Material Symbols Rounded"
                                            font.features: ({"liga": true})
                                            renderType: Text.NativeRendering
                                            font.variableAxes: ({"FILL": 1, "GRAD": 200})
                                            Layout.alignment: Qt.AlignVCenter
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignVCenter
                                            spacing: 1

                                            Text {
                                                Layout.fillWidth: true
                                                text: root.displayName(devRow.dev)
                                                color: Settings.textColor
                                                font.family: Settings.fontName
                                                font.pixelSize: 14
                                                font.bold: devRow.dev.connected
                                                elide: Text.ElideRight
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: root.subtitle(devRow.dev)
                                                color: Settings.textColor
                                                opacity: 0.7
                                                font.family: Settings.fontName
                                                font.pixelSize: 11
                                                elide: Text.ElideRight
                                            }
                                        }

                                        Text {
                                            text: "progress_activity"
                                            color: Settings.textColor
                                            font.pixelSize: 20
                                            font.family: "Material Symbols Rounded"
                                            font.features: ({"liga": true})
                                            renderType: Text.NativeRendering
                                            font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                            id: rowSpinner
                                            visible: devRow.working
                                            Layout.alignment: Qt.AlignVCenter
                                        }

                                        NumberAnimation {
                                            target: rowSpinner
                                            property: "rotation"
                                            from: 0
                                            to: 360
                                            duration: 900
                                            loops: Animation.Infinite
                                            running: devRow.working
                                        }

                                        // More (forget / disconnect / trust)
                                        Rectangle {
                                            visible: devRow.known && !devRow.working
                                            Layout.preferredWidth: 30
                                            Layout.preferredHeight: 30
                                            Layout.alignment: Qt.AlignVCenter
                                            radius: Settings.disableCornerRounding ? 0 : 15
                                            color: moreArea.containsMouse
                                                ? Qt.alpha(Settings.accentColor, 0.5)
                                                : "transparent"

                                            Text {
                                                text: "more_horiz"
                                                color: Settings.textColor
                                                font.pixelSize: 20
                                                font.family: "Material Symbols Rounded"
                                                font.features: ({"liga": true})
                                                renderType: Text.NativeRendering
                                                font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                                anchors.centerIn: parent
                                            }

                                            MouseArea {
                                                id: moreArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.expandedAddress = devRow.expanded ? "" : devRow.dev.address
                                            }
                                        }
                                    }
                                }

                                // Expanded actions
                                RowLayout {
                                    visible: devRow.expanded
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 12
                                    Layout.rightMargin: 12
                                    Layout.bottomMargin: 12
                                    spacing: 8

                                    Repeater {
                                        model: devRow.actionList

                                        delegate: Rectangle {
                                            id: actionBtn
                                            required property var modelData

                                            Layout.preferredWidth: 100
                                            Layout.preferredHeight: 34
                                            radius: Settings.disableCornerRounding ? 0 : 10
                                            color: actionArea.containsMouse
                                                ? Settings.accentColor
                                                : Qt.alpha(Settings.accentColor, 0.5)

                                            Behavior on color {
                                                ColorAnimation { duration: Settings.animationDuration }
                                            }

                                            Text {
                                                anchors.centerIn: parent
                                                text: actionBtn.modelData.label
                                                color: Settings.textColor
                                                font.family: Settings.fontName
                                                font.pixelSize: 13
                                            }

                                            MouseArea {
                                                id: actionArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    const d = devRow.dev;
                                                    const k = actionBtn.modelData.kind;
                                                    if (k === "connect") {
                                                        root.startConnect(d);
                                                    } else if (k === "disconnect") {
                                                        d.disconnect();
                                                        root.expandedAddress = "";
                                                    } else if (k === "forget") {
                                                        root.forgetDevice(d);
                                                    } else {
                                                        d.trusted = !d.trusted;
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }
                    }

                    Flickable {
                        id: flick
                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true
                        contentWidth: width
                        contentHeight: col.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        visible: root.adapter !== null && root.adapterEnabled

                        Column {
                            id: col
                            width: flick.width
                            spacing: 4

                            // ── My devices ──
                            Item {
                                width: col.width
                                height: 28
                                visible: pairedRepeater.count > 0

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "My devices"
                                    color: Settings.textColor
                                    font.family: Settings.fontName
                                    font.pixelSize: 12
                                }
                            }

                            Repeater {
                                id: pairedRepeater
                                model: ScriptModel {
                                    values: root.deviceList(true)
                                }
                                delegate: devDelegate
                            }

                            // ── Available devices ──
                            Item {
                                width: col.width
                                height: 28

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Available devices:"
                                    color: Settings.textColor
                                    font.family: Settings.fontName
                                    font.pixelSize: 14
                                }

                                Text {
                                    text: "progress_activity"
                                    color: Settings.textColor
                                    font.pixelSize: 16
                                    font.family: "Material Symbols Rounded"
                                    font.features: ({"liga": true})
                                    renderType: Text.NativeRendering
                                    font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                    id: scanSpinner
                                    visible: root.discovering
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                NumberAnimation {
                                    target: scanSpinner
                                    property: "rotation"
                                    from: 0
                                    to: 360
                                    duration: 900
                                    loops: Animation.Infinite
                                    running: root.discovering
                                }
                            }

                            Repeater {
                                id: availableRepeater
                                model: ScriptModel {
                                    values: root.deviceList(false)
                                }
                                delegate: devDelegate
                            }

                            Item {
                                width: col.width
                                height: 44
                                visible: availableRepeater.count === 0

                                Text {
                                    anchors.centerIn: parent
                                    text: root.discovering ? "Searching for devices…" : "No devices found"
                                    color: Settings.textColor
                                    font.family: Settings.fontName
                                    font.pixelSize: 13
                                }
                            }
                        }
                    }

                    // Off / no adapter states
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 10
                        visible: root.adapter === null || !root.adapterEnabled

                        Text {
                            text: "bluetooth_disabled"
                            color: Settings.textColor
                            font.pixelSize: 48
                            font.family: "Material Symbols Rounded"
                            font.features: ({"liga": true})
                            renderType: Text.NativeRendering
                            font.variableAxes: ({"FILL": 0, "GRAD": 200})
                            Layout.alignment: Qt.AlignHCenter
                            opacity: 0.5
                        }

                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.adapter === null ? "No Bluetooth adapter found" : "Bluetooth is turned off"
                            color: Settings.textColor
                            opacity: 0.7
                            font.family: Settings.fontName
                            font.pixelSize: 15
                        }

                        Rectangle {
                            visible: root.adapter !== null
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 110
                            Layout.preferredHeight: 36
                            radius: Settings.disableCornerRounding ? 0 : 12
                            color: turnOnArea.containsMouse
                                ? Settings.accentColor
                                : Qt.alpha(Settings.accentColor, 0.5)

                            Text {
                                anchors.centerIn: parent
                                text: "Turn on"
                                color: Settings.textColor
                                font.family: Settings.fontName
                                font.pixelSize: 14
                            }

                            MouseArea {
                                id: turnOnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.setEnabled(true)
                            }
                        }
                    }
                }

                // ── Status line ──
                Rectangle {
                    visible: root.statusText !== ""
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    radius: Settings.disableCornerRounding ? 0 : 12
                    color: root.statusIsError
                        ? Qt.alpha(root.errorColor, 0.25)
                        : Qt.alpha(Settings.accentColor, 0.5)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: root.statusIsError ? "error" : "check_circle"
                            color: Settings.textColor
                            font.pixelSize: 18
                            font.family: "Material Symbols Rounded"
                            font.features: ({"liga": true})
                            renderType: Text.NativeRendering
                            font.variableAxes: ({"FILL": 1, "GRAD": 200})
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.statusText
                            color: Settings.textColor
                            font.family: Settings.fontName
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                    }
                }

                // ── Footer ──
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Rectangle {
                        Layout.preferredWidth: unnamedRow.implicitWidth + 24
                        Layout.preferredHeight: 34
                        radius: Settings.disableCornerRounding ? 0 : 12
                        opacity: root.adapterEnabled ? 1 : 0.4
                        color: root.showUnnamed
                            ? Settings.accentColor
                            : unnamedArea.containsMouse
                                ? Settings.accentColor
                                : Qt.alpha(Settings.accentColor, 0.5)

                        Behavior on color {
                            ColorAnimation { duration: Settings.animationDuration }
                        }

                        Row {
                            id: unnamedRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                text: "device_unknown"
                                color: Settings.textColor
                                font.pixelSize: 18
                                font.family: "Material Symbols Rounded"
                                font.features: ({"liga": true})
                                renderType: Text.NativeRendering
                                font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Show unnamed"
                                color: Settings.textColor
                                font.family: Settings.fontName
                                font.pixelSize: 13
                            }
                        }

                        MouseArea {
                            id: unnamedArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            enabled: root.adapterEnabled
                            onClicked: root.showUnnamed = !root.showUnnamed
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        visible: root.adapter !== null && root.adapterEnabled
                        text: root.adapter ? root.adapter.name : ""
                        color: Settings.textColor
                        font.family: Settings.fontName
                        font.pixelSize: 12
                    }
                }
            }
        }
}
