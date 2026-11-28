import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications

Scope {
    id: root

    property var shellState // Reference to main shell state
    property var activeToasts: []

    NotificationServer {
        id: server
        actionsSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        imageSupported: true
        keepOnReload: false

        onNotification: function(notification) {
            notification.tracked = true;
            root.activeToasts.push(notification);
            root.activeToasts = root.activeToasts.slice();

            // Drop the toast as soon as the notification is closed/dismissed elsewhere
            // (e.g. Clear All in the drawer) so we never hold a destroyed object
            notification.closed.connect(function() {
                root.removeToast(notification);
            });
        }
    }

    function removeToast(notif) {
        let index = root.activeToasts.indexOf(notif);
        if (index !== -1) {
            root.activeToasts.splice(index, 1);
            root.activeToasts = root.activeToasts.slice();
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: notifWindow
            required property var modelData
            screen: modelData

            // Hide toasts if activeToasts is empty OR if the notification drawer is open
            visible: root.activeToasts.length > 0 && !(root.shellState && root.shellState.notificationMenuOpen)
            focusable: false
            color: "transparent"

            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-notifications"
            exclusionMode: ExclusionMode.Ignore

            anchors {
                bottom: true
                right: true
            }

            implicitWidth: 360
            implicitHeight: notifColumn.implicitHeight + 40

            ColumnLayout {
                id: notifColumn
                anchors.bottom: parent.bottom
                anchors.right: parent.right                
                anchors.bottomMargin: 10
                anchors.rightMargin: 10
                anchors.leftMargin: 10
                
                width: 340
                spacing: 8

                // --- Active Toast Popups (Showing up to 4 most recent) ---
                Repeater {
                    model: root.activeToasts.slice(-4)

                    delegate: Rectangle {
                        id: notifCard
                        required property var modelData
                    
                        Layout.fillWidth: true
                        implicitHeight: cardRow.implicitHeight + 24
                        radius: Settings.disableCornerRounding ? 0 : 16

                        color: Settings.bgColor
                        clip: true

                        property bool hovered: false

                        // Same translucent card tint as the rest of the theme
                        Rectangle {
                            anchors.fill: parent
                            radius: Settings.disableCornerRounding ? 0 : parent.radius
                            color: Settings.bgColor
                        }

                        NumberAnimation on opacity {
                            from: 0
                            to: 1
                            duration: 180
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: notifCard.hovered = true
                            onExited: notifCard.hovered = false
                        }
                    
                        Timer {
                            interval: Settings.notificationTimeout
                            running: Settings.notificationTimeout > 0 && !notifCard.hovered
                            repeat: false
                            onTriggered: root.removeToast(notifCard.modelData)
                        }
                    
                        RowLayout {
                            id: cardRow
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 10
                    
                            Rectangle {
                                Layout.fillHeight: true
                                Layout.preferredWidth: 4
                                color: notifCard.modelData.urgency === 2 ? "#ff4444" : Settings.accentColor
                                radius: Settings.disableCornerRounding ? 0 : 2
                            }

                            Image {
                                source: {
                                    if (notifCard.modelData.image && notifCard.modelData.image !== "") {
                                        return notifCard.modelData.image;
                                    }
                                    if (notifCard.modelData.appIcon && notifCard.modelData.appIcon !== "") {
                                        let resolved = Quickshell.iconPath(notifCard.modelData.appIcon);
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
                                id: cardContent
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 6
                    
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    
                                    Text {
                                        text: notifCard.modelData.summary || "Notification"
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
                                        radius: Settings.disableCornerRounding ? 0 : 11
                                        color: closeArea.containsMouse
                                            ? Qt.alpha(Settings.accentColor, 0.5)
                                            : "transparent"
                                        Layout.alignment: Qt.AlignVCenter
                    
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
                                            onClicked: root.removeToast(notifCard.modelData)
                                        }
                                    }
                                }
                    
                                Text {
                                    text: notifCard.modelData.body || ""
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
                                    visible: notifCard.modelData.actions.length > 0

                                    Repeater {
                                        model: notifCard.modelData.actions

                                        delegate: Rectangle {
                                            required property var modelData
                                            width: actionText.implicitWidth + 18
                                            height: 26
                                            color: actionMouse.containsMouse
                                                ? Settings.accentColor
                                                : Qt.alpha(Settings.accentColor, 0.5)
                                            radius: Settings.disableCornerRounding ? 0 : 8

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
                                                    root.removeToast(notifCard.modelData);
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