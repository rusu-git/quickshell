import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.Pam
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

ShellRoot {
    id: root

    // =====================================================================
    //  PIXEL-GRID DESIGN
    //  Everything non-text is built from whole physical pixels, so nothing is
    //  blurry or unevenly spaced at fractional scales (your 1.75).
    //    p.u(n)    n physical pixels -> logical units
    //    p.snap(v) logical value -> nearest whole physical pixel
    //  Inline components can't see outer ids, so each instantiates its own Pal.
    // =====================================================================
    component Pal: QtObject {
        readonly property color bg:     "#f3f5f4"
        readonly property color line:   "#d3dad8"
        readonly property color edge:   "#c4cdca"
        readonly property color fg:     "#4a5256"
        readonly property color dim:    "#8a9498"
        readonly property color accent: "#e0585a"

        readonly property string mono:  "Terminess Nerd Font Mono"
        // Terminus is pixel-perfect at physical sizes 12/14/16/18/20/22/24/28/32.
        // physical = size * output scale. Scale 1.75: 16 -> 28px (default), 8 -> 14px.
        readonly property int size:     16

        // ---- pixel grid -------------------------------------------------
        readonly property real dpr: Quickshell.screens.length > 0
            ? Quickshell.screens[0].devicePixelRatio : 1
        readonly property int bu: Math.max(1, Math.round(dpr))     // "bitmap unit" in physical px
        function u(n) { return n / dpr }
        function snap(v) { return Math.round(v * dpr) / dpr }

        readonly property real rule: u(bu)                         // hairlines
        // NieR-style ticks (physical px)
        readonly property real tickW:   u(Math.round(2.5 * bu))
        readonly property real tickGap: u(Math.round(1.5 * bu))
        readonly property real tickH:   u(9 * bu)

        // pixel-art icons ('#' = filled)
        readonly property var bmpPhones: [
            "...#####...",
            "..#.....#..",
            ".#.......#.",
            ".#.......#.",
            ".#.......#.",
            "###.....###",
            "###.....###",
            "###.....###",
            "###.....###"
        ]
        readonly property var bmpPlus: [
            "..#..",
            "..#..",
            "#####",
            "..#..",
            "..#.."
        ]
        readonly property var bmpDot7: [
            "..###..",
            ".#####.",
            "#######",
            "#######",
            "#######",
            ".#####.",
            "..###.."
        ]
        readonly property var bmpDot5: [
            ".###.",
            "#####",
            "#####",
            "#####",
            ".###."
        ]
        readonly property var bmpDot: dpr >= 1.5 ? bmpDot7 : bmpDot5     // indicator dot, 1 physical px per bitmap px
    }

    component Txt: Text {                         // base text: crisp, hinted, monospaced grid
        id: txt
        Pal { id: p }
        // Text boxes include descender space, so plain box-centring looks too high.
        // midY(h): y that puts the middle of CAPITALS / digits at the middle of height h.
        TextMetrics { id: tm; font: txt.font; text: "H" }
        readonly property real capMid: baselineOffset + tm.tightBoundingRect.y + tm.tightBoundingRect.height / 2
        function midY(h) { return p.snap(h / 2 - capMid) }
        color: p.fg
        font.family: p.mono
        font.pixelSize: p.size
        font.hintingPreference: Font.PreferFullHinting
        font.kerning: false
        font.preferShaping: false
        renderType: Text.NativeRendering
    }

    component Cap: Txt {                          // small section caption
        Pal { id: p }
        color: p.dim
    }

    component Centered: Item {                    // horizontally centred text line
        id: c
        Pal { id: p }
        property string text: ""
        property color color: p.fg
        property int pixelSize: p.size
        Layout.fillWidth: true
        implicitHeight: t.height
        Txt {
            id: t
            text: c.text
            color: c.color
            font.pixelSize: c.pixelSize
            x: p.snap((c.width - width) / 2)
        }
    }

    component Sep: Rectangle {                    // hairline divider
        Pal { id: p }
        Layout.fillWidth: true
        implicitHeight: p.rule
        color: p.line
    }

    component VSep: Item {                        // vertical hairline in the bar
        Pal { id: p }
        Layout.fillHeight: true
        implicitWidth: p.snap(17)
        Rectangle {
            x: p.snap((parent.width - width) / 2)
            y: p.snap((parent.height - height) / 2)
            width: p.rule
            height: p.snap(18)
            color: p.line
        }
    }

    component Stat: RowLayout {                   // "label ........ value"
        id: s
        Pal { id: p }
        property string label: ""
        property string value: ""
        Layout.fillWidth: true
        spacing: p.snap(8)
        Txt { Layout.fillWidth: true; text: s.label; color: p.dim }
        Txt { text: s.value }
    }

    component Pixmap: Item {                      // pixel-art bitmap from string rows
        id: pm
        Pal { id: p }
        property var rows: []
        property color color: p.fg
        property int unit: p.bu                   // physical px per bitmap pixel
        readonly property int cols: rows.length > 0 ? rows[0].length : 0
        readonly property var runs: {             // horizontal runs of '#'
            const out = []
            for (let y = 0; y < rows.length; y++) {
                const r = rows[y]
                let x = 0
                while (x < r.length) {
                    if (r[x] === "#") {
                        let w = 1
                        while (x + w < r.length && r[x + w] === "#") w++
                        out.push({ x: x, y: y, w: w })
                        x += w
                    } else {
                        x++
                    }
                }
            }
            return out
        }
        implicitWidth: p.u(cols * unit)
        implicitHeight: p.u(rows.length * unit)
        width: implicitWidth
        height: implicitHeight

        Repeater {
            model: pm.runs
            Rectangle {
                required property var modelData
                x: p.u(modelData.x * pm.unit)
                y: p.u(modelData.y * pm.unit)
                width: p.u(modelData.w * pm.unit)
                height: p.u(pm.unit)
                color: pm.color
                antialiasing: false
            }
        }
    }

    // NieR-style slider: same-height rectangular ticks on a physical-pixel grid.
    component Ticks: Item {
        id: t
        Pal { id: p }
        property int count: 10
        property int filled: 0
        property bool warn: false
        property bool stretch: false              // fit to available width (popups)

        readonly property int gapPx: Math.round(p.tickGap * p.dpr)
        readonly property int availPx: Math.round(width * p.dpr)
        readonly property int wPx: stretch
            ? Math.max(2, Math.floor((availPx - (count - 1) * gapPx) / count))
            : Math.round(p.tickW * p.dpr)
        readonly property int usedPx: count * wPx + (count - 1) * gapPx
        readonly property int offPx: stretch ? Math.floor((availPx - usedPx) / 2) : 0

        implicitWidth: stretch ? 0 : p.u(usedPx)
        implicitHeight: p.tickH
        Layout.fillWidth: stretch

        Repeater {
            model: t.count
            Rectangle {
                required property int index
                x: p.u(t.offPx + index * (t.wPx + t.gapPx))
                y: 0
                width: p.u(t.wPx)
                height: p.tickH
                antialiasing: false
                color: index < t.filled ? (t.warn ? p.accent : p.fg) : p.edge
            }
        }
    }

    component Underline: Rectangle {              // pill, ~3 logical px thick
        Pal { id: p }
        height: p.u(Math.round(3 * p.dpr))
        radius: height / 2
        antialiasing: true
        color: p.accent
    }

    component MonoIcon: Item {                    // greyscale icon
        id: mi
        property string source: ""
        property real level: 1.0                  // opacity
        Image {
            id: img
            anchors.fill: parent
            source: mi.source
            sourceSize: Qt.size(64, 64)
            smooth: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: img
            saturation: -1.0
            contrast: 0.1
            opacity: mi.level
        }
    }

    component BarBtn: Item {                      // flat text button
        id: btn
        Pal { id: p }
        property string text: ""
        property bool active: false               // popup open -> red underline
        property bool lit: false                  // small red square (connected / on)
        property real level: -1                   // >= 0: tick bar before text
        property bool low: false                  // ticks turn red
        property bool phones: false               // pixel headphones
        property bool plus: false                 // pixel bolt (charging)
        property bool compact: false              // for use inside popups
        signal clicked()
        signal scrolled(int delta)

        readonly property real padX: p.snap(compact ? 6 : 8)
        Layout.fillHeight: true
        implicitWidth: row.width + 2 * padX
        implicitHeight: p.snap(26)

        Row {
            id: row
            x: btn.padX
            spacing: p.snap(6)

            Pixmap {                              // charging: plain "+", same colour as text
                visible: btn.plus
                rows: p.bmpPlus
                color: p.fg
                y: p.snap((btn.height - height) / 2)
            }
            Ticks {
                visible: btn.level >= 0
                count: 10
                warn: btn.low
                filled: btn.level > 0.02 ? Math.max(1, Math.round(btn.level * 10)) : 0
                y: p.snap((btn.height - height) / 2)
            }
            Pixmap {
                visible: btn.phones
                rows: p.bmpPhones
                y: p.snap((btn.height - height) / 2)
            }
            Txt {
                id: label
                visible: btn.text !== ""
                text: btn.text
                y: label.midY(btn.height)
            }
        }

        Pixmap {                                  // red indicator dot
            visible: btn.lit
            rows: p.bmpDot
            unit: 1
            color: p.accent
            x: btn.width - width - p.snap(4)
            y: p.snap(6)
        }
        Underline {
            visible: btn.active || mouse.containsMouse
            color: btn.active ? p.accent : p.edge
            width: p.snap(Math.max(20, btn.width - 18))
            x: p.snap((btn.width - width) / 2)
            y: btn.height - height - (btn.compact ? 0 : p.snap(4))
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: btn.clicked()
            onWheel: wheel => btn.scrolled(wheel.angleDelta.y)
        }
    }

    component Entry: Item {                       // popup list row
        id: e
        Pal { id: p }
        property string label: ""
        property string detail: ""
        property bool active: false
        signal clicked()

        Layout.fillWidth: true
        implicitHeight: p.snap(26)

        Rectangle {                               // marker: red = active, grey = hover
            visible: e.active || area.containsMouse
            width: p.u(Math.round(1.5 * p.bu))
            height: p.snap(14)
            x: 0
            y: p.snap((e.height - height) / 2)
            color: e.active ? p.accent : p.edge
            antialiasing: false
        }
        Txt {
            id: lbl
            x: p.snap(10)
            y: lbl.midY(e.height)
            width: Math.max(0, p.snap(e.width - x - (det.text !== "" ? det.width + p.snap(16) : p.snap(4))))
            text: e.label
            elide: Text.ElideRight
        }
        Txt {
            id: det
            text: e.detail
            color: p.dim
            x: e.width - width - p.snap(4)
            y: det.midY(e.height)
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            onClicked: e.clicked()
        }
    }

    component Fader: Item {                       // clickable / draggable Ticks
        id: f
        Pal { id: p }
        property real value: 0                    // 0..1
        property int ticks: 40
        signal moved(real v)

        Layout.fillWidth: true
        implicitHeight: p.snap(24)

        Ticks {
            anchors.left: parent.left
            anchors.right: parent.right
            y: p.snap((f.height - height) / 2)
            stretch: true
            count: f.ticks
            filled: Math.round(Math.max(0, Math.min(1, f.value)) * f.ticks)
        }
        MouseArea {
            anchors.fill: parent
            function update(mx) {
                f.moved(Math.max(0, Math.min(1, Math.ceil(mx / f.width * f.ticks) / f.ticks)))
            }
            onPressed: mouse => update(mouse.x)
            onPositionChanged: mouse => update(mouse.x)
        }
    }

    // =====================================================================
    //  State / logic (shared by every screen's bar)
    // =====================================================================
    Pal { id: pal }
    SystemClock { id: clock; precision: SystemClock.Seconds }
    PwObjectTracker { objects: Pipewire.nodes.values }

    // ---- workspaces ----------------------------------------------------
    // Native: Quickshell talks ext-workspace-v1 to the compositor (labwc >= 0.8),
    // so state is live and switching is a real protocol request.
    property real lastWsStep: 0
    // Quickshell.WindowManager only exists in Quickshell >= 0.3. It is loaded at
    // runtime so an older build still starts (the workspace widget is just hidden).
    property var wm: null
    function loadWm() {
        try {
            wm = Qt.createQmlObject(
                "import QtQuick\nimport Quickshell.WindowManager\n"
              + "QtObject { function projection(screen) { return WindowManager.screenProjection(screen) } }",
                root, "wm-loader")
        } catch (err) {
            console.warn("Quickshell.WindowManager not available (need Quickshell >= 0.3) - using the wtype fallback")
        }
    }
    // our own switch popup. Off by default: labwc's built-in one is used.
    // (turn on only together with <popupTime>0</popupTime> in labwc's rc.xml)
    readonly property bool workspaceOsd: false
    readonly property int osdMs: 1400

    // ---- fallback for Quickshell < 0.3 (no WindowManager): fixed list of workspaces,
    // switched by sending your labwc W-1..W-4 keybinds with wtype; the keybinds also
    // write the current workspace to a file (see labwc-snippets.md) so we can show it.
    readonly property int fbCount: 4
    property int fbWs: 1
    FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/labwc-ws"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.fbWs = parseInt(text()) || 1
    }
    Process { id: fbProc }
    function fbGoto(n) {
        fbProc.command = ["wtype", "-M", "logo", "-k", String(n), "-m", "logo"]
        fbProc.running = true
    }

    function wsList(proj) {
        const out = []
        if (!wm) {                                   // fallback mode
            for (let i = 1; i <= fbCount; i++) {
                out.push({
                    active: fbWs === i,
                    canActivate: true,
                    shouldDisplay: true,
                    activate: (function (n) { return function () { root.fbGoto(n) } })(i)
                })
            }
            return out
        }
        if (!proj) return out
        const l = proj.windowsets
        for (let i = 0; i < l.length; i++) if (l[i].shouldDisplay) out.push(l[i])
        return out
    }
    function wsStep(proj, d) {
        const now = Date.now()
        if (now - lastWsStep < 120) return
        lastWsStep = now
        const l = wsList(proj)
        if (l.length === 0) return
        const i = (l.findIndex(w => w.active) + d + l.length) % l.length
        if (l[i].canActivate) l[i].activate()
    }

    // ---- calendar ------------------------------------------------------
    property date today: new Date()
    property int calYear: today.getFullYear()
    property int calMonth: today.getMonth()
    // Monday-first. Sunday-first: new Date(calYear, calMonth, 1).getDay()
    readonly property int calOffset: (new Date(calYear, calMonth, 1).getDay() + 6) % 7
    readonly property int calDays: new Date(calYear, calMonth + 1, 0).getDate()
    readonly property var monthNames: ["January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"]
    function calReset() {
        today = new Date()
        calYear = today.getFullYear()
        calMonth = today.getMonth()
    }
    function calStep(d) {
        let m = calMonth + d
        let y = calYear
        if (m < 0) { m = 11; y-- }
        else if (m > 11) { m = 0; y++ }
        calMonth = m
        calYear = y
    }

    // ---- audio ---------------------------------------------------------
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var audio: sink ? sink.audio : null
    readonly property real volume: audio ? audio.volume : 0
    readonly property bool muted: audio ? audio.muted : false
    function setVolume(v) { if (audio) audio.volume = Math.max(0, Math.min(1, v)) }
    function toggleMute() { if (audio) audio.muted = !audio.muted }

    // headphones: ask the PulseAudio-compat layer which port / form factor the
    // default sink uses (jack, USB and bluetooth headsets all show up there)
    property bool headphones: false
    function headRefresh() { headProc.running = true }
    onSinkChanged: headRefresh()
    Component.onCompleted: { headRefresh(); loadWm() }
    Timer { id: headDebounce; interval: 200; onTriggered: root.headRefresh() }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: root.headRefresh() }  // safety net
    Timer { id: subRestart; interval: 3000; onTriggered: subProc.running = true }
    Process {
        id: subProc
        command: ["pactl", "subscribe"]
        running: true
        stdout: SplitParser {
            onRead: line => {
                if (line.includes(" on sink #") || line.includes(" on server")) headDebounce.restart()
            }
        }
        onExited: subRestart.start()
    }
    Process {
        id: headProc
        command: ["sh", "-c", "export LC_ALL=C; echo \"DEFAULT=$(pactl get-default-sink)\"; pactl --format=json list sinks 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const nl = text.indexOf("\n")
                const def = text.substring(0, nl).replace("DEFAULT=", "").trim()
                let sinks = []
                try { sinks = JSON.parse(text.substring(nl + 1)) } catch (err) { sinks = [] }
                const re = /head(phone|set)|hands-?free|ear(phone|bud)/i
                let hit = false
                for (const s of sinks) {
                    if (s.name !== def) continue
                    const pr = s.properties || {}
                    hit = re.test((s.active_port || "") + " "
                                + (pr["device.form_factor"] || "") + " "
                                + (pr["device.icon_name"] || ""))
                }
                const label = root.sink ? ((root.sink.description || "") + " " + (root.sink.nickname || "")) : ""
                root.headphones = hit || re.test(label)
            }
        }
    }

    // ---- wifi (nmcli) --------------------------------------------------
    property bool wifiOn: true
    property var networks: []
    readonly property string activeSsid: {
        for (const n of networks) if (n.active) return n.ssid
        return ""
    }
    function wifiRefresh() { radioProc.running = true; listProc.running = true }
    function wifiRescan() { rescanProc.running = true }
    function wifiRun(cmd) { actProc.command = cmd; actProc.running = true }

    Timer {
        interval: 10000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.wifiRefresh()
    }
    Process {
        id: radioProc
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector { onStreamFinished: root.wifiOn = text.trim() === "enabled" }
    }
    Process {
        id: listProc
        command: ["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", "--rescan", "no"]
        stdout: StdioCollector {
            onStreamFinished: {
                const rows = []
                for (const line of text.split("\n")) {
                    if (line === "") continue
                    // nmcli escapes ':' inside values as '\:'
                    const f = line.replace(/\\:/g, "\u0001").split(":").map(s => s.replace(/\u0001/g, ":"))
                    if (!f[1]) continue
                    rows.push({
                        active: f[0] === "*",
                        ssid: f[1],
                        signal: parseInt(f[2]) || 0,
                        secure: !!f[3] && f[3] !== "--"
                    })
                }
                rows.sort((a, b) => (b.active - a.active) || (b.signal - a.signal))
                const seen = {}
                root.networks = rows.filter(r => seen[r.ssid] ? false : (seen[r.ssid] = true))
            }
        }
    }
    Process { id: rescanProc; command: ["nmcli", "dev", "wifi", "rescan"]; onExited: root.wifiRefresh() }
    Process { id: actProc; onExited: root.wifiRefresh() }

    // ---- bluetooth -----------------------------------------------------
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool btOn: btAdapter ? btAdapter.enabled : false
    readonly property bool btScanning: btAdapter ? btAdapter.discovering : false
    readonly property bool btConnected: Bluetooth.devices.values.some(d => d.connected)
    function btStopScan() { if (btAdapter && btAdapter.discovering) btAdapter.discovering = false }

    // ---- battery (UPower) + TLP ---------------------------------------
    readonly property var bat: UPower.displayDevice
    readonly property bool batPresent: bat && bat.ready && bat.isPresent !== false
    // UPower via Quickshell reports 0..1; tolerate 0..100 just in case
    readonly property real batLevel: {
        if (!bat) return 0
        const p = bat.percentage
        return p > 1 ? p / 100 : p
    }
    readonly property bool batCharging: bat ? bat.state === UPowerDeviceState.Charging : false
    readonly property bool batLow: batLevel <= 0.2 && !batCharging
    readonly property string batStateText: {
        if (!bat) return "-"
        switch (bat.state) {
        case UPowerDeviceState.Charging:         return "charging"
        case UPowerDeviceState.Discharging:      return "discharging"
        case UPowerDeviceState.FullyCharged:     return "full"
        case UPowerDeviceState.PendingCharge:    return "not charging"
        case UPowerDeviceState.PendingDischarge: return "idle"
        default:                                 return "-"
        }
    }
    function fmtTime(s) {
        if (!s || s <= 0) return "-"
        const h = Math.floor(s / 3600)
        const m = Math.floor((s % 3600) / 60)
        return h > 0 ? h + "h " + m + "m" : m + "m"
    }
    readonly property string batTime: bat ? fmtTime(batCharging ? bat.timeToFull : bat.timeToEmpty) : "-"
    readonly property string batPower: (bat && bat.changeRate !== undefined)
        ? Math.abs(bat.changeRate).toFixed(1) + " W" : "-"

    property string tlpLimit: "-"
    function tlpRefresh() { tlpProc.running = true }
    Process {
        id: tlpProc
        command: ["sh", "-c",
            "{ cat /sys/class/power_supply/BAT*/charge_control_start_threshold 2>/dev/null | head -n1; "
          + "cat /sys/class/power_supply/BAT*/charge_control_end_threshold 2>/dev/null | head -n1; } | tr '\\n' ' '"]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = text.trim().split(/\s+/).map(Number).filter(x => !isNaN(x) && x > 0)
                root.tlpLimit = n.length >= 2 ? n[0] + "-" + n[1] + "%"
                              : (n.length === 1 ? "up to " + n[0] + "%" : "not set")
            }
        }
    }

    // ---- power menu ----------------------------------------------------
    // edit commands to taste
    readonly property var powerActions: [
        { id: "lock",      label: "lock",      cmd: null,                       confirm: false },
        { id: "suspend",   label: "suspend",   cmd: ["systemctl", "suspend"],    confirm: false, lockFirst: true },
        { id: "hibernate", label: "hibernate", cmd: ["systemctl", "hibernate"],  confirm: false, lockFirst: true },
        { id: "logout",    label: "log out",   cmd: ["labwc", "--exit"],         confirm: true },
        { id: "reboot",    label: "reboot",    cmd: ["systemctl", "reboot"],     confirm: true },
        { id: "poweroff",  label: "shut down", cmd: ["systemctl", "poweroff"],   confirm: true }
    ]
    property string pendingPower: ""
    function powerActivate(a) {        // returns true when the action actually ran
        if (a.confirm && pendingPower !== a.id) { pendingPower = a.id; return false }
        pendingPower = ""
        if (a.id === "lock" || a.lockFirst) startLock()
        if (a.cmd) {
            if (a.lockFirst) { delayedCmd = a.cmd; delayT.start() }   // let the lock cover the screen first
            else Quickshell.execDetached(a.cmd)
        }
        return true
    }
    property var delayedCmd: []
    Timer { id: delayT; interval: 600; onTriggered: Quickshell.execDetached(root.delayedCmd) }

    // =====================================================================
    //  Lockscreen: ext-session-lock + PAM.
    //  Lock with:   qs ipc call session lock      (or the PWR menu)
    //  If this shell dies while locked the compositor stays locked (that's the
    //  security model) - keep `swaylock` installed as a rescue lock client.
    // =====================================================================
    property string lockBuffer: ""
    property string lockState: ""              // "", busy, fail, max, error
    property bool lockSubmitQueued: false
    property int lockShake: 0

    function startLock() {
        if (sessionLock.locked) return
        lockBuffer = ""
        lockState = ""
        lockSubmitQueued = false
        sessionLock.locked = true
        pam.start()
    }
    function lockSubmit() {
        if (lockState === "busy" || lockBuffer.length === 0) return
        if (pam.responseRequired) {
            lockState = "busy"
            pam.respond(lockBuffer)
            lockBuffer = ""
        } else {
            lockSubmitQueued = true
        }
    }

    IpcHandler {
        target: "session"
        function lock(): void { root.startLock() }
    }

    PamContext {
        id: pam
        config: "login"                        // change if your distro's "login" service won't auth
        onPamMessage: {
            if (root.lockSubmitQueued && responseRequired) {
                root.lockSubmitQueued = false
                root.lockSubmit()
            }
        }
        onCompleted: result => {
            if (result === PamResult.Success) {
                root.lockState = ""
                root.lockBuffer = ""
                sessionLock.locked = false
            } else {
                root.lockState = result === PamResult.MaxTries ? "max"
                               : (result === PamResult.Error ? "error" : "fail")
                root.lockBuffer = ""
                root.lockShake++
                retryTimer.restart()
            }
        }
    }
    Timer {
        id: retryTimer
        interval: 700
        onTriggered: if (sessionLock.locked && !pam.active) pam.start()
    }

    WlSessionLock {
        id: sessionLock

        WlSessionLockSurface {
            color: pal.bg

            Item {
                id: scene
                anchors.fill: parent
                focus: true
                Component.onCompleted: forceActiveFocus()

                readonly property string stateText: ({
                    "": "ENTER PASSWORD", busy: "VERIFYING", fail: "ACCESS DENIED",
                    max: "TOO MANY ATTEMPTS", error: "AUTH ERROR"
                })[root.lockState] || "ENTER PASSWORD"

                Keys.onPressed: event => {
                    if (root.lockState === "busy") { event.accepted = true; return }
                    const k = event.key
                    const mods = event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)
                    if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                        root.lockSubmit()
                    } else if (k === Qt.Key_Backspace) {
                        root.lockBuffer = root.lockBuffer.slice(0, -1)
                    } else if (k === Qt.Key_Escape || ((event.modifiers & Qt.ControlModifier) && k === Qt.Key_U)) {
                        root.lockBuffer = ""
                    } else if (!mods && event.text.length > 0
                               && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
                        root.lockBuffer += event.text
                    } else {
                        return
                    }
                    if (root.lockState !== "" && root.lockState !== "busy") root.lockState = ""
                    event.accepted = true
                }

                MouseArea { anchors.fill: parent; onClicked: scene.forceActiveFocus() }

                // faint scanlines
                Repeater {
                    model: Math.ceil(scene.height / pal.snap(6))
                    Rectangle {
                        required property int index
                        y: index * pal.snap(6)
                        width: scene.width
                        height: pal.rule
                        color: pal.line
                        opacity: 0.5
                        antialiasing: false
                    }
                }

                // frame: hairline + heavy corner brackets
                Rectangle {
                    x: pal.snap(28); y: pal.snap(28)
                    width: pal.snap(scene.width - 2 * x)
                    height: pal.snap(scene.height - 2 * y)
                    color: "transparent"
                    border.color: pal.edge
                    border.width: pal.rule
                    antialiasing: false
                }
                Repeater {
                    model: 4
                    Item {
                        id: corner
                        required property int index
                        readonly property bool atRight: index % 2 === 1
                        readonly property bool atBottom: index >= 2
                        readonly property real m: pal.snap(28)
                        readonly property real len: pal.snap(34)
                        readonly property real t: pal.u(2 * pal.bu)
                        width: len
                        height: len
                        x: atRight ? pal.snap(scene.width - m - len) : m
                        y: atBottom ? pal.snap(scene.height - m - len) : m
                        Rectangle { x: 0; y: corner.atBottom ? corner.len - corner.t : 0; width: corner.len; height: corner.t; color: pal.fg; antialiasing: false }
                        Rectangle { x: corner.atRight ? corner.len - corner.t : 0; y: 0; width: corner.t; height: corner.len; color: pal.fg; antialiasing: false }
                    }
                }

                // corner captions
                Cap { x: pal.snap(52); y: pal.snap(46); text: "SESSION LOCKED" }
                Item {
                    visible: root.batPresent
                    width: lockBat.width + pal.snap(10) + lockBatTxt.width
                    height: lockBat.height
                    x: pal.snap(scene.width - width - 52)
                    y: pal.snap(46)
                    Ticks {
                        id: lockBat
                        count: 10
                        filled: Math.max(1, Math.round(root.batLevel * 10))
                        warn: root.batLow
                    }
                    Cap {
                        id: lockBatTxt
                        x: lockBat.width + pal.snap(10)
                        y: lockBatTxt.midY(parent.height)
                        text: Math.round(root.batLevel * 100) + "%"
                    }
                }
                Cap {
                    id: userCap
                    x: pal.snap(52)
                    y: pal.snap(scene.height - height - 46)
                    text: "USER  " + (Quickshell.env("USER") || "").toUpperCase()
                }

                // centre: clock, date, seconds, password
                Item {
                    id: center
                    width: pal.snap(420)
                    height: col.implicitHeight
                    x: pal.snap((scene.width - width) / 2)
                    y: pal.snap((scene.height - height) / 2 - scene.height * 0.03)

                    ColumnLayout {
                        id: col
                        width: parent.width
                        spacing: pal.snap(10)

                        // 112 physical px = 4x Terminus 28: a pixel-perfect giant
                        Centered {
                            text: Qt.formatDateTime(clock.date, "HH:mm")
                            pixelSize: Math.round(112 / pal.dpr)
                        }
                        Ticks {
                            stretch: true
                            count: 60
                            filled: clock.date.getSeconds() + 1
                        }
                        Centered {
                            text: Qt.formatDate(clock.date, "dddd, d MMMM yyyy").toUpperCase()
                            color: pal.dim
                        }
                        Item { implicitHeight: pal.snap(34) }

                        Item {
                            id: auth
                            Layout.fillWidth: true
                            implicitHeight: authCol.implicitHeight
                            transform: Translate { id: shakeT }

                            ColumnLayout {
                                id: authCol
                                width: parent.width
                                spacing: pal.snap(10)
                                Centered { text: scene.stateText }
                                Ticks {
                                    stretch: true
                                    count: 48
                                    filled: Math.min(48, root.lockBuffer.length)
                                    warn: root.lockState !== "" && root.lockState !== "busy"
                                }
                                Centered { text: "ENTER  UNLOCK     ESC  CLEAR"; color: pal.dim }
                            }
                        }
                    }
                }

                SequentialAnimation {
                    id: shakeAnim
                    NumberAnimation { target: shakeT; property: "x"; to: pal.snap(-12); duration: 45 }
                    NumberAnimation { target: shakeT; property: "x"; to: pal.snap(12);  duration: 80 }
                    NumberAnimation { target: shakeT; property: "x"; to: pal.snap(-8);  duration: 70 }
                    NumberAnimation { target: shakeT; property: "x"; to: pal.snap(8);   duration: 70 }
                    NumberAnimation { target: shakeT; property: "x"; to: 0;             duration: 45 }
                }
                Connections {
                    target: root
                    function onLockShakeChanged() { shakeAnim.restart() }
                }
            }
        }
    }

    // =====================================================================
    //  One bar + one popup per screen
    // =====================================================================
    Variants {
        model: Quickshell.screens

        Scope {
            id: scope
            required property var modelData

            // ------------------------------------------------------ bar
            PanelWindow {
                id: bar
                screen: scope.modelData
                anchors { top: true; left: true; right: true }
                implicitHeight: 32
                color: pal.bg

                property string openPopup: ""
                property string prevPopup: ""
                property real anchorX: 0

                // workspaces for this screen (ext-workspace-v1 via Quickshell.WindowManager)
                property var proj: root.wm ? root.wm.projection(scope.modelData) : null
                readonly property var wsModel: root.wsList(proj)
                readonly property int activeIdx: {
                    const l = wsModel
                    for (let i = 0; i < l.length; i++) if (l[i].active) return i
                    return -1
                }
                property bool osdArmed: false
                property bool osdShown: false
                Timer { running: true; interval: 1500; onTriggered: bar.osdArmed = true }   // ignore startup
                Timer { id: osdTimer; interval: root.osdMs; onTriggered: bar.osdShown = false }
                onActiveIdxChanged: if (osdArmed && activeIdx >= 0 && root.workspaceOsd) {
                    osdShown = true
                    osdTimer.restart()
                }

                function toggle(name, item) {
                    if (openPopup === name) { openPopup = ""; return }
                    anchorX = item.mapToItem(null, item.width / 2, 0).x
                    openPopup = name
                }
                onOpenPopupChanged: {
                    if (prevPopup === "bluetooth") root.btStopScan()
                    if (openPopup === "wifi") root.wifiRescan()
                    if (openPopup === "calendar") root.calReset()
                    if (openPopup === "battery") root.tlpRefresh()
                    root.pendingPower = ""
                    prevPopup = openPopup
                }

                // background: bottom hairline + scroll anywhere on the bar = switch workspace
                Item {
                    anchors.fill: parent
                    WheelHandler {
                        onWheel: event => root.wsStep(bar.proj, event.angleDelta.y > 0 ? -1 : 1)
                    }
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: pal.rule
                        color: pal.line
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: pal.snap(8)
                    anchors.rightMargin: pal.snap(8)
                    anchors.bottomMargin: pal.rule
                    spacing: 0

                    // ---- workspaces (click or scroll) ----
                    Repeater {
                        model: bar.wsModel

                        Item {
                            id: ws
                            required property var modelData
                            required property int index
                            readonly property bool current: modelData.active
                            Layout.fillHeight: true
                            implicitWidth: pal.snap(30)

                            Txt {
                                id: wsTxt
                                x: pal.snap((ws.width - width) / 2)
                                y: wsTxt.midY(ws.height)
                                text: ws.index + 1
                            }
                            Underline {
                                visible: ws.current || wsMouse.containsMouse
                                color: ws.current ? pal.accent : pal.edge
                                width: pal.snap(16)
                                x: pal.snap((ws.width - width) / 2)
                                y: ws.height - height - pal.snap(4)
                            }
                            MouseArea {
                                id: wsMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: if (ws.modelData.canActivate) ws.modelData.activate()
                                onWheel: wheel => root.wsStep(bar.proj, wheel.angleDelta.y > 0 ? -1 : 1)
                            }
                        }
                    }

                    VSep { visible: bar.wsModel.length > 0 }

                    // ---- open windows (monochrome) ----
                    Repeater {
                        model: ToplevelManager.toplevels

                        Item {
                            id: win
                            required property var modelData
                            Layout.fillHeight: true
                            implicitWidth: pal.snap(30)

                            MonoIcon {
                                width: pal.snap(16)
                                height: width
                                x: pal.snap((win.width - width) / 2)
                                y: pal.snap((win.height - height) / 2)
                                level: (winMouse.containsMouse || win.modelData.activated) ? 1.0 : 0.55
                                source: {
                                    const e = DesktopEntries.heuristicLookup(win.modelData.appId)
                                    return Quickshell.iconPath(e ? e.icon : win.modelData.appId, "application-x-executable")
                                }
                            }
                            Underline {
                                visible: win.modelData.activated || winMouse.containsMouse
                                color: win.modelData.activated ? pal.accent : pal.edge
                                width: pal.snap(16)
                                x: pal.snap((win.width - width) / 2)
                                y: win.height - height - pal.snap(4)
                            }
                            MouseArea {
                                id: winMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: win.modelData.activate()
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // ---- tray (monochrome) ----
                    Repeater {
                        model: SystemTray.items

                        Item {
                            id: trayItem
                            required property var modelData
                            Layout.fillHeight: true
                            implicitWidth: pal.snap(26)

                            MonoIcon {
                                width: pal.snap(16)
                                height: width
                                x: pal.snap((trayItem.width - width) / 2)
                                y: pal.snap((trayItem.height - height) / 2)
                                source: trayItem.modelData.icon
                                level: trayMouse.containsMouse ? 1.0 : 0.7
                            }
                            MouseArea {
                                id: trayMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: mouse => mouse.button === Qt.LeftButton
                                    ? trayItem.modelData.activate() : trayItem.modelData.secondaryActivate()
                            }
                        }
                    }

                    VSep {}

                    // ---- wifi / bluetooth / volume / battery / clock / power ----
                    BarBtn {
                        id: wifiBtn
                        text: root.wifiOn ? "WIFI" : "WIFI OFF"
                        lit: root.wifiOn && root.activeSsid !== ""
                        active: bar.openPopup === "wifi"
                        onClicked: bar.toggle("wifi", wifiBtn)
                    }
                    BarBtn {
                        id: btBtn
                        text: root.btOn ? "BT" : "BT OFF"
                        lit: root.btConnected
                        active: bar.openPopup === "bluetooth"
                        onClicked: bar.toggle("bluetooth", btBtn)
                    }
                    BarBtn {
                        id: volBtn
                        text: root.muted ? "MUTE" : "VOL " + Math.round(root.volume * 100) + "%"
                        phones: root.headphones
                        active: bar.openPopup === "audio"
                        onClicked: bar.toggle("audio", volBtn)
                        onScrolled: delta => root.setVolume(root.volume + (delta > 0 ? 0.02 : -0.02))
                    }
                    BarBtn {
                        id: batBtn
                        visible: root.batPresent
                        level: root.batLevel
                        low: root.batLow
                        plus: root.batCharging
                        active: bar.openPopup === "battery"
                        onClicked: bar.toggle("battery", batBtn)
                    }
                    BarBtn {
                        id: clockBtn
                        text: Qt.formatDateTime(clock.date, "HH:mm:ss")
                        active: bar.openPopup === "calendar"
                        onClicked: bar.toggle("calendar", clockBtn)
                    }
                    BarBtn {
                        id: pwrBtn
                        text: "PWR"
                        active: bar.openPopup === "power"
                        onClicked: bar.toggle("power", pwrBtn)
                    }
                }
            }

            // ------------------------------- click outside = close popup
            PanelWindow {
                screen: scope.modelData
                visible: bar.openPopup !== ""
                anchors { top: true; bottom: true; left: true; right: true }
                margins.top: bar.implicitHeight
                exclusionMode: ExclusionMode.Ignore
                color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: bar.openPopup = ""
                }
            }

            // ------------- the popup itself: a real layer surface on top
            PanelWindow {
                id: menu
                screen: scope.modelData
                visible: bar.openPopup !== ""
                WlrLayershell.layer: WlrLayer.Overlay
                exclusionMode: ExclusionMode.Ignore
                anchors { top: true; left: true }
                color: "transparent"

                readonly property real pad: pal.snap(12)

                implicitWidth: Math.ceil(frame.width)
                implicitHeight: Math.ceil(frame.height)
                margins.top: bar.implicitHeight + 4
                margins.left: Math.max(6, Math.min(scope.modelData.width - implicitWidth - 6,
                                                   Math.round(bar.anchorX - implicitWidth / 2)))

                readonly property Item activeCol:
                    bar.openPopup === "calendar" ? calCol
                    : bar.openPopup === "audio" ? audCol
                    : bar.openPopup === "wifi" ? wifiCol
                    : bar.openPopup === "bluetooth" ? btCol
                    : bar.openPopup === "battery" ? batCol
                    : pwrCol

                Rectangle {
                    id: frame
                    width: menu.activeCol.width + 2 * menu.pad
                    height: menu.activeCol.implicitHeight + 2 * menu.pad
                    color: pal.bg
                    border.color: pal.edge
                    border.width: pal.rule
                    radius: 0
                    antialiasing: false

                    // ---------------- calendar ----------------
                    ColumnLayout {
                        id: calCol
                        visible: bar.openPopup === "calendar"
                        x: menu.pad; y: menu.pad
                        width: pal.snap(224)
                        spacing: pal.snap(6)

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            BarBtn { compact: true; text: "<"; onClicked: root.calStep(-1) }
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                implicitHeight: monthTxt.height
                                Txt {
                                    id: monthTxt
                                    x: pal.snap((parent.width - width) / 2)
                                    y: monthTxt.midY(parent.height)
                                    text: root.monthNames[root.calMonth] + " " + root.calYear
                                }
                            }
                            BarBtn { compact: true; text: ">"; onClicked: root.calStep(1) }
                        }

                        Grid {
                            Layout.alignment: Qt.AlignHCenter
                            columns: 7

                            Repeater {
                                model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                                Item {
                                    id: wd
                                    required property string modelData
                                    width: pal.snap(32); height: pal.snap(24)
                                    Txt {
                                        id: wdTxt
                                        x: pal.snap((wd.width - width) / 2)
                                        y: wdTxt.midY(wd.height)
                                        text: wd.modelData
                                        color: pal.dim
                                    }
                                }
                            }
                            Repeater {
                                model: 42
                                Item {
                                    id: cell
                                    required property int index
                                    readonly property int day: index - root.calOffset + 1
                                    readonly property bool valid: day >= 1 && day <= root.calDays
                                    readonly property bool isToday: valid
                                        && day === root.today.getDate()
                                        && root.calMonth === root.today.getMonth()
                                        && root.calYear === root.today.getFullYear()
                                    width: pal.snap(32); height: pal.snap(26)

                                    Txt {
                                        id: dayTxt
                                        visible: cell.valid
                                        x: pal.snap((cell.width - width) / 2)
                                        y: dayTxt.midY(cell.height)
                                        text: cell.day
                                    }
                                    Underline {
                                        visible: cell.isToday
                                        width: pal.snap(16)
                                        x: pal.snap((cell.width - width) / 2)
                                        y: cell.height - height
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: dateTxt.height
                            Cap {
                                id: dateTxt
                                x: pal.snap((parent.width - width) / 2)
                                text: Qt.formatDate(root.today, "dddd, d MMMM yyyy")
                            }
                        }
                    }

                    // ---------------- audio ----------------
                    ColumnLayout {
                        id: audCol
                        visible: bar.openPopup === "audio"
                        x: menu.pad; y: menu.pad
                        width: pal.snap(280)
                        spacing: pal.snap(6)

                        RowLayout {
                            Layout.fillWidth: true
                            Cap { Layout.fillWidth: true; text: "VOLUME" }
                            Txt { text: Math.round(root.volume * 100) + "%" }
                        }
                        Fader { value: root.volume; onMoved: v => root.setVolume(v) }
                        Entry {
                            label: root.muted ? "unmute" : "mute"
                            active: root.muted
                            onClicked: root.toggleMute()
                        }
                        Sep {}
                        Cap { text: "OUTPUT" }
                        Repeater {
                            model: Pipewire.nodes.values.filter(n => n.isSink && !n.isStream)
                            Entry {
                                required property var modelData
                                label: modelData.description || modelData.nickname || modelData.name
                                active: Pipewire.defaultAudioSink === modelData
                                onClicked: Pipewire.preferredDefaultAudioSink = modelData
                            }
                        }
                    }

                    // ---------------- wifi ----------------
                    ColumnLayout {
                        id: wifiCol
                        visible: bar.openPopup === "wifi"
                        x: menu.pad; y: menu.pad
                        width: pal.snap(300)
                        spacing: pal.snap(6)

                        RowLayout {
                            Layout.fillWidth: true
                            Cap { Layout.fillWidth: true; text: "WI-FI" }
                            BarBtn {
                                compact: true
                                text: root.wifiOn ? "ON" : "OFF"
                                lit: root.wifiOn
                                onClicked: root.wifiRun(["nmcli", "radio", "wifi", root.wifiOn ? "off" : "on"])
                            }
                        }
                        Cap {
                            visible: !root.wifiOn || root.networks.length === 0
                            text: root.wifiOn ? "no networks found" : "wi-fi is off"
                        }
                        Repeater {
                            model: root.wifiOn ? root.networks.slice(0, 10) : []
                            Entry {
                                required property var modelData
                                label: modelData.ssid
                                detail: modelData.signal + "%" + (modelData.secure ? " *" : "")
                                active: modelData.active
                                onClicked: root.wifiRun(modelData.active
                                    ? ["nmcli", "connection", "down", "id", modelData.ssid]
                                    : ["nmcli", "dev", "wifi", "connect", modelData.ssid])
                            }
                        }
                        Sep {}
                        Entry {
                            label: "network settings"
                            onClicked: Quickshell.execDetached(["nm-connection-editor"])
                        }
                    }

                    // ---------------- bluetooth ----------------
                    ColumnLayout {
                        id: btCol
                        visible: bar.openPopup === "bluetooth"
                        x: menu.pad; y: menu.pad
                        width: pal.snap(300)
                        spacing: pal.snap(6)

                        RowLayout {
                            Layout.fillWidth: true
                            Cap { Layout.fillWidth: true; text: "BLUETOOTH" }
                            BarBtn {
                                compact: true
                                text: root.btOn ? "ON" : "OFF"
                                lit: root.btOn
                                onClicked: if (root.btAdapter) root.btAdapter.enabled = !root.btAdapter.enabled
                            }
                        }
                        Cap {
                            visible: !root.btOn
                            text: root.btAdapter ? "bluetooth is off" : "no adapter found"
                        }
                        Entry {
                            visible: root.btOn
                            label: root.btScanning ? "scanning... (click to stop)" : "scan for devices"
                            active: root.btScanning
                            onClicked: root.btAdapter.discovering = !root.btAdapter.discovering
                        }
                        Repeater {
                            model: Bluetooth.devices
                            Entry {
                                required property var modelData
                                visible: root.btOn && (modelData.paired || modelData.connected || root.btScanning)
                                label: modelData.name || modelData.address
                                detail: modelData.connected ? "connected" : (modelData.paired ? "paired" : "")
                                active: modelData.connected
                                onClicked: {
                                    if (modelData.connected) modelData.disconnect()
                                    else if (modelData.paired) modelData.connect()
                                    else modelData.pair()
                                }
                            }
                        }
                    }

                    // ---------------- battery ----------------
                    ColumnLayout {
                        id: batCol
                        visible: bar.openPopup === "battery"
                        x: menu.pad; y: menu.pad
                        width: pal.snap(280)
                        spacing: pal.snap(6)

                        RowLayout {
                            Layout.fillWidth: true
                            Cap { Layout.fillWidth: true; text: "BATTERY" }
                            Txt { text: Math.round(root.batLevel * 100) + "%" }
                        }

                        Ticks {
                            stretch: true
                            count: 40
                            filled: Math.round(root.batLevel * 40)
                            warn: root.batLow
                        }

                        Stat { label: "state"; value: root.batStateText }
                        Stat { label: root.batCharging ? "full in" : "remaining"; value: root.batTime }
                        Stat { label: "power"; value: root.batPower }

                        Sep {}
                        Cap { text: "TLP" }
                        Stat { label: "source"; value: UPower.onBattery ? "battery" : "AC" }
                        Stat { label: "charge limit"; value: root.tlpLimit }
                        Cap { text: "POWER PROFILE" }
                        Entry {
                            label: "power saver"
                            active: PowerProfiles.profile === PowerProfile.PowerSaver
                            onClicked: PowerProfiles.profile = PowerProfile.PowerSaver
                        }
                        Entry {
                            label: "balanced"
                            active: PowerProfiles.profile === PowerProfile.Balanced
                            onClicked: PowerProfiles.profile = PowerProfile.Balanced
                        }
                        Entry {
                            visible: PowerProfiles.hasPerformanceProfile !== false
                            label: "performance"
                            active: PowerProfiles.profile === PowerProfile.Performance
                            onClicked: PowerProfiles.profile = PowerProfile.Performance
                        }
                        Sep {}
                        Entry {
                            label: "charge to 100% now"
                            onClicked: {
                                Quickshell.execDetached(["pkexec", "tlp", "fullcharge"])
                                bar.openPopup = ""
                            }
                        }
                        Entry {
                            label: "restore charge limit"
                            onClicked: {
                                Quickshell.execDetached(["pkexec", "tlp", "setcharge"])
                                bar.openPopup = ""
                            }
                        }
                    }

                    // ---------------- power menu ----------------
                    ColumnLayout {
                        id: pwrCol
                        visible: bar.openPopup === "power"
                        x: menu.pad; y: menu.pad
                        width: pal.snap(240)
                        spacing: pal.snap(4)

                        Cap { text: "SESSION" }
                        Repeater {
                            model: root.powerActions
                            Entry {
                                required property var modelData
                                label: modelData.label
                                detail: root.pendingPower === modelData.id ? "click to confirm" : ""
                                active: root.pendingPower === modelData.id
                                onClicked: if (root.powerActivate(modelData)) bar.openPopup = ""
                            }
                        }
                    }
                }
            }

            // ------------------------- workspace switch popup (click-through)
            PanelWindow {
                id: osd
                screen: scope.modelData
                visible: root.workspaceOsd && (bar.osdShown || osdFrame.opacity > 0)
                WlrLayershell.layer: WlrLayer.Overlay
                exclusionMode: ExclusionMode.Ignore
                color: "transparent"
                mask: Region {}
                implicitWidth: Math.ceil(osdFrame.width)
                implicitHeight: Math.ceil(osdFrame.height)

                Rectangle {
                    id: osdFrame
                    readonly property real pad: pal.snap(16)
                    width: osdCol.width + 2 * pad
                    height: osdCol.implicitHeight + 2 * pad
                    color: pal.bg
                    border.color: pal.edge
                    border.width: pal.rule
                    antialiasing: false
                    opacity: bar.osdShown ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }

                    ColumnLayout {
                        id: osdCol
                        x: osdFrame.pad
                        y: osdFrame.pad
                        width: Math.max(pal.snap(180), boxes.implicitWidth)
                        spacing: pal.snap(10)

                        Cap { text: "WORKSPACE" }
                        Row {
                            id: boxes
                            spacing: pal.snap(8)
                            Repeater {
                                model: bar.wsModel
                                Rectangle {
                                    id: box
                                    required property var modelData
                                    required property int index
                                    width: pal.snap(30)
                                    height: width
                                    color: modelData.active ? pal.fg : "transparent"
                                    border.color: pal.fg
                                    border.width: pal.rule
                                    antialiasing: false
                                    Txt {
                                        id: boxTxt
                                        text: box.index + 1
                                        color: box.modelData.active ? pal.bg : pal.fg
                                        x: pal.snap((box.width - width) / 2)
                                        y: boxTxt.midY(box.height)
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
