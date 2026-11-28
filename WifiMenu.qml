import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Networking

// Wi-Fi window, built on Quickshell's native NetworkManager integration (Quickshell.Networking).
//
// Usage:
//     WifiMenu { id: wifiMenu }
//     ...
//     onClicked: wifiMenu.toggle()          // or: wifiMenu.visible = true / false
FloatingWindow {
    id: root

    title: "Wi-Fi"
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

    // First Wi-Fi device NetworkManager knows about
    readonly property var wifiDevice: {
        const list = Networking.devices.values;
        for (let i = 0; i < list.length; i++) {
            if (list[i].type === DeviceType.Wifi)
                return list[i];
        }
        return null;
    }

    readonly property bool hasAdapter: wifiDevice !== null
    readonly property bool wifiOn: Networking.wifiEnabled
    readonly property bool hardwareBlocked: !Networking.wifiHardwareEnabled
    readonly property bool scanning: wifiDevice ? wifiDevice.scannerEnabled : false

    property string filterText: ""
    property string expandedName: ""
    property string retryName: ""         // known network whose saved password was rejected
    property string passwordText: ""

    // Connection attempt tracking
    property var attemptNet: null
    property bool attemptWasKnown: false
    property bool attemptUsedPsk: false

    property string statusText: ""
    property bool statusIsError: false
    readonly property color errorColor: "#ff4444"

    onExpandedNameChanged: passwordText = ""

    // Filtered + sorted networks (live Network objects, so signal/state updates reach the rows)
    readonly property var networks: {
        const d = wifiDevice;
        if (!d)
            return [];
        const list = d.networks.values;
        const q = filterText.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const n = list[i];
            if (!n.name || n.name === "")
                continue;
            if (q !== "" && n.name.toLowerCase().indexOf(q) === -1)
                continue;
            out.push(n);
        }
        out.sort((a, b) => (b.connected - a.connected)
                        || (b.known - a.known)
                        || (Math.round(b.signalStrength * 10) - Math.round(a.signalStrength * 10))
                        || a.name.localeCompare(b.name));
        return out;
    }

    // ───────────────────────── Helpers ─────────────────────────

    function isOpen(n) {
        return n.security === WifiSecurityType.Open || n.security === WifiSecurityType.Owe;
    }

    function needsPsk(n) {
        return n.security === WifiSecurityType.WpaPsk
            || n.security === WifiSecurityType.Wpa2Psk
            || n.security === WifiSecurityType.Sae;
    }

    function isEnterprise(n) {
        return n.security === WifiSecurityType.WpaEap
            || n.security === WifiSecurityType.Wpa2Eap
            || n.security === WifiSecurityType.Wpa3SuiteB192
            || n.security === WifiSecurityType.Leap;
    }

    function isWep(n) {
        return n.security === WifiSecurityType.StaticWep
            || n.security === WifiSecurityType.DynamicWep;
    }

    function isSecured(n) {
        return !isOpen(n) && n.security !== WifiSecurityType.Unknown;
    }

    function securityLabel(n) {
        if (n.security === WifiSecurityType.Open) return "Open";
        if (n.security === WifiSecurityType.Owe) return "Open (encrypted)";
        if (n.security === WifiSecurityType.WpaPsk) return "WPA";
        if (n.security === WifiSecurityType.Wpa2Psk) return "WPA2";
        if (n.security === WifiSecurityType.Sae) return "WPA3";
        if (isEnterprise(n)) return "Enterprise";
        if (isWep(n)) return "WEP";
        return "Secured";
    }

    function signalIcon(s) {
        if (s >= 0.75) return "wifi";
        if (s >= 0.5) return "wifi_2_bar";
        return "wifi_1_bar";
    }

    function rowSubtitle(n) {
        if (n.connected) return "Connected";
        if (n.stateChanging) return "Connecting…";
        if (n.known) return "Saved";
        return securityLabel(n);
    }

    function setStatus(text, isError) {
        statusText = text;
        statusIsError = isError;
        statusClearTimer.restart();
    }

    // ───────────────────────── Actions ─────────────────────────

    function setWifi(on) {
        Networking.wifiEnabled = on;
        if (!on)
            expandedName = "";
    }

    function toggleScan() {
        if (wifiDevice)
            wifiDevice.scannerEnabled = !wifiDevice.scannerEnabled;
    }

    function connectTo(net, psk) {
        statusText = "";
        retryName = "";
        attemptNet = net;
        attemptWasKnown = net.known;
        attemptUsedPsk = psk !== "";
        attemptTimer.restart();

        if (psk !== "")
            net.connectWithPsk(psk);
        else
            net.connect();
    }

    function attemptSucceeded() {
        const name = attemptNet ? attemptNet.name : "";
        attemptTimer.stop();
        attemptNet = null;
        expandedName = "";
        setStatus("Connected to " + name, false);
    }

    function attemptFailed(reason) {
        const net = attemptNet;
        const name = net ? net.name : "";
        attemptTimer.stop();
        attemptNet = null;

        if (reason === ConnectionFailReason.NoSecrets) {
            expandedName = name;
            if (attemptUsedPsk) {
                setStatus("Incorrect password", true);
                // Don't leave a profile with a bad password behind
                if (!attemptWasKnown && net) {
                    try { net.forget(); } catch (e) {}
                }
            } else {
                setStatus("Password required", false);
            }
            if (attemptWasKnown)
                retryName = name;
        } else {
            setStatus("Couldn't connect to " + name, true);
        }
    }

    function forgetNetwork(net) {
        const name = net.name;
        expandedName = "";
        net.forget();
        setStatus("Forgot " + name, false);
    }

    // ───────────────────────── Window lifecycle ─────────────────────────

    onVisibleChanged: {
        if (visible) {
            filterText = "";
            searchField.text = "";
            expandedName = "";
            retryName = "";
            statusText = "";
            if (wifiDevice)
                wifiDevice.scannerEnabled = true;
            focusTimer.restart();
        } else {
            // Don't keep scanning in the background
            if (wifiDevice)
                wifiDevice.scannerEnabled = false;
        }
    }

    // If the Wi-Fi device shows up / changes while the window is open, start scanning on it
    onWifiDeviceChanged: {
        if (visible && wifiDevice)
            wifiDevice.scannerEnabled = true;
    }

    Timer {
        id: focusTimer
        interval: 60
        onTriggered: searchField.forceActiveFocus()
    }

    Timer {
        id: statusClearTimer
        interval: 6000
        onTriggered: root.statusText = ""
    }

    Timer {
        id: attemptTimer
        interval: 25000
        onTriggered: {
            const name = root.attemptNet ? root.attemptNet.name : "";
            root.attemptNet = null;
            root.setStatus("Connection to " + name + " timed out", true);
        }
    }

    Connections {
        target: root.attemptNet
        ignoreUnknownSignals: true

        function onConnectionFailed(reason) {
            root.attemptFailed(reason);
        }

        function onConnectedChanged() {
            if (root.attemptNet && root.attemptNet.connected)
                root.attemptSucceeded();
        }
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
                    text: root.wifiOn ? "wifi" : "wifi_off"
                    color: Settings.textColor
                    font.pixelSize: 24
                    font.family: "Material Symbols Rounded"
                    font.features: ({"liga": true})
                    renderType: Text.NativeRendering
                    font.variableAxes: ({"FILL": 1, "GRAD": 200})
                    Layout.alignment: Qt.AlignVCenter
                }

                Text {
                    text: "Wi-Fi"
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
                    radius: Settings.disableCornerRounding ? 0 :12
                    opacity: (root.wifiOn && root.hasAdapter) ? 1 : 0
                    color: root.scanning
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
                        enabled: root.wifiOn && root.hasAdapter
                        onClicked: root.toggleScan()
                    }
                }

                // On / off switch
                Rectangle {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 28
                    radius: Settings.disableCornerRounding ? 0 :14
                    opacity: (root.hasAdapter && !root.hardwareBlocked) ? 1 : 0
                    color: root.wifiOn
                        ? Settings.accentColor
                        : Qt.alpha(Settings.accentColor, 0.2)

                    Behavior on color {
                        ColorAnimation { duration: Settings.animationDuration }
                    }

                    Rectangle {
                        width: 22
                        height: 22
                        radius: Settings.disableCornerRounding ? 0 :11
                        anchors.verticalCenter: parent.verticalCenter
                        x: root.wifiOn ? parent.width - width - 3 : 3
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
                        enabled: root.hasAdapter && !root.hardwareBlocked
                        onClicked: root.setWifi(!root.wifiOn)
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
                placeholderText: "Search networks"
                color: Settings.textColor
                placeholderTextColor: Qt.alpha(Settings.textColor, 0.6)
                selectByMouse: true
                leftPadding: 42
                verticalAlignment: TextInput.AlignVCenter
                font.family: Settings.fontName
                font.pixelSize: 14
                enabled: root.wifiOn && root.hasAdapter

                onTextChanged: root.filterText = text

                Keys.onEscapePressed: {
                    if (text !== "")
                        text = "";
                    else
                        root.visible = false;
                }

                background: Rectangle {
                    radius: Settings.disableCornerRounding ? 0 :14
                    color: Qt.alpha(Settings.accentColor, 0.5)
                    border.width: searchField.activeFocus ? 2 : 0
                    border.color: Settings.accentColor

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

            // ── Network list ──
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Settings.disableCornerRounding ? 0 :16
                color: Qt.alpha(Settings.accentColor, 0.2)

                ListView {
                    id: netList
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    visible: root.wifiOn && root.hasAdapter
                    model: ScriptModel {
                        values: root.networks
                    }

                    delegate: Rectangle {
                        id: netRow

                        required property var modelData
                        readonly property var net: modelData
                        readonly property bool expanded: root.expandedName === net.name
                        readonly property bool askPassword: root.needsPsk(net) && !net.connected
                                                            && (!net.known || root.retryName === net.name)
                        property bool showPw: false

                        readonly property var actionList: {
                            const a = [];
                            if (net.connected)
                                a.push({ label: "Disconnect", kind: "disconnect", width: 100 });
                            else
                                a.push({ label: "Connect", kind: "connect", width: 100 });
                            if (net.known && root.needsPsk(net) && !net.connected)
                                a.push({ label: "Change password", kind: "password", width: 140 });
                            if (net.known)
                                a.push({ label: "Forget", kind: "forget", width: 100 });
                            return a;
                        }

                        width: netList.width
                        height: rowCol.implicitHeight
                        radius: Settings.disableCornerRounding ? 0 :12
                        clip: true
                        color: net.connected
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

                            // Header
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 52

                                MouseArea {
                                    id: headerArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        const n = netRow.net;
                                        if (n.stateChanging)
                                            return;
                                        if (n.connected)
                                            root.expandedName = netRow.expanded ? "" : n.name;
                                        else if (n.known || root.isOpen(n) || n.security === WifiSecurityType.Unknown)
                                            root.connectTo(n, "");
                                        else
                                            root.expandedName = netRow.expanded ? "" : n.name;
                                    }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 10
                                    spacing: 12

                                    Text {
                                        text: root.signalIcon(netRow.net.signalStrength)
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
                                            text: netRow.net.name
                                            color: Settings.textColor
                                            font.family: Settings.fontName
                                            font.pixelSize: 14
                                            font.bold: netRow.net.connected
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: root.rowSubtitle(netRow.net)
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
                                        visible: netRow.net.stateChanging
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    NumberAnimation {
                                        target: rowSpinner
                                        property: "rotation"
                                        from: 0
                                        to: 360
                                        duration: 900
                                        loops: Animation.Infinite
                                        running: netRow.net.stateChanging
                                    }

                                    Text {
                                        text: "lock"
                                        color: Settings.textColor
                                        font.pixelSize: 16
                                        font.family: "Material Symbols Rounded"
                                        font.features: ({"liga": true})
                                        renderType: Text.NativeRendering
                                        font.variableAxes: ({"FILL": 1, "GRAD": 200})
                                        visible: root.isSecured(netRow.net) && !netRow.net.stateChanging
                                        opacity: 0.8
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    // More (forget / disconnect / change password)
                                    Rectangle {
                                        visible: (netRow.net.known || netRow.net.connected) && !netRow.net.stateChanging
                                        Layout.preferredWidth: 30
                                        Layout.preferredHeight: 30
                                        Layout.alignment: Qt.AlignVCenter
                                        radius: Settings.disableCornerRounding ? 0 :15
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
                                            onClicked: root.expandedName = netRow.expanded ? "" : netRow.net.name
                                        }
                                    }
                                }
                            }

                            // Expanded area
                            ColumnLayout {
                                visible: netRow.expanded
                                Layout.fillWidth: true
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                Layout.bottomMargin: 12
                                spacing: 8

                                // Password entry
                                RowLayout {
                                    visible: netRow.askPassword
                                    Layout.fillWidth: true
                                    spacing: 8

                                    TextField {
                                        id: pwField
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 38
                                        placeholderText: "Password"
                                        color: Settings.textColor
                                        placeholderTextColor: Qt.alpha(Settings.textColor, 0.6)
                                        echoMode: netRow.showPw ? TextInput.Normal : TextInput.Password
                                        selectByMouse: true
                                        rightPadding: 40
                                        verticalAlignment: TextInput.AlignVCenter
                                        font.family: Settings.fontName
                                        font.pixelSize: 14

                                        Component.onCompleted: text = root.passwordText
                                        onTextChanged: root.passwordText = text
                                        onVisibleChanged: {
                                            if (visible)
                                                forceActiveFocus();
                                        }

                                        Keys.onReturnPressed: {
                                            if (text.length > 0)
                                                root.connectTo(netRow.net, text);
                                        }
                                        Keys.onEnterPressed: {
                                            if (text.length > 0)
                                                root.connectTo(netRow.net, text);
                                        }
                                        Keys.onEscapePressed: root.expandedName = ""

                                        background: Rectangle {
                                            radius: Settings.disableCornerRounding ? 0 :10
                                            color: Qt.alpha(Settings.accentColor, 0.5)
                                            border.width: pwField.activeFocus ? 2 : 0
                                            border.color: Settings.accentColor
                                        }

                                        // Show / hide password
                                        Item {
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.bottom: parent.bottom
                                            width: 38

                                            Text {
                                                text: netRow.showPw ? "visibility_off" : "visibility"
                                                color: Settings.textColor
                                                font.pixelSize: 20
                                                font.family: "Material Symbols Rounded"
                                                font.features: ({"liga": true})
                                                renderType: Text.NativeRendering
                                                font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                                anchors.centerIn: parent
                                                opacity: 0.8
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: netRow.showPw = !netRow.showPw
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 88
                                        Layout.preferredHeight: 38
                                        radius: Settings.disableCornerRounding ? 0 :10
                                        opacity: pwField.text.length > 0 ? 1 : 0.5
                                        color: pwConnectArea.containsMouse
                                            ? Settings.accentColor
                                            : Qt.alpha(Settings.accentColor, 0.5)

                                        Behavior on color {
                                            ColorAnimation { duration: Settings.animationDuration }
                                        }

                                        Text {
                                            anchors.centerIn: parent
                                            text: "Connect"
                                            color: Settings.textColor
                                            font.family: Settings.fontName
                                            font.pixelSize: 13
                                        }

                                        MouseArea {
                                            id: pwConnectArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            enabled: pwField.text.length > 0
                                            onClicked: root.connectTo(netRow.net, pwField.text)
                                        }
                                    }
                                }

                                // Networks that can't be set up with a plain password
                                Text {
                                    visible: (root.isEnterprise(netRow.net) || root.isWep(netRow.net)) && !netRow.net.known
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: root.isEnterprise(netRow.net)
                                        ? "This is an enterprise (802.1X) network. Add it first with nm-connection-editor, then it will show up as saved here."
                                        : "WEP networks can't be set up from here. Add it first with nm-connection-editor."
                                    color: Settings.textColor
                                    opacity: 0.8
                                    font.family: Settings.fontName
                                    font.pixelSize: 12
                                }

                                // Actions for saved / connected networks
                                RowLayout {
                                    visible: netRow.net.known || netRow.net.connected
                                    Layout.fillWidth: true
                                    spacing: 8

                                    Repeater {
                                        model: netRow.actionList

                                        delegate: Rectangle {
                                            id: actionBtn
                                            required property var modelData

                                            Layout.preferredWidth: modelData.width
                                            Layout.preferredHeight: 34
                                            radius: Settings.disableCornerRounding ? 0 :10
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
                                                    const n = netRow.net;
                                                    const k = actionBtn.modelData.kind;
                                                    if (k === "connect") {
                                                        root.connectTo(n, "");
                                                    } else if (k === "disconnect") {
                                                        n.disconnect();
                                                        root.expandedName = "";
                                                    } else if (k === "password") {
                                                        root.retryName = n.name;
                                                    } else {
                                                        root.forgetNetwork(n);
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
                }

                // Empty / off / blocked / no adapter states
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    visible: !root.hasAdapter || !root.wifiOn || netList.count === 0

                    Text {
                        text: (root.hasAdapter && root.wifiOn) ? "wifi_find" : "wifi_off"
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
                        text: !root.hasAdapter ? "No Wi-Fi adapter found"
                            : root.hardwareBlocked ? "Wi-Fi is blocked by a hardware switch"
                            : !root.wifiOn ? "Wi-Fi is turned off"
                            : root.scanning ? "Searching for networks…"
                            : root.filterText !== "" ? "No matching networks"
                            : "No networks found"
                        color: Settings.textColor
                        opacity: 0.7
                        font.family: Settings.fontName
                        font.pixelSize: 15
                    }

                    Rectangle {
                        visible: root.hasAdapter && !root.wifiOn && !root.hardwareBlocked
                        Layout.alignment: Qt.AlignHCenter
                        Layout.preferredWidth: 110
                        Layout.preferredHeight: 36
                        radius: Settings.disableCornerRounding ? 0 :12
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
                            onClicked: root.setWifi(true)
                        }
                    }
                }
            }

            // ── Status line ──
            Rectangle {
                visible: root.statusText !== ""
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                radius: Settings.disableCornerRounding ? 0 :12
                color: root.statusIsError
                    ? Qt.alpha(root.errorColor, 0.25)
                    : Qt.alpha(Settings.accnetColor, 0.5)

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

                Text {
                    visible: root.wifiOn && root.hasAdapter
                    text: root.scanning ? "Scanning" : "Scan paused"
                    color: Settings.textColor
                    opacity: 0.6
                    font.family: Settings.fontName
                    font.pixelSize: 12
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: root.wifiOn && root.hasAdapter
                    text: root.networks.length + (root.networks.length === 1 ? " network" : " networks")
                        + (root.wifiDevice ? " · " + root.wifiDevice.name : "")
                    color: Settings.textColor
                    opacity: 0.6
                    font.family: Settings.fontName
                    font.pixelSize: 12
                }
            }
        }
    }
}
