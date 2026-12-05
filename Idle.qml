import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

Scope {
    id: root

    property var shellState

    readonly property string dpmsOffCommand: "hl.dsp.dpms({ action = 'off' })"
    readonly property string dpmsOnCommand: "hl.dsp.dpms({ action = 'on' })"

    function ensureLocked() {
        if (shellState && !shellState.screenLocked)
            shellState.lockScreen()
    }

    // --- Screens off / on ---
    IdleMonitor {
        timeout: Settings.screenOffTime
        enabled: Settings.screenOffTime > 0
        respectInhibitors: screenLocked ? false : true

        onIsIdleChanged: Hyprland.dispatch(
            isIdle ? root.dpmsOffCommand : root.dpmsOnCommand)
    }

    // --- Lock ---
    IdleMonitor {
        timeout: Settings.lockScreenTime
        enabled: Settings.lockScreenTime > 0
        respectInhibitors: true

        onIsIdleChanged: {
            if (isIdle) root.ensureLocked()
        }
    }

    // --- Suspend ---
    IdleMonitor {
        timeout: Settings.suspendTime
        enabled: Settings.suspendTime > 0
        respectInhibitors: true

        onIsIdleChanged: {
            if (isIdle) {
                // Lock first so the session is already locked when it resumes,
                // then give the lock surface a moment to appear.
                root.ensureLocked()
                suspendDelay.restart()
            } else {
                // Activity during the grace period cancels the suspend
                suspendDelay.stop()
            }
        }
    }

    Timer {
        id: suspendDelay
        interval: 2000
        onTriggered: suspendProc.running = true
    }

    Process {
        id: suspendProc
        command: ["systemctl", "suspend"]
    }
}
