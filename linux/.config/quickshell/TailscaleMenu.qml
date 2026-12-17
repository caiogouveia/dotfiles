import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Menu do Tailscale aberto pelo módulo custom/tailscale do waybar.
// Mesmo visual da CommandPalette. Aciona via:
//   qs -p ~/.config/quickshell ipc call tailscale toggle
// As ações (ligar/desligar, exit node, copiar) passam pelo
// ~/.local/bin/tailscale-waybar.sh, que já trata pkexec e atualiza a barra.
PanelWindow {
  id: root

  readonly property string uiFont: "JetBrainsMono Nerd Font"
  readonly property color accent: "#85448E"
  readonly property color green: "#50fa7b"
  readonly property color red: "#ff5555"
  readonly property string script: Quickshell.env("HOME") + "/.local/bin/tailscale-waybar.sh"

  readonly property string iconOn: "󰕥"
  readonly property string iconOff: "󰦞"

  property bool menuOpen: false
  property int selectedIndex: 0
  property var status: null
  property bool loading: false
  // posição x do clique: o overlay abre sob o ponteiro (que está no ícone
  // do waybar), então o primeiro evento de hover dá a posição. -1 = ainda não sabemos.
  property real popX: -1

  readonly property bool running: !!status && status.BackendState === "Running"

  // linhas: kind = "header" (não clicável) | "action" | "copy"
  readonly property var rows: {
    const out = [];
    const s = root.status;

    if (!s) {
      out.push({ kind: "header", icon: root.iconOff, label: root.loading ? "Carregando..." : "tailscaled não está rodando", color: root.red });
      return out;
    }

    if (!root.running) {
      out.push({ kind: "header", icon: root.iconOff, label: "Desativado (" + s.BackendState + ")", color: root.red });
      out.push({ kind: "action", icon: root.iconOn, label: "Ativar Tailscale", exec: [root.script, "toggle"] });
      return out;
    }

    const peers = Object.values(s.Peer || {}).sort((a, b) => (b.Online - a.Online) || a.HostName.localeCompare(b.HostName));
    const online = peers.filter(p => p.Online).length;
    const exitPeer = peers.find(p => p.ExitNode);
    const strip = d => (d || "").replace(/\.$/, "");

    out.push({ kind: "header", icon: root.iconOn, label: "Ativo — " + s.Self.HostName + "  ·  " + (online + 1) + "/" + (peers.length + 1) + " online", color: root.green });
    out.push({ kind: "action", icon: root.iconOff, label: "Desativar Tailscale", exec: [root.script, "toggle"] });

    const exitOpts = peers.filter(p => p.ExitNodeOption);
    if (exitOpts.length > 0) {
      out.push({ kind: "section", label: "Exit node" });
      out.push({ kind: "action", icon: exitPeer ? "󰄱" : "󰄵", label: "Nenhum", exec: [root.script, "exit-node", ""] });
      for (const p of exitOpts)
        out.push({ kind: "action", icon: p.ExitNode ? "󰄵" : "󰄱", label: p.HostName, sub: p.Online ? "" : "offline", exec: [root.script, "exit-node", p.HostName] });
    }

    // ícone = tipo (󰩟 IP, 󰖟 DNS); cor = status (verde online, cinza offline)
    const device = (host, ips, dns, isOnline) => {
      const c = isOnline ? root.green : "#888888";
      for (const ip of ips) out.push({ kind: "copy", icon: "󰩟", iconColor: c, label: host, sub: ip, value: ip });
      if (dns) out.push({ kind: "copy", icon: "󰖟", iconColor: c, label: host, sub: dns, value: dns });
    };

    out.push({ kind: "section", label: "Esta máquina — clique para copiar" });
    device(s.Self.HostName, s.Self.TailscaleIPs || [], strip(s.Self.DNSName), true);

    if (peers.length > 0) {
      out.push({ kind: "section", label: "Devices" });
      for (const p of peers)
        device(p.HostName + (p.Online ? "" : "  (offline)"), (p.TailscaleIPs || []).slice(0, 1), strip(p.DNSName), p.Online);
    }
    return out;
  }

  readonly property var filteredRows: {
    const q = searchInput.text.trim().toLowerCase();
    if (!q) return root.rows;
    return root.rows.filter(r => r.kind === "header" ||
      (r.kind !== "section" && (r.label + " " + (r.sub || "")).toLowerCase().includes(q)));
  }

  function selectable(i) {
    const r = root.filteredRows[i];
    return !!r && (r.kind === "action" || r.kind === "copy");
  }

  function firstSelectable() {
    for (let i = 0; i < root.filteredRows.length; i++) if (root.selectable(i)) return i;
    return -1;
  }

  function step(dir) {
    let i = root.selectedIndex + dir;
    while (i >= 0 && i < root.filteredRows.length && !root.selectable(i)) i += dir;
    if (i >= 0 && i < root.filteredRows.length) root.selectedIndex = i;
  }

  onFilteredRowsChanged: root.selectedIndex = root.firstSelectable()
  onSelectedIndexChanged: if (root.selectedIndex >= 0) resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)

  function refresh() {
    root.loading = true;
    statusProc.running = true;
  }

  function open() {
    searchInput.text = "";
    root.popX = -1;
    root.refresh();
    root.menuOpen = true;
  }

  function close() { root.menuOpen = false; }
  function toggle() { if (root.menuOpen) root.close(); else root.open(); }

  function activateRow(row) {
    if (!row) return;
    if (row.kind === "action") Quickshell.execDetached(row.exec);
    else if (row.kind === "copy") Quickshell.execDetached([root.script, "copy", row.value]);
    else return;
    root.close();
  }

  Process {
    id: statusProc
    command: ["tailscale", "status", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.status = JSON.parse(this.text); } catch (e) { root.status = null; }
        root.loading = false;
      }
    }
    onExited: (code) => { if (code !== 0) { root.status = null; root.loading = false; } }
  }

  visible: menuOpen
  color: "transparent"
  exclusiveZone: -1

  WlrLayershell.namespace: "tailscale-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  anchors { top: true; bottom: true; left: true; right: true }

  onVisibleChanged: if (visible) searchInput.forceActiveFocus()

  IpcHandler {
    target: "tailscale"
    function toggle(): void { root.toggle() }
    function open(): void { root.open() }
    function close(): void { root.close() }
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

    // se o ponteiro não estiver na tela, abre no canto direito
    Timer {
      running: root.menuOpen && root.popX < 0
      interval: 150
      onTriggered: root.popX = root.width - 300
    }

    Rectangle {
      id: card
      // popup logo abaixo da barra, centrado no ícone (limitado à tela)
      y: 48
      x: {
        const cx = root.popX < 0 ? parent.width - 300 : root.popX;
        return Math.max(8, Math.min(cx - width / 2, parent.width - width - 8));
      }
      visible: root.popX >= 0
      width: 560
      implicitHeight: cardLayout.implicitHeight + 24
      radius: 18
      color: Qt.rgba(0.06, 0.06, 0.08, 0.97)
      border.width: 3
      border.color: Qt.rgba(1, 1, 1, 0.22)

      MouseArea { anchors.fill: parent }

      ColumnLayout {
        id: cardLayout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 12
        spacing: 8

        Rectangle {
          Layout.fillWidth: true
          implicitHeight: 42
          radius: 12
          color: Qt.rgba(1, 1, 1, 0.08)

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: "Tailscale — buscar host ou IP..."
            color: Qt.rgba(1, 1, 1, 0.4)
            font.family: root.uiFont
            font.pixelSize: 14
            visible: searchInput.text.length === 0
          }

          TextInput {
            id: searchInput
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            color: "white"
            font.family: root.uiFont
            font.pixelSize: 14
            selectByMouse: true

            Keys.onPressed: event => {
              if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true; }
              else if (event.key === Qt.Key_Down) { root.step(1); event.accepted = true; }
              else if (event.key === Qt.Key_Up) { root.step(-1); event.accepted = true; }
              else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.activateRow(root.filteredRows[root.selectedIndex]);
                event.accepted = true;
              }
            }
          }
        }

        ListView {
          id: resultList
          Layout.fillWidth: true
          implicitHeight: Math.min(contentHeight, 10 * 46)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.filteredRows

          delegate: Rectangle {
            id: row
            required property var modelData
            required property int index
            readonly property bool isSection: modelData.kind === "section"
            readonly property bool isHeader: modelData.kind === "header"
            width: ListView.view.width
            height: isSection ? 30 : 46
            radius: 10
            color: row.index === root.selectedIndex ? root.accent
                 : isHeader ? Qt.rgba(1, 1, 1, 0.05) : "transparent"

            Text {
              visible: row.isSection
              anchors.left: parent.left
              anchors.leftMargin: 10
              anchors.bottom: parent.bottom
              anchors.bottomMargin: 4
              text: row.modelData.label
              color: Qt.rgba(1, 1, 1, 0.45)
              font.family: root.uiFont
              font.pixelSize: 11
              font.capitalization: Font.AllUppercase
            }

            RowLayout {
              visible: !row.isSection
              anchors.fill: parent
              anchors.leftMargin: 10
              anchors.rightMargin: 12
              spacing: 10

              Text {
                Layout.preferredWidth: 22
                horizontalAlignment: Text.AlignHCenter
                text: row.modelData.icon || ""
                color: row.modelData.color || row.modelData.iconColor || "white"
                font.family: root.uiFont
                font.pixelSize: row.isHeader ? 18 : 16
              }

              Text {
                Layout.fillWidth: true
                text: row.modelData.label
                color: row.modelData.color || "white"
                font.family: root.uiFont
                font.pixelSize: 14
                font.bold: row.isHeader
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
              enabled: row.modelData.kind === "action" || row.modelData.kind === "copy"
              cursorShape: Qt.PointingHandCursor
              hoverEnabled: true
              onClicked: root.activateRow(row.modelData)
              onEntered: root.selectedIndex = row.index
            }
          }
        }
      }
    }
  }
}
