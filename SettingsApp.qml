import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// Standalone settings editor for Settings.qml.
//
// Run it on its own (it does not need your shell to be running):
//     qs -p /path/to/SettingsApp.qml
// or put it at ~/.config/quickshell/settings/shell.qml and run:  qs -c settings
//
// It reads the target file, builds a control for every `property <type> name: value`
// line it finds, and writes your changes back in place. Comments, ordering and any
// line it doesn't understand are left untouched. If the file doesn't exist yet, it
// offers a starter template and creates the file on save.
//
// Target file: $QS_SETTINGS_FILE, else ~/.config/quickshell/Settings.qml
// (you can also type another path into the box at the top).
FloatingWindow {
    id: win

    title: "Shell Settings" + (dirtyCount > 0 || newFile ? " •" : "")
    implicitWidth: 660
    implicitHeight: 800
    minimumSize: Qt.size(480, 420)
    color: bg

    onClosed: Qt.quit()

    // ───────────────────────── State ─────────────────────────

    property string filePath: Quickshell.env("QS_SETTINGS_FILE")
        || (Quickshell.env("HOME") + "/.config/quickshell/Settings.qml")

    property var lines: []            // the file, line by line (untouched lines are written back verbatim)
    property bool newFile: false      // file doesn't exist yet (or is empty): Save creates it
    property int dirtyCount: 0
    property int invalidCount: 0
    property int rev: 0               // bumped on every edit; theme bindings depend on it
    property string pendingText: ""
    property string status: ""
    property bool statusIsError: false

    property bool adding: false
    property string newType: "bool"

    readonly property color errorColor: "#ff6b6b"

    // The editor themes itself from the values being edited, so colour changes preview live.
    readonly property color accent: { rev; return themeHex("accentColor", "#6c95e5"); }
    readonly property color textCol: { rev; return themeHex("textColor", "#ffffff"); }
    readonly property color bg: {
        rev;
        const e = lookup("bgColor");
        if (e && e.mode === "literal" && validColor(e.val))
            return e.val;
        let f = 5;
        if (e && e.mode === "expr") {
            const m = /^Qt\.(darker|lighter)\(\s*accentColor\s*,\s*([\d.]+)\s*\)$/.exec(e.val.trim());
            if (m && m[1] === "lighter")
                return Qt.lighter(accent, Number(m[2]));
            if (m)
                f = Number(m[2]);
        }
        return Qt.darker(accent, f);
    }
    readonly property string fontFamily: {
        rev;
        const e = lookup("fontName");
        return (e && e.mode === "literal" && e.val !== "") ? e.val : "sans-serif";
    }

    // ───────────────────────── Logic (pure helpers) ─────────────────────────
    // BEGIN LOGIC

    function validColor(s) {
        return /^#([0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(String(s));
    }

    // Index where a trailing // comment starts (ignoring // inside quotes)
    function splitComment(rest) {
        let q = "";
        for (let i = 0; i < rest.length; i++) {
            const c = rest[i];
            if (q !== "") {
                if (c === "\\") i++;
                else if (c === q) q = "";
            } else if (c === '"' || c === "'") {
                q = c;
            } else if (c === "/" && rest[i + 1] === "/") {
                return i;
            }
        }
        return rest.length;
    }

    function isBalanced(s) {
        let depth = 0, q = "";
        for (let i = 0; i < s.length; i++) {
            const c = s[i];
            if (q !== "") {
                if (c === "\\") i++;
                else if (c === q) q = "";
            } else if (c === '"' || c === "'") {
                q = c;
            } else if (c === "(" || c === "[" || c === "{") {
                depth++;
            } else if (c === ")" || c === "]" || c === "}") {
                depth--;
            }
        }
        return depth === 0 && q === "";
    }

    function parseProp(line) {
        const m = /^(\s*)(readonly\s+|required\s+|default\s+)?property\s+([A-Za-z_][\w.]*)\s+([A-Za-z_]\w*)\s*:\s*/.exec(line);
        if (!m)
            return null;
        const rest = line.slice(m[0].length);
        const cut = splitComment(rest);
        const body = rest.slice(0, cut);
        const value = body.replace(/\s+$/, "");
        return {
            indent: m[1],
            locked: !!m[2],
            type: m[3],
            name: m[4],
            prefix: m[0],
            value: value,
            tail: body.slice(value.length) + rest.slice(cut)
        };
    }

    // Is the raw QML value a plain literal we can edit with a proper control?
    function classify(type, raw) {
        if (type === "bool") {
            if (raw === "true" || raw === "false")
                return { mode: "literal", val: raw };
        } else if (type === "int") {
            if (/^-?\d+$/.test(raw))
                return { mode: "literal", val: raw };
        } else if (type === "real" || type === "double") {
            if (/^-?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(raw))
                return { mode: "literal", val: raw };
        } else if (type === "string" || type === "color" || type === "url") {
            if (/^"(?:[^"\\]|\\.)*"$/.test(raw)) {
                try {
                    return { mode: "literal", val: JSON.parse(raw) };
                } catch (e) {}
            }
            const sq = /^'((?:[^'\\]|\\.)*)'$/.exec(raw);
            if (sq)
                return { mode: "literal", val: sq[1].replace(/\\(.)/g, "$1") };
        }
        return { mode: "expr", val: raw };
    }

    function serializeValue(type, mode, val) {
        const v = String(val);
        if (mode === "expr") {
            const t = v.trim();
            if (type === "color" && /^#[0-9a-fA-F]{3,8}$/.test(t))
                return JSON.stringify(t);
            return t;
        }
        if (type === "bool") return v === "true" ? "true" : "false";
        if (type === "int") return String(parseInt(v, 10));
        if (type === "real" || type === "double") return String(Number(v));
        return JSON.stringify(v);
    }

    function validate(type, mode, val) {
        const v = String(val).trim();
        if (mode === "expr") return v !== "";
        if (type === "int") return /^-?\d+$/.test(v);
        if (type === "real" || type === "double") return /^-?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$/.test(v);
        if (type === "color") return validColor(v) || /^[A-Za-z]+$/.test(v);
        return true;
    }

    function humanize(name) {
        const s = name.replace(/([a-z0-9])([A-Z])/g, "$1 $2").toLowerCase();
        return s.charAt(0).toUpperCase() + s.slice(1);
    }

    function unitFor(name, section, type) {
        if (type !== "int" && type !== "real" && type !== "double") return "";
        if (/idle/i.test(section)) return "sec";
        if (/(duration|timeout|delay|interval)/i.test(name)) return "ms";
        if (/(radius|size|width|height|margin|spacing|padding)/i.test(name)) return "px";
        return "";
    }

    function sectionEntry(title) {
        return { kind: "section", title: title, name: "", ptype: "", mode: "", val: "", orig: "",
                 comment: "", unit: "", valid: true, dirty: false, isNew: false, line: -1, prefix: "", tail: "" };
    }

    function parseSource(text) {
        const lines = text.split("\n");
        const entries = [];
        let section = "Settings";
        let sectionShown = false;
        let pending = [];

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];

            const sm = /^\s*\/\/\s*-{2,}\s*(.+?)\s*-{2,}\s*$/.exec(line);
            if (sm) {
                section = sm[1];
                sectionShown = false;
                pending = [];
                continue;
            }

            const cm = /^\s*\/\/\s?(.*)$/.exec(line);
            if (cm) {
                if (!/^property\s/.test(cm[1].trim()))
                    pending.push(cm[1].trim());
                continue;
            }

            const p = parseProp(line);
            if (p && !p.locked && p.value !== "" && isBalanced(p.value)) {
                if (!sectionShown) {
                    entries.push(sectionEntry(section));
                    sectionShown = true;
                }
                const c = classify(p.type, p.value);
                entries.push({
                    kind: "prop", title: section, name: p.name, ptype: p.type,
                    mode: c.mode, val: c.val, orig: c.val,
                    comment: pending.join(" "), unit: unitFor(p.name, section, p.type),
                    valid: true, dirty: false, isNew: false,
                    line: i, prefix: p.prefix, tail: p.tail
                });
            }
            pending = [];
        }
        return { lines: lines, entries: entries };
    }

    // Rewrites only the lines that changed; new settings go just before the closing brace.
    function buildTextFrom(lines, entries) {
        const out = lines.slice();
        const additions = [];

        for (let i = 0; i < entries.length; i++) {
            const e = entries[i];
            if (e.kind !== "prop") continue;
            if (e.isNew)
                additions.push(e.prefix + serializeValue(e.ptype, e.mode, e.val));
            else if (e.dirty)
                out[e.line] = e.prefix + serializeValue(e.ptype, e.mode, e.val) + e.tail;
        }

        if (additions.length > 0) {
            let at = out.length;
            for (let i = out.length - 1; i >= 0; i--) {
                if (out[i].trim() === "}") { at = i; break; }
            }
            out.splice(at, 0, ...additions);
        }
        return out.join("\n");
    }

    // END LOGIC

    // ───────────────────────── Model glue ─────────────────────────

    function lookup(name) {
        for (let i = 0; i < settingsModel.count; i++) {
            const e = settingsModel.get(i);
            if (e.kind === "prop" && e.name === name)
                return e;
        }
        return null;
    }

    function themeHex(name, fallback) {
        const e = lookup(name);
        return (e && e.mode === "literal" && validColor(e.val)) ? e.val : fallback;
    }

    function recount() {
        let d = 0, bad = 0;
        for (let i = 0; i < settingsModel.count; i++) {
            const e = settingsModel.get(i);
            if (e.kind !== "prop") continue;
            if (e.dirty) d++;
            if (!e.valid) bad++;
        }
        dirtyCount = d;
        invalidCount = bad;
        rev++;
    }

    function touched(i) {
        const e = settingsModel.get(i);
        settingsModel.setProperty(i, "valid", validate(e.ptype, e.mode, e.val));
        settingsModel.setProperty(i, "dirty", e.isNew || e.val !== e.orig);
        status = "";
        recount();
    }

    function setStatus(msg, isError) {
        status = msg;
        statusIsError = isError;
    }

    function loadText(text, created) {
        let src = text;
        let isNew = created;
        if (src.trim() === "") {
            src = defaultTemplate;
            isNew = true;
        }
        const parsed = parseSource(src);
        lines = parsed.lines;
        settingsModel.clear();
        for (let i = 0; i < parsed.entries.length; i++)
            settingsModel.append(parsed.entries[i]);
        newFile = isNew;
        recount();
    }

    function setPath(p) {
        p = p.trim().replace(/^~(?=\/|$)/, Quickshell.env("HOME"));
        if (p === "") return;
        const same = (p === filePath);
        filePath = p;
        if (same) file.reload();
    }

    function save() {
        if ((dirtyCount === 0 && !newFile) || invalidCount > 0)
            return;
        const entries = [];
        for (let i = 0; i < settingsModel.count; i++)
            entries.push(settingsModel.get(i));
        pendingText = buildTextFrom(lines, entries);
        file.setText(pendingText);
    }

    function addSetting(name, type, valueText) {
        name = name.trim();
        if (!/^[a-z_][A-Za-z0-9_]*$/.test(name)) {
            setStatus("Name must start with a lowercase letter, e.g. showSeconds", true);
            return false;
        }
        if (/^(id|property|signal|function|default|readonly|required|import|on)$/.test(name) || lookup(name)) {
            setStatus("\"" + name + "\" is already used or reserved", true);
            return false;
        }
        const defaults = { bool: "false", int: "0", real: "0", string: "", color: "#ffffff" };
        const v = valueText.trim() !== "" || type === "string" ? valueText : defaults[type];
        if (!validate(type, "literal", v)) {
            setStatus("That value isn't a valid " + type, true);
            return false;
        }

        let indent = "    ";
        for (let i = 0; i < settingsModel.count; i++) {
            const e = settingsModel.get(i);
            if (e.kind === "prop" && !e.isNew) {
                indent = e.prefix.match(/^\s*/)[0];
                break;
            }
        }

        settingsModel.append({
            kind: "prop", title: "New", name: name, ptype: type, mode: "literal",
            val: v, orig: "", comment: "", unit: unitFor(name, "", type),
            valid: true, dirty: true, isNew: true, line: -1,
            prefix: indent + "property " + type + " " + name + ": ", tail: ""
        });
        recount();
        setStatus("Added " + name + " — remember to save", false);
        Qt.callLater(() => list.positionViewAtEnd());
        return true;
    }

    // Starter content used when the file doesn't exist (or is empty)
    readonly property string defaultTemplate: `pragma Singleton
import QtQuick
import Quickshell
QtObject {

    // --- Theme & Colors ---
    property color accentColor: "#6c95e5"
    property color textColor: "#fff"
    // Set this as "Qt.darker(accentColor, 5)" to automatically derive color from accent
    property color bgColor: Qt.darker(accentColor, 5)

    // --- General ---
    property int workspacesCount: 10
    property int animationDuration: 100
    property bool disableCornerRounding: false
    property string wallpaper: ""
    property string backgroundsDirectory: Quickshell.env("HOME") + "/Pictures/Wallpapers"
    property string screenshotsDirectory: Quickshell.env("HOME") + "/Pictures/Screenshots"
    property string fontName: "Adwaita"
    property bool showBatteryPercentage: true
    property bool showLauncherIcon: true
    property bool islandMode: true

    // --- Clock Settings ---
    property string timeFormat: "h:mm AP"
    property string dateFormat: "dddd, MMM d"
    property bool boldClock: false

    // --- Notification Settings ---
    property int notificationBorderRadius: 10
    property int notificationTimeout: 5000

    // --- Idle Times ---
    // Seconds of inactivity, 0 = disabled
    property int screenOffTime: 180
    property int lockScreenTime: 300
    property int hibernateTime: 3600
}
`

    // ───────────────────────── File I/O ─────────────────────────

    ListModel { id: settingsModel }

    FileView {
        id: file
        path: win.filePath
        watchChanges: false
        atomicWrites: false      // write in place so symlinked dotfiles stay symlinks
        printErrors: false

        onLoaded: win.loadText(text(), false)

        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                win.loadText("", true);
                win.setStatus("No file at this path yet — saving will create it.", false);
            } else {
                settingsModel.clear();
                win.recount();
                win.setStatus("Couldn't read the file: " + FileViewError.toString(error), true);
            }
        }

        onSaved: {
            const y = list.contentY;
            win.loadText(win.pendingText, false);
            win.setStatus("Saved. A running shell reloads on its own.", false);
            Qt.callLater(() => list.contentY = y);
        }

        onSaveFailed: error => win.setStatus("Couldn't save: " + FileViewError.toString(error), true)
    }

    Shortcut {
        sequence: StandardKey.Save
        onActivated: win.save()
    }

    // ───────────────────────── Reusable controls ─────────────────────────
    // (inline components can't see the window's ids, so the window is passed in as `th`)

    component Btn: Rectangle {
        id: btn
        required property var th
        property string label: ""
        property bool primary: false
        signal clicked()

        implicitWidth: btnText.implicitWidth + 28
        implicitHeight: 34
        radius: 10
        opacity: enabled ? 1 : 0.4
        color: primary
            ? (btnArea.containsMouse ? Qt.lighter(th.accent, 1.15) : th.accent)
            : (btnArea.containsMouse ? Qt.alpha(th.accent, 0.45) : Qt.alpha(th.accent, 0.22))

        Behavior on color { ColorAnimation { duration: 100 } }

        Text {
            id: btnText
            anchors.centerIn: parent
            text: btn.label
            color: th.textCol
            font.family: th.fontFamily
            font.pixelSize: 14
            font.bold: btn.primary
        }

        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    component Field: Rectangle {
        id: field
        required property var th
        property alias text: input.text
        property alias validator: input.validator
        property bool invalid: false
        property bool mono: false
        property string placeholder: ""
        signal edited()
        signal accepted()

        implicitWidth: 200
        implicitHeight: 34
        radius: 10
        color: Qt.alpha(th.textCol, 0.08)
        border.width: (invalid || input.activeFocus) ? 2 : 0
        border.color: invalid ? th.errorColor : th.accent

        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            color: th.textCol
            selectionColor: th.accent
            selectedTextColor: th.textCol
            font.family: field.mono ? "monospace" : th.fontFamily
            font.pixelSize: 14
            onTextEdited: field.edited()
            onAccepted: field.accepted()

            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: input.text === "" && !input.activeFocus
                text: field.placeholder
                font: input.font
                color: Qt.alpha(th.textCol, 0.4)
            }
        }
    }

    component Toggle: Rectangle {
        id: toggle
        required property var th
        property bool checked: false
        signal toggled(bool value)

        implicitWidth: 48
        implicitHeight: 26
        radius: 13
        color: checked ? th.accent : Qt.alpha(th.textCol, 0.2)

        Behavior on color { ColorAnimation { duration: 120 } }

        Rectangle {
            width: 20
            height: 20
            radius: 10
            y: 3
            x: toggle.checked ? toggle.width - width - 3 : 3
            color: "#ffffff"

            Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.InOutCubic } }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: toggle.toggled(!toggle.checked)
        }
    }

    // ───────────────────────── UI ─────────────────────────

    Rectangle {
        anchors.fill: parent
        color: win.bg

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 14

            // ── Header ──
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Text {
                    Layout.fillWidth: true
                    text: "Settings"
                    color: win.textCol
                    font.family: win.fontFamily
                    font.pixelSize: 26
                    font.bold: true
                }

                Rectangle {
                    visible: win.newFile
                    implicitWidth: newTag.implicitWidth + 20
                    implicitHeight: 26
                    radius: 13
                    color: Qt.alpha(win.accent, 0.35)

                    Text {
                        id: newTag
                        anchors.centerIn: parent
                        text: "new file"
                        color: win.textCol
                        font.family: win.fontFamily
                        font.pixelSize: 12
                    }
                }
            }

            // ── File path ──
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Field {
                    id: pathField
                    th: win
                    Layout.fillWidth: true
                    mono: true
                    text: win.filePath
                    placeholder: "Path to Settings.qml"
                    onAccepted: win.setPath(text)
                }

                Btn {
                    th: win
                    label: "Load"
                    onClicked: win.setPath(pathField.text)
                }
            }

            // ── Settings list ──
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 6
                boundsBehavior: Flickable.StopAtBounds
                model: settingsModel

                delegate: Item {
                    id: row

                    required property int index
                    required property string kind
                    required property string title
                    required property string name
                    required property string ptype
                    required property string mode
                    required property string val
                    required property string comment
                    required property string unit
                    required property bool valid
                    required property bool dirty

                    width: ListView.view.width
                    height: kind === "section" ? 40 : propRow.implicitHeight + 18

                    function setVal(v) {
                        settingsModel.setProperty(row.index, "val", v);
                        win.touched(row.index);
                    }

                    function nudge(dir) {
                        const cur = Number(row.val);
                        const base = isNaN(cur) ? 0 : cur;
                        const mag = Math.abs(base);
                        let next;
                        if (row.ptype === "int") {
                            const step = mag >= 1000 ? 100 : (mag >= 100 ? 10 : 1);
                            next = Math.round(base + dir * step);
                        } else {
                            const step = mag >= 10 ? 1 : 0.1;
                            next = Math.round((base + dir * step) * 1000) / 1000;
                        }
                        setVal(String(next));
                    }

                    // Section header
                    Text {
                        visible: row.kind === "section"
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        text: row.title.toUpperCase()
                        color: win.accent
                        font.family: win.fontFamily
                        font.pixelSize: 12
                        font.bold: true
                        font.letterSpacing: 1.2
                    }

                    // Setting row
                    Rectangle {
                        visible: row.kind === "prop"
                        anchors.fill: parent
                        radius: 12
                        color: Qt.alpha(win.textCol, 0.05)
                        border.width: row.dirty ? 1 : 0
                        border.color: Qt.alpha(win.accent, 0.8)

                        RowLayout {
                            id: propRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            spacing: 12

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    Layout.fillWidth: true
                                    text: win.humanize(row.name)
                                    elide: Text.ElideRight
                                    color: win.textCol
                                    font.family: win.fontFamily
                                    font.pixelSize: 15
                                }

                                Text {
                                    visible: row.comment !== ""
                                    Layout.fillWidth: true
                                    text: row.comment
                                    wrapMode: Text.WordWrap
                                    color: Qt.alpha(win.textCol, 0.6)
                                    font.family: win.fontFamily
                                    font.pixelSize: 12
                                }

                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: row.name + " · " + row.ptype
                                        + (row.mode === "expr" ? " · expression" : "")
                                        + (row.dirty ? " · modified" : "")
                                    color: Qt.alpha(win.textCol, 0.4)
                                    font.family: "monospace"
                                    font.pixelSize: 11
                                }
                            }

                            Loader {
                                Layout.alignment: Qt.AlignVCenter
                                sourceComponent: row.mode === "expr" ? exprEditor
                                    : row.ptype === "bool" ? boolEditor
                                    : (row.ptype === "int" || row.ptype === "real" || row.ptype === "double") ? numEditor
                                    : row.ptype === "color" ? colorEditor
                                    : stringEditor
                            }
                        }
                    }

                    // ── Editors ──
                    Component {
                        id: boolEditor
                        Toggle {
                            th: win
                            checked: row.val === "true"
                            onToggled: value => row.setVal(value ? "true" : "false")
                        }
                    }

                    Component {
                        id: numEditor
                        RowLayout {
                            spacing: 6

                            Btn {
                                th: win
                                label: "−"
                                Layout.preferredWidth: 34
                                onClicked: row.nudge(-1)
                            }

                            Field {
                                th: win
                                implicitWidth: 96
                                mono: true
                                text: row.val
                                invalid: !row.valid
                                validator: RegularExpressionValidator {
                                    regularExpression: row.ptype === "int"
                                        ? /-?\d*/
                                        : /-?\d*\.?\d*([eE][-+]?\d*)?/
                                }
                                onEdited: row.setVal(text)
                            }

                            Btn {
                                th: win
                                label: "+"
                                Layout.preferredWidth: 34
                                onClicked: row.nudge(1)
                            }

                            Text {
                                visible: row.unit !== ""
                                Layout.preferredWidth: 26
                                text: row.unit
                                color: Qt.alpha(win.textCol, 0.6)
                                font.family: win.fontFamily
                                font.pixelSize: 12
                            }
                        }
                    }

                    Component {
                        id: colorEditor
                        RowLayout {
                            spacing: 8

                            Rectangle {
                                implicitWidth: 28
                                implicitHeight: 28
                                radius: 8
                                color: win.validColor(row.val) ? row.val : "transparent"
                                border.width: 1
                                border.color: Qt.alpha(win.textCol, 0.35)
                            }

                            Field {
                                th: win
                                implicitWidth: 120
                                mono: true
                                text: row.val
                                invalid: !row.valid
                                placeholder: "#rrggbb"
                                onEdited: row.setVal(text)
                            }
                        }
                    }

                    Component {
                        id: stringEditor
                        Field {
                            th: win
                            implicitWidth: 270
                            text: row.val
                            invalid: !row.valid
                            onEdited: row.setVal(text)
                        }
                    }

                    Component {
                        id: exprEditor
                        Field {
                            th: win
                            implicitWidth: 270
                            mono: true
                            text: row.val
                            invalid: !row.valid
                            onEdited: row.setVal(text)
                        }
                    }
                }
            }

            // ── Add a setting ──
            Rectangle {
                visible: win.adding
                Layout.fillWidth: true
                implicitHeight: addCol.implicitHeight + 24
                radius: 12
                color: Qt.alpha(win.textCol, 0.06)

                ColumnLayout {
                    id: addCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "Type"
                            color: Qt.alpha(win.textCol, 0.7)
                            font.family: win.fontFamily
                            font.pixelSize: 13
                        }

                        Repeater {
                            model: ["bool", "int", "real", "string", "color"]

                            delegate: Btn {
                                required property string modelData
                                th: win
                                label: modelData
                                primary: win.newType === modelData
                                implicitHeight: 28
                                onClicked: win.newType = modelData
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Field {
                            id: newName
                            th: win
                            Layout.fillWidth: true
                            mono: true
                            placeholder: "settingName"
                        }

                        Field {
                            id: newValue
                            th: win
                            Layout.preferredWidth: 150
                            placeholder: win.newType === "bool" ? "true / false"
                                : win.newType === "color" ? "#rrggbb" : "value"
                        }

                        Btn {
                            th: win
                            label: "Add"
                            primary: true
                            onClicked: {
                                if (win.addSetting(newName.text, win.newType, newValue.text)) {
                                    newName.text = "";
                                    newValue.text = "";
                                    win.adding = false;
                                }
                            }
                        }
                    }
                }
            }

            // ── Footer ──
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Btn {
                    th: win
                    label: win.adding ? "Cancel" : "+ Add setting"
                    onClicked: win.adding = !win.adding
                }

                Text {
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    elide: Text.ElideRight
                    text: win.invalidCount > 0 ? "Fix the highlighted fields to save." : win.status
                    color: (win.invalidCount > 0 || win.statusIsError) ? win.errorColor : Qt.alpha(win.textCol, 0.7)
                    font.family: win.fontFamily
                    font.pixelSize: 13
                }

                Btn {
                    th: win
                    label: "Revert"
                    enabled: win.dirtyCount > 0
                    onClicked: {
                        win.setStatus("", false);
                        file.reload();
                    }
                }

                Btn {
                    th: win
                    label: win.newFile ? "Create file" : "Save"
                    primary: true
                    enabled: (win.dirtyCount > 0 || win.newFile) && win.invalidCount === 0
                    onClicked: win.save()
                }
            }
        }
    }
}
