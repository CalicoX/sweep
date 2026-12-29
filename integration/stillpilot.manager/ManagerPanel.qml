import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import "Model.js" as Model

Panel {
  id: root
  moduleName: "stillpilot.manager"
  ipcTarget: "stillpilot.manager"

  property bool chinese: Qt.locale().name.startsWith("zh")
  property var snapshot: Model.emptySnapshot()
  property var cpuHistory: []
  property var memHistory: []
  property var gpuHistory: []
  readonly property var cpu: snapshot.cpu
  readonly property var mem: snapshot.mem
  readonly property var gpu: snapshot.gpu
  readonly property var net: snapshot.net
  readonly property var disk: snapshot.disk
  readonly property var nvme: snapshot.nvme || Model.emptyNvme()
  readonly property var heavy: snapshot.top && snapshot.top.cpu ? snapshot.top : { cpu: [], mem: [], gpu: [], apps: [] }
  readonly property var apps: {
    var data = root.heavy
    if (data && Array.isArray(data.apps)) return data.apps
    return []
  }
  readonly property string fontFamily: "Noto Sans"
  readonly property var appLibrary: bar && bar.shell ? bar.shell.appLibrary : null

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function applySnapshot(raw) {
    const data = Model.parseJson(raw, {})
    if (data.language) root.chinese = data.language.startsWith("zh")
    var next = Model.parseSnapshot(raw)
    root.snapshot = next
    root.cpuHistory = Model.pushHistory(root.cpuHistory, next.cpu.percent, 40)
    root.memHistory = Model.pushHistory(root.memHistory, next.mem.percent, 40)
    if (next.gpu)
      root.gpuHistory = Model.pushHistory(root.gpuHistory, next.gpu.percent, 40)
  }

  readonly property string manager: Quickshell.env("HOME") + "/.local/bin/sweep"
  function launchManager() {
    root.close()
    Quickshell.execDetached([manager, "--performance"])
  }
  Component.onCompleted: if (moduleName !== "preview") Quickshell.execDetached([manager, "--background"])
  Socket {
    id: feed
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/sweep-manager.sock"
    parser: SplitParser { onRead: line => root.applySnapshot(line) }
    onConnectionStateChanged: {
      if (connected) { write("watch\n"); flush() }
      else root.snapshot = Model.emptySnapshot()
    }
  }
  Timer {
    interval: 2000
    repeat: true
    running: !feed.connected
    onTriggered: feed.connected = true
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰓅"
    tooltipText: Model.tooltip(root.snapshot)
    active: Model.isHot(root.cpu.percent) || Model.isHot(root.mem.percent) || (root.gpu ? Model.isHot(root.gpu.percent) : false)
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    WlrLayershell.namespace: "stillpilot-manager-glass"
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened === true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(402))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)
    padding: Style.space(21)
    borderSpec: Border.none()
    gap: Style.space(12)
    // A critically damped close and a lightly underdamped release. Carry
    // velocity across direction changes, including a rapid second click.
    property real travel: 0
    property real speed: 0
    readonly property real destination: open ? 1 : 0
    readonly property bool side: barPos === "left" || barPos === "right"
    readonly property real direction: barPos === "bottom" || barPos === "right" ? 1 : -1
    property FrameAnimation motion: FrameAnimation {
      // Start on mapping so a cold Wayland surface cannot skip the entrance.
      running: (!panel.open || panel.backingWindowVisible) && !pull.active && (panel.travel !== panel.destination || panel.speed !== 0)
      onTriggered: {
        let x = panel.travel, v = panel.speed
        const target = panel.destination
        const k = panel.open ? 380 : 475
        const damping = panel.open ? 24 : 43
        for (let remaining = Math.min(frameTime,.024); remaining > 0; remaining -= .004) {
          const dt = Math.min(.004, remaining)
          v += (k * (target - x) - damping * v) * dt
          x += v * dt
        }
        if (Style.reduceMotion || panel.popoutSwitching || Math.abs(x-target) < .001 && Math.abs(v) < .02) {
          x = target
          v = 0
        }
        panel.speed = v
        panel.travel = x
      }
    }

    PanelKeyCatcher {
      id: keyCatcher
      // Suppress only this instance's stock fill. Leave the shell's
      // dismissal mask, keyboard focus, and popout handoff intact.
      readonly property Item surface: parent?.parent?.borderSpec !== undefined ? parent.parent : null
      Binding {
        target: keyCatcher.surface
        when: keyCatcher.surface !== null
        property: "color"
        value: "transparent"
      }
      // Keep the shell surface mapped through the return spring, instead
      // of letting the default 120 ms fade cut the movement short.
      Binding {
        target: keyCatcher.surface
        when: keyCatcher.surface !== null
        property: "opacity"
        value: panel.popoutSwitching ? 1 : Math.min(1,Math.max(0,(panel.travel-.055)*1.28))
      }
      transform: [
        Scale {
          origin.x: panel.growOrigin.x - panel.padding
          origin.y: panel.growOrigin.y - panel.padding
          xScale: 1 - (1-panel.travel)*(panel.side ? .44 : .24)
          yScale: 1 - (1-panel.travel)*(panel.side ? .24 : .44)
        },
        Translate {
          x: panel.side ? panel.direction * (1-panel.travel)*Style.space(40) : 0
          y: panel.side ? 0 : panel.direction * (1-panel.travel)*Style.space(40)
        }
      ]
      ShaderEffect {
        property real margin: Style.space(56)
        property real curvature: Style.space(36)
        property vector2d extent: Qt.vector2d(width-2*margin,height-2*margin)
        anchors.fill: parent
        anchors.margins: -panel.padding-margin
        fragmentShader: Qt.resolvedUrl("lens.frag.qsb")
      }
      anchors.fill: parent
      onActivateRequested: root.launchManager()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: scrollArea
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: column
          width: scrollArea.width
          spacing: Style.space(15)
          Item {
            width: parent.width
            height: Style.space(34)
            DragHandler {
              id: pull
              target: null
              xAxis.enabled: panel.side
              yAxis.enabled: !panel.side
              onActiveTranslationChanged: {
                if (!active) return
                const delta = panel.direction * (panel.side ? activeTranslation.x : activeTranslation.y)
                panel.travel = delta > 0 ? Math.max(.06,1-delta/185) : 1+.13*(1-Math.exp(delta/80))
              }
              onActiveChanged: {
                if (active) { panel.speed = 0; return }
                const velocity = panel.direction * (panel.side ? centroid.velocity.x : centroid.velocity.y)
                panel.speed = Math.max(-5,Math.min(5,-velocity/185))
                if (panel.travel < .75 || velocity > 400) root.close()
              }
            }
            Image {
              id: logo
              source: "manager.svg"
              width: parent.height
              height: width
              sourceSize.width: 96
              sourceSize.height: 96
            }
            Copy {
              anchors.left: logo.right
              anchors.leftMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              text: "Manager"
              font.pixelSize: Style.space(19)
              font.bold: true
              color: "#f5f6fa"
            }
            Rectangle {
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              height: Style.space(30)
              width: action.implicitWidth + Style.space(24)
              radius: height / 2
              color: mouse.containsMouse ? "#36ffffff" : "#20ffffff"
              border.color: "#20ffffff"
              scale: mouse.pressed ? .94 : mouse.containsMouse ? 1.025 : 1
              Behavior on scale { NumberAnimation { duration: Style.duration(240); easing.type: Easing.OutBack } }
              Behavior on color { ColorAnimation { duration: Style.duration(120) } }
              Copy {
                id: action
                anchors.centerIn: parent
                text: (root.chinese ? "打开性能监控" : "Open performance") + "   ↗"
                color: "#f8f9fc"
                font.weight: Font.DemiBold
              }
              MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.launchManager()
              }
            }
          }
          Row {
            width: parent.width
            spacing: Style.space(20)
            Metric { title: "CPU"; value: root.cpu.percent; series: root.cpuHistory; ink: "#8fc1ff"; note: Model.formatTemp(root.cpu.tempC) }
            Metric { title: root.chinese ? "内存" : "RAM"; value: root.mem.percent; series: root.memHistory; ink: "#73e3bb"; note: Model.formatBytes(root.mem.used) }
            Metric { visible: !!root.gpu; title: "GPU"; value: root.gpu?.percent || 0; series: root.gpuHistory; ink: "#c6a5ff"; note: Model.formatTemp(root.gpu?.tempC) }
          }
          Rectangle { width: parent.width; height: 1; color: "#29ffffff" }
          Column {
            width: parent.width
            spacing: Style.space(6)
            Item {
              width: parent.width
              height: Style.space(20)
              Copy { text: root.chinese ? "资源占用排行" : "Top applications"; font.weight: Font.DemiBold; color: "#edf0f5" }
              Copy { anchors.right: parent.right; anchors.rightMargin: Style.space(74); text: "CPU" }
              Copy { anchors.right: parent.right; text: root.chinese ? "内存" : "Memory" }
            }
            Repeater {
              model: root.apps.slice(0,5)
              ProcessRow {
                required property var modelData
                width: column.width
                app: modelData
                foreground: "#e7ebf2"
                appLibrary: root.appLibrary
                fontFamily: root.fontFamily
              }
            }
          }
          Rectangle { width: parent.width; height: 1; color: "#29ffffff" }
          Column {
            width: parent.width
            spacing: Style.space(10)
            Repeater {
              model: root.nvme.drives.length ? root.nvme.drives : [{ ctrl: "Disk /", usedBytes: root.disk.used, totalBytes: root.disk.total, usedPercent: root.disk.percent }]
              Column {
                required property var modelData
                width: column.width
                spacing: Style.space(6)
                Item {
                  width: parent.width
                  height: Style.space(18)
                  Copy {
                    width: parent.width - spaceUsed.width - Style.space(10)
                    text: (modelData.ctrl || "").toUpperCase() + (modelData.isRoot ? "  /" : "") + (modelData.tempC != null ? "     " + Model.formatTemp(modelData.tempC) : "")
                    color: "#d8dde7"
                  }
                  Copy {
                    id: spaceUsed
                    anchors.right: parent.right
                    text: Model.formatBytes(modelData.usedBytes) + " / " + Model.formatBytes(modelData.totalBytes) + "     " + Model.formatPercent(modelData.usedPercent)
                  }
                }
                Rectangle {
                  width: parent.width; height: Style.space(5); radius: height
                  color: "#28ffffff"
                  Rectangle {
                    height: parent.height; radius: height
                    width: parent.width * modelData.usedPercent / 100
                    color: modelData.usedPercent >= 89.5 ? "#ff8a85" : "#87b7f7"
                  }
                }
              }
            }
          }
          Item {
            width: parent.width
            height: Style.space(19)
            Copy { text: root.net.iface || (root.chinese ? "网络" : "Network"); width: parent.width - speeds.width; color: "#d8dde7" }
            Row {
              id: speeds
              anchors.right: parent.right
              spacing: Style.space(20)
              Copy { color: "#7ce2bc"; text: "↓  " + Model.formatRate(root.net.rxBps) }
              Copy { color: "#9dc6fa"; text: "↑  " + Model.formatRate(root.net.txBps) }
            }
          }
        }
      }
    }
  }

  component Copy: Text {
    textFormat: Text.PlainText
    font.family: root.fontFamily
    font.pixelSize: Style.space(12)
    color: "#c2ccdb"
    elide: Text.ElideRight
  }

  component Metric: Item {
    id: tile
    required property string title
    required property real value
    required property color ink
    required property string note
    required property var series
    width: (parent.width - parent.spacing * (root.gpu ? 2 : 1)) / (root.gpu ? 3 : 2)
    height: Style.space(92)
    Column {
      anchors.fill: parent
      spacing: Style.space(4)
      Item {
        width: parent.width
        height: Style.space(17)
        Copy { text: tile.title; font.weight: Font.DemiBold; color: "#e8e8ee" }
        Copy { text: tile.note; anchors.right: parent.right; font.pixelSize: Style.space(11) }
      }
      Copy { text: feed.connected ? Model.formatPercent(tile.value) : "—"; font.pixelSize: Style.space(26); font.weight: Font.DemiBold; color: tile.ink }
      Canvas {
        width: parent.width
        height: Style.space(28)
        property var points: tile.series
        onPointsChanged: requestPaint()
        onPaint: {
          const ctx = getContext("2d")
          ctx.reset()
          if (!points.length) return
          ctx.beginPath()
          for (let i=0; i<40; ++i) {
            const x = i * width / 39
            const v = points[Math.max(0,points.length-40+i)]
            const y = height - 2 - v / 100 * (height-4)
            if (i === 0) ctx.moveTo(x,y)
            else ctx.lineTo(x,y)
          }
          ctx.strokeStyle = tile.ink
          ctx.lineWidth = 1.7
          ctx.stroke()
          ctx.lineTo(width,height)
          ctx.lineTo(0,height)
          ctx.closePath()
          const fill = ctx.createLinearGradient(0,0,0,height)
          fill.addColorStop(0, Qt.alpha(tile.ink,.44))
          fill.addColorStop(1, Qt.alpha(tile.ink,.03))
          ctx.fillStyle = fill
          ctx.fill()
        }
      }
    }
  }
}
