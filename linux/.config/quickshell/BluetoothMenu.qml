import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Wayland

// Popup de Bluetooth aberto pelo módulo da barra.
// Mesmo visual/posicionamento do WifiMenu. Aciona via:
//   qs -p ~/.config/quickshell ipc call bluetooth toggle
// Fala direto com o BlueZ pelo serviço nativo do Quickshell, menos para parear:
// ele não tem agente de pareamento, então isso passa por
// ~/.local/bin/bluetooth-pair.sh. Aparelhos que exigem PIN precisam do bluetoothctl.
PanelWindow {
  id: root

  readonly property string uiFont: "JetBrainsMono Nerd Font"
  readonly property color accent: "#85448E"
  readonly property color green: "#50fa7b"
  readonly property color red: "#ff5555"
  readonly property int maxFound: 8

  property bool menuOpen: false
  property int selectedIndex: 0
  property real popX: -1
  property string pairingAddr: ""  // aparelho sendo pareado pelo script

  property string forgetAddr: ""   // aparelho com a confirmação "Esquecer" aberta
  property int recovery: 0         // religando o rádio: 1 desligando, 2 ligando, 3 nova busca
  property bool scanFailed: false  // a busca não começou (adaptador travado)

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool powered: !!adapter && adapter.enabled
  readonly property bool scanning: !!adapter && adapter.discovering
  readonly property bool userScanning: scanning && !probing   // o teste do vigia não aparece no menu

  function deviceIcon(d) {
    const i = d.icon || "";
    if (i.includes("headset") || i.includes("headphone")) return "󰋋";
    if (i.startsWith("audio")) return "󰓃";
    if (i.includes("keyboard")) return "󰌌";
    if (i.includes("mouse")) return "󰍽";
    if (i.includes("gaming")) return "󰊴";
    if (i.includes("phone")) return "󰄜";
    if (i.includes("computer")) return "󰌢";
    return "󰂯";
  }

  function deviceStatus(d) {
    if (d.pairing || d.address === root.pairingAddr) return "pareando...";
    if (d.state === BluetoothDeviceState.Connecting) return "conectando...";
    if (d.state === BluetoothDeviceState.Disconnecting) return "desconectando...";
    if (d.connected) return d.batteryAvailable ? "󰁹 " + Math.round(d.battery * 100) + "%" : "conectado";
    return "";
  }

  readonly property var rows: {
    const out = [];
    if (!root.adapter) {
      out.push({ kind: "header", icon: "󰂲", label: "Nenhum adaptador Bluetooth", color: root.red });
      return out;
    }
    if (root.recovery === 1 || root.recovery === 2) {
      out.push({ kind: "header", icon: "󰂯", label: "Reiniciando o adaptador...", color: "white" });
      return out;
    }
    if (!root.powered) {
      out.push({ kind: "header", icon: "󰂲", label: "Bluetooth desligado", color: root.red });
      out.push({ kind: "action", icon: "󰂯", label: "Ligar Bluetooth", action: "on" });
      return out;
    }

    const all = Bluetooth.devices.values;
    const byName = (a, b) => a.name.localeCompare(b.name);
    const known = all.filter(d => d.paired || d.connected)
                     .sort((a, b) => (b.connected - a.connected) || byName(a, b));
    const n = known.filter(d => d.connected).length;

    out.push({
      kind: "header", icon: n > 0 ? "󰂱" : "󰂯",
      label: n === 0 ? "Bluetooth ligado" : n === 1 ? "1 aparelho conectado" : n + " aparelhos conectados",
      color: n > 0 ? root.green : "white"
    });

    out.push({ kind: "section", label: "Aparelhos" });
    for (const d of known) {
      out.push({ kind: "device", icon: root.deviceIcon(d), label: d.name, sub: root.deviceStatus(d),
                 color: d.connected ? root.green : "white", device: d, canForget: d.paired });
      if (d.paired && d.address === root.forgetAddr)
        out.push({ kind: "action", icon: "󰆴", label: "Esquecer (" + d.address.slice(-5) + ")", color: root.red,
                   action: "forget", device: d });
    }
    if (known.length === 0) out.push({ kind: "note", label: "Nenhum aparelho pareado" });

    out.push({ kind: "section", label: "" });
    out.push({ kind: "action", icon: "󰑓", label: root.userScanning ? "Parar de procurar" : "Procurar aparelhos", action: "scan" });
    out.push({ kind: "action", icon: "󰂲", label: "Desligar Bluetooth", action: "off" });

    if (root.scanFailed)
      out.push({ kind: "note", label: "Adaptador travou: desligue e ligue o Bluetooth", color: root.red });

    // por último, para a lista crescer sem deslocar o resto;
    // quem não anuncia nome fica de fora
    const found = all.filter(d => !d.paired && !d.connected && d.deviceName).sort(byName);
    if (root.userScanning || found.length > 0) {
      out.push({ kind: "section", label: root.userScanning ? "Encontrados — procurando..." : "Encontrados" });
      for (const d of found.slice(0, root.maxFound))
        out.push({ kind: "device", icon: root.deviceIcon(d), label: d.name,
                   sub: root.deviceStatus(d) || "parear", device: d });
      if (found.length === 0) out.push({ kind: "note", label: "..." });
    }
    return out;
  }

  function selectable(i) {
    const r = root.rows[i];
    return !!r && (r.kind === "action" || r.kind === "device");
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

  function open() {
    root.scanFailed = false;
    root.forgetAddr = "";
    root.popX = -1;
    root.menuOpen = true;
    root.selectedIndex = root.firstSelectable();
  }
  function close() {
    root.menuOpen = false;
    scanCheck.stop();
    if (root.recovery === 3) root.recovery = 0;
    if (root.userScanning) root.adapter.discovering = false;
  }
  function toggle() { if (root.menuOpen) root.close(); else root.open(); }

  // lixeira, botão direito ou Delete: abre/fecha a confirmação abaixo do aparelho
  function askForget(r) {
    if (!r || !r.canForget || !r.device) return;
    root.forgetAddr = root.forgetAddr === r.device.address ? "" : r.device.address;
  }

  function activate(r) {
    if (!r) return;
    const wasProbing = root.probing;
    root.probing = false;
    if (r.kind === "device") {
      const d = r.device;
      if (!d || d.pairing) return;
      if (d.connected) d.disconnect();
      else if (d.paired) d.connect();
      else if (!pairProc.running) {
        scanCheck.stop();
        root.recovery = 0;
        if (root.scanning) root.adapter.discovering = false;   // buscar e parear juntos dá "Busy"
        root.pairingAddr = d.address;
        pairProc.command = [Quickshell.env("HOME") + "/.local/bin/bluetooth-pair.sh", d.address];
        pairProc.running = true;
      }
    } else if (r.kind === "action") {
      if (r.action === "forget") {
        root.forgetAddr = "";
        if (r.device) r.device.forget();
        root.selectedIndex = root.firstSelectable();
      } else if (r.action === "scan") {
        root.scanFailed = false;
        if (root.scanning && !wasProbing) scanCheck.stop(); else scanCheck.restart();
        root.adapter.discovering = wasProbing || !root.adapter.discovering;
      }
      else root.adapter.enabled = r.action === "on";
    }
  }

  onScanningChanged: if (scanning) scanFailed = false
  Timer {
    id: scanCheck
    interval: 2500
    onTriggered: {
      if (root.scanning) { root.recovery = 0; return; }
      // o adaptador trava quando um aparelho cai; religar o rádio resolve.
      // Só uma vez por busca, e nunca derrubando quem está conectado.
      if (root.recovery === 0 && !Bluetooth.devices.values.some(d => d.connected)) {
        root.recovery = 1;
        root.adapter.enabled = false;
        recoveryStep.restart();
      } else {
        root.recovery = 0;
        root.scanFailed = true;
      }
    }
  }
  // ── vigia ───────────────────────────────────────────────────────────────
  // O adaptador (clone de CSR) costuma travar quando um aparelho cai, e aí nada
  // reconecta. Quando o último cai (e ao iniciar), testa com uma busca curta; se
  // ela não começar, religa o rádio e testa de novo, até 3 vezes.
  property bool probing: false
  property int watchTries: 0
  readonly property int connectedCount: Bluetooth.devices.values.filter(d => d.connected).length
  onConnectedCountChanged: {
    watchTries = 0;
    if (connectedCount === 0) watchdog.restart(); else watchdog.stop();
  }
  Timer {
    id: watchdog
    interval: 4000
    running: true
    onTriggered: {
      if (!root.powered || root.connectedCount > 0) return;
      // alguém já está usando o rádio: tenta mais tarde
      if (root.scanning || root.recovery > 0 || pairProc.running || scanCheck.running) { restart(); return; }
      root.probing = true;
      root.adapter.discovering = true;
      probeCheck.restart();
    }
  }
  Timer {
    id: probeCheck
    interval: 2000
    onTriggered: {
      if (!root.probing) return;
      root.probing = false;
      if (root.scanning) { root.adapter.discovering = false; return; }   // saudável
      if (!root.powered || root.connectedCount > 0 || root.watchTries >= 3) return;
      root.watchTries++;
      console.log("bluetooth: adaptador travado, religando o rádio (tentativa " + root.watchTries + ")");
      root.recovery = 1;
      root.adapter.enabled = false;
      recoveryStep.restart();
      watchdog.restart();
    }
  }

  Timer {
    id: recoveryStep
    interval: 1500
    onTriggered: {
      if (!root.adapter) { root.recovery = 0; return; }
      if (root.recovery === 1) {
        root.recovery = 2;
        root.adapter.enabled = true;
        restart();
      } else if (root.recovery === 2) {
        if (!root.menuOpen) { root.recovery = 0; return; }   // fechou no meio: só religa
        root.recovery = 3;
        root.adapter.discovering = true;
        scanCheck.restart();
      }
    }
  }

  Process {
    id: pairProc
    onExited: root.pairingAddr = ""
  }

  visible: menuOpen
  color: "transparent"
  exclusiveZone: -1

  WlrLayershell.namespace: "bluetooth-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  anchors { top: true; bottom: true; left: true; right: true }

  onVisibleChanged: if (visible) keyCatcher.forceActiveFocus()

  IpcHandler {
    target: "bluetooth"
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
      else if (event.key === Qt.Key_Delete) root.askForget(root.rows[root.selectedIndex]);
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
            readonly property bool clickable: kind === "action" || kind === "device"
            Layout.fillWidth: true
            implicitHeight: kind === "section" ? (modelData.label ? 28 : 10)
                          : kind === "note" ? 32 : 42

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
              color: row.modelData.color || Qt.rgba(1, 1, 1, 0.4)
              font.family: root.uiFont
              font.pixelSize: 13
              font.italic: true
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
                  textFormat: Text.PlainText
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

                Text {
                  id: trash
                  visible: !!row.modelData.canForget && row.index === root.selectedIndex
                  text: "󰆴"
                  color: "white"
                  font.family: root.uiFont
                  font.pixelSize: 16
                }
              }

              MouseArea {
                anchors.fill: parent
                enabled: row.clickable
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.selectedIndex = row.index
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                  const onTrash = trash.visible && mouse.x >= width - 40;
                  if (mouse.button === Qt.RightButton || onTrash) root.askForget(row.modelData);
                  else root.activate(row.modelData);
                }
              }
            }
          }
        }
      }
    }
  }
}
