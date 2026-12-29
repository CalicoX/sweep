pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

GridLayout {
    id: page
    objectName: "performanceView"
    columns: width > 710 ? 2 : 1
    columnSpacing: 14
    rowSpacing: 14
    readonly property var dataSet: backend.performance
    readonly property var mem: dataSet.mem || {}
    readonly property var cpu: dataSet.cpu || {}
    readonly property var gpu: dataSet.gpu || {}
    readonly property var net: dataSet.net || {}
    readonly property var disk: dataSet.disk || {}
    property var history: []
    onDataSetChanged: if (dataSet.t) history = history.slice(-39).concat([dataSet])
    function pct(v) { return v == null ? "—" : Math.round(v) + "%" }
    function bytes(v) { return v == null ? "—" : backend.formatSize(v) }
    function temp(v) { return v == null ? "" : Math.round(v) + "°C" }
    function pair(a,b) { return bytes(a) + " / " + bytes(b) }
    component Label: Text {
        textFormat: Text.PlainText
        color: "#bbc2cf"
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    component Heading: Label { color: "#f5f7fa"; font.pixelSize: 16; font.weight: Font.DemiBold }
    component Card: Rectangle {
        default property alias contents: body.data
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        implicitHeight: body.implicitHeight + 36
        radius: 18
        color: "#292c31"
        border.color: "#393d44"
        ColumnLayout { id: body; anchors.fill: parent; anchors.margins: 18; spacing: 11 }
    }
    component Meter: Rectangle {
        property real value: 0
        property color ink: "#71dec0"
        Layout.fillWidth: true
        implicitHeight: 6
        radius: 3
        color: "#41454c"
        Rectangle {
            height: parent.height; radius: 3
            width: parent.width * Math.max(0, Math.min(1, parent.value / 100))
            color: parent.value >= 90 ? "#ff7986" : parent.ink
        }
    }
    component Ring: Item {
        id: gauge
        required property string caption
        required property color ink
        property real value
        Layout.fillWidth: true
        implicitHeight: 132
        Canvas {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height)
            height: width
            property real amount: gauge.value
            onAmountChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"), r = width/2
                c.reset()
                c.lineWidth = 10
                c.lineCap = "round"
                for (const part of [100, amount]) {
                    if (!part || r <= 7) continue
                    c.beginPath()
                    c.arc(r,r,r-7,-Math.PI/2,Math.PI*(part/50-.5))
                    c.strokeStyle = part === amount ? gauge.ink : "#41454c"
                    c.stroke()
                }
            }
        }
        Column {
            anchors.centerIn: parent
            Heading { anchors.horizontalCenter: parent.horizontalCenter; text: page.pct(gauge.value); font.pixelSize: 24 }
            Label { anchors.horizontalCenter: parent.horizontalCenter; text: gauge.caption; font.pixelSize: 12 }
        }
    }
    component Trend: Row {
        id: trend
        required property string metric
        required property color ink
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        spacing: 2
        Repeater {
            model: 40
            Rectangle {
                required property int index
                readonly property var item: page.history[index + page.history.length - 40]
                width: Math.max(1, (trend.width - 78) / 40)
                height: Math.max(2, 44 * (item?.[trend.metric]?.percent || 0) / 100)
                y: 44 - height
                radius: 2
                color: item ? trend.ink : "#474b52"
            }
        }
    }
    Card {
        RowLayout {
            Ring { caption: qsTr("Memory pressure"); value: page.mem.pressure || 0; ink: "#78dfbd" }
            Ring { caption: qsTr("Memory"); value: page.mem.percent || 0; ink: "#f6be71" }
        }
        RowLayout {
            Label { Layout.fillWidth: true; text: qsTr("Memory") }
            Label { text: page.pair(page.mem.used,page.mem.total) }
        }
        Meter { value: page.mem.percent || 0; ink: "#f6be71" }
        RowLayout {
            Label { Layout.fillWidth: true; text: qsTr("Swap Usage") }
            Label { text: page.pair(page.mem.swapUsed,page.mem.swapTotal) }
        }
        Meter { value: page.mem.swapPercent || 0 }
    }
    Card {
        RowLayout {
            Heading { Layout.fillWidth: true; text: qsTr("Top applications") }
            Label { text: "CPU"; Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight }
            Label { text: qsTr("Memory"); Layout.preferredWidth: 85; horizontalAlignment: Text.AlignRight }
        }
        Repeater {
            model: 6
            RowLayout {
                required property int index
                readonly property var app: page.dataSet.top?.apps?.[index]
                Label { Layout.fillWidth: true; color: "#edf1f8"; text: parent.app ? parent.app.name + "  ·  " + parent.app.count : "—" }
                Label { Layout.preferredWidth: 60; horizontalAlignment: Text.AlignRight; color: "#78dfbd"; text: parent.app ? parent.app.percent.toFixed(1) + "%" : "" }
                Label { Layout.preferredWidth: 85; horizontalAlignment: Text.AlignRight; text: parent.app ? page.bytes(parent.app.rss) : "" }
            }
        }
    }
    Card {
        RowLayout {
            Heading { text: "CPU"; Layout.fillWidth: true }
            Label { text: (page.cpu.freqMhz ? (page.cpu.freqMhz/1000).toFixed(2)+" GHz    " : "") + page.temp(page.cpu.tempC) }
            Heading { text: page.pct(page.cpu.percent); color: "#80baff" }
        }
        Meter { value: page.cpu.percent || 0; ink: "#80baff" }
        Trend { metric: "cpu"; ink: "#80baff" }
        RowLayout {
            Repeater {
                model: page.cpu.cores || []
                Meter { required property real modelData; value: modelData; ink: "#80baff" }
            }
        }
        Label { text: qsTr("Load Average") + "    " + (page.cpu.load || []).join("    ") }
    }
    Card {
        visible: !!page.dataSet.gpu
        RowLayout {
            Heading { text: "GPU"; Layout.fillWidth: true }
            Label { text: page.temp(page.gpu.tempC) + (page.gpu.powerW != null ? "    " + Math.round(page.gpu.powerW) + " W" : "") }
            Heading { text: page.pct(page.gpu.percent); color: "#c4a4ff" }
        }
        Meter { value: page.gpu.percent || 0; ink: "#c4a4ff" }
        Trend { metric: "gpu"; ink: "#c4a4ff" }
        Meter { value: page.gpu.memPercent || 0; ink: "#c4a4ff" }
        Label { Layout.fillWidth: true; text: (page.gpu.name || "") + "   ·   " + (page.gpu.memUsedMiB || 0) + " / " + (page.gpu.memTotalMiB || 0) + " MiB" }
    }
    Card {
        Layout.columnSpan: page.columns
        RowLayout {
            Heading { Layout.fillWidth: true; text: qsTr("Disk (/)") + "    " + page.pct(page.disk.percent) }
            Label { text: page.pair(page.disk.used, page.disk.total) }
        }
        Repeater {
            model: page.dataSet.nvme?.drives || []
            ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                RowLayout {
                    Label { Layout.fillWidth: true; text: modelData.ctrl + "   " + modelData.model }
                    Label { text: page.temp(modelData.tempC) + "   " + page.pct(modelData.usedPercent) }
                }
                Meter { value: modelData.usedPercent || 0 }
                RowLayout {
                    Label { Layout.fillWidth: true; text: page.pair(modelData.usedBytes, modelData.totalBytes) }
                    Label { text: "R  " + page.bytes(modelData.readBps) + "/s     W  " + page.bytes(modelData.writeBps) + "/s" }
                }
            }
        }
        RowLayout {
            Heading { Layout.fillWidth: true; text: qsTr("Network Traffic") + "   " + (page.net.iface || "") }
            Label { text: "↓ " + page.bytes(page.net.rxBps) + "/s     ↑ " + page.bytes(page.net.txBps) + "/s" }
        }
    }
}
