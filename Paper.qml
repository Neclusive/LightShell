import QtQuick
import Quickshell
import Quickshell.Wayland

Scope {
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: wallpaperWin
            required property var modelData
            screen: modelData

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "quickshell-wallpaper"

            exclusionMode: ExclusionMode.Ignore
            focusable: false

            // Crossfade between wallpapers with two stacked images.
            //
            // Only one transition runs at a time (load -> fade). If the wallpaper
            // changes again meanwhile, only the *latest* request is remembered and
            // it is picked up as soon as the current fade ends, so rapid switching
            // always settles on the right wallpaper and never piles up decodes.
            Item {
                id: stage
                anchors.fill: parent

                // Decode at screen resolution instead of full file size (much faster)
                readonly property int decodeWidth: Math.ceil(
                    wallpaperWin.modelData.width * wallpaperWin.modelData.devicePixelRatio)

                property Image shown: imgA       // fully visible image
                property Image incoming: null    // image loading / fading in
                property string requested: ""    // latest wallpaper asked for
                property string showing: ""      // wallpaper currently displayed
                property string loadingPath: ""  // wallpaper being transitioned to
                property bool busy: false

                readonly property string wallpaper: Settings.wallpaper
                onWallpaperChanged: { requested = wallpaper; pump() }
                Component.onCompleted: { requested = wallpaper; pump() }

                function pump() {
                    if (busy || requested === showing || requested === "") return

                    // First wallpaper: show immediately, no fade
                    if (shown.source == "") {
                        shown.source = requested
                        shown.opacity = 1
                        showing = requested
                        return
                    }

                    busy = true
                    loadingPath = requested

                    const next = (shown === imgA) ? imgB : imgA
                    incoming = next
                    next.opacity = 0
                    shown.z = 0
                    next.z = 1
                    next.source = loadingPath

                    // Already loaded (same source / pixmap cache): no status signal fires
                    if (next.status === Image.Ready) beginFade()
                }

                function imageStatus(img) {
                    if (img !== incoming) return

                    if (img.status === Image.Ready) {
                        beginFade()
                    } else if (img.status === Image.Error) {
                        // Give up on this file so we don't retry it forever
                        showing = loadingPath
                        incoming = null
                        busy = false
                        pump()
                    }
                }

                function beginFade() {
                    if (fade.running || !incoming) return
                    fade.target = incoming
                    fade.restart()
                }

                Image {
                    id: imgA
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    asynchronous: true
                    opacity: 0
                    sourceSize.width: stage.decodeWidth
                    onStatusChanged: stage.imageStatus(imgA)
                }

                Image {
                    id: imgB
                    anchors.fill: parent
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    asynchronous: true
                    opacity: 0
                    sourceSize.width: stage.decodeWidth
                    onStatusChanged: stage.imageStatus(imgB)
                }

                NumberAnimation {
                    id: fade
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Settings.animationDuration
                    easing.type: Easing.InOutCubic

                    onFinished: {
                        stage.shown = stage.incoming
                        stage.incoming = null
                        stage.showing = stage.loadingPath
                        stage.busy = false
                        stage.pump()   // handle anything requested during the fade
                    }
                }
            }
        }
    }
}
