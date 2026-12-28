import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 960
    height: 640
    minimumWidth: 720
    minimumHeight: 500
    visible: true
    title: qsTr("Sweep")
    color: theme.background

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property color surfaceColor: theme.light
        ? Qt.darker(theme.background, 1.04)
        : Qt.lighter(theme.background, 1.18)
    readonly property color sidebarColor: theme.light
        ? Qt.darker(theme.background, 1.07)
        : Qt.darker(theme.background, 1.18)
    readonly property color borderColor: theme.light
        ? Qt.rgba(0, 0, 0, 0.10)
        : Qt.rgba(1, 1, 1, 0.10)
    readonly property color mutedColor: theme.light
        ? Qt.rgba(0, 0, 0, 0.56)
        : Qt.rgba(1, 1, 1, 0.56)
    readonly property int cardRadius: Math.min(10, theme.radius > 0 ? theme.radius + 2 : 0)

    property string currentPage: "overview"
    property string pendingTrashPath: ""
    property string pendingTrashName: ""
    property int pendingKillPid: -1
    property string pendingKillName: ""

    readonly property var navItems: [
        { id: "overview", icon: "󰓅", label: qsTr("Overview") },
        { id: "cleanup",  icon: "󰃢", label: qsTr("Cleanup") },
        { id: "files",    icon: "󰋊", label: qsTr("Large Files") },
        { id: "health",   icon: "󰍛", label: qsTr("Health") }
    ]

    function stepPage(delta) {
        var idx = 0
        for (let i = 0; i < navItems.length; ++i) {
            if (navItems[i].id === currentPage) {
                idx = i
                break
            }
        }
        var next = Math.max(0, Math.min(navItems.length - 1, idx + delta))
        currentPage = navItems[next].id
        if (currentPage === "health")
            backend.refreshHealth()
    }

    // Keyboard-first shortcuts (window context by default per Omarchy rules).
    Shortcut { sequence: "Space"; onActivated: {
        if (win.currentPage === "files")
            backend.scanLargeFiles()
        else
            backend.startScan()
    }}
    Shortcut { sequence: "J"; onActivated: win.stepPage(1) }
    Shortcut { sequence: "K"; onActivated: win.stepPage(-1) }
    Shortcut { sequence: "R"; onActivated: backend.refreshHealth() }
    Shortcut { sequence: "Ctrl+R"; onActivated: backend.refreshHealth() }
    Shortcut { sequence: "?"; onActivated: helpPopup.opened ? helpPopup.close() : helpPopup.open() }
    Shortcut { sequence: "Q"; onActivated: Qt.quit() }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // -------- Left Sidebar --------
            Rectangle {
                Layout.preferredWidth: 210
                Layout.fillHeight: true
                color: win.sidebarColor

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.bottomMargin: 8
                        spacing: 10

                        Image {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            source: "qrc:/sweep.svg"
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }

                        ColumnLayout {
                            spacing: 0
                            Text {
                                text: qsTr("Sweep")
                                color: theme.foreground
                                font.pixelSize: 15
                                font.weight: Font.Bold
                            }
                            Text {
                                text: qsTr("System Optimizer")
                                color: win.mutedColor
                                font.pixelSize: 10
                            }
                        }
                    }

                    Repeater {
                        model: win.navItems

                        Rectangle {
                            id: navBtn
                            required property var modelData
                            readonly property bool active: win.currentPage === modelData.id

                            Layout.fillWidth: true
                            height: 38
                            radius: Math.min(8, theme.radius)
                            color: active
                                ? theme.accent
                                : (navMouse.containsMouse ? win.surfaceColor : "transparent")

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                spacing: 10

                                Text {
                                    text: navBtn.modelData.icon
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 14
                                    color: navBtn.active ? theme.accentForeground : win.mutedColor
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: navBtn.modelData.label
                                    color: navBtn.active ? theme.accentForeground : theme.foreground
                                    font.pixelSize: 13
                                    font.weight: navBtn.active ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: navMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.currentPage = navBtn.modelData.id
                                    if (win.currentPage === "health")
                                        backend.refreshHealth()
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: scoreCol.implicitHeight + 20
                        radius: win.cardRadius
                        color: win.surfaceColor
                        border.color: win.borderColor
                        border.width: 1

                        ColumnLayout {
                            id: scoreCol
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 4

                            Text {
                                text: qsTr("Health Score")
                                color: win.mutedColor
                                font.pixelSize: 11
                            }
                            Text {
                                objectName: "sidebarScore"
                                text: backend.healthScore + " / 100"
                                color: theme.foreground
                                font.pixelSize: 18
                                font.weight: Font.Bold
                            }
                            Text {
                                text: backend.hasScanned
                                    ? qsTr("Reclaimable: %1").arg(backend.formatSize(backend.totalReclaimableBytes))
                                    : qsTr("Not scanned yet")
                                color: win.mutedColor
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }

            Rectangle {
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: win.borderColor
            }

            // -------- Right Main Pane --------
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Header
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    color: theme.background

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 22
                        anchors.rightMargin: 16
                        spacing: 10

                        Text {
                            Layout.fillWidth: true
                            text: win.currentPage === "overview" ? qsTr("Overview")
                                : win.currentPage === "cleanup" ? qsTr("Cleanup")
                                : win.currentPage === "files" ? qsTr("Large Files")
                                : qsTr("Health")
                            color: theme.foreground
                            font.pixelSize: 18
                            font.weight: Font.Bold
                        }

                        ToolButton {
                            text: ""
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 14
                            onClicked: backend.refreshHealth()
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Refresh")
                        }

                        ToolButton {
                            text: "?"
                            font.pixelSize: 14
                            font.weight: Font.DemiBold
                            onClicked: helpPopup.opened ? helpPopup.close() : helpPopup.open()
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Shortcuts")
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: win.borderColor
                    }
                }

                // Content area
                ScrollView {
                    id: mainScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    Item {
                        width: mainScroll.availableWidth
                        implicitHeight: contentColumn.implicitHeight + 44

                        ColumnLayout {
                            id: contentColumn
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 22
                            spacing: 18

                            // ==================== OVERVIEW ====================
                            ColumnLayout {
                                visible: win.currentPage === "overview"
                                Layout.fillWidth: true
                                spacing: 18

                                // Hero card
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: heroRow.implicitHeight + 40
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    RowLayout {
                                        id: heroRow
                                        anchors.fill: parent
                                        anchors.margins: 20
                                        spacing: 24

                                        // Score ring
                                        Item {
                                            Layout.preferredWidth: 112
                                            Layout.preferredHeight: 112

                                            Canvas {
                                                id: ringCanvas
                                                anchors.fill: parent
                                                property real score: backend.healthScore / 100.0
                                                onScoreChanged: requestPaint()
                                                onPaint: {
                                                    var ctx = getContext("2d")
                                                    ctx.reset()
                                                    var cx = width / 2
                                                    var cy = height / 2
                                                    var r = Math.min(cx, cy) - 9
                                                    ctx.lineWidth = 10
                                                    ctx.lineCap = "round"
                                                    ctx.strokeStyle = win.borderColor.toString()
                                                    ctx.beginPath()
                                                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                                    ctx.stroke()

                                                    ctx.strokeStyle = theme.accent.toString()
                                                    ctx.beginPath()
                                                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.02, score))
                                                    ctx.stroke()
                                                }
                                            }

                                            Column {
                                                anchors.centerIn: parent
                                                spacing: 0
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: backend.healthScore
                                                    color: theme.foreground
                                                    font.pixelSize: 28
                                                    font.weight: Font.Bold
                                                }
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: qsTr("Health")
                                                    color: win.mutedColor
                                                    font.pixelSize: 10
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            Text {
                                                text: backend.scanning ? qsTr("Scanning your system...")
                                                    : backend.hasScanned ? qsTr("Found %1 to review").arg(backend.formatSize(backend.totalReclaimableBytes))
                                                    : qsTr("Ready to optimize your system")
                                                color: theme.foreground
                                                font.pixelSize: 20
                                                font.weight: Font.Bold
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }

                                            Text {
                                                text: backend.hasScanned
                                                    ? qsTr("Selected user caches ready for safe cleanup: %1").arg(backend.formatSize(backend.selectedReclaimableBytes))
                                                    : qsTr("Scan caches, orphan packages, logs, and system health without touching personal files.")
                                                color: win.mutedColor
                                                font.pixelSize: 12
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }

                                            RowLayout {
                                                spacing: 10
                                                Layout.topMargin: 4

                                                Button {
                                                    objectName: "scanButton"
                                                    highlighted: true
                                                    enabled: !backend.scanning && !backend.cleaning
                                                    Material.roundedScale: theme.radius
                                                    leftPadding: 18
                                                    rightPadding: 18
                                                    background: Rectangle {
                                                        implicitWidth: 116
                                                        implicitHeight: 38
                                                        radius: Math.min(8, theme.radius)
                                                        color: parent.enabled
                                                            ? (parent.down ? Qt.darker(theme.accent, 1.12)
                                                               : parent.hovered ? Qt.lighter(theme.accent, 1.08)
                                                               : theme.accent)
                                                            : win.borderColor
                                                    }
                                                    contentItem: Text {
                                                        text: backend.scanning ? qsTr("Scanning...") : qsTr("Smart Scan")
                                                        color: theme.accentForeground
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                        horizontalAlignment: Text.AlignHCenter
                                                        verticalAlignment: Text.AlignVCenter
                                                    }
                                                    onClicked: backend.startScan()
                                                }

                                                Button {
                                                    visible: backend.hasScanned && backend.selectedReclaimableBytes > 0
                                                    text: qsTr("Clean Selected")
                                                    enabled: !backend.cleaning && !backend.scanning
                                                    Material.roundedScale: theme.radius
                                                    onClicked: cleanConfirmDialog.open()
                                                }
                                            }
                                        }
                                    }
                                }

                                // 3 KPI Cards
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 14

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 92
                                        radius: win.cardRadius
                                        color: win.surfaceColor
                                        border.color: win.borderColor
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 4
                                            Text { text: qsTr("Memory"); color: win.mutedColor; font.pixelSize: 11 }
                                            Text { text: backend.memorySummary || "—"; color: theme.foreground; font.pixelSize: 16; font.weight: Font.Bold }
                                            ProgressBar {
                                                Layout.fillWidth: true
                                                from: 0; to: 100
                                                value: backend.memoryUsedPercent
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 92
                                        radius: win.cardRadius
                                        color: win.surfaceColor
                                        border.color: win.borderColor
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 4
                                            Text { text: qsTr("Disk (/)"); color: win.mutedColor; font.pixelSize: 11 }
                                            Text { text: backend.diskSummary || "—"; color: theme.foreground; font.pixelSize: 16; font.weight: Font.Bold }
                                            ProgressBar {
                                                Layout.fillWidth: true
                                                from: 0; to: 100
                                                value: backend.diskUsedPercent
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        implicitHeight: 92
                                        radius: win.cardRadius
                                        color: win.surfaceColor
                                        border.color: win.borderColor
                                        border.width: 1

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 4
                                            Text { text: qsTr("Orphan Packages"); color: win.mutedColor; font.pixelSize: 11 }
                                            Text { text: String(backend.orphanCount); color: theme.foreground; font.pixelSize: 16; font.weight: Font.Bold }
                                            Text { text: qsTr("Uptime: %1").arg(backend.uptimeSummary || "—"); color: win.mutedColor; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                    }
                                }
                            }

                            // ==================== CLEANUP ====================
                            ColumnLayout {
                                visible: win.currentPage === "cleanup"
                                Layout.fillWidth: true
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.hasScanned
                                            ? qsTr("Selected: %1").arg(backend.formatSize(backend.selectedReclaimableBytes))
                                            : qsTr("Run a scan to inspect reclaimable caches.")
                                        color: theme.foreground
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                    }

                                    Button {
                                        text: qsTr("Select Safe")
                                        flat: true
                                        visible: backend.cleanupItems.length > 0
                                        onClicked: backend.selectAllUserCleanup(true)
                                    }

                                    Button {
                                        text: qsTr("Scan")
                                        flat: true
                                        enabled: !backend.scanning && !backend.cleaning
                                        onClicked: backend.startScan()
                                    }

                                    Button {
                                        highlighted: true
                                        enabled: !backend.cleaning && backend.selectedReclaimableBytes > 0
                                        Material.roundedScale: theme.radius
                                        leftPadding: 16
                                        rightPadding: 16
                                        background: Rectangle {
                                            implicitWidth: 120
                                            implicitHeight: 36
                                            radius: Math.min(8, theme.radius)
                                            color: parent.enabled
                                                ? (parent.down ? Qt.darker(theme.accent, 1.12)
                                                   : parent.hovered ? Qt.lighter(theme.accent, 1.08)
                                                   : theme.accent)
                                                : win.borderColor
                                        }
                                        contentItem: Text {
                                            text: backend.cleaning ? qsTr("Cleaning...") : qsTr("Clean Selected")
                                            color: theme.accentForeground
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                        onClicked: cleanConfirmDialog.open()
                                    }
                                }

                                Rectangle {
                                    visible: backend.cleanupItems.length === 0
                                    Layout.fillWidth: true
                                    implicitHeight: 96
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: backend.scanning ? qsTr("Scanning caches...") : qsTr("Nothing to clean yet. Click Smart Scan or press Space.")
                                        color: win.mutedColor
                                        font.pixelSize: 13
                                    }
                                }

                                Rectangle {
                                    visible: backend.cleanupItems.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: cleanupCol.implicitHeight
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: cleanupCol
                                        anchors.fill: parent
                                        spacing: 0

                                        Repeater {
                                            model: backend.cleanupItems

                                            Item {
                                                id: cleanRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                implicitHeight: 64

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 14
                                                    spacing: 10

                                                    CheckBox {
                                                        enabled: !cleanRow.modelData.systemOnly
                                                        checked: cleanRow.modelData.selected
                                                        onToggled: backend.toggleCleanupItem(cleanRow.modelData.id, checked)
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            text: cleanRow.modelData.name
                                                            color: theme.foreground
                                                            font.pixelSize: 13
                                                            font.weight: Font.Medium
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: cleanRow.modelData.systemOnly
                                                                ? cleanRow.modelData.commandHint
                                                                : cleanRow.modelData.description
                                                            color: win.mutedColor
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    Text {
                                                        text: cleanRow.modelData.sizeText
                                                        color: theme.foreground
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                    }

                                                    Button {
                                                        visible: cleanRow.modelData.systemOnly && cleanRow.modelData.commandHint.length > 0
                                                        text: qsTr("Copy Command")
                                                        flat: true
                                                        onClicked: backend.copyCommand(cleanRow.modelData.commandHint)
                                                    }
                                                }

                                                Rectangle {
                                                    visible: cleanRow.index < backend.cleanupItems.length - 1
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    height: 1
                                                    color: win.borderColor
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ==================== LARGE FILES ====================
                            ColumnLayout {
                                visible: win.currentPage === "files"
                                Layout.fillWidth: true
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Files larger than %1 MB in your home folder").arg(backend.largeFilesThresholdMb)
                                        color: theme.foreground
                                        font.pixelSize: 13
                                    }

                                    ComboBox {
                                        Layout.preferredWidth: 110
                                        model: ["50 MB", "100 MB", "250 MB", "500 MB"]
                                        readonly property var vals: [50, 100, 250, 500]
                                        currentIndex: Math.max(0, vals.indexOf(backend.largeFilesThresholdMb))
                                        onActivated: function(idx) {
                                            backend.largeFilesThresholdMb = vals[idx]
                                        }
                                    }

                                    Button {
                                        highlighted: true
                                        enabled: !backend.scanningFiles
                                        Material.roundedScale: theme.radius
                                        leftPadding: 16
                                        rightPadding: 16
                                        background: Rectangle {
                                            implicitWidth: 110
                                            implicitHeight: 36
                                            radius: Math.min(8, theme.radius)
                                            color: parent.enabled
                                                ? (parent.down ? Qt.darker(theme.accent, 1.12)
                                                   : parent.hovered ? Qt.lighter(theme.accent, 1.08)
                                                   : theme.accent)
                                                : win.borderColor
                                        }
                                        contentItem: Text {
                                            text: backend.scanningFiles ? qsTr("Scanning...") : qsTr("Scan Files")
                                            color: theme.accentForeground
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                        }
                                        onClicked: backend.scanLargeFiles()
                                    }
                                }

                                Rectangle {
                                    visible: backend.largeFiles.length === 0
                                    Layout.fillWidth: true
                                    implicitHeight: 96
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: backend.scanningFiles ? qsTr("Searching for large files...") : qsTr("No large files listed. Click Scan Files to start.")
                                        color: win.mutedColor
                                        font.pixelSize: 13
                                    }
                                }

                                Rectangle {
                                    visible: backend.largeFiles.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: filesCol.implicitHeight
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: filesCol
                                        anchors.fill: parent
                                        spacing: 0

                                        Repeater {
                                            model: backend.largeFiles

                                            Item {
                                                id: fileRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                implicitHeight: 58

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    spacing: 10

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            text: fileRow.modelData.name
                                                            color: theme.foreground
                                                            font.pixelSize: 13
                                                            font.weight: Font.Medium
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: fileRow.modelData.folder
                                                            color: win.mutedColor
                                                            font.pixelSize: 11
                                                            elide: Text.ElideMiddle
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    Text {
                                                        text: fileRow.modelData.sizeText
                                                        color: theme.foreground
                                                        font.pixelSize: 13
                                                        font.weight: Font.DemiBold
                                                    }

                                                    Button {
                                                        text: qsTr("Open Folder")
                                                        flat: true
                                                        onClicked: backend.revealFile(fileRow.modelData.path)
                                                    }

                                                    Button {
                                                        text: qsTr("Trash")
                                                        flat: true
                                                        onClicked: {
                                                            win.pendingTrashPath = fileRow.modelData.path
                                                            win.pendingTrashName = fileRow.modelData.name
                                                            trashConfirmDialog.open()
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    visible: fileRow.index < backend.largeFiles.length - 1
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    height: 1
                                                    color: win.borderColor
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ==================== HEALTH ====================
                            ColumnLayout {
                                visible: win.currentPage === "health"
                                Layout.fillWidth: true
                                spacing: 16

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: sysCol.implicitHeight + 28
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: sysCol
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 8

                                        Text { text: qsTr("System Status"); color: theme.foreground; font.pixelSize: 14; font.weight: Font.DemiBold }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Load Average"); color: win.mutedColor; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text { text: backend.loadSummary || "—"; color: theme.foreground; font.pixelSize: 12 }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Swap Usage"); color: win.mutedColor; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text { text: backend.swapSummary || "—"; color: theme.foreground; font.pixelSize: 12 }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Boot Time"); color: win.mutedColor; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text { text: backend.bootSummary || qsTr("Unavailable"); color: theme.foreground; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: 420 }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Failed Services"); color: win.mutedColor; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text {
                                                text: backend.failedUnits.length === 0 ? qsTr("None") : backend.failedUnits.join(", ")
                                                color: backend.failedUnits.length === 0 ? theme.foreground : "#ff453a"
                                                font.pixelSize: 12
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: 420
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: procCol.implicitHeight + 16
                                    radius: win.cardRadius
                                    color: win.surfaceColor
                                    border.color: win.borderColor
                                    border.width: 1

                                    ColumnLayout {
                                        id: procCol
                                        anchors.fill: parent
                                        anchors.topMargin: 12
                                        anchors.bottomMargin: 4
                                        spacing: 0

                                        Text {
                                            leftPadding: 14
                                            bottomPadding: 8
                                            text: qsTr("Top Memory Processes")
                                            color: theme.foreground
                                            font.pixelSize: 14
                                            font.weight: Font.DemiBold
                                        }

                                        Repeater {
                                            model: backend.topProcesses

                                            Item {
                                                id: procRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                implicitHeight: 44

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    spacing: 10

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: procRow.modelData.name + "  (" + procRow.modelData.pid + ")"
                                                        color: theme.foreground
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        text: procRow.modelData.cpu.toFixed(1) + "% CPU"
                                                        color: win.mutedColor
                                                        font.pixelSize: 11
                                                    }
                                                    Text {
                                                        text: procRow.modelData.rssText
                                                        color: theme.foreground
                                                        font.pixelSize: 12
                                                        font.weight: Font.DemiBold
                                                    }
                                                    Button {
                                                        text: qsTr("Stop")
                                                        flat: true
                                                        onClicked: {
                                                            win.pendingKillPid = procRow.modelData.pid
                                                            win.pendingKillName = procRow.modelData.name
                                                            killConfirmDialog.open()
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    visible: procRow.index < backend.topProcesses.length - 1
                                                    anchors.left: parent.left
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    height: 1
                                                    color: win.borderColor
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Status toast
        Rectangle {
            visible: backend.statusText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 18
            implicitWidth: Math.min(parent.width - 48, toastLabel.implicitWidth + 32)
            implicitHeight: 36
            radius: Math.min(8, theme.radius > 0 ? theme.radius : 0)
            color: backend.statusIsError ? "#5c1d22" : win.surfaceColor
            border.color: backend.statusIsError ? "#ff453a" : win.borderColor
            border.width: 1

            Text {
                id: toastLabel
                anchors.centerIn: parent
                text: backend.statusText
                color: backend.statusIsError ? "#ffffff" : theme.foreground
                font.pixelSize: 12
            }
        }
    }

    // Confirm cleanup dialog
    Dialog {
        id: cleanConfirmDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Clean Selected Caches")
        standardButtons: Dialog.Cancel | Dialog.Ok

        Text {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            text: qsTr("Remove %1 of selected user cache files?").arg(backend.formatSize(backend.selectedReclaimableBytes))
            color: theme.foreground
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        onAccepted: backend.cleanSelected()
    }

    // Confirm trash dialog
    Dialog {
        id: trashConfirmDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Move to Trash")
        standardButtons: Dialog.Cancel | Dialog.Ok

        Text {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            text: qsTr("Move \"%1\" to Trash?").arg(win.pendingTrashName)
            color: theme.foreground
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        onAccepted: {
            if (win.pendingTrashPath.length > 0)
                backend.trashFile(win.pendingTrashPath)
            win.pendingTrashPath = ""
            win.pendingTrashName = ""
        }
    }

    // Confirm stop process dialog
    Dialog {
        id: killConfirmDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Stop Process")
        standardButtons: Dialog.Cancel | Dialog.Ok

        Text {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            text: qsTr("Send SIGTERM to %1 (%2)?").arg(win.pendingKillName).arg(win.pendingKillPid)
            color: theme.foreground
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        onAccepted: {
            if (win.pendingKillPid > 1)
                backend.terminateProcess(win.pendingKillPid, win.pendingKillName)
            win.pendingKillPid = -1
            win.pendingKillName = ""
        }
    }

    // Shortcuts overlay (`?`)
    Popup {
        id: helpPopup
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 20
        width: 360
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        contentItem: ColumnLayout {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 10

            Text {
                text: qsTr("Keyboard Shortcuts")
                color: theme.foreground
                font.pixelSize: 15
                font.weight: Font.Bold
            }

            Repeater {
                model: [
                    { k: "Space", v: qsTr("Start scan") },
                    { k: "J / K", v: qsTr("Next / previous section") },
                    { k: "R / Ctrl+R", v: qsTr("Refresh system health") },
                    { k: "?", v: qsTr("Show or hide the shortcuts") },
                    { k: "Q", v: qsTr("Quit") }
                ]

                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: modelData.v; color: theme.foreground; font.pixelSize: 12 }
                    Rectangle {
                        implicitWidth: keyTxt.implicitWidth + 12
                        implicitHeight: 22
                        radius: Math.min(4, theme.radius)
                        color: win.sidebarColor
                        border.color: win.borderColor
                        border.width: 1
                        Text {
                            id: keyTxt
                            anchors.centerIn: parent
                            text: modelData.k
                            color: theme.foreground
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }
}
