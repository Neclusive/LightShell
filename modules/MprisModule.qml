import QtQuick
import QtQuick.Controls
import Quickshell.Services.Mpris

Rectangle {
    id: root
    
    signal openPlayerWindow()

    readonly property var activePlayer: {
        let players = Mpris.players?.values ?? [];
        return players.length > 0 ? players[0] : null;
    }
    
    readonly property bool hasMedia: activePlayer !== null

    implicitWidth: hasMedia ? (contentRow.implicitWidth + 16) : 0
    implicitHeight: 20
    width: implicitWidth
    height: implicitHeight
    radius: Settings.disableCornerRounding ? 0 : height / 2
    color: Qt.alpha(Settings.accentColor, 0.5)
    anchors.verticalCenter: parent.verticalCenter
    clip: true

    Behavior on implicitWidth {
        NumberAnimation { duration: Settings.animationDuration; easing.type: Easing.OutQuad }
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: 4

        // 1. Play / Pause Button
        Item {
            width: 24
            height: root.height

            Text {
                anchors.centerIn: parent
                text: root.activePlayer && root.activePlayer.isPlaying ? "pause" : "play_arrow"
                color: playArea.containsMouse ? Settings.accentColor : Settings.textColor
                font.pixelSize: 20
                font.family: "Material Symbols Rounded"
                font.features: {"liga": true}
                font.variableAxes: ({ "FILL": 1})
                renderType: Text.NativeRendering
            }

            MouseArea {
                id: playArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    let p = root.activePlayer;
                    if (p) p.togglePlaying();
                }
            }
        }

        // 2. Song Title & Hover Progress Bar Section
        Item {
            id: centerContainer
            width: Math.min(titleText.implicitWidth, 250)
            height: root.height
            
            HoverHandler {
                id: hoverHandler
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openPlayerWindow()
            }

            // Default state: Song Title Only
            Text {
                id: titleText
                anchors.centerIn: parent
                width: parent.width 
                text: root.activePlayer?.trackTitle ?? ""
                color: Settings.textColor
                font.pixelSize: 14
                font.family: Settings.fontName
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                opacity: hoverHandler.hovered ? 0.0 : 1.0
                Behavior on opacity { NumberAnimation { duration: Settings.animationDuration } }
            }

            // Hover state: Thicker, Vertically Centered Progress Bar
            Item {
                anchors.fill: parent
                opacity: hoverHandler.hovered ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: Settings.animationDuration } }

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: 8
                    color: Qt.alpha(Settings.accentColor, 0.5)
                    radius: Settings.disableCornerRounding ? 0 : 4

                    Rectangle {
                        readonly property real prog: root.activePlayer && root.activePlayer.length > 0 
                            ? (root.activePlayer.position / root.activePlayer.length) 
                            : 0
                        width: parent.width * Math.max(0, Math.min(1, prog))
                        height: parent.height
                        color: Settings.accentColor
                        radius: Settings.disableCornerRounding ? 0 : 4
                    }
                }
            }
        }

        // 3. Skip / Next Buttons (< >)
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0

            // Previous Button
            Item {
                width: 18
                height: root.height

                Text {
                    anchors.centerIn: parent
                    text: "skip_previous"
                    color: prevArea.containsMouse ? Settings.accentColor : Settings.textColor
                    font.pixelSize: 20
                    font.family: "Material Symbols Rounded"
                    font.features: {"liga": true}
                    font.variableAxes: ({ "FILL": 1})
                    renderType: Text.NativeRendering
                }

                MouseArea {
                    id: prevArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        let p = root.activePlayer;
                        if (p && p.canGoPrevious) p.previous();
                    }
                }
            }

            // Next Button
            Item {
                width: 18
                height: root.height

                Text {
                    anchors.centerIn: parent
                    text: "skip_next"
                    color: nextArea.containsMouse ? Settings.accentColor : Settings.textColor
                    font.pixelSize: 20
                    font.family: "Material Symbols Rounded"
                    font.features: {"liga": true}
                    font.variableAxes: ({ "FILL": 1})
                    renderType: Text.NativeRendering
                }

                MouseArea {
                    id: nextArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        let p = root.activePlayer;
                        if (p && p.canGoNext) p.next();
                    }
                }
            }
        }
    }
}