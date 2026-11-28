pragma Singleton
import QtQuick
QtObject {

    // --- Theme & Colors ---
    property color accentColor: "#6c95e5"
    property color textColor: "#fff"
    // Set this as "Qt.darker(accentColor, 5)" to automatically derive color from accent
    property color bgColor: Qt.darker(accentColor, 5)

    // --- General ---
    property int workspacesCount: 10
    property int animationDuration: 100
    property string wallpaper: ""
    property string backgroundsDirectory: "/home/zlight/Pictures/Wallpapers"
    property string screenshotsDirectory: "/home/zlight/Pictures/Screenshots"
    property string fontName: "Adwaita"
    property bool showBatteryPercentage: true
    property bool showLauncherIcon: true
    property bool islandMode: true
    property bool disableCornerRounding: false

    // --- Clock Settings ---
    property string timeFormat: "h:mm AP"
    property string dateFormat: "dddd, MMM d"
    property bool boldClock: false

    // --- Notification Settings ---
    property int notificationBorderRadius: 10
    property int notificationTimeout: 5000 

    // --- Idle Times ---
    property int lockScreenTime: 300
    property int screenOffTime: 180
    property int suspendTime: 3600
}
