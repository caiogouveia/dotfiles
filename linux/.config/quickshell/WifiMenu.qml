import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Popup de Wi-Fi aberto pelo módulo network do waybar.
// Mesmo visual/posicionamento do TailscaleMenu/PowerMenu. Aciona via:
//   qs -p ~/.config/quickshell ipc call wifi toggle
// Ações passam por ~/.local/bin/wifi-menu.sh (nmcli).
PanelWindow {
  id: root

  readonly property string uiFont: "JetBrainsMono Nerd Font"
  readonly property color accent: "#85448E"
  readonly property color green: "#50fa7b"
  readonly property color red: "#ff5555"
  readonly property string script: Quickshell.env("HOME") + "/.local/bin/wifi-menu.sh"

  property bool menuOpen: false
  property int selectedIndex: 0
  property real popX: -1
  property bool scanning: false
  property string askSsid: ""      // rede aguardando senha

  property bool radioOn: true
  property string connection: ""
  property var info: ({})          // ip, gw, dns, mac
  property var saved: []
  property var networks: []        // {ssid, signal, secure, inUse}
  property string dev: ""
  property int liveSignal: -1      // % ao vivo, mesma fórmula do waybar

  // mesma fórmula do waybar (network.cpp): ótimo em -45 dBm, mínimo -90 dBm
  function dbmToPct(dbm) {
    const v = Math.trunc(100 - (Math.abs(dbm - (-45)) / 45) * 100);
    return Math.max(0, Math.min(100, v));
  }

  function signalIcon(s) {
    if (s >= 75) return "󰤨";
    if (s >= 50) return "󰤥";
    if (s >= 25) return "󰤢";
    return "󰤟";
  }

  // campos do nmcli -t: ":" separa, "\:" é ":" literal
  function splitTerse(line, n) {
    const out = [];
    let cur = "";
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (c === "\\" && i + 1 < line.length) { cur += line[++i]; continue; }
      if (c === ":" && out.length < n - 1) { out.push(cur); cur = ""; continue; }
      cur += c;
    }
    out.push(cur);
    return out;
  }

  function parse(text) {
    const sec = {};
    let name = "";
    for (const l of text.split("\n")) {
      if (l.startsWith("##")) { name = l.slice(2); sec[name] = []; continue; }
      if (name) sec[name].push(l);
    }
    root.radioOn = (sec.radio || [])[0] === "enabled";
    root.dev = (sec.dev || [])[0] || "";
    const inf = sec.info || [];
    root.connection = inf[0] || "";
    root.info = {
      ip: (inf[1] || "").split(" | ")[0],
      gw: inf[2] || "",
      dns: (inf[3] || "").split(" | ")[0],
      mac: (inf[4] || "").replace(/\\:/g, ":")
    };
    root.saved = (sec.saved || []).filter(s => s.length > 0).map(s => s.replace(/\\:/g, ":"));

    const best = {};
    for (const l of sec.list || []) {
      if (!l) continue;
      const f = root.splitTerse(l, 4);
      const ssid = f[3];
      if (!ssid) continue;
      const n = { ssid: ssid, signal: parseInt(f[1]) || 0, secure: !!f[2] && f[2] !== "--", inUse: f[0] === "*" };
      const prev = best[ssid];
      if (!prev || n.inUse || (!prev.inUse && n.signal > prev.signal)) best[ssid] = n;
    }
    root.networks = Object.values(best).sort((a, b) => (b.inUse - a.inUse) || (b.signal - a.signal));
  }

  readonly property var rows: {
    const out = [];
    if (!root.radioOn) {
      out.push({ kind: "header", icon: "󰤭", label: "Wi-Fi desligado", color: root.red });
      out.push({ kind: "action", icon: "󰤨", label: "Ligar Wi-Fi", run: [root.script, "radio", "on"] });
      out.push({ kind: "action", icon: "󰒓", label: "Configurações de rede...", run: ["nm-connection-editor"] });
      return out;
    }

    const cur = root.networks.find(n => n.inUse);
    if (root.connection && cur) {
      const sig = root.liveSignal >= 0 ? root.liveSignal : cur.signal;
      out.push({ kind: "header", icon: root.signalIcon(sig), label: root.connection, sub: sig + "%", color: root.green });
    } else if (root.connection) {
      out.push({ kind: "header", icon: "󰤨", label: root.connection, color: root.green });
    } else {
      out.push({ kind: "header", icon: "󰤯", label: "Desconectado", color: root.red });
    }

    if (root.connection) {
      out.push({ kind: "section", label: "Conexão — clique para copiar" });
      if (root.info.ip)  out.push({ kind: "copy", icon: "󰩟", label: "IP", sub: root.info.ip, value: root.info.ip.split("/")[0] });
      if (root.info.gw)  out.push({ kind: "copy", icon: "󰑩", label: "Gateway", sub: root.info.gw, value: root.info.gw });
      if (root.info.dns) out.push({ kind: "copy", icon: "󰇖", label: "DNS", sub: root.info.dns, value: root.info.dns });
      if (root.info.mac) out.push({ kind: "copy", icon: "󰌘", label: "MAC", sub: root.info.mac, value: root.info.mac });
    }

    out.push({ kind: "section", label: root.scanning ? "Redes — procurando..." : "Redes" });
    for (const n of root.networks) {
      if (n.inUse) continue;
      const known = root.saved.includes(n.ssid);
      out.push({
        kind: "net", icon: root.signalIcon(n.signal), label: n.ssid,
        sub: (known ? "salva  " : "") + (n.secure ? "󰌾 " : "") + n.signal + "%",
        ssid: n.ssid, needsPass: n.secure && !known
      });
      if (root.askSsid === n.ssid) out.push({ kind: "password", ssid: n.ssid });
    }
    if (root.networks.filter(n => !n.inUse).length === 0)
      out.push({ kind: "note", label: root.scanning ? "..." : "Nenhuma outra rede encontrada" });

    out.push({ kind: "section", label: "" });
    out.push({ kind: "action", icon: "󰑓", label: "Procurar redes", run: null, rescan: true, keepOpen: true });
    if (root.connection)
      out.push({ kind: "action", icon: "󰖪", label: "Desconectar", run: [root.script, "disconnect"] });
    out.push({ kind: "action", icon: "󰤭", label: "Desligar Wi-Fi", run: [root.script, "radio", "off"] });
    out.push({ kind: "action", icon: "󰒓", label: "Configurações de rede...", run: ["nm-connection-editor"] });
    return out;
  }

  function selectable(i) {
    const r = root.rows[i];
    return !!r && (r.kind === "action" || r.kind === "copy" || r.kind === "net");
  }

  function step(dir) {
    let i = root.selectedIndex + dir;
    while (i >= 0 && i < root.rows.length && !root.selectable(i)) i += dir;
    if (i >= 0 && i < root.rows.length) root.selectedIndex = i;
  }

  function firstSelectable() {
    for (let i = 0; i < root.rows.length; i++) if (root.selectable(i)) return i;
    return 0;
  }

  function refresh() { statusProc.running = true; }

  function rescan() {
    if (root.scanning) return;
    root.scanning = true;
    rescanProc.running = true;
  }

  function open() {
    root.askSsid = "";
    root.popX = -1;
    root.refresh();
    root.rescan();
    root.menuOpen = true;
    root.selectedIndex = root.firstSelectable();
  }
  function close() { root.menuOpen = false; root.askSsid = ""; }
  function toggle() { if (root.menuOpen) root.close(); else root.open(); }

  function connect(ssid, psk) {
    connectProc.environment = { "WIFI_PSK": psk || "" };
    connectProc.command = [root.script, "connect", ssid];
    connectProc.running = true;
    root.close();
  }

  function activate(r) {
    if (!r) return;
    if (r.kind === "copy") {
      Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy && notify-send -t 2000 Wi-Fi \"$1 copiado\"", "sh", r.value]);
      root.close();
    } else if (r.kind === "net") {
      if (r.needsPass) root.askSsid = (root.askSsid === r.ssid ? "" : r.ssid);
      else root.connect(r.ssid, "");
    } else if (r.kind === "action") {
      if (r.rescan) { root.rescan(); return; }
      Quickshell.execDetached(r.run);
      root.close();
    }
  }

  Process {
    id: statusProc
    command: [root.script, "status"]
    stdout: StdioCollector { onStreamFinished: root.parse(this.text) }
  }

  Process {
    id: rescanProc
    command: [root.script, "rescan"]
    onExited: { rescanDelay.restart(); }
  }

  // o rescan do NM retorna antes da lista atualizar
  Timer {
    id: rescanDelay
    interval: 2500
    onTriggered: { root.scanning = false; root.refresh(); }
  }

  Process { id: connectProc }

  // sinal ao vivo via nl80211 (iw), a mesma fonte do waybar
  Process {
    id: signalProc
    command: ["sh", "-c", "iw dev \"$1\" link | awk '/signal:/ {print $2}'", "sh", root.dev]
    stdout: StdioCollector {
      onStreamFinished: {
        const dbm = parseInt(this.text);
        if (!isNaN(dbm) && dbm < 0 && dbm > -110) root.liveSignal = root.dbmToPct(dbm);
      }
    }
  }

  Timer {
    running: root.menuOpen && root.dev !== ""
    interval: 1000
    repeat: true
    triggeredOnStart: true
    onTriggered: signalProc.running = true
  }

  visible: menuOpen
  color: "transparent"
  exclusiveZone: -1

  WlrLayershell.namespace: "wifi-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  anchors { top: true; bottom: true; left: true; right: true }

  onVisibleChanged: if (visible) keyCatcher.forceActiveFocus()

  IpcHandler {
    target: "wifi"
    function toggle(): void { root.toggle() }
    function open(): void { root.open() }
    function close(): void { root.close() }
  }

  Item {
    id: keyCatcher
    focus: true
    Keys.onPressed: event => {
      if (event.key === Qt.Key_Escape) root.close();
      else if (event.key === Qt.Key_Down || event.key === Qt.Key_J) root.step(1);
      else if (event.key === Qt.Key_Up || event.key === Qt.Key_K) root.step(-1);
      else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.activate(root.rows[root.selectedIndex]);
      else return;
      event.accepted = true;
    }
  }

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.15)

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: root.close()
      onEntered: if (root.popX < 0) root.popX = mouseX
      onPositionChanged: mouse => { if (root.popX < 0) root.popX = mouse.x }
    }

    Timer {
      running: root.menuOpen && root.popX < 0
      interval: 150
      onTriggered: root.popX = root.width - 500
    }

    Rectangle {
      id: card
      y: 48
      x: Math.max(8, Math.min(root.popX - width / 2, parent.width - width - 8))
      visible: root.popX >= 0
      width: 400
      implicitHeight: list.implicitHeight + 16
      radius: 18
      color: Qt.rgba(0.06, 0.06, 0.08, 0.97)
      border.width: 3
      border.color: Qt.rgba(1, 1, 1, 0.22)

      MouseArea { anchors.fill: parent }

      ColumnLayout {
        id: list
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 2

        Repeater {
          model: root.rows

          delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property string kind: modelData.kind
            readonly property bool clickable: kind === "action" || kind === "copy" || kind === "net"
            Layout.fillWidth: true
            implicitHeight: kind === "section" ? (modelData.label ? 28 : 10)
                          : kind === "note" ? 32
                          : kind === "password" ? 50 : 42

            // título de seção (ou só separador, se vazio)
            Text {
              visible: row.kind === "section" && !!row.modelData.label
              anchors.left: parent.left
              anchors.leftMargin: 12
              anchors.bottom: parent.bottom
              anchors.bottomMargin: 4
              text: row.modelData.label || ""
              color: Qt.rgba(1, 1, 1, 0.45)
              font.family: root.uiFont
              font.pixelSize: 11
              font.capitalization: Font.AllUppercase
            }
            Rectangle {
              visible: row.kind === "section" && !row.modelData.label
              anchors.centerIn: parent
              width: parent.width - 20
              height: 1
              color: Qt.rgba(1, 1, 1, 0.12)
            }

            Text {
              visible: row.kind === "note"
              anchors.left: parent.left
              anchors.leftMargin: 46
              anchors.verticalCenter: parent.verticalCenter
              text: row.modelData.label || ""
              color: Qt.rgba(1, 1, 1, 0.4)
              font.family: root.uiFont
              font.pixelSize: 13
              font.italic: true
            }

            // campo de senha
            Rectangle {
              visible: row.kind === "password"
              anchors.fill: parent
              anchors.leftMargin: 34
              anchors.topMargin: 4
              anchors.bottomMargin: 4
              radius: 10
              color: Qt.rgba(1, 1, 1, 0.08)
              border.width: 1
              border.color: root.accent

              Text {
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "Senha de " + (row.modelData.ssid || "") + " — Enter conecta"
                color: Qt.rgba(1, 1, 1, 0.4)
                font.family: root.uiFont
                font.pixelSize: 13
                visible: pass.text.length === 0
              }

              TextInput {
                id: pass
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                echoMode: TextInput.Password
                color: "white"
                font.family: root.uiFont
                font.pixelSize: 14
                Component.onCompleted: if (row.kind === "password") forceActiveFocus()
                Keys.onPressed: event => {
                  if (event.key === Qt.Key_Escape) { root.askSsid = ""; keyCatcher.forceActiveFocus(); event.accepted = true; }
                  else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && pass.text.length > 0) {
                    root.connect(row.modelData.ssid, pass.text);
                    event.accepted = true;
                  }
                }
              }
            }

            Rectangle {
              visible: row.kind === "header" || row.clickable
              anchors.fill: parent
              radius: 10
              color: row.clickable && row.index === root.selectedIndex ? root.accent
                   : row.kind === "header" ? Qt.rgba(1, 1, 1, 0.05) : "transparent"

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12

                Text {
                  Layout.preferredWidth: 22
                  horizontalAlignment: Text.AlignHCenter
                  text: row.modelData.icon || ""
                  color: row.modelData.color || "white"
                  font.family: root.uiFont
                  font.pixelSize: row.kind === "header" ? 18 : 16
                }

                Text {
                  Layout.fillWidth: true
                  text: row.modelData.label || ""
                  color: row.modelData.color || "white"
                  font.family: root.uiFont
                  font.pixelSize: 14
                  font.bold: row.kind === "header"
                  elide: Text.ElideRight
                }

                Text {
                  visible: !!row.modelData.sub
                  text: row.modelData.sub || ""
                  color: Qt.rgba(1, 1, 1, 0.6)
                  font.family: root.uiFont
                  font.pixelSize: 13
                }
              }

              MouseArea {
                anchors.fill: parent
                enabled: row.clickable
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectedIndex = row.index
                onClicked: root.activate(row.modelData)
              }
            }
          }
        }
      }
    }
  }
}
