import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Menu de energia aberto pelo custom/power do waybar (via power-menu.sh).
// Mesmo visual/posicionamento do TailscaleMenu. Aciona via:
//   qs -p ~/.config/quickshell ipc call power toggle
// Sair / Reiniciar / Desligar pedem confirmação (segundo clique ou Enter).
PanelWindow {
  id: root

  readonly property string uiFont: "JetBrainsMono Nerd Font"
  readonly property color accent: "#85448E"
  readonly property color danger: "#c0392b"

  readonly property bool isSway: !!Quickshell.env("SWAYSOCK")

  property bool menuOpen: false
  property int selectedIndex: 0
  property string pendingId: ""   // ação aguardando confirmação
  property real popX: -1

  readonly property var actions: [
    { id: "lock", icon: "󰌾", label: "Bloquear",
      exec: root.isSway ? ["swaylock", "-f", "-c", "000000"] : ["hyprlock"] },
    { id: "suspend", icon: "󰤄", label: "Suspender", exec: ["systemctl", "suspend"] },
    { id: "sep" },
    { id: "reload-wm", icon: "󰑐", label: root.isSway ? "Recarregar Sway" : "Recarregar Hyprland",
      exec: root.isSway ? ["swaymsg", "reload"] : ["hyprctl", "reload"] },
    { id: "reload-bar", icon: "󰑓", label: "Recarregar Waybar",
      exec: root.isSway ? ["sh", "-c", "pkill -x waybar; swaymsg reload"]
                        : ["sh", "-c", "pkill -x waybar; setsid waybar >/dev/null 2>&1 &"] },
    { id: "sep" },
    { id: "logout", icon: "󰍃", label: "Sair", confirm: true,
      exec: root.isSway ? ["swaymsg", "exit"] : ["hyprctl", "dispatch", "exit"] },
    { id: "reboot", icon: "󰜉", label: "Reiniciar", confirm: true, exec: ["systemctl", "reboot"] },
    { id: "shutdown", icon: "󰐥", label: "Desligar", confirm: true, exec: ["systemctl", "poweroff"] }
  ]

  function selectable(i) { return !!root.actions[i] && root.actions[i].id !== "sep"; }

  function step(dir) {
    let i = root.selectedIndex + dir;
    while (i >= 0 && i < root.actions.length && !root.selectable(i)) i += dir;
    if (i >= 0 && i < root.actions.length) { root.selectedIndex = i; root.pendingId = ""; }
  }

  function open() {
    root.selectedIndex = 0;
    root.pendingId = "";
    root.popX = -1;
    root.menuOpen = true;
  }
  function close() { root.menuOpen = false; }
  function toggle() { if (root.menuOpen) root.close(); else root.open(); }

  function activate(a) {
    if (!a || a.id === "sep") return;
    if (a.confirm && root.pendingId !== a.id) { root.pendingId = a.id; return; }
    root.close();
    Quickshell.execDetached(a.exec);
  }

  visible: menuOpen
  color: "transparent"
  exclusiveZone: -1

  WlrLayershell.namespace: "power-menu"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  anchors { top: true; bottom: true; left: true; right: true }

  onVisibleChanged: if (visible) keyCatcher.forceActiveFocus()

  IpcHandler {
    target: "power"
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
      else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.activate(root.actions[root.selectedIndex]);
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
      onTriggered: root.popX = root.width - 40
    }

    Rectangle {
      id: card
      y: 48
      x: Math.max(8, Math.min(root.popX - width / 2, parent.width - width - 8))
      visible: root.popX >= 0
      width: 280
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
          model: root.actions

          delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool isSep: modelData.id === "sep"
            readonly property bool pending: root.pendingId === modelData.id
            Layout.fillWidth: true
            implicitHeight: isSep ? 11 : 42

            Rectangle {
              visible: row.isSep
              anchors.centerIn: parent
              width: parent.width - 20
              height: 1
              color: Qt.rgba(1, 1, 1, 0.12)
            }

            Rectangle {
              visible: !row.isSep
              anchors.fill: parent
              radius: 10
              color: row.pending ? root.danger
                   : row.index === root.selectedIndex ? root.accent : "transparent"

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12

                Text {
                  Layout.preferredWidth: 22
                  horizontalAlignment: Text.AlignHCenter
                  text: row.modelData.icon || ""
                  color: "white"
                  font.family: root.uiFont
                  font.pixelSize: 17
                }

                Text {
                  Layout.fillWidth: true
                  text: row.pending ? row.modelData.label + "?  clique de novo" : (row.modelData.label || "")
                  color: "white"
                  font.family: root.uiFont
                  font.pixelSize: 14
                  font.bold: row.pending
                  elide: Text.ElideRight
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: {
                  if (root.selectedIndex !== row.index) root.pendingId = "";
                  root.selectedIndex = row.index;
                }
                onClicked: root.activate(row.modelData)
              }
            }
          }
        }
      }
    }
  }
}
