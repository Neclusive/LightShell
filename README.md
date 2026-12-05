# LightShell

A custom desktop shell for [Hyprland](https://hypr.land), written entirely in [Quickshell](https://quickshell.org) with minimal dependencies.


![Bar](images/bar.png)
![Island Style Bar](images/islandBar.png)
![Control Panel](images/controlPanel.png)
![Launcher](images/launcher.png)
![Power Menu](images/powerMenu.png)


## Features

| Component | What it does |
| --- | --- |
| **Bar** | Left/center/right islands: launcher button, Hyprland workspaces; clock; media controls, volume, bluetooth, network, notifications, battery, control panel and power indicatiors. |
| **Launcher** | Fuzzy search desktop entries, with most used at the top. Simple, built-in calculator. |
| **Control panel** | Tabbed quick settings: **Overview** (Wi-Fi, Bluetooth, Screenshot and Dark Mode tiles, brightness, volume, media, battery shown if installed), **Performance** (live CPU, memory and storage), and **Wallpaper** (thumbnail picker). |
| **Notifications** | Toast popups and a notification drawer. |
| **Lock screen** | Session lock (`ext-session-lock`) with PAM authentication. |
| **Volume popup** | On-screen volume slider driven by PipeWire. |
| **Power menu** | Lock, sleep, log out, restart and shut down. |
| **Wi-Fi and Bluetooth windows** | Windows built on Quickshell's native NetworkManager and BlueZ integrations: scan, connect, forget, pair. |
| **Wallpaper** | Background layer that fades on wallpaper change. The chosen wallpaper is remembered across restarts. |
| **Screenshot tool** | Region, window and full-screen capture with an optional delay. |
| **Idle manager** | Turns screens off, locks, and suspends after configurable idle times. |
| **Settings editor** | Standalone window that edits `Settings.qml` for you. |

## Requirements

**Required**

- [Quickshell](https://quickshell.org), built with the Wayland, Hyprland, PipeWire, UPower, Bluetooth,
  Networking, MPRIS, Notifications and PAM modules.
- **Hyprland 0.55 or newer.** The shell uses the Lua dispatcher syntax (`hl.dsp.*`) for workspace
  switching, log out and screen power. On an older Hyprland you will need to change those calls.
- PipeWire, UPower, BlueZ and NetworkManager running as system services.
- systemd (suspend, hibernate, reboot and power off go through `systemctl`).
- A PAM service named `login` (present on practically every distro).
- Fonts: **Material Symbols Rounded** (all icons).

Most of these will already be installed on a hyprland system except for Material Symbols.
If they are not, install with: ```sudo pacman -S quickshell hyprland pipewire upower bluez networkmanager material-symbols-variable```

**Optional**

| Tool | Used for |
| --- | --- |
| `brightnessctl` | The brightness slider in the control panel. It is hidden if the tool isn't installed. |
| `gsettings` | The Dark Mode tile (sets `org.gnome.desktop.interface color-scheme`). |

Install with: ```sudo pacman -S brightnessctl gsettings```

The screenshot tool, wallpaper picker, idle manager and settings editor need no extra programs.
Screenshots are captured and cropped inside Quickshell itself.

## Installation

```sh
mkdir -p ~/.config/quickshell
git clone "https://github.com/Neclusive/LightShell.git" ~/.config/quickshell
qs # or: qs -c LightShell if you cloned into ~/.config/quickshell/LightShell
```

To start it with your session, add `qs` to your Hyprland autostart.

## Configuration

Everything configurable lives in **`Settings.qml`**. Generate it first using the
[settings editor](#settings-editor).

## Usage

### Control from the command line

The shell exposes an IPC target named `LightShell`, so you can drive it from keybinds or scripts:

```sh
qs ipc call LightShell toggleLauncher
qs ipc call LightShell lockScreen
qs ipc call LightShell toggleNotificationMenu
qs ipc call LightShell toggleScreenshotTool
```

Recommended Hyprland keybinds:
```lua
hl.bind(mainMod .. " + SPACE", hl.dsp.exec_cmd("qs -p ~/.config/quickshell/shell.qml ipc call LightShell toggleLauncher"))
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("qs -p ~/.config/quickshell/shell.qml ipc call LightShell lockScreen"))
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("qs -p ~/.config/quickshell/shell.qml ipc call LightShell toggleNotificationMenu"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd("qs -p ~/.config/quickshell/shell.qml ipc call LightShell toggleScreenshotTool"))
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd("qs -p ~/.config/quickshell/shell.qml ipc call LightShell toggleControlPanel"))
```

Add `-c <name>` if you run Quickshell with a named config. Bind these to keys in your Hyprland config.

### Screenshots

Open the screenshot tool from the control panel tile, or `toggleScreenshotTool`.

- **Region (R)**: drag a box over a frozen copy of the screen.
- **Window (W)**: click any window on the visible workspace.
- **Screen (S)**: capture the focused monitor.
- **Delay**: off, 3, 5 or 10 seconds.

Images are saved as PNG to `screenshotsDirectory`, and a small toast confirms the save. Esc or a
right-click cancels. There is no clipboard copy.

### Wallpapers

Open the control panel and switch to the **Wallpaper** tab. Click a thumbnail to apply it immediately,
or use the shuffle button for a random one. The selection is stored in
`~/.local/state/quickshell/wallpaper` and restored on startup.

### Idle management

`Idle.qml` watches for inactivity (respecting apps that inhibit idle, such as video players):

1. After `screenOffTime`: screens turn off and wake on any input.
2. After `lockScreenTime`: the session locks.
3. After `suspendTime`: the session locks (if it isn't already) and the machine suspends.

### Settings editor

`SettingsApp.qml` is a separate Quickshell app that edits `Settings.qml` through a GUI
Command is typically: 
```sh
qs -p ~/.config/quickshell/SettingsApp.qml
```
Or put it at `~/.config/quickshell/settings/shell.qml` and run `qs -c settings`.

It builds a control for every `property <type> name: value` line in the file (toggles, number fields,
color pickers, text fields) and writes your changes back **in place**. Comments, ordering and anything
it doesn't understand are left untouched. You can also add new settings, and if the file doesn't exist
yet it offers a starter template and creates it on save. Your running shell reloads automatically.

- Target file: `~/.config/quickshell/Settings.qml`, or whatever `$QS_SETTINGS_FILE` points to.
- Save with the button or Ctrl+S.

## Troubleshooting

- **Icons show as empty boxes or text:** install the *Material Symbols Rounded* font.
- **No brightness slider:** install `brightnessctl` and make sure you have permission to write to the backlight (usually the `video` group).
- **Screenshot says it couldn't save:** create the folder first with `mkdir -p ~/Pictures/Screenshots`.
- **Screens don't turn off when idle:** the idle manager uses Hyprland's Lua dispatcher syntax (`hl.dsp.dpms(...)`). On an older Hyprland, change the two command strings at the top of `Idle.qml` to `dpms off` and `dpms on`.

## Contribution
Please submit a bug report or pull request if you want a new feature. Any help is greatly appreciated.