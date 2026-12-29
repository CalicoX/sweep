import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Sweep.Graphics 1.0

ColumnLayout {
    id: map
    spacing: 12
    readonly property var dataSet: backend.diskMap
    readonly property var entries: dataSet.rows || []
    readonly property string path: dataSet.relative || ""
    // Chart identities are absolute directory indices, independent of list recycling.
    readonly property var rows: entries
    readonly property alias directoryList: directory
    readonly property bool narrow: width < 740
    property int selected: 0
    property int preview: -1
    readonly property int current: preview >= 0 ? preview : selected
    readonly property var detail: rows[current]
    property int mode: 2
    readonly property bool tree: mode === 1
    readonly property bool sankey: mode === 2
    property int pinnedType: -1
    readonly property var types: [qsTr("Images"),qsTr("Video"),qsTr("Audio"),qsTr("Archives"),
                                  qsTr("Documents"),qsTr("Code"),qsTr("Binaries"),qsTr("Other")]
    onModeChanged: {
        chart.resetView()
        preview = -1
        pinnedType = -1
        if (!sankey) art.requestPaint()
    }
    property real mix: tree ? 1 : 0
    Behavior on mix { NumberAnimation { duration: 520; easing.type: Easing.InOutCubic } }
    readonly property var flowColors: ["#ff796f","#ff9b74","#fabc84","#ffd590","#ffe9a5",
                                       "#ebeeb2","#c1efd1","#9be5df","#a7ccfa","#c5b7fc"]
    readonly property var nodeColors: ["#84e3d1","#ffbc82","#ada9ff","#82caff","#f38fa9",
                                    "#d7df95","#77b9ac","#e6a6e2","#98aef0","#e7cf99"]
    function nodeColor(i) { return nodeColors[i % nodeColors.length] }
    function share(row) { return dataSet.bytes ? row.bytes / dataSet.bytes : 0 }
    function explore(i) {
        if (backend.analyzingDisk || !rows[i]) return
        selected = i
        if (rows[i].folder)
            backend.analyzeDisk((path ? path + "/" : "") + rows[i].name)
    }
    function up() {
        if (path) backend.analyzeDisk(path.substring(0, Math.max(0, path.lastIndexOf("/"))))
    }
    function resetDirectory() {
        chart.resetView()
        preview = -1
        pinnedType = -1
        selected = 0
        directory.positionViewAtBeginning()
        if (!sankey) unfold.restart()
    }
    Connections {
        target: backend
        function onDiskMapChanged() { map.resetDirectory() }
    }
    Shortcut { sequence: "1"; enabled: map.visible; onActivated: map.mode = 0 }
    Shortcut { sequence: "2"; enabled: map.visible; onActivated: map.mode = 1 }
    Shortcut { sequence: "3"; enabled: map.visible; onActivated: map.mode = 2 }
    Shortcut { sequence: "Alt+Up"; enabled: map.visible && !backend.analyzingDisk; onActivated: map.up() }

    component LabelText: Text {
        textFormat: Text.PlainText
        color: "#ebeff4"
        font.pixelSize: 12
        elide: Text.ElideMiddle
        maximumLineCount: 1
    }
    component Action: AbstractButton {
        id: action
        property bool chosen: false
        implicitWidth: Math.max(32, caption.implicitWidth + 22)
        implicitHeight: 32
        hoverEnabled: true
        opacity: enabled ? 1 : 0.38
        scale: down ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: 165; easing.type: Easing.OutCubic } }
        background: Rectangle {
            radius: 10
            color: action.chosen ? "#305650" : action.hovered ? "#394147" : "#282c31"
            border.color: action.visualFocus ? "#84e3d1" : "#18ffffff"
            Behavior on color { ColorAnimation { duration: 160 } }
        }
        contentItem: LabelText {
            id: caption
            text: action.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Action { text: "~"; enabled: map.path !== "" && !backend.analyzingDisk; onClicked: backend.analyzeDisk("") }
        Action { objectName: "diskUp"; text: "↑"; enabled: map.path !== "" && !backend.analyzingDisk; onClicked: map.up() }
        LabelText {
            Layout.fillWidth: true
            Layout.leftMargin: 6
            text: "~/" + map.path
            color: "#b6c0c9"
        }
        Action { objectName: "diskRadial"; text: qsTr("Radial"); chosen: map.mode === 0; onClicked: map.mode = 0 }
        Action { objectName: "diskTree"; text: qsTr("Branches"); chosen: map.tree; onClicked: map.mode = 1 }
        Action { objectName: "diskFlow"; text: qsTr("Sankey"); chosen: map.sankey; onClicked: map.mode = 2 }
    }
    GridLayout {
        columns: map.narrow ? 1 : 2
        columnSpacing: 12
        rowSpacing: 12
        Layout.fillWidth: true
        Rectangle {
            id: chart
            objectName: "diskChart"
            clip: true
            property real zoom: 1
            property real panX: 0
            property real panY: 0
            readonly property bool radial: map.mode === 0
            readonly property real treeStep: Math.min(60, (height-60)/Math.max(1,map.rows.length)) * zoom
            readonly property real maxZoom: Math.max(2, Math.ceil(map.rows.length * (radial ? 120 / Math.max(1, Math.PI * Math.min(width*.48,height-114)) : 56 / Math.max(1, height-80))))
            function resetView() { zoom = 1; panX = 0; panY = 0 }
            function adjust(factor) {
                const next = Math.min(maxZoom, Math.max(1, zoom*factor))
                panX *= (next-1)/Math.max(.001,zoom-1)
                panY *= (next-1)/Math.max(.001,zoom-1)
                zoom = next
            }
            onZoomChanged: art.requestPaint()
            onPanXChanged: art.requestPaint()
            onPanYChanged: art.requestPaint()
            DragHandler {
                id: drag
                enabled: chart.zoom > 1
                target: null
                property real startX: 0
                property real startY: 0
                onActiveChanged: if (active) {
                    startX = chart.panX
                    startY = chart.panY
                    map.preview = -1
                }
                onActiveTranslationChanged: {
                    const dx = chart.width * (chart.zoom-1)/2
                    const dy = chart.height * (chart.zoom-1)/2
                    chart.panX = chart.radial ? Math.max(-dx, Math.min(dx, startX + activeTranslation.x)) : 0
                    chart.panY = Math.max(-dy, Math.min(dy, startY + activeTranslation.y))
                }
            }
            Row {
                z: 8
                anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: 8
                spacing: 4
                Action { objectName: "diskZoomOut"; text: "−"; enabled: chart.zoom > 1; onClicked: chart.adjust(.5) }
                Action { objectName: "diskFit"; text: Math.round(chart.zoom*100)+"%"; onClicked: chart.resetView() }
                Action { objectName: "diskZoomIn"; text: "+"; enabled: chart.zoom < chart.maxZoom; onClicked: chart.adjust(2) }
            }
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: map.narrow ? Math.max(420, Math.min(width, 590)) : Math.max(520, Math.min(780, map.Window.height - 202))
            color: "#10161b"
            radius: 22
            border.color: "#20ffffff"
            property real progress: 1
            NumberAnimation {
                id: unfold
                target: chart; property: "progress"; from: 0; to: 1
                duration: 620; easing.type: Easing.OutQuart
            }
            Component.onCompleted: if (!map.sankey) unfold.start()
            readonly property real cx: width * (0.5 - 0.29 * map.mix) + panX
            readonly property real cy: height / 2 + (radial ? panY : 0)
            readonly property real radiusMax: Math.min(width, height) / 2
            readonly property real core: Math.min(67, radiusMax * 0.26)
            function angle(i) { return i * 2 * Math.PI / map.rows.length - Math.PI / 2 }
            function endpoint(i) {
                const a = angle(i)
                const rx = width / 2 - Math.min(146, width * 0.27)
                const ry = height / 2 - 57
                const t = map.mix
                return Qt.point((width / 2 + panX + zoom * rx * Math.cos(a)) * (1-t) + width * 0.71 * t,
                                height/2 + panY + zoom * ry * Math.sin(a) * (1-t) + (i - (map.rows.length-1)/2) * treeStep * t)
            }
            onProgressChanged: art.requestPaint()
            Connections {
                target: map
                function onMixChanged() { art.requestPaint() }
                function onCurrentChanged() { art.requestPaint() }
                function onRowsChanged() { art.requestPaint() }
            }
            FlowView {
                id: flow
                objectName: "diskFlows"
                anchors.fill: parent
                visible: map.sankey
                rows: visible ? map.rows : []
                labels: map.types
                magnification: chart.zoom
                offsetY: chart.panY
                sourceIndex: map.preview >= 0 ? map.preview : map.pinnedType >= 0 ? map.selected : -1
                typeIndex: map.pinnedType
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    property point hit: Qt.point(-1,-1)
                    cursorShape: hit.x >= 0 || hit.y >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPositionChanged: mouse => {
                        hit = flow.pick(Qt.point(mouse.x, mouse.y))
                        map.preview = hit.x
                    }
                    onExited: map.preview = -1
                    onClicked: mouse => {
                        const pick = flow.pick(Qt.point(mouse.x,mouse.y))
                        if (pick.x >= 0 && pick.y < 0) map.explore(pick.x)
                        else {
                            if (pick.x >= 0) map.selected = pick.x
                            map.pinnedType = map.pinnedType === pick.y ? -1 : pick.y
                        }
                    }
                }
                LabelText {
                    x: 14; y: 12; width: parent.width-175
                    color: "#c1cbd2"
                    text: backend.analyzingDisk ? qsTr("Scanning...") : map.pinnedType >= 0 ? map.types[map.pinnedType] + "  ·  " + qsTr("Click blank space to reset") :
                          qsTr("Click a flow to inspect")
                }
                LabelText {
                    x: 14; y: parent.height-27; width: parent.width-28
                    color: "#b0bcc3"
                    text: qsTr("Chart total · %1").arg(backend.formatSize(map.rows.reduce((sum,r) => sum+r.bytes,0)))
                }
            }
            Canvas {
                visible: !map.sankey
                id: art
                anchors.fill: parent
                onPaint: {
                    if (map.sankey) return
                    const c = getContext("2d")
                    c.reset()
                    const tau = 2 * Math.PI, x = chart.cx, y = chart.cy, r = chart.core
                    const t = map.mix, p = chart.progress
                    function circle(x0,y0,size,color,fill) {
                        c.beginPath()
                        c.arc(x0,y0,size,0,tau)
                        if (fill) { c.fillStyle = color; c.fill() }
                        else { c.strokeStyle = color; c.stroke() }
                    }
                    const glow = c.createRadialGradient(x,y,0,x,y,chart.radiusMax * 1.35)
                    glow.addColorStop(0,"#254147")
                    glow.addColorStop(1,"#0010161b")
                    c.fillStyle = glow
                    c.fillRect(1,1,width-2,height-2)
                    c.lineWidth = 1
                    c.globalAlpha = 1-t
                    for (let k=1;k<=3;k++) circle(x,y,r+(chart.radiusMax-r)*k/4,"#13cfe7f9",false)
                    for (let j=0;j<180;j++) {
                        const a = tau*j/180, d = chart.radiusMax * 0.83
                        const f = d + (j%5 ? 3 : 7)
                        c.beginPath()
                        c.moveTo(x+d*Math.cos(a),y+d*Math.sin(a))
                        c.lineTo(x+f*Math.cos(a),y+f*Math.sin(a))
                        c.strokeStyle = j%5 ? "#26b3cbd8" : "#55b3cbd8"
                        c.stroke()
                    }
                    let start = -Math.PI/2
                    for (let i=0;i<map.rows.length;i++) {
                        const row = map.rows[i], color = map.nodeColor(i), active = i === map.current
                        const a = chart.angle(i)*(1-t)
                        const end = chart.endpoint(i)
                        const sx = x+(r+8)*Math.cos(a), sy = y+(r+8)*Math.sin(a)
                        const ex = sx+(end.x-sx)*p, ey = sy+(end.y-sy)*p
                        const mx = (sx+ex)/2
                        c.globalAlpha = active ? 1 : 0.58
                        c.lineWidth = (active ? 1.6 : 0.7) + 2*Math.sqrt(map.share(row))
                        c.strokeStyle = color
                        c.beginPath()
                        c.moveTo(sx,sy)
                        c.bezierCurveTo(mx,sy+(ey-sy)*0.34*(1-t),mx,ey-(ey-sy)*0.34*(1-t),ex,ey)
                        c.stroke()
                        const children = active || chart.treeStep >= 26 ? row.branches : []
                        for (let j=0;j<children.length;j++) {
                            const delta = (j-(children.length-1)/2) / Math.max(6,children.length)
                            const b = a+delta*Math.min(0.54,5/map.rows.length)
                            const weight = Math.sqrt(children[j]/children[0])
                            const length = r+10+(Math.min(chart.radiusMax*0.72,chart.width*0.26)-r-10)*p*(0.3+weight*0.7)
                            const bx = (x+length*Math.cos(b))*(1-t)+(ex-6-weight*46)*t
                            const by = (y+length*Math.sin(b))*(1-t)+(ey+delta*36)*t
                            c.lineWidth = 0.8
                            c.globalAlpha = (active ? 0.7 : 0.32)*p
                            c.beginPath()
                            c.moveTo(sx,sy)
                            const bend = (sx+bx)/2
                            c.bezierCurveTo(bend,sy,bend,by,bx,by)
                            c.strokeStyle = color
                            c.stroke()
                            c.globalAlpha = (active ? 1 : 0.76)*p
                            circle(bx,by,1+weight*1.7,color,true)
                        }
                        c.globalAlpha = 1
                        circle(ex,ey,active ? 5 : Math.min(3.2,Math.max(1,chart.treeStep*.31)),color,true)
                        circle(ex,ey,active ? 11 : 7,Qt.alpha(color,0.22),true)
                        const span = tau*map.share(row)*p
                        if (span > 0.008) {
                            c.lineWidth = active ? 5 : 3
                            c.beginPath()
                            c.arc(x,y,r+4,start,start+span-0.008)
                            c.strokeStyle = color
                            c.stroke()
                        }
                        start += span
                    }
                    c.lineWidth = 1
                    circle(x,y,r,"#10181f",true)
                    circle(x,y,r-4,"#385660",false)
                }
            }
            MouseArea {
                visible: !map.sankey
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: hit >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                property int hit: -1
                function findNode(x,y) {
                    if (!map.rows.length) return -1
                    if (map.tree) {
                        if (x < chart.cx + chart.core) return -1
                        const idx = Math.round((y - chart.height/2 - chart.panY)/chart.treeStep + (map.rows.length-1)/2)
                        return idx >= 0 && idx < map.rows.length ? idx : -1
                    }
                    const dx = x-chart.cx, dy = y-chart.cy
                    const radius = Math.hypot(dx,dy)
                    if (radius < chart.core || radius > Math.max(chart.width,chart.height)*chart.zoom) return -1
                    const count = map.rows.length
                    const rx = chart.width/2 - Math.min(146,chart.width*.27)
                    const ry = chart.height/2 - 57
                    const turn = (Math.atan2(dy, radius < chart.core+9 ? dx : dx*ry/rx)/(2*Math.PI)+1.25)%1
                    if (radius < chart.core+9) {
                        let end = 0
                        for (let j=0; j<count; j++) {
                            end += map.share(map.rows[j])
                            if (turn < end) return j
                        }
                        return -1
                    }
                    const sector = turn*count
                    return Math.abs(sector-Math.round(sector)) < 0.45 ? Math.round(sector)%count : -1
                }
                onPositionChanged: mouse => { hit = findNode(mouse.x,mouse.y); map.preview = hit }
                onExited: { hit = -1; map.preview = -1 }
                onClicked: mouse => map.explore(findNode(mouse.x,mouse.y))
            }
            Column {
                visible: !map.sankey
                x: chart.cx-width/2; y: chart.cy-height/2
                width: chart.core * 1.8
                spacing: 4
                LabelText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: 11; color: "#a0b9bb"
                    text: backend.analyzingDisk ? qsTr("Scanning...") : map.path.split("/").pop() || "~"
                }
                LabelText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: 19; minimumPixelSize: 10; fontSizeMode: Text.Fit
                    font.weight: Font.DemiBold
                    text: map.dataSet.path ? backend.formatSize(map.dataSet.bytes) : "—"
                }
            }
            LabelText {
                visible: map.sankey && !backend.analyzingDisk && !map.rows.some(r => r.bytes > 0)
                anchors.centerIn: parent
                text: !map.dataSet.path ? qsTr("Scan to explore your home folder") :
                      map.rows.length ? backend.formatSize(0) : qsTr("No files or folders")
            }
            BusyIndicator {
                visible: running
                running: backend.analyzingDisk
                width: 34; height: 34
                x: chart.cx - 17; y: map.sankey ? chart.cy - 17 : chart.cy + chart.core + 14
            }
            Repeater {
                // Draw every endpoint in the canvas. Only instantiate labels that fit.
                model: {
                    if (map.sankey || chart.height < 100 || chart.width < 100) return []
                    const labels = []
                    const tree = map.tree
                    const gap = tree ? chart.treeStep : chart.zoom * Math.PI * Math.min(chart.width*.48,chart.height-114) / Math.max(1,map.rows.length)
                    const step = Math.max(1, Math.ceil((tree ? 44 : 108)/Math.max(.001,gap)))
                    for (let i=0; i<map.rows.length; i+=step) {
                        const pt = chart.endpoint(i)
                        if (pt.y >= 10 && pt.y <= chart.height-10 && pt.x >= -80 && pt.x <= chart.width+80)
                            labels.push(i)
                    }
                    return labels
                }
                delegate: AbstractButton {
                    id: node
                    required property int modelData
                    readonly property int index: modelData
                    readonly property var entry: map.rows[index]
                    z: lit ? 3 : 1
                    objectName: "diskNode" + index
                    readonly property point point: chart.endpoint(index)
                    readonly property real dx: Math.cos(chart.angle(index))
                    readonly property real dy: Math.sin(chart.angle(index))
                    readonly property bool lit: map.current === index
                    width: Math.min(128,chart.width * (0.25))
                    height: 40
                    x: Math.max(5, Math.min(chart.width-width-5,point.x-width/2+(1-map.mix)*dx*68+map.mix*(width/2+10)))
                    y: point.y-height/2+(1-map.mix)*dy*32
                    opacity: chart.progress
                    hoverEnabled: true
                    onHoveredChanged: map.preview = hovered ? index : -1
                    onClicked: map.explore(index)
                    scale: down ? 0.94 : lit ? 1.045 : 1
                    Behavior on scale { NumberAnimation { duration: 230; easing.type: Easing.OutCubic } }
                    background: Rectangle {
                        color: node.lit ? "#ee253338" : "#bb10161b"
                        radius: 10
                        border.color: node.lit || node.visualFocus ? Qt.alpha(map.nodeColor(node.index),0.65) : "transparent"
                        Behavior on color { ColorAnimation { duration: 180 } }
                    }
                    contentItem: Column {
                        spacing: 2
                        topPadding: 4
                        LabelText {
                            width: parent.width-10; x: 5
                            text: node.entry?.name ?? ""
                            horizontalAlignment: Text.AlignHCenter
                            font.weight: Font.Medium
                        }
                        LabelText {
                            width: parent.width; text: backend.formatSize(node.entry?.bytes ?? 0)
                            color: map.nodeColor(node.index); font.pixelSize: 11
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: map.narrow
            Layout.preferredWidth: map.narrow ? 1 : 290
            Layout.preferredHeight: map.narrow ? 182 + Math.min(8, map.entries.length) * 46 : chart.height
            radius: 22
            color: "#dd22262b"
            border.color: "#20ffffff"
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    LabelText {
                        Layout.fillWidth: true
                        text: qsTr("%1 items").arg(map.entries.length)
                        font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                }
                ListView {
                    id: directory
                    objectName: "diskEntries"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 0
                    clip: true
                    model: map.entries
                    reuseItems: true
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property int stride: 48
                    cacheBuffer: stride * 2
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    delegate: AbstractButton {
                        id: row
                        required property var modelData
                        required property int index
                        objectName: "diskEntry" + index
                        readonly property color tint: map.sankey
                            ? map.flowColors[index % map.flowColors.length] : map.nodeColor(index)
                        readonly property real bytes: map.pinnedType < 0 ? modelData.bytes : modelData.types[map.pinnedType]
                        width: directory.width - 10
                        height: directory.stride
                        onClicked: map.explore(index)
                        background: Rectangle {
                            radius: 8
                            color: map.current === row.index ? Qt.alpha(row.tint,0.12) : "transparent"
                            border.color: row.visualFocus ? row.tint : "transparent"
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Rectangle {
                                x: 24; y: parent.height-5
                                height: 2; radius: 1
                                width: (parent.width-36)*(map.dataSet.bytes ? row.bytes/map.dataSet.bytes : 0)*chart.progress
                                color: row.tint
                            }
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            Rectangle { Layout.leftMargin: 8; width: 8; height: 8; radius: row.modelData.folder ? 2 : 4; color: row.tint }
                            LabelText { Layout.fillWidth: true; text: row.modelData.name }
                            LabelText { text: backend.formatSize(row.bytes); color: "#c2cbd4" }
                            LabelText { Layout.rightMargin: 8; text: row.modelData.folder ? "›" : " "; color: row.tint }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: "#24ffffff" }
                LabelText {
                    Layout.topMargin: 6
                    Layout.fillWidth: true
                    font.pixelSize: 14; font.weight: Font.DemiBold
                    text: map.detail ? map.detail.name : backend.analyzingDisk ? qsTr("Scanning...") :
                          map.dataSet.path ? qsTr("No files or folders") : qsTr("Scan to explore your home folder")
                }
                LabelText {
                    Layout.fillWidth: true
                    color: "#afbac4"
                    text: map.detail && map.pinnedType >= 0 ? map.types[map.pinnedType] + "   ·   " + backend.formatSize(map.detail.types[map.pinnedType]) : map.detail ? (map.detail.folder ? qsTr("Files · %1").arg(map.detail.files) : backend.formatSize(map.detail.bytes)) + "   ·   " + (100*map.share(map.detail)).toFixed(1) + "%" : ""
                }
                Action {
                    Layout.fillWidth: true
                    text: qsTr("Show in file manager")
                    enabled: !!map.detail
                    onClicked: backend.revealFile(map.dataSet.path + "/" + map.detail.name)
                }
            }
        }
    }
    LabelText {
        Layout.fillWidth: true
        color: map.dataSet.skipped ? "#ffc58c" : "#aeb5be"
        text: map.dataSet.skipped ? qsTr("Partial results · %1 entries skipped").arg(map.dataSet.skipped) :
              map.dataSet.path ? qsTr("Files · %1").arg(map.dataSet.files) + "   ·   " + map.dataSet.path : ""
    }
}
