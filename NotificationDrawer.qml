import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications

PanelWindow {
    id: popup

    property var shellState

    // True while "Clear all" is running its staggered sweep
    property bool clearing: false

    NotificationServer {
        id: server
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        keepOnReload: false

        onNotification: function(notification) {
            notification.tracked = true;
        }
    }

    // Clear-all sweep. Every tick it starts the slide-out animation on ONE visible
    // card (top to bottom). A card only calls dismiss() after its animation has
    // finished, so notifications are never destroyed in a burst while the UI is
    // still reading from them. Off-screen cards (which have no delegate to animate)
    // are dismissed a few at a time.
    Timer {
        id: clearTimer
        interval: Settings.animationDuration
        repeat: true
        running: popup.clearing

        onTriggered: {
            const list = Array.from(server.trackedNotifications.values);
            const total = list.length;

            if (total === 0) {
                popup.clearing = false;
                return;
            }

            let offscreenBudget = 3;

            // The list shows newest first, so index i maps to list[total - 1 - i]
            for (let i = 0; i < total; i++) {
                const item = notifListView.itemAtIndex(i);

                if (item) {
                    if (!item.leaving) {
                        item.leaving = true;
                        return;
                    }
                } else {
                    if (offscreenBudget-- <= 0)
                        return;
                    list[total - 1 - i].dismiss();
                }
            }
        }
    }

    anchors {
        bottom: true
        top: true
        left: true
        right: true
    }
    color: "transparent"

    WlrLayershell.namespace: "quickshell-notification-drawer"

    exclusionMode: ExclusionMode.Normal

    WlrLayershell.keyboardFocus: popup.shellState.notificationMenuOpen
        ? WlrKeyboardFocus.Exclusive
        : WlrKeyboardFocus.None

    mask: Region {
        item: popup.shellState.notificationMenuOpen ? outsideClickArea : osd
    }

    MouseArea {
        id: outsideClickArea
        anchors.fill: parent
        enabled: popup.shellState.notificationMenuOpen
        z: 0
        onPressed: popup.shellState.toggleNotificationMenu()
    }

    Process {
        id: sysProc
    }

    Item {
        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: {
            popup.shellState.toggleNotificationMenu()
        }
    }

    Rectangle {
        id: osd

        anchors {
            top: parent.top
            bottom: parent.bottom
            right: parent.right
            topMargin: 12
            bottomMargin: 12
        }

        width: popup.shellState.notificationMenuOpen ? 380 : 0
        bottomLeftRadius: 22
        topLeftRadius: 22
        color: Settings.bgColor
        clip: true

        Behavior on width {
            NumberAnimation {
                duration: Settings.animationDuration
                easing.type: Easing.OutCubic
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            // --- Header: Title & Clear All ---
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: headerRow.implicitHeight + 24
                radius: 18
                color: Settings.surfaceColor

                RowLayout {
                    id: headerRow
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    Text {
                        text: "notifications"
                        color: Settings.textColor
                        font.pixelSize: 22
                        font.family: "Material Symbols Rounded"
                        font.features: ({"liga": true})
                        renderType: Text.NativeRendering
                        font.variableAxes: ({"FILL": 1, "GRAD": 200})
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Text {
                        text: "Notifications"
                        color: Settings.textColor
                        font.family: Settings.fontName
                        font.pixelSize: 16
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Rectangle {
                        visible: server.trackedNotifications.values.length > 0
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: countText.implicitWidth + 14
                        implicitHeight: 20
                        radius: 10
                        color: Settings.hoverColor

                        Text {
                            id: countText
                            anchors.centerIn: parent
                            text: server.trackedNotifications.values.length
                            color: Settings.textColor
                            font.family: Settings.fontName
                            font.pixelSize: 12
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        id: clearButton
                        visible: server.trackedNotifications.values.length > 0
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: clearRow.implicitWidth + 24
                        implicitHeight: 32
                        radius: 10
                        opacity: popup.clearing ? 0.5 : 1
                        color: clearHover.containsMouse && !popup.clearing
                            ? Settings.accentColor
                            : Settings.hoverColor

                        Behavior on color {
                            ColorAnimation { duration: Settings.animationDuration }
                        }

                        Row {
                            id: clearRow
                            anchors.centerIn: parent
                            spacing: 6

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "clear_all"
                                color: Settings.textColor
                                font.pixelSize: 18
                                font.family: "Material Symbols Rounded"
                                font.features: ({"liga": true})
                                renderType: Text.NativeRendering
                                font.variableAxes: ({"FILL": 0, "GRAD": 200})
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Clear all"
                                color: Settings.textColor
                                font.family: Settings.fontName
                                font.pixelSize: 13
                            }
                        }

                        MouseArea {
                            id: clearHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!popup.clearing)
                                    popup.clearing = true;
                            }
                        }
                    }
                }
            }

            // --- Notification list ---
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 18
                color: Settings.surfaceColor

                // Empty state
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 8
                    visible: notifListView.count === 0

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "notifications_off"
                        color: Settings.textColor
                        opacity: 0.5
                        font.pixelSize: 48
                        font.family: "Material Symbols Rounded"
                        font.features: ({"liga": true})
                        renderType: Text.NativeRendering
                        font.variableAxes: ({"FILL": 0, "GRAD": 200})
                    }

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "No Notifications"
                        color: Settings.textColor
                        opacity: 0.7
                        font.family: Settings.fontName
                        font.pixelSize: 15
                    }
                }

                // ScriptModel updates incrementally (by object identity), so removing one
                // notification removes one row instead of rebuilding the whole list.
                ScriptModel {
                    id: notifModel
                    values: server.trackedNotifications.values.slice().reverse()
                }

                ListView {
                    id: notifListView
                    anchors.fill: parent
                    anchors.margins: 8
                    clip: true
                    spacing: 8
                    model: notifModel
                    boundsBehavior: Flickable.StopAtBounds

                    add: Transition {
                        NumberAnimation {
                            property: "opacity"
                            from: 0
                            to: 1
                            duration: 180
                        }
                    }

                    displaced: Transition {
                        NumberAnimation {
                            properties: "y"
                            duration: 200
                            easing.type: Easing.OutCubic
                        }
                    }

                    delegate: Rectangle {
                        id: historyCard
                        required property var modelData

                        // Set to true to play the slide-out; dismiss() is called when it ends
                        property bool leaving: false
                        property real slideX: 0

                        width: notifListView.width
                        implicitHeight: historyCardRow.implicitHeight + 24
                        radius: 16
                        color: Settings.surfaceColor
                        clip: true

                        transform: Translate { x: historyCard.slideX }

                        onLeavingChanged: {
                            if (leaving)
                                leaveAnim.start();
                        }

                        SequentialAnimation {
                            id: leaveAnim

                            ParallelAnimation {
                                NumberAnimation {
                                    target: historyCard
                                    property: "slideX"
                                    to: notifListView.width + 20
                                    duration: 260
                                    easing.type: Easing.InCubic
                                }
                                NumberAnimation {
                                    target: historyCard
                                    property: "opacity"
                                    to: 0
                                    duration: 260
                                }
                            }

                            ScriptAction {
                                script: {
                                    if (historyCard.modelData)
                                        historyCard.modelData.dismiss();
                                }
                            }
                        }

                        RowLayout {
                            id: historyCardRow
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10

                            Rectangle {
                                Layout.fillHeight: true
                                Layout.preferredWidth: 4
                                color: historyCard.modelData.urgency === 2 ? Settings.errorColor : Settings.accentColor
                                radius: 2
                            }

                            Image {
                                source: {
                                    if (historyCard.modelData.image && historyCard.modelData.image !== "") {
                                        return historyCard.modelData.image;
                                    }
                                    if (historyCard.modelData.appIcon && historyCard.modelData.appIcon !== "") {
                                        let resolved = Quickshell.iconPath(historyCard.modelData.appIcon);
                                        return resolved !== "" ? resolved : "";
                                    }
                                    return "";
                                }
                                visible: source != ""
                                Layout.preferredWidth: visible ? 36 : 0
                                Layout.preferredHeight: visible ? 36 : 0
                                Layout.alignment: Qt.AlignTop
                                fillMode: Image.PreserveAspectFit
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true

                                    Text {
                                        text: historyCard.modelData.summary || "Notification"
                                        color: Settings.textColor
                                        font.family: Settings.fontName
                                        font.bold: true
                                        font.pixelSize: 14
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        radius: 11
                                        color: closeArea.containsMouse
                                            ? Settings.hoverColor
                                            : "transparent"

                                        Text {
                                            anchors.centerIn: parent
                                            text: "close"
                                            color: Settings.textColor
                                            font.pixelSize: 16
                                            font.family: "Material Symbols Rounded"
                                            font.features: ({"liga": true})
                                            renderType: Text.NativeRendering
                                            font.variableAxes: ({"FILL": 0, "GRAD": 200})
                                        }

                                        MouseArea {
                                            id: closeArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: historyCard.leaving = true
                                        }
                                    }
                                }

                                Text {
                                    text: historyCard.modelData.body || ""
                                    color: Settings.textColor
                                    opacity: 0.8
                                    font.family: Settings.fontName
                                    font.pixelSize: 12
                                    textFormat: Text.StyledText
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                    visible: text !== ""
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    visible: historyCard.modelData.actions.length > 0

                                    Repeater {
                                        model: historyCard.modelData.actions

                                        delegate: Rectangle {
                                            required property var modelData
                                            width: actionText.implicitWidth + 18
                                            height: 26
                                            radius: 8
                                            color: actionMouse.containsMouse
                                                ? Settings.accentColor
                                                : Settings.hoverColor

                                            Behavior on color {
                                                ColorAnimation { duration: Settings.animationDuration }
                                            }

                                            Text {
                                                id: actionText
                                                anchors.centerIn: parent
                                                text: modelData.text
                                                color: Settings.textColor
                                                font.pixelSize: 11
                                                font.family: Settings.fontName
                                            }

                                            MouseArea {
                                                id: actionMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    modelData.invoke();
                                                    historyCard.leaving = true;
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
        }
    }
}
