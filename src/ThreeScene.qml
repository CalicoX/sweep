import QtQuick
import Sweep.Graphics 1.0

Rectangle {
    id: root
    signal wheelScrolled(real angleY, real pixelY)
    property string sceneMode: "overview"
    property var payload: ({})
    property bool paused: false
    readonly property bool failed: scene.failed
    readonly property bool home: sceneMode === "overview"
    readonly property bool foreground: Window.active || mouse.containsMouse
    readonly property bool animating: !paused && visible && (busy || (foreground && activity.running))
    readonly property bool busy: !!(payload.scanning || payload.cleaning)
    readonly property real spacing: clamp(width / Math.max(1,height) * 1.03, 2.22, 3.05)
    readonly property real unit: Math.min(height / 3.85, width / (spacing + 5.55))
    readonly property color cyan: "#54edff"
    readonly property color mint: "#52ffbc"
    readonly property color gold: "#ffb456"
    readonly property color rose: "#f0647a"
    readonly property color health: payload.healthScore >= 75 ? mint : (payload.healthScore >= 50 ? gold : rose)
    readonly property var readouts: stats(sceneMode, payload)
    readonly property real yaw: (home ? .56 : 0) + turn + pointerX * (home ? .075 : .09)
    readonly property real pitch: (home ? .29 : 0) + tilt * (home ? .56 : 1) + pointerY * (home ? .024 : .067)
    property real memory: clamp(Number(payload.memPct) || 0, 0, 100) / 100
    property real disk: clamp(Number(payload.diskPct) || 0, 0, 100) / 100
    property real pointerX: 0
    property real pointerY: 0
    property real turn: 0
    property real tilt: 0
    radius: 14
    color: "#0b0b0d"

    function clamp(v, low, high) { return Math.min(high, Math.max(low, v)) }
    function bytes(n, accent) {
        let i = 0
        n = Number(n) || 0
        while (n >= 1024 && i < 5) { n /= 1024; ++i }
        return [Number(n.toFixed(n < 10 ? 1 : 0)), ["B","KB","MB","GB","TB","PB"][i], accent]
    }
    function stats(mode, p) {
        switch (mode) {
        case "cleanup": return [bytes(p.totalBytes, gold), bytes(p.selectedBytes, gold)]
        case "duplicates": return [[p.groupCount || 0, "", cyan], bytes(p.savingsBytes, cyan)]
        case "files": return [[p.totalCount || 0, "", gold], [p.thresholdMb || 0, "MB", gold]]
        case "apps": return [[p.totalCount || 0, "", "#ad97ff"], [p.residueTotal || 0, "", gold]]
        case "startup": return [[p.enabledCount || 0, "", mint], [p.totalCount || 0, "", cyan]]
        case "privacy": return [[p.cleanableCount || 0, "/ " + (p.traceCount || 0), gold], bytes(p.totalBytes, cyan)]
        case "health": return [[Math.round(p.healthScore || 0), "/ 100", health], [Number(p.load1 || 0).toFixed(2), "", p.failedCount ? rose : cyan]]
        default: return [[Math.round(p.memPct || 0), "%", "#34d399"], [Math.round(p.diskPct || 0), "%", "#68b5ff"]]
        }
    }

    // Keep a full-quality frame when idle. Live readings still update on
    // demand, while pointer input, navigation and scans resume animation.
    Timer { id: activity; interval: 10000; running: true }
    onSceneModeChanged: activity.restart()
    onForegroundChanged: if (foreground) activity.restart()
    onPausedChanged: if (!paused) activity.restart()
    onBusyChanged: activity.restart()

    Behavior on memory { enabled: root.home && root.animating; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    Behavior on disk { enabled: root.home && root.animating; NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    Behavior on turn { enabled: !mouse.pressed; NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
    Behavior on tilt { enabled: !mouse.pressed; NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
    Behavior on pointerX { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on pointerY { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

    SceneView {
        id: scene
        objectName: "sceneView"
        anchors.fill: parent
        mode: root.sceneMode
        payload: root.payload
        angles: Qt.point(root.yaw, root.pitch)
        levels: Qt.point(root.memory, root.disk)
        frameInterval: !root.animating ? 0 : mouse.containsMouse || root.busy ? 33 : 63
    }

    // These labels use the same orthographic projection as the pillars, without
    // reading any pixels back from the GPU. Module readouts stay at the sides.
    Repeater {
        model: 2
        Column {
            id: readout
            required property int index
            readonly property bool atRight: index === 1 && !root.home
            readonly property var stat: root.readouts[index]
            readonly property real level: index ? root.disk : root.memory
            readonly property real offset: (index ? root.spacing : 0) - .16
                        + .41 * (Math.abs(Math.cos(root.yaw)) + Math.abs(Math.sin(root.yaw))) + .1
            readonly property real altitude: (root.clamp(level * 2.42, .42, 2.36) - 1.06) * Math.cos(root.pitch)
                        - (index ? -.32 : .32) * Math.sin(root.pitch)
            x: root.home ? root.clamp(root.width / 2 + offset * root.unit, 3, root.width - width - 4)
                         : atRight ? root.width * .96 - width : root.width * .04
            y: root.clamp(root.height / 2 - (root.home ? altitude * root.unit : 0), 22, root.height - 22) - height / 2
            width: root.home ? Math.max(48, Math.min(root.width * .15, (root.spacing - 1.23) * root.unit, 145))
                             : root.width * .215
            spacing: 1
            Row {
                anchors.left: readout.atRight ? undefined : parent.left
                anchors.right: readout.atRight ? parent.right : undefined
                spacing: 2
                Text {
                    id: value
                    text: readout.stat[0]
                    font.pixelSize: root.home ? root.clamp(root.height * .10, 16, 23) : root.clamp(root.width * .047, 15, 24)
                    font.weight: root.home ? Font.Medium : Font.DemiBold
                    color: "#f4f4f5"
                }
                Text {
                    anchors.baseline: value.baseline
                    text: readout.stat[1]
                    font.pixelSize: root.clamp(root.width * .026, 10, 13)
                    font.weight: Font.DemiBold
                    color: root.home ? "#e2e3e6" : readout.stat[2]
                }
            }
            Row {
                anchors.left: readout.atRight ? undefined : parent.left
                anchors.right: readout.atRight ? parent.right : undefined
                layoutDirection: readout.atRight ? Qt.RightToLeft : Qt.LeftToRight
                spacing: 5
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.home ? "◀" : "◆"
                    color: readout.stat[2]
                    font.pixelSize: 7
                }
                Text {
                    text: (readout.index ? root.payload.subtitle : root.payload.title) || ""
                    font.pixelSize: root.width < 390 ? 10 : 11
                    color: root.home ? "#a1a1aa" : "#b9cadb"
                    width: Math.min(implicitWidth, readout.width - 11)
                    elide: Text.ElideRight
                }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.color: "#15ffffff"
        radius: root.radius
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point origin
        onPressed: event => {
            activity.restart()
            origin = Qt.point(event.x - root.turn / .008, event.y - root.tilt / .004)
        }
        onEntered: activity.restart()
        onPositionChanged: event => {
            activity.restart()
            root.pointerX = event.x * 2 / width - 1
            root.pointerY = event.y * 2 / height - 1
            if (pressed) {
                root.turn = root.clamp((event.x - origin.x) * .008, -.52, .61)
                root.tilt = root.clamp((event.y - origin.y) * .004, -.24, .24)
            }
        }
        onReleased: { root.turn = 0; root.tilt = 0 }
        onCanceled: { root.turn = 0; root.tilt = 0 }
        onExited: { root.pointerX = 0; root.pointerY = 0 }
        onWheel: event => {
            root.wheelScrolled(event.angleDelta.y, event.pixelDelta.y)
            event.accepted = true
        }
    }
}
