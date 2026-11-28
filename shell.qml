import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: shell

    property bool launcherOpen: false
    property bool powerMenuOpen: false
    property bool controlPanelOpen: false
    property bool notificationMenuOpen: false
    property bool screenshotToolOpen: false  
    property bool screenLocked: false
    property var appUsageCounts: ({})
    property color bgColor: Settings.manualBgColor 
        ? Settings.bgColor
        : Qt.alpha(Qt.darker(Settings.accentColor, 8), 0.8)

 
    function toggleLauncher() {
        controlPanelOpen = false
        powerMenuOpen = false
        screenshotToolOpen = false
        launcherOpen = !launcherOpen
    }

    function togglePowerMenu() {
        notificationMenuOpen = false
        powerMenuOpen = !powerMenuOpen
    }

    function toggleNotificationMenu() {
        powerMenuOpen = false
        notificationMenuOpen = !notificationMenuOpen
    }

    function toggleControlPanel() {
        launcherOpen = false
        screenshotToolOpen = false
        controlPanelOpen = !controlPanelOpen
    }

    function closeCenterOverlay() {
        launcherOpen = false
        controlPanelOpen = false
        screenshotToolOpen = false
    }

    function toggleScreenshotTool() {
        const next = !screenshotToolOpen
        closeCenterOverlay()
        screenshotToolOpen = next
    }

    function lockScreen() {
        screenLocked =  true
    }

    function unlockScreen() {
        screenLocked = false
    }

    IpcHandler {
        target: "LightShell"

        function toggleLauncher(): void {
            shell.toggleLauncher()
        }

        function lockScreen(): void {
            shell.lockScreen()
        }

        function toggleNotificationMenu(): void {
            shell.toggleNotificationMenu()
        }

        function toggleScreenshotTool(): void {
            shell.toggleScreenshotTool()
        }

        function toggleControlPanel(): void {
            shell.toggleControlPanel()
        }
    }

    function recordAppLaunch(appId) {
        const counts = Object.assign({}, appUsageCounts)
        counts[appId] = (counts[appId] || 0) + 1
        appUsageCounts = counts
    }

    Paper               {                   }
    Notifications       { shellState: shell }
    Bar                 { shellState: shell }
    Launcher            { shellState: shell }
    ScreenshotTool      { shellState: shell }
    VolumePopup         { shellState: shell }
    PowerPopup          { shellState: shell }
    ControlPanel        { shellState: shell }
    NotificationDrawer  { shellState: shell }
    Lockscreen          { shellState: shell }
    BluetoothMenu       { id: bluetoothMenu }
    WifiMenu            { id: wifiMenu      }
    Idle                { shellState: shell }
}
