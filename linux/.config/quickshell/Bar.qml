import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.Mpris

// Barra no mesmo layout/visual do waybar (waybar/config.jsonc + style.css):
//   esquerda: terminal, workspaces, mpris
//   centro:   scratchpad
//   direita:  cpu, memória, disco, rede, tailscale, bluetooth, volume, brilho,
//             inibir suspensão, gammastep, tray, relógio, power
PanelWindow {
  id: bar

  readonly property string textFont: "Iosevka Charon"   // fonte do waybar
  readonly property string iconFont: "JetBrainsMono Nerd Font"
  readonly property color accent: "#85448E"              // @trasse
  readonly property color laranja: "#ffa000"
  readonly property color invBg: "white"                 // módulo "activated"
  readonly property color invFg: "#4d3e63"               // @bg

  property bool calendarOpen: false

  // ── geometria (waybar: height 37, margin 5) ─────────────────────────────
  readonly property int barMargin: 5
  readonly property int barHeight: 37

  anchors {
    top: true
    left: true
    right: true
  }
  margins {
    top: bar.barMargin
    left: bar.barMargin
    right: bar.barMargin
  }
  // margem de baixo fica dentro da janela, para a zona exclusiva incluí-la
  implicitHeight: barHeight + barMargin
  color: "transparent"

  // ── workspaces (Hyprland via IPC; sway via swaymsg) ─────────────────────
  // HYPRLAND_INSTANCE_SIGNATURE vence: um SWAYSOCK velho pode ter sobrado no ambiente
  readonly property bool isSway: !Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") && !!Quickshell.env("SWAYSOCK")
  // persistent-workspaces 1..4, mais qualquer outro workspace em uso
  readonly property int minWorkspaces: 4
  readonly property var wsIds: {
    const used = bar.isSway
      ? bar.swayWorkspaces.map(w => w.num)
      : Hyprland.workspaces.values.map(w => w.id);
    const ids = [];
    for (let i = 1; i <= bar.minWorkspaces; i++) ids.push(i);
    for (const id of used) if (id > 0 && !ids.includes(id)) ids.push(id);
    return ids.sort((a, b) => a - b);
  }
  property var swayWorkspaces: []

  Process {
    id: swayWsQuery
    command: ["swaymsg", "-t", "get_workspaces"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { bar.swayWorkspaces = JSON.parse(text); } catch (e) {}
      }
    }
  }

  Process {
    running: bar.isSway
    command: ["swaymsg", "-t", "subscribe", "-m", "[\"workspace\"]"]
    stdout: SplitParser {
      onRead: data => swayWsQuery.running = true
    }
  }

  Component.onCompleted: if (bar.isSway) swayWsQuery.running = true

  function wsGo(n) {
    if (bar.isSway) Quickshell.execDetached(["swaymsg", "workspace", "number", String(n)]);
    else Hyprland.dispatch("workspace " + n);
  }
  function wsScroll(delta) {
    const dir = delta > 0 ? "next_on_output" : "prev_on_output";
    if (bar.isSway) Quickshell.execDetached(["swaymsg", "workspace", dir]);
    else Hyprland.dispatch("workspace " + (delta > 0 ? "e+1" : "e-1"));
  }

  // ── scratchpad (sway: __i3_scratch; Hyprland: special:magic) ────────────
  property int swayScratch: 0
  readonly property int scratchCount: {
    if (bar.isSway) return bar.swayScratch;
    const ws = Hyprland.workspaces.values.find(w => w.name === "special:magic");
    return ws ? ws.toplevels.values.length : 0;
  }

  Process {
    id: swayScratchProc
    command: ["sh", "-c", "swaymsg -t get_tree | jq '[.. | select(.name? == \"__i3_scratch\") | .floating_nodes[]] | length'"]
    stdout: StdioCollector {
      onStreamFinished: bar.swayScratch = parseInt(text) || 0
    }
  }
  Timer {
    interval: 2000
    running: bar.isSway
    repeat: true
    triggeredOnStart: true
    onTriggered: swayScratchProc.running = true
  }

  // ── cpu / memória (interval 2) ──────────────────────────────────────────
  property var cpuPrev: null
  property int cpuUsage: 0
  property int memPercent: 0
  property string memTip: ""

  Process {
    id: statProc
    command: ["sh", "-c", "head -1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo"]
    stdout: StdioCollector {
      onStreamFinished: {
        const lines = text.trim().split("\n");
        const f = lines[0].trim().split(/\s+/).slice(1).map(Number);
        const idle = f[3] + (f[4] || 0);
        const total = f.reduce((a, b) => a + b, 0);
        if (bar.cpuPrev) {
          const dt = total - bar.cpuPrev.total;
          if (dt > 0) bar.cpuUsage = Math.round(100 * (1 - (idle - bar.cpuPrev.idle) / dt));
        }
        bar.cpuPrev = { idle: idle, total: total };

        let memTotal = 0, memAvail = 0;
        for (const l of lines.slice(1)) {
          const kb = parseInt(l.split(/\s+/)[1]);
          if (l.startsWith("MemTotal")) memTotal = kb;
          else memAvail = kb;
        }
        if (memTotal > 0) {
          const used = memTotal - memAvail;
          bar.memPercent = Math.round(100 * used / memTotal);
          const gib = kb => (kb / 1048576).toFixed(1);
          bar.memTip = "RAM: " + gib(used) + " / " + gib(memTotal) + " GiB";
        }
      }
    }
  }
  Timer {
    interval: 2000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: statProc.running = true
  }

  // ── disco / (interval 30) ───────────────────────────────────────────────
  property int diskFreePercent: 0
  property string diskTip: ""

  Process {
    id: diskProc
    command: ["sh", "-c", "df -B1 --output=size,used,avail / | tail -1"]
    stdout: StdioCollector {
      onStreamFinished: {
        const [size, used, avail] = text.trim().split(/\s+/).map(Number);
        if (!size) return;
        bar.diskFreePercent = Math.round(100 * avail / size);
        bar.diskTip = "SSD: " + bar.human(used) + " / " + bar.human(size) + " (" + bar.human(avail) + " livre)";
      }
    }
  }
  Timer {
    interval: 30000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: diskProc.running = true
  }

  function human(bytes) {
    const units = ["B", "KiB", "MiB", "GiB", "TiB"];
    let i = 0;
    while (bytes >= 1024 && i < units.length - 1) { bytes /= 1024; i++; }
    return bytes.toFixed(1) + " " + units[i];
  }

  // ── rede (wifi wlp3s0*) ─────────────────────────────────────────────────
  // saída: estado|ssid|sinal|ip/cidr|gateway
  property string netState: ""
  property string netSsid: ""
  property int netSignal: 0
  property string netAddr: ""
  property string netGw: ""

  Process {
    id: netProc
    command: ["sh", "-c",
      "export LC_ALL=C; d=$(nmcli -t -f DEVICE,TYPE dev | awk -F: '$2==\"wifi\" && $1 ~ /^wlp3s0/ {print $1; exit}'); " +
      "[ -z \"$d\" ] && { echo 'none||0||'; exit; }; " +
      "st=$(nmcli -g GENERAL.STATE dev show \"$d\" | sed 's/^[0-9]* (\\(.*\\))/\\1/'); " +
      "ssid=$(nmcli -g GENERAL.CONNECTION dev show \"$d\"); " +
      "sig=$(nmcli -t -f active,signal dev wifi list ifname \"$d\" --rescan no 2>/dev/null | awk -F: '$1==\"yes\"{print $2; exit}'); " +
      "ip=$(nmcli -g IP4.ADDRESS dev show \"$d\" | head -1 | cut -d'|' -f1 | tr -d ' '); " +
      "gw=$(nmcli -g IP4.GATEWAY dev show \"$d\"); " +
      "echo \"$st|$ssid|${sig:-0}|$ip|$gw\""]
    stdout: StdioCollector {
      onStreamFinished: {
        const p = text.trim().split("|");
        bar.netState = p[0] || "";
        bar.netSsid = p[1] || "";
        bar.netSignal = parseInt(p[2]) || 0;
        bar.netAddr = p[3] || "";
        bar.netGw = p[4] || "";
      }
    }
  }
  Timer {
    interval: 2000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: netProc.running = true
  }

  // ── tailscale (mesmo script do waybar, saída JSON) ──────────────────────
  property string tsText: ""
  property string tsClass: ""
  property string tsTip: ""

  Process {
    id: tsProc
    command: [Quickshell.env("HOME") + "/.local/bin/tailscale-waybar.sh"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const j = JSON.parse(text);
          // o texto vem como "<span ...>ícone</span>   N": fica só o "N"
          bar.tsText = (j.text || "").replace(/<span[^>]*>.*?<\/span>/, "").trim();
          bar.tsClass = j.class || "";
          bar.tsTip = j.tooltip || "";
        } catch (e) {}
      }
    }
  }
  Timer {
    interval: 2000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: tsProc.running = true
  }

  // ── bluetooth (some quando não há adaptador) ────────────────────────────
  readonly property var btAdapter: Bluetooth.defaultAdapter
  readonly property bool btOn: !!btAdapter && btAdapter.enabled
  readonly property var btConnected: Bluetooth.devices.values.filter(d => d.connected)

  // ── áudio ───────────────────────────────────────────────────────────────
  PwObjectTracker {
    objects: [Pipewire.defaultAudioSink]
  }
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property int volume: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
  readonly property bool muted: !sink || !sink.audio || sink.audio.muted
  readonly property bool sinkBluetooth: !!sink && (sink.name || "").startsWith("bluez")
  readonly property string volBlocks: {
    const n = Math.max(0, Math.min(10, Math.floor(bar.volume / 10)));
    return "█".repeat(n) + "░".repeat(10 - n);
  }

  // ── brilho (some quando não há backlight, como no waybar) ───────────────
  property int backlight: -1

  Process {
    id: blProc
    command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -r \"$d/brightness\" ] && echo $(( $(cat $d/brightness) * 100 / $(cat $d/max_brightness) )) && exit; done; echo -1"]
    stdout: StdioCollector {
      onStreamFinished: bar.backlight = parseInt(text)
    }
  }
  Timer {
    interval: 2000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: blProc.running = true
  }

  // ── inibir suspensão (idle_inhibitor) ───────────────────────────────────
  property bool inhibitIdle: false
  IdleInhibitor {
    window: bar
    enabled: bar.inhibitIdle
  }

  // ── gammastep ───────────────────────────────────────────────────────────
  property bool gammaOn: false

  Process {
    id: gammaProc
    command: ["pgrep", "-x", "gammastep"]
    onExited: code => bar.gammaOn = code === 0
  }
  Timer {
    interval: 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: gammaProc.running = true
  }

  // ── mpris ───────────────────────────────────────────────────────────────
  readonly property var player: {
    const ps = Mpris.players.values;
    return ps.find(p => p.isPlaying) ?? ps[0] ?? null;
  }
  readonly property string mprisText: {
    const p = bar.player;
    if (!p) return "";
    // como o {dynamic} do waybar: corta os campos menos importantes primeiro
    const parts = [p.trackTitle, p.trackArtist, p.trackAlbum].filter(s => s && s.length);
    const max = 36;
    let s = parts.join(" - ");
    while (s.length > max && parts.length > 1) { parts.pop(); s = parts.join(" - "); }
    return s.length > max ? s.slice(0, max - 1) + "…" : s;
  }

  SystemClock {
    id: clock
    precision: SystemClock.Seconds
  }

  // ── módulo genérico: ícone (Nerd Font) + texto (Iosevka), com tooltip ───
  component Module: Rectangle {
    id: m

    property string icon: ""
    property string label: ""
    property string suffix: ""                 // texto extra depois do label (barrinha do volume)
    property color suffixColor: "white"
    property color iconColor: "white"
    property color labelColor: "white"
    property string tip: ""
    property bool inverted: false              // estilo ".activated" do waybar
    property color baseColor: "transparent"
    property color hoverColor: "transparent"
    property int radius_: 0
    property int minWidth: 22
    property int padH: 6
    property int gap: 8
    readonly property bool hovered: ma.containsMouse

    signal clicked(int button)
    signal scrolled(int delta)

    implicitHeight: 31
    implicitWidth: Math.max(minWidth, row.implicitWidth + padH * 2)
    radius: radius_
    color: inverted ? "white" : (hovered && hoverColor.a > 0 ? hoverColor : baseColor)

    Rectangle { // border-bottom 2px do estilo activated
      visible: m.inverted
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
      height: 2
      color: "white"
    }

    Row {
      id: row
      anchors.centerIn: parent
      spacing: m.icon !== "" && m.label !== "" ? m.gap : 0

      Text {
        visible: m.icon !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: m.icon
        color: m.inverted ? "#4d3e63" : m.iconColor
        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: 17
      }
      Text {
        visible: m.label !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: m.label
        textFormat: Text.PlainText
        color: m.inverted ? "#4d3e63" : m.labelColor
        font.family: "Iosevka Charon"
        font.pixelSize: 14
        font.bold: true
      }
      Text {
        visible: m.suffix !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: m.suffix
        textFormat: Text.PlainText
        color: m.suffixColor
        font.family: "Iosevka Charon"
        font.pixelSize: 14
        font.bold: true
      }
    }

    MouseArea {
      id: ma
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      cursorShape: Qt.PointingHandCursor
      onClicked: mouse => m.clicked(mouse.button)
      onWheel: wheel => m.scrolled(wheel.angleDelta.y)
    }

    property bool tipShown: false
    onHoveredChanged: if (!hovered) tipShown = false
    Timer {
      interval: 500
      running: m.hovered && m.tip !== ""
      onTriggered: m.tipShown = true
    }

    PopupWindow {
      visible: m.tipShown && m.tip !== ""
      anchor.item: m
      anchor.rect.x: m.width / 2
      anchor.rect.y: m.height + 10
      anchor.gravity: Edges.Bottom
      implicitWidth: tipText.implicitWidth + 20
      implicitHeight: tipText.implicitHeight + 14
      color: "transparent"

      Rectangle {
        anchors.fill: parent
        radius: 8
        color: Qt.rgba(0, 0, 0, 0.9)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)

        Text {
          id: tipText
          anchors.centerIn: parent
          text: m.tip.replace(/\n/g, "<br>")
          textFormat: Text.StyledText
          color: "white"
          font.family: "Iosevka Charon"
          font.pixelSize: 13
        }
      }
    }
  }

  // ── a barra ─────────────────────────────────────────────────────────────
  Rectangle {
    id: content
    anchors {
      left: parent.left
      right: parent.right
      top: parent.top
    }
    height: bar.barHeight
    radius: 15
    color: Qt.rgba(0, 0, 0, 0.85)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.14)

    // esquerda
    RowLayout {
      anchors.left: parent.left
      anchors.leftMargin: 3
      anchors.verticalCenter: parent.verticalCenter
      spacing: 0

      Module {
        icon: "\uF120"
        minWidth: 50
        padH: 5
        radius_: 15
        hoverColor: Qt.rgba(1, 1, 1, 0.14)
        Layout.margins: 2
        onClicked: Quickshell.execDetached(["ghostty"])
      }

      // workspaces
      Rectangle {
        Layout.leftMargin: 20
        Layout.rightMargin: 20
        radius: 15
        color: Qt.rgba(1, 1, 1, 0.1)
        implicitHeight: 31
        implicitWidth: wsRow.implicitWidth + 4

        WheelHandler {
          onWheel: event => bar.wsScroll(event.angleDelta.y < 0 ? 1 : -1)
        }

        Row {
          id: wsRow
          anchors.centerIn: parent
          spacing: 4

          Repeater {
            model: bar.wsIds
            delegate: Rectangle {
              id: wsBtn
              required property int modelData
              readonly property var wsIcons: ({ 1: "一", 2: "二", 3: "三", 4: "四", 5: "五",
                                                6: "六", 7: "七", 8: "八", 9: "九", 10: "十" })
              readonly property bool active: bar.isSway
                ? bar.swayWorkspaces.some(w => w.num === modelData && w.focused)
                : Hyprland.focusedWorkspace?.id === modelData
              radius: 15
              implicitWidth: Math.max(50, wsLabel.implicitWidth + 10)
              implicitHeight: 27
              color: active ? bar.accent : (wsMa.containsMouse ? Qt.rgba(0, 0, 0, 0.35) : "transparent")

              Text {
                id: wsLabel
                anchors.centerIn: parent
                text: wsBtn.wsIcons[wsBtn.modelData] ?? wsBtn.modelData
                color: "white"
                font.family: bar.textFont
                font.pixelSize: 14
                font.bold: true
              }

              MouseArea {
                id: wsMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: bar.wsGo(wsBtn.modelData)
              }
            }
          }
        }
      }

      // mpris
      Module {
        visible: bar.player !== null && bar.mprisText !== ""
        minWidth: 100
        icon: !bar.player ? ""
          : !bar.player.isPlaying ? "\uF04C"
          : (bar.player.identity || "").toLowerCase().includes("spotify") ? "\uF1BC" : "🎜"
        label: bar.mprisText
        baseColor: bar.player && !bar.player.isPlaying ? "#90b1b1" : "transparent"
        tip: bar.player ? [bar.player.identity, bar.player.trackTitle, bar.player.trackArtist, bar.player.trackAlbum]
                            .filter(s => s).join("\n") : ""
        Layout.leftMargin: 2
        Layout.rightMargin: 2
        onClicked: b => {
          if (!bar.player) return;
          if (b === Qt.LeftButton) bar.player.togglePlaying();
          else if (b === Qt.MiddleButton) bar.player.previous();
          else bar.player.next();
        }
      }
    }

    // centro: scratchpad
    Module {
      anchors.centerIn: parent
      visible: bar.scratchCount > 0
      icon: "\uF2D2"
      label: String(bar.scratchCount)
      radius_: 15
      baseColor: Qt.rgba(0, 0, 1, 0.25)
      tip: "scratchpad: " + bar.scratchCount + (bar.scratchCount === 1 ? " janela" : " janelas")
      onClicked: bar.isSway
        ? Quickshell.execDetached(["swaymsg", "scratchpad", "show"])
        : Hyprland.dispatch("togglespecialworkspace magic")
    }

    // direita
    RowLayout {
      anchors.right: parent.right
      anchors.rightMargin: 3
      anchors.verticalCenter: parent.verticalCenter
      spacing: 4

      Module {
        icon: "\uF4BC"
        label: bar.cpuUsage + "%"
        onClicked: Quickshell.execDetached(["ghostty", "-e", "btop"])
      }

      Module {
        icon: "\uEFC5"
        label: bar.memPercent + "%"
        tip: bar.memTip
      }

      Module {
        icon: "\uF0A0"
        label: bar.diskFreePercent + "% livre"
        tip: bar.diskTip
      }

      Module {
        icon: bar.netState === "connected" ? "\uF1EB" : ""
        label: bar.netState === "connected" ? bar.netSignal + "%"
             : bar.netState.startsWith("connecting") ? "wlp3s0 (No IP)"
             : "Disconnected ⚠"
        tip: bar.netState === "connected"
          ? bar.netSsid + " · " + bar.netSignal + "%\n" + bar.netAddr + " via " + bar.netGw
          : ""
        onClicked: b => {
          if (b === Qt.RightButton) Quickshell.execDetached(["nm-connection-editor"]);
          else Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/quickshell", "ipc", "call", "wifi", "toggle"]);
        }
      }

      Module {
        visible: bar.tsClass !== ""
        icon: bar.tsClass === "connected" || bar.tsClass === "exitnode" ? "\u{F0565}" : "\u{F099E}"
        label: bar.tsText
        inverted: bar.tsClass === "exitnode"
        iconColor: bar.tsClass === "connected" ? "#50fa7b" : Qt.rgba(1, 0, 0, 0.8)
        labelColor: iconColor
        tip: bar.tsTip
        onClicked: b => {
          if (b === Qt.RightButton) Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/tailscale-waybar.sh", "toggle"]);
          else Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/quickshell", "ipc", "call", "tailscale", "toggle"]);
        }
      }

      Module {
        visible: bar.btAdapter !== null
        icon: !bar.btOn ? "\u{F00B2}" : bar.btConnected.length > 0 ? "\u{F00B1}" : "\u{F00AF}"
        label: bar.btOn && bar.btConnected.length > 0 ? String(bar.btConnected.length) : ""
        iconColor: bar.btOn ? "white" : "#b0a89a"
        tip: !bar.btOn ? "Bluetooth desligado"
           : bar.btConnected.length === 0 ? "Bluetooth ligado"
           : bar.btConnected.map(d => d.name + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + "%" : "")).join("\n")
        onClicked: b => {
          if (b === Qt.RightButton) bar.btAdapter.enabled = !bar.btAdapter.enabled;
          else Quickshell.execDetached(["qs", "-p", Quickshell.env("HOME") + "/.config/quickshell", "ipc", "call", "bluetooth", "toggle"]);
        }
      }

      // volume: ícone e barrinha laranja, número branco
      Module {
        icon: bar.muted ? "\u{F0581}" : bar.sinkBluetooth ? "\u{F02CB}" : "\u{F057E}"
        label: bar.muted ? "mudo" : bar.volume + "%"
        iconColor: bar.muted ? "#b0a89a" : bar.laranja
        labelColor: bar.muted ? "#b0a89a" : "white"
        hoverColor: "#a37800"
        suffix: bar.muted ? "" : bar.volBlocks
        suffixColor: bar.laranja
        tip: bar.sink ? (bar.sink.description || bar.sink.name || "") : ""
        onClicked: Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/volume-osd.sh", "mute"])
        onScrolled: d => Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/volume-osd.sh", d > 0 ? "up" : "down"])

      }

      Module {
        visible: bar.backlight >= 0
        label: bar.backlight + "% " + ["🌑", "🌘", "🌗", "🌖", "🌕"][Math.min(4, Math.floor(bar.backlight / 20))]
      }

      Module {
        icon: bar.inhibitIdle ? "\uF06E" : "\uF070"
        inverted: bar.inhibitIdle
        tip: bar.inhibitIdle ? "Suspensão bloqueada" : "Suspensão liberada"
        onClicked: bar.inhibitIdle = !bar.inhibitIdle
      }

      Module {
        icon: bar.gammaOn ? "\uF186" : "\uF185"
        tip: bar.gammaOn ? "Nightlight is on" : "Nightlight is off"
        onClicked: {
          Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/gammastep.sh", "toggle"]);
          bar.gammaOn = !bar.gammaOn;
        }
      }

      // tray
      Row {
        visible: SystemTray.items.values.length > 0
        Layout.leftMargin: 8
        Layout.rightMargin: 8
        spacing: 8

        Repeater {
          model: SystemTray.items

          delegate: IconImage {
            id: trayIcon
            required property var modelData
            implicitSize: 18
            source: modelData.icon

            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              cursorShape: Qt.PointingHandCursor
              onClicked: mouse => {
                const item = trayIcon.modelData;
                if (mouse.button === Qt.LeftButton && !item.onlyMenu) {
                  item.activate();
                } else if (item.hasMenu) {
                  const p = trayIcon.mapToItem(null, 0, trayIcon.height + 8);
                  item.display(bar, p.x, p.y);
                }
              }
            }
          }
        }
      }

      Module {
        label: Qt.formatDateTime(clock.date, "ddd  dd/MM/yyyy - HH:mm:ss")
        onClicked: {
          if (!bar.calendarOpen) calendarPopup.viewDate = new Date();
          bar.calendarOpen = !bar.calendarOpen;
        }
      }

      Module {
        icon: "⏻"
        Layout.rightMargin: 4
        onClicked: Quickshell.execDetached([Quickshell.env("HOME") + "/.local/bin/power-menu.sh"])
      }
    }
  }

  // ── calendário (clique no relógio) ──────────────────────────────────────
  PanelWindow {
    id: calendarPopup
    visible: bar.calendarOpen

    property date viewDate: new Date()
    readonly property date today: new Date()

    readonly property var dayNames: ["D", "S", "T", "Q", "Q", "S", "S"]
    readonly property var monthNames: [
      "Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho",
      "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"
    ]

    readonly property var cells: {
      const y = viewDate.getFullYear();
      const m = viewDate.getMonth();
      const firstDow = new Date(y, m, 1).getDay();
      const totalDays = new Date(y, m + 1, 0).getDate();
      const prevTotalDays = new Date(y, m, 0).getDate();

      const out = [];
      for (let i = 0; i < firstDow; i++) {
        out.push({ day: prevTotalDays - firstDow + 1 + i, current: false, isToday: false });
      }
      for (let d = 1; d <= totalDays; d++) {
        const isToday = d === today.getDate() && m === today.getMonth() && y === today.getFullYear();
        out.push({ day: d, current: true, isToday: isToday });
      }
      let nextDay = 1;
      while (out.length < 42) {
        out.push({ day: nextDay, current: false, isToday: false });
        nextDay++;
      }
      return out;
    }

    function monthLabel() {
      return monthNames[viewDate.getMonth()] + " " + viewDate.getFullYear();
    }

    anchors {
      top: true
      right: true
    }

    margins {
      top: bar.barMargin + bar.barHeight + 8
      right: 20
    }

    implicitWidth: 260
    implicitHeight: 300
    color: "transparent"
    exclusiveZone: -1

    Rectangle {
      anchors.fill: parent
      radius: 15
      color: Qt.rgba(0, 0, 0, 0.85)
      border.width: 1
      border.color: Qt.rgba(1, 1, 1, 0.14)

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        RowLayout {
          Layout.fillWidth: true

          Text {
            text: "‹"
            color: "white"
            font.pixelSize: 18
            font.bold: true

            TapHandler {
              onTapped: calendarPopup.viewDate = new Date(calendarPopup.viewDate.getFullYear(), calendarPopup.viewDate.getMonth() - 1, 1)
            }
          }

          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: calendarPopup.monthLabel()
            color: "white"
            font.family: bar.textFont
            font.pixelSize: 15
            font.bold: true
          }

          Text {
            text: "›"
            color: "white"
            font.pixelSize: 18
            font.bold: true

            TapHandler {
              onTapped: calendarPopup.viewDate = new Date(calendarPopup.viewDate.getFullYear(), calendarPopup.viewDate.getMonth() + 1, 1)
            }
          }
        }

        GridLayout {
          Layout.fillWidth: true
          columns: 7
          rowSpacing: 6
          columnSpacing: 0

          Repeater {
            model: calendarPopup.dayNames
            delegate: Text {
              required property string modelData
              Layout.preferredWidth: 32
              horizontalAlignment: Text.AlignHCenter
              text: modelData
              color: Qt.rgba(1, 1, 1, 0.5)
              font.family: bar.textFont
              font.pixelSize: 12
              font.bold: true
            }
          }

          Repeater {
            model: calendarPopup.cells
            delegate: Rectangle {
              required property var modelData
              Layout.preferredWidth: 32
              Layout.preferredHeight: 28
              radius: 8
              color: modelData.isToday ? bar.accent : "transparent"

              Text {
                anchors.centerIn: parent
                text: modelData.day
                color: modelData.current ? "white" : Qt.rgba(1, 1, 1, 0.3)
                font.family: bar.textFont
                font.pixelSize: 12
                font.bold: modelData.isToday
              }
            }
          }
        }
      }
    }
  }
}
