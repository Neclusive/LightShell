import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: island

    property var shellState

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

        WlrLayershell.namespace: "quickshell-launcher"
        WlrLayershell.exclusionMode: ExclusionMode.Normal
        WlrLayershell.keyboardFocus: island.shellState.launcherOpen
            ? WlrKeyboardFocus.Exclusive
            : WlrKeyboardFocus.None

        mask: Region {
            item: island.shellState.launcherOpen
                ? outsideClickArea
                : centerIsland
        }

        MouseArea {
            id: outsideClickArea
            anchors.fill: parent
            enabled: island.shellState.launcherOpen

            onPressed: event => {
                const point = mapToItem(centerIsland, event.x, event.y)
                const insidePanel =
                    point.x >= 0 && point.x < centerIsland.width &&
                    point.y >= 0 && point.y < centerIsland.height

                if (!insidePanel)
                    island.shellState.closeCenterOverlay()
            }
        }

        Rectangle {
            id: centerIsland

            anchors {
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
            }

            width: 420
            height: island.shellState.launcherOpen ? 660 : 0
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
                id: launcherRoot

                required property var shellState
                shellState: island.shellState
                signal closeRequested()

                anchors.fill: parent

                function fuzzyScore(text, query) {
                    const source = (text || "").toLowerCase();
                    const needle = (query || "").toLowerCase().trim();

                    if (!needle.length)
                        return 0;

                    let sourceIndex = 0;
                    let score = 0;
                    let previousIndex = -2;
                    let firstMatch = -1;

                    for (let i = 0; i < needle.length; i++) {
                        const foundIndex = source.indexOf(needle[i], sourceIndex);
                        if (foundIndex === -1)
                            return -1;

                        if (firstMatch === -1)
                            firstMatch = foundIndex;

                        score += 10;
                        if (foundIndex === previousIndex + 1)
                            score += 8;

                        score -= foundIndex;
                        previousIndex = foundIndex;
                        sourceIndex = foundIndex + 1;
                    }

                    return score - firstMatch;
                }

                function evaluateMath(query) {
                    const sanitized = query.trim();
                    if (!/^[0-9+\-*/().\s]+$/.test(sanitized))
                        return null;

                    try {
                        const result = Function(
                            `'use strict'; return (${sanitized});`
                        )();

                        if (typeof result === "number"
                                && !isNaN(result)
                                && isFinite(result)) {
                            return result;
                        }
                    } catch (e) {
                        // Ignore syntax errors during typing
                    }

                    return null;
                }

                function launchSelectedApp() {
                    const entry = filteredApps.values[appGrid.currentIndex];
                    if (!entry)
                        return;

                    if (entry.type === "calc") {
                        appSearch.text = entry.calculationResult.toString();
                        return;
                    }

                    shellState.recordAppLaunch(entry.id);
                    entry.execute();
                    closeRequested();
                    appSearch.text = "";
                }

                function focusSearch() {
                    appSearch.forceActiveFocus();
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    TextField {
                        id: appSearch

                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        placeholderText: "Search apps"
                        color: Settings.textColor
                        placeholderTextColor: Settings.textColor
                        selectByMouse: true
                        leftPadding: 46
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: Settings.fontName
                        font.pixelSize: 15

                        background: Rectangle {
                            radius: Settings.disableCornerRounding ? 0 : 14
                            color: Qt.alpha(Settings.accentColor, 0.25 )

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                text: "search"
                                color: Settings.textColor
                                font.pixelSize: 20
                                font.family: "Material Symbols Rounded"
                                font.features: ({"liga": true})
                                renderType: Text.NativeRendering
                                font.variableAxes: ({"FILL": 0, "GRAD": 200})
                            }
                        }

                        onTextChanged: {
                            appGrid.currentIndex = 0;
                        }

                        Keys.onDownPressed: event => {
                            if (appGrid.count > 0) {
                                appGrid.currentIndex = Math.min(
                                    appGrid.currentIndex + 2,
                                    appGrid.count - 1
                                );
                                event.accepted = true;
                            }
                        }

                        Keys.onUpPressed: event => {
                            if (appGrid.count > 0) {
                                appGrid.currentIndex = Math.max(
                                    appGrid.currentIndex - 2,
                                    0
                                );
                                event.accepted = true;
                            }
                        }

                        Keys.onRightPressed: event => {
                            if (appGrid.count > 0) {
                                appGrid.currentIndex = Math.min(
                                    appGrid.currentIndex + 1,
                                    appGrid.count - 1
                                );
                                event.accepted = true;
                            }
                        }

                        Keys.onLeftPressed: event => {
                            if (appGrid.count > 0) {
                                appGrid.currentIndex = Math.max(
                                    appGrid.currentIndex - 1,
                                    0
                                );
                                event.accepted = true;
                            }
                        }

                        Keys.onReturnPressed: launcherRoot.launchSelectedApp()
                        Keys.onEnterPressed: launcherRoot.launchSelectedApp()

                        Keys.onEscapePressed: {
                            launcherRoot.closeRequested();
                            appSearch.text = "";
                        }

                        Component.onCompleted: {
                            Qt.callLater(() => appSearch.forceActiveFocus());
                        }
                    }

                    ScriptModel {
                        id: filteredApps

                        values: {
                            const query = appSearch.text.trim();
                            const results = [];

                            if (query.length > 0) {
                                const calcResult =
                                    launcherRoot.evaluateMath(query);

                                if (calcResult !== null) {
                                    results.push({
                                        type: "calc",
                                        id: "calc-result",
                                        name: `= ${calcResult}`,
                                        icon: "accessories-calculator",
                                        genericName: "Calculator Result",
                                        calculationResult: calcResult
                                    });
                                }
                            }

                            const entries = [
                                ...DesktopEntries.applications.values
                            ].filter(entry => entry.name);

                            const counts = shellState.appUsageCounts || {};

                            if (query === "") {
                                const sortedApps = entries.sort((a, b) =>
                                    (counts[b.id] || 0) - (counts[a.id] || 0)
                                    || a.name.localeCompare(b.name)
                                );

                                return results.concat(sortedApps);
                            }

                            const matches = [];

                            for (const entry of entries) {
                                const searchableText = [
                                    entry.name || "",
                                    entry.genericName || "",
                                    entry.comment || "",
                                    (entry.keywords || []).join(" "),
                                    (entry.categories || []).join(" ")
                                ].join(" ");

                                const score = launcherRoot.fuzzyScore(
                                    searchableText,
                                    query
                                );

                                if (score >= 0)
                                    matches.push({ entry, score });
                            }

                            matches.sort((a, b) =>
                                b.score - a.score
                                || a.entry.name.localeCompare(b.entry.name)
                            );

                            return results.concat(
                                matches.map(match => match.entry)
                            );
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Settings.disableCornerRounding ? 0 : 16
                        color: Qt.alpha(Settings.accentColor, 0.25)

                    GridView {
                        id: appGrid

                        anchors.fill: parent
                        anchors.margins: 8
                        clip: true
                        model: filteredApps
                        cellWidth: width / 2
                        cellHeight: 54
                        currentIndex: count > 0 ? 0 : -1

                        delegate: ItemDelegate {
                            required property var modelData
                            required property int index

                            width: appGrid.cellWidth - 4
                            height: appGrid.cellHeight - 4
                            padding: 7

                            background: Rectangle {
                                radius: Settings.disableCornerRounding ? 0 : 12
                                color: appGrid.currentIndex === index
                                    ? Settings.accentColor
                                    : parent.hovered
                                        ? Qt.alpha(Settings.accentColor, 0.5)
                                        : "transparent"

                                Behavior on color {
                                    ColorAnimation { duration: Settings.animationDuration }
                                }
                            }

                            contentItem: RowLayout {
                                spacing: 8

                                IconImage {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    Layout.alignment: Qt.AlignVCenter
                                    source: Quickshell.iconPath(
                                        modelData.icon
                                            || "application-x-executable",
                                        true
                                    )
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 2

                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.name
                                        color: Settings.textColor
                                        font.family: Settings.fontName
                                        font.pixelSize: 14
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        visible: modelData.type === "calc"
                                        text: modelData.genericName || ""
                                        color: Settings.textColor
                                        opacity: 0.6
                                        font.pixelSize: 10
                                        font.family: Settings.fontName
                                        elide: Text.ElideMiddle
                                    }
                                }
                            }

                            onClicked: {
                                appGrid.currentIndex = index;
                                launcherRoot.launchSelectedApp();
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: appGrid.count === 0
                            text: "No results"
                            color: Settings.textColor
                            opacity: 0.7
                            font.family: Settings.fontName
                            font.pixelSize: 15
                        }
                    }
                    }
                }

                Component.onCompleted: {
                    Qt.callLater(() => launcherRoot.focusSearch());
                }
            }

            Connections {
                target: launcherRoot

                function onCloseRequested() {
                    island.shellState.closeCenterOverlay();
                }
            }
        }

        Connections {
            target: island.shellState

            function onLauncherOpenChanged() {
                if (island.shellState.launcherOpen)
                    Qt.callLater(() => launcherRoot.focusSearch());
            }
        }

        Connections {
            target: Hyprland

            function onFocusedMonitorChanged() {
                if (island.shellState.launcherOpen)
                    island.shellState.closeCenterOverlay();
            }
        }
    }
}
