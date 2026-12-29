import QtQuick
import qs.Commons

// Attached behind a bar popup's content. Its owner keeps the keyboard,
// pointer, geometry and dismissal behavior provided by Omarchy.
Item {
  id: sheet
  objectName: "sweepBarSheet"
  required property var popup
  required property Item card
  readonly property string edge: popup?.bar?.position || "top"
  readonly property bool side: edge === "left" || edge === "right"
  readonly property bool keyboard: popup && "growOrigin" in popup
  readonly property bool opened: !!popup?.open
  readonly property real target: opened ? 1 : 0
  property real travel: 0
  property real velocity: 0
  anchors.fill: parent
  z: -10
  Binding { target: sheet.card; property: "color"; value: "transparent" }
  Binding { target: sheet.card; property: "borderSpec"; value: Border.none() }
  Binding { target: sheet.card; property: "radius"; value: Math.min(Style.space(36),sheet.height/2,sheet.width/2) }
  Binding { target: sheet.card; property: "opacity"; value: sheet.popup?.popoutSwitching ? 1 : Math.max(0,Math.min(1,(sheet.travel-.055)*1.28)) }
  Binding { target: sheet.card; property: "scale"; value: .68 + .32 * sheet.travel }
  Binding {
    target: sheet.card
    property: "transformOrigin"
    value: {
      if (sheet.side) return sheet.edge === "left" ? Item.Left : Item.Right
      const x = sheet.keyboard ? sheet.popup.growOrigin.x / Math.max(1,sheet.width) : .5
      if (sheet.edge === "bottom") return x < .33 ? Item.BottomLeft : x > .67 ? Item.BottomRight : Item.Bottom
      return x < .33 ? Item.TopLeft : x > .67 ? Item.TopRight : Item.Top
    }
  }
  FrameAnimation {
    running: (!sheet.opened || sheet.popup?.backingWindowVisible) && (sheet.travel !== sheet.target || sheet.velocity !== 0)
    onTriggered: {
      let x = sheet.travel, v = sheet.velocity
      const k = sheet.opened ? 380 : 475
      const damping = sheet.opened ? 24 : 43
      for (let remaining = Math.min(frameTime,.024); remaining > 0; remaining -= .004) {
        const dt = Math.min(.004,remaining)
        v += (k * (sheet.target-x) - damping*v)*dt
        x += v*dt
      }
      if (Style.reduceMotion || sheet.popup?.popoutSwitching || Math.abs(x-sheet.target)<.001 && Math.abs(v)<.02) {
        x = sheet.target
        v = 0
      }
      sheet.velocity = v
      sheet.travel = x
    }
  }
  ShaderEffect {
    property real margin: sheet.keyboard ? Style.space(56) : 0
    property real curvature: sheet.card?.radius ?? 0
    property vector2d extent: Qt.vector2d(sheet.width,sheet.height)
    anchors.fill: parent
    anchors.margins: -margin
    fragmentShader: Qt.resolvedUrl("lens.frag.qsb")
  }
}
