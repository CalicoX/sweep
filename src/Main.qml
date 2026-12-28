import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1060
    height: 700
    minimumWidth: 420
    minimumHeight: 500
    visible: true
    title: qsTr("Sweep")
    color: win.bgCanvas

    Material.theme: Material.Dark
    Material.accent: win.lime
    Material.background: win.bgCanvas
    Material.foreground: win.textLight

    readonly property bool compactMode: win.width < 760
    property bool mobileMenuOpen: false
    onCompactModeChanged: if (!compactMode) mobileMenuOpen = false

    // High-contrast Bento Dashboard palette inspired by modern analytics UIs
    readonly property color bgCanvas: "#0e1116"
    readonly property color cardDark: "#181c23"
    readonly property color cardDarkRaised: "#212630"
    readonly property color cardWhite: "#f4f6f9"
    readonly property color lineDark: Qt.rgba(1, 1, 1, 0.08)
    readonly property color lineLight: Qt.rgba(0, 0, 0, 0.08)
    readonly property color lime: "#b8f229"
    readonly property color limeDark: "#9dd419"
    readonly property color cyan: "#5ee1e6"
    readonly property color coral: "#ff5c77"
    readonly property color textLight: "#f4f6f9"
    readonly property color textDim: "#8c95a6"
    readonly property color textDark: "#111419"
    readonly property color textDarkMuted: "#5e6675"

    property string currentPage: "overview"
    property string previewId: "cleanup"
    property string appSearchQuery: ""
    property string pendingTrashPath: ""
    property string pendingTrashName: ""
    property bool pendingTrashIsDup: false
    property int pendingKillPid: -1
    property string pendingKillName: ""
    property string pendingPrivacyId: ""
    property string pendingPrivacyName: ""

    readonly property var navItems: [
        { id: "overview",   icon: "󰓅", label: qsTr("Overview") },
        { id: "cleanup",    icon: "󰃢", label: qsTr("Cleanup") },
        { id: "duplicates", icon: "󰆏", label: qsTr("Duplicates") },
        { id: "files",      icon: "󰋊", label: qsTr("Large Files") },
        { id: "apps",       icon: "󰏖", label: qsTr("Uninstaller") },
        { id: "startup",    icon: "󰐥", label: qsTr("Startup") },
        { id: "privacy",    icon: "󰒃", label: qsTr("Privacy") },
        { id: "health",     icon: "󰍛", label: qsTr("Health") }
    ]

    function pageTitle(id) {
        for (let i = 0; i < navItems.length; ++i)
            if (navItems[i].id === id) return navItems[i].label
        return qsTr("Sweep")
    }

    function navigateTo(id) {
        currentPage = id
        mobileMenuOpen = false
        if (id === "health") backend.refreshHealth()
        else if (id === "startup") backend.refreshStartup()
        else if (id === "apps") backend.refreshApps()
        else if (id === "privacy") backend.refreshPrivacy()
    }

    function stepPage(delta) {
        let idx = 0
        for (let i = 0; i < navItems.length; ++i)
            if (navItems[i].id === currentPage) { idx = i; break }
        navigateTo(navItems[Math.max(0, Math.min(navItems.length - 1, idx + delta))].id)
    }

    function filteredApps() {
        const q = appSearchQuery.trim().toLowerCase()
        if (q.length === 0) return backend.installedApps
        const out = []
        for (let i = 0; i < backend.installedApps.length; ++i) {
            const a = backend.installedApps[i]
            if (a.name.toLowerCase().indexOf(q) >= 0 || a.description.toLowerCase().indexOf(q) >= 0)
                out.push(a)
        }
        return out
    }

    readonly property bool typingFocus: activeFocusItem !== null &&
        (activeFocusItem.toString().indexOf("TextInput") >= 0 ||
         activeFocusItem.toString().indexOf("TextField") >= 0)

    Shortcut { sequence: "Space"; onActivated: if (!win.typingFocus) {
        if (win.currentPage === "files") backend.scanLargeFiles()
        else if (win.currentPage === "duplicates") backend.scanDuplicates()
        else backend.startScan()
    }}
    Shortcut { sequence: "J"; onActivated: if (!win.typingFocus) win.stepPage(1) }
    Shortcut { sequence: "K"; onActivated: if (!win.typingFocus) win.stepPage(-1) }
    Shortcut { sequence: "R"; onActivated: if (!win.typingFocus) backend.refreshHealth() }
    Shortcut { sequence: "Ctrl+R"; onActivated: backend.refreshHealth() }
    Shortcut { sequence: "?"; onActivated: if (!win.typingFocus) { helpPopup.opened ? helpPopup.close() : helpPopup.open() } }
    Shortcut { sequence: "Q"; onActivated: if (!win.typingFocus) Qt.quit() }

    // Soft rounded dark Bento card
    component BentoCard: Rectangle {
        radius: 22
        color: win.cardDark
        border.color: win.lineDark
        border.width: 1
    }

    // Lime / White pill CTA
    component PillButton: Button {
        id: pb
        property string caption: ""
        property color fill: win.lime
        property color hoverFill: win.limeDark
        property color ink: win.textDark
        Material.roundedScale: theme.radius
        leftPadding: 18
        rightPadding: 18
        hoverEnabled: true

        background: Rectangle {
            implicitWidth: Math.max(92, pbLabel.implicitWidth + 36)
            implicitHeight: 38
            radius: 19
            color: !pb.enabled ? "#2b303a" : (pb.hovered ? pb.hoverFill : pb.fill)
            Behavior on color { ColorAnimation { duration: 110 } }
        }
        contentItem: Text {
            id: pbLabel
            text: pb.caption
            color: pb.enabled ? pb.ink : win.textDim
            font.pixelSize: 12
            font.weight: Font.Bold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // Circular icon button
    component CircleIconBtn: Rectangle {
        property string glyph: ""
        property string tip: ""
        signal pressed()
        width: 38; height: 38; radius: 19
        color: cMouse.containsMouse ? win.cardDarkRaised : win.cardDark
        border.color: win.lineDark
        border.width: 1
        Behavior on color { ColorAnimation { duration: 110 } }

        Text {
            anchors.centerIn: parent
            text: parent.glyph
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 14
            color: win.textLight
        }
        MouseArea {
            id: cMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.pressed()
        }
        ToolTip.visible: tip.length > 0 && cMouse.containsMouse
        ToolTip.text: tip
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: win.compactMode ? 14 : 26
            anchors.rightMargin: win.compactMode ? 14 : 26
            anchors.topMargin: 16
            anchors.bottomMargin: 14
            spacing: 16

            // ==================== FLOATING PILL TOP BAR ====================
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // Brand
                RowLayout {
                    spacing: 9
                    Image {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        source: "qrc:/sweep.svg"
                        fillMode: Image.PreserveAspectFit
                        smooth: true; mipmap: true
                    }
                    Text {
                        text: qsTr("Sweep")
                        color: win.textLight
                        font.pixelSize: 16
                        font.weight: Font.Bold
                    }
                }

                Item { Layout.fillWidth: true; visible: !win.compactMode }

                // Signature White Floating Pill Navigation (wide mode)
                Rectangle {
                    visible: !win.compactMode
                    implicitHeight: 44
                    implicitWidth: topNavRow.implicitWidth + 10
                    radius: 22
                    color: win.cardWhite

                    RowLayout {
                        id: topNavRow
                        anchors.centerIn: parent
                        spacing: 2

                        Repeater {
                            model: win.navItems

                            Rectangle {
                                id: pillTab
                                required property var modelData
                                readonly property bool active: win.currentPage === modelData.id
                                implicitHeight: 36
                                implicitWidth: pillTabText.implicitWidth + 24
                                radius: 18
                                color: active ? win.lime : (tabMouse.containsMouse ? Qt.rgba(0,0,0,0.06) : "transparent")
                                Behavior on color { ColorAnimation { duration: 120 } }

                                Text {
                                    id: pillTabText
                                    anchors.centerIn: parent
                                    text: pillTab.modelData.label
                                    color: pillTab.active ? win.textDark : win.textDarkMuted
                                    font.pixelSize: 12
                                    font.weight: pillTab.active ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: tabMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.navigateTo(pillTab.modelData.id)
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Mobile menu button (compact mode)
                CircleIconBtn {
                    visible: win.compactMode
                    objectName: "menuButton"
                    glyph: win.mobileMenuOpen ? "✕" : "󰍜"
                    tip: qsTr("Menu")
                    onPressed: win.mobileMenuOpen = !win.mobileMenuOpen
                }

                CircleIconBtn {
                    glyph: ""
                    tip: qsTr("Refresh")
                    onPressed: backend.refreshHealth()
                }

                CircleIconBtn {
                    glyph: "?"
                    tip: qsTr("Shortcuts")
                    onPressed: helpPopup.opened ? helpPopup.close() : helpPopup.open()
                }
            }

            // Compact dropdown nav panel
            BentoCard {
                visible: win.compactMode && win.mobileMenuOpen
                Layout.fillWidth: true
                implicitHeight: mobileNavGrid.implicitHeight + 20
                GridLayout {
                    id: mobileNavGrid
                    anchors.fill: parent
                    anchors.margins: 10
                    columns: 2
                    columnSpacing: 8
                    rowSpacing: 8
                    Repeater {
                        model: win.navItems
                        Rectangle {
                            required property var modelData
                            readonly property bool active: win.currentPage === modelData.id
                            Layout.fillWidth: true
                            height: 36
                            radius: 18
                            color: active ? win.lime : win.cardDarkRaised
                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: active ? win.textDark : win.textLight
                                font.pixelSize: 12
                                font.weight: active ? Font.Bold : Font.Medium
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.navigateTo(modelData.id)
                            }
                        }
                    }
                }
            }

            // ==================== SCROLLABLE BODY ====================
            ScrollView {
                id: mainScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                Item {
                    width: mainScroll.availableWidth
                    implicitHeight: bodyCol.implicitHeight + 20

                    ColumnLayout {
                        id: bodyCol
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 16

                        // ==================== OVERVIEW (Signature Bento) ====================
                        ColumnLayout {
                            visible: win.currentPage === "overview"
                            Layout.fillWidth: true
                            spacing: 16

                            // Row 1: Big airy title + inline giant metrics (like reference images)
                            GridLayout {
                                Layout.fillWidth: true
                                columns: win.width >= 760 ? 2 : 1
                                columnSpacing: 24
                                rowSpacing: 14

                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: qsTr("System Optimizer")
                                        color: win.textLight
                                        font.pixelSize: win.compactMode ? 24 : 30
                                        font.weight: Font.Normal
                                    }
                                    Text {
                                        text: backend.hasScanned
                                            ? qsTr("Found %1 to review").arg(backend.formatSize(backend.totalReclaimableBytes))
                                            : qsTr("Ready to optimize your system")
                                        color: win.textDim
                                        font.pixelSize: 12
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    Layout.alignment: win.width >= 760 ? Qt.AlignRight | Qt.AlignVCenter : Qt.AlignLeft
                                    columns: win.width >= 500 ? 3 : 2
                                    columnSpacing: 26
                                    rowSpacing: 10

                                    // Metric 1: Health Score
                                    ColumnLayout {
                                        spacing: 2
                                        RowLayout {
                                            spacing: 8
                                            Text {
                                                objectName: "sidebarScore"
                                                text: String(backend.healthScore)
                                                color: win.textLight
                                                font.pixelSize: 28
                                                font.weight: Font.Medium
                                            }
                                            Rectangle {
                                                implicitWidth: badge1.implicitWidth + 12
                                                implicitHeight: 20
                                                radius: 10
                                                color: win.lime
                                                Text {
                                                    id: badge1
                                                    anchors.centerIn: parent
                                                    text: "/ 100"
                                                    color: win.textDark
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }
                                        }
                                        Text { text: qsTr("Health Score"); color: win.textDim; font.pixelSize: 11 }
                                    }

                                    // Metric 2: Memory
                                    ColumnLayout {
                                        spacing: 2
                                        RowLayout {
                                            spacing: 8
                                            Text {
                                                text: Math.round(backend.memoryUsedPercent) + "%"
                                                color: win.textLight
                                                font.pixelSize: 28
                                                font.weight: Font.Medium
                                            }
                                            Rectangle {
                                                implicitWidth: badge2.implicitWidth + 12
                                                implicitHeight: 20
                                                radius: 10
                                                color: backend.memoryUsedPercent > 80 ? win.coral : win.cyan
                                                Text {
                                                    id: badge2
                                                    anchors.centerIn: parent
                                                    text: "RAM"
                                                    color: win.textDark
                                                    font.pixelSize: 10
                                                    font.weight: Font.Bold
                                                }
                                            }
                                        }
                                        Text { text: backend.memorySummary || "—"; color: win.textDim; font.pixelSize: 11 }
                                    }

                                    // Metric 3: Reclaimable / Orphans
                                    ColumnLayout {
                                        spacing: 2
                                        RowLayout {
                                            spacing: 8
                                            Text {
                                                text: backend.hasScanned ? backend.formatSize(backend.totalReclaimableBytes) : String(backend.orphanCount)
                                                color: win.textLight
                                                font.pixelSize: 28
                                                font.weight: Font.Medium
                                            }
                                        }
                                        Text {
                                            text: backend.hasScanned ? qsTr("Reclaimable: %1").arg(backend.formatSize(backend.selectedReclaimableBytes)) : qsTr("Orphan Packages")
                                            color: win.textDim
                                            font.pixelSize: 11
                                        }
                                    }
                                }
                            }

                            // Row 2: Two Bento Cards (Chart left + Action Cards right)
                            GridLayout {
                                Layout.fillWidth: true
                                columns: win.width >= 780 ? 2 : 1
                                columnSpacing: 16
                                rowSpacing: 16

                                // LEFT: Bar Chart Card (inspired by "ROI by Campaign" in image 1)
                                BentoCard {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: win.width >= 780 ? 580 : -1
                                    implicitHeight: 230

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 18
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                Layout.fillWidth: true
                                                text: qsTr("System Status")
                                                color: win.textLight
                                                font.pixelSize: 15
                                                font.weight: Font.Medium
                                            }
                                            Text {
                                                text: qsTr("Uptime: %1").arg(backend.uptimeSummary || "—")
                                                color: win.textDim
                                                font.pixelSize: 11
                                            }
                                        }

                                        Canvas {
                                            id: barChart
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            property real memPct: backend.memoryUsedPercent
                                            property real diskPct: backend.diskUsedPercent
                                            property real scorePct: backend.healthScore
                                            property real orphanPct: Math.min(100, backend.orphanCount * 10 + 18)
                                            onMemPctChanged: requestPaint()
                                            onDiskPctChanged: requestPaint()
                                            onScorePctChanged: requestPaint()
                                            onWidthChanged: requestPaint()
                                            onPaint: {
                                                const ctx = getContext("2d")
                                                ctx.reset()
                                                const bars = [
                                                    { label: "Health", val: Math.max(8, scorePct), text: Math.round(scorePct) + "%", color: "#b8f229", striped: false },
                                                    { label: "Memory", val: Math.max(8, memPct),   text: Math.round(memPct) + "%",   color: "#5ee1e6", striped: false },
                                                    { label: "Disk /", val: Math.max(8, diskPct),  text: Math.round(diskPct) + "%",  color: "#9ae600", striped: true },
                                                    { label: "Orphans", val: Math.max(8, orphanPct), text: String(backend.orphanCount), color: "#3b4252", striped: false }
                                                ]
                                                const n = bars.length
                                                const gap = 14
                                                const bw = Math.max(24, (width - gap * (n - 1)) / n)
                                                const topPad = 24
                                                const botPad = 22
                                                const maxH = Math.max(20, height - topPad - botPad)

                                                for (let i = 0; i < n; ++i) {
                                                    const b = bars[i]
                                                    const x = i * (bw + gap)
                                                    const bh = Math.max(16, (b.val / 100.0) * maxH)
                                                    const y = height - botPad - bh
                                                    const r = Math.min(12, bw / 3)

                                                    // Subtle full-height track column
                                                    ctx.fillStyle = "rgba(255,255,255,0.04)"
                                                    ctx.beginPath()
                                                    ctx.roundedRect(x, topPad, bw, maxH, r, r)
                                                    ctx.fill()

                                                    // Colored bar
                                                    const grad = ctx.createLinearGradient(0, y, 0, height - botPad)
                                                    grad.addColorStop(0.0, b.color)
                                                    grad.addColorStop(1.0, i === 1 ? "#2b7a8a" : (i === 3 ? "#232833" : "#6c9e0b"))
                                                    ctx.fillStyle = grad
                                                    ctx.beginPath()
                                                    ctx.roundedRect(x, y, bw, bh, r, r)
                                                    ctx.fill()

                                                    // Diagonal hatch accent on bar 2 (like ROI chart!)
                                                    if (b.striped) {
                                                        ctx.save()
                                                        ctx.beginPath()
                                                        ctx.roundedRect(x, y, bw, bh, r, r)
                                                        ctx.clip()
                                                        ctx.strokeStyle = "rgba(14,17,22,0.35)"
                                                        ctx.lineWidth = 3
                                                        for (let sx = -bh; sx < bw + bh; sx += 10) {
                                                            ctx.beginPath()
                                                            ctx.moveTo(x + sx, y + bh)
                                                            ctx.lineTo(x + sx + bh, y)
                                                            ctx.stroke()
                                                        }
                                                        ctx.restore()
                                                    }

                                                    // Value label above bar
                                                    ctx.fillStyle = "#f4f6f9"
                                                    ctx.font = "600 12px sans-serif"
                                                    ctx.textAlign = "center"
                                                    ctx.fillText(b.text, x + bw / 2, y - 7)

                                                    // Category label below bar
                                                    ctx.fillStyle = "#8c95a6"
                                                    ctx.font = "500 11px sans-serif"
                                                    ctx.fillText(b.label, x + bw / 2, height - 5)
                                                }
                                            }
                                        }
                                    }
                                }

                                // RIGHT: 3-Tile Action Card (inspired by Visa/Stripe/PayPal block in image 2)
                                BentoCard {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: win.width >= 780 ? 390 : -1
                                    implicitHeight: 230

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 18
                                        spacing: 14

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                spacing: 2
                                                Text { text: qsTr("Smart Scan"); color: win.textDim; font.pixelSize: 11 }
                                                Text {
                                                    text: backend.hasScanned ? backend.formatSize(backend.selectedReclaimableBytes) : "0 B"
                                                    color: win.textLight
                                                    font.pixelSize: 26
                                                    font.weight: Font.Medium
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            PillButton {
                                                objectName: "scanButton"
                                                enabled: !backend.scanning && !backend.cleaning
                                                caption: backend.scanning ? qsTr("Scanning...") : qsTr("Smart Scan")
                                                fill: win.cardWhite
                                                hoverFill: "#e2e6ec"
                                                ink: win.textDark
                                                onClicked: backend.startScan()
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            spacing: 10

                                            // Highlighted Electric Lime Tile
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                radius: 16
                                                color: tile1Mouse.containsMouse ? win.limeDark : win.lime
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    Text { text: "󰃢"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18; color: win.textDark }
                                                    Item { Layout.fillHeight: true }
                                                    Text { text: qsTr("Cleanup"); color: win.textDark; font.pixelSize: 12; font.weight: Font.Bold }
                                                }
                                                MouseArea {
                                                    id: tile1Mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.navigateTo("cleanup")
                                                }
                                            }

                                            // Dark Tile 2
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                radius: 16
                                                color: tile2Mouse.containsMouse ? win.cardDarkRaised : "#111419"
                                                border.color: win.lineDark
                                                border.width: 1
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    Text { text: "󰆏"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18; color: win.cyan }
                                                    Item { Layout.fillHeight: true }
                                                    Text { text: qsTr("Duplicates"); color: win.textLight; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                MouseArea {
                                                    id: tile2Mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.navigateTo("duplicates")
                                                }
                                            }

                                            // Dark Tile 3
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                radius: 16
                                                color: tile3Mouse.containsMouse ? win.cardDarkRaised : "#111419"
                                                border.color: win.lineDark
                                                border.width: 1
                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    anchors.margins: 12
                                                    Text { text: "󰋊"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 18; color: win.textLight }
                                                    Item { Layout.fillHeight: true }
                                                    Text { text: qsTr("Large Files"); color: win.textLight; font.pixelSize: 12; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                MouseArea {
                                                    id: tile3Mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.navigateTo("files")
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Row 3: Signature High-Contrast WHITE Inversion Panel (like Invoices panel in image 2!)
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: whitePanelGrid.implicitHeight + 36
                                radius: 26
                                color: win.cardWhite

                                GridLayout {
                                    id: whitePanelGrid
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    columns: win.width >= 780 ? 2 : 1
                                    columnSpacing: 18
                                    rowSpacing: 14

                                    // Left compact module list on white background
                                    ColumnLayout {
                                        Layout.fillWidth: win.width < 780
                                        Layout.preferredWidth: win.width >= 780 ? 330 : -1
                                        Layout.maximumWidth: win.width >= 780 ? 360 : -1
                                        Layout.alignment: Qt.AlignTop
                                        spacing: 4

                                        Repeater {
                                            model: [
                                                { id: "cleanup",    icon: "󰃢", label: qsTr("Cleanup"),     meta: backend.hasScanned ? backend.formatSize(backend.totalReclaimableBytes) : "Caches" },
                                                { id: "duplicates", icon: "󰆏", label: qsTr("Duplicates"),  meta: backend.duplicateGroups.length + " groups" },
                                                { id: "apps",       icon: "󰏖", label: qsTr("Uninstaller"), meta: backend.installedApps.length + " pkgs" },
                                                { id: "startup",    icon: "󰐥", label: qsTr("Startup"),     meta: backend.startupItems.length + " items" },
                                                { id: "privacy",    icon: "󰒃", label: qsTr("Privacy"),     meta: qsTr("Clipboard") }
                                            ]

                                            Rectangle {
                                                id: whiteRow
                                                required property var modelData
                                                readonly property bool active: win.previewId === modelData.id
                                                Layout.fillWidth: true
                                                height: 44
                                                radius: 22
                                                color: active ? win.textDark : (wMouse.containsMouse ? Qt.rgba(0,0,0,0.05) : "transparent")
                                                Behavior on color { ColorAnimation { duration: 110 } }

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    spacing: 10
                                                    Text {
                                                        text: whiteRow.modelData.icon
                                                        font.family: "JetBrainsMono Nerd Font"
                                                        font.pixelSize: 14
                                                        color: whiteRow.active ? win.lime : win.textDarkMuted
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: whiteRow.modelData.label
                                                        color: whiteRow.active ? win.textLight : win.textDark
                                                        font.pixelSize: 13
                                                        font.weight: whiteRow.active ? Font.Bold : Font.Medium
                                                    }
                                                    Rectangle {
                                                        implicitWidth: metaTxt.implicitWidth + 14
                                                        implicitHeight: 22
                                                        radius: 11
                                                        color: whiteRow.active ? win.cardWhite : Qt.rgba(0,0,0,0.07)
                                                        Text {
                                                            id: metaTxt
                                                            anchors.centerIn: parent
                                                            text: whiteRow.modelData.meta
                                                            color: win.textDark
                                                            font.pixelSize: 10
                                                            font.weight: Font.Bold
                                                        }
                                                    }
                                                }

                                                MouseArea {
                                                    id: wMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.previewId = whiteRow.modelData.id
                                                    onDoubleClicked: win.navigateTo(whiteRow.modelData.id)
                                                }
                                            }
                                        }
                                    }

                                    // Right embedded DARK detail card inside the white panel!
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 236
                                        Layout.minimumWidth: win.width >= 780 ? 320 : 0
                                        radius: 22
                                        color: "#14171d"

                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 20
                                            spacing: 14

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: win.pageTitle(win.previewId)
                                                    color: win.textLight
                                                    font.pixelSize: 20
                                                    font.weight: Font.Medium
                                                }
                                                Rectangle {
                                                    implicitWidth: statusPill.implicitWidth + 14
                                                    implicitHeight: 24
                                                    radius: 12
                                                    color: "#222731"
                                                    Text {
                                                        id: statusPill
                                                        anchors.centerIn: parent
                                                        text: backend.healthScore + " / 100"
                                                        color: win.lime
                                                        font.pixelSize: 10
                                                        font.weight: Font.Bold
                                                    }
                                                }
                                            }

                                            GridLayout {
                                                Layout.fillWidth: true
                                                columns: 2
                                                columnSpacing: 12
                                                rowSpacing: 12

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: 74
                                                    radius: 16
                                                    color: "#1f242e"
                                                    ColumnLayout {
                                                        anchors.fill: parent; anchors.margins: 12; spacing: 2
                                                        Text { text: qsTr("Disk (/)"); color: win.textDim; font.pixelSize: 10 }
                                                        Text { text: backend.diskSummary || "—"; color: win.textLight; font.pixelSize: 16; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    }
                                                }

                                                Rectangle {
                                                    Layout.fillWidth: true
                                                    implicitHeight: 74
                                                    radius: 16
                                                    color: "#1f242e"
                                                    ColumnLayout {
                                                        anchors.fill: parent; anchors.margins: 12; spacing: 2
                                                        Text { text: qsTr("Swap Usage"); color: win.textDim; font.pixelSize: 10 }
                                                        Text { text: backend.swapSummary || "—"; color: win.textLight; font.pixelSize: 16; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    }
                                                }
                                            }

                                            Item { Layout.fillHeight: true }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Load Average") + ": " + (backend.loadSummary || "—")
                                                    color: win.textDim
                                                    font.pixelSize: 11
                                                    elide: Text.ElideRight
                                                }
                                                PillButton {
                                                    caption: qsTr("Scan")
                                                    fill: win.lime
                                                    hoverFill: win.limeDark
                                                    ink: win.textDark
                                                    onClicked: win.navigateTo(win.previewId)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== CLEANUP ====================
                        ColumnLayout {
                            visible: win.currentPage === "cleanup"
                            Layout.fillWidth: true
                            spacing: 14

                            GridLayout {
                                Layout.fillWidth: true
                                columns: win.compactMode ? 1 : 2
                                columnSpacing: 12; rowSpacing: 10
                                Text {
                                    Layout.fillWidth: true
                                    text: backend.hasScanned ? qsTr("Selected: %1").arg(backend.formatSize(backend.selectedReclaimableBytes)) : qsTr("Run a scan to inspect reclaimable caches.")
                                    color: win.textDim; font.pixelSize: 13; wrapMode: Text.WordWrap
                                }
                                RowLayout {
                                    spacing: 8
                                    Button { text: qsTr("Select Safe"); flat: true; visible: backend.cleanupItems.length > 0; onClicked: backend.selectAllUserCleanup(true) }
                                    Button { text: qsTr("Scan"); flat: true; enabled: !backend.scanning && !backend.cleaning; onClicked: backend.startScan() }
                                    PillButton { enabled: !backend.cleaning && backend.selectedReclaimableBytes > 0; caption: backend.cleaning ? qsTr("Cleaning...") : qsTr("Clean Selected"); onClicked: cleanConfirmDialog.open() }
                                }
                            }

                            BentoCard {
                                visible: backend.cleanupItems.length === 0
                                Layout.fillWidth: true; implicitHeight: 120
                                Text { anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: backend.scanning ? qsTr("Scanning caches...") : qsTr("Nothing to clean yet. Click Smart Scan or press Space."); color: win.textDim; font.pixelSize: 13 }
                            }

                            BentoCard {
                                visible: backend.cleanupItems.length > 0
                                Layout.fillWidth: true; implicitHeight: cleanupCol.implicitHeight
                                ColumnLayout {
                                    id: cleanupCol; anchors.fill: parent; spacing: 0
                                    Repeater {
                                        model: backend.cleanupItems
                                        Item {
                                            id: cleanRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: Math.max(64, cleanRowInner.implicitHeight + 16)
                                            RowLayout {
                                                id: cleanRowInner; anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 16; spacing: 10
                                                CheckBox { enabled: !cleanRow.modelData.systemOnly; checked: cleanRow.modelData.selected; onToggled: backend.toggleCleanupItem(cleanRow.modelData.id, checked) }
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: cleanRow.modelData.name; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: cleanRow.modelData.systemOnly ? cleanRow.modelData.commandHint : cleanRow.modelData.description; color: win.textDim; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                Rectangle {
                                                    implicitWidth: szTxt.implicitWidth + 14; implicitHeight: 24; radius: 12; color: win.cardDarkRaised
                                                    Text { id: szTxt; anchors.centerIn: parent; text: cleanRow.modelData.sizeText; color: win.lime; font.pixelSize: 11; font.weight: Font.Bold }
                                                }
                                                Button { visible: cleanRow.modelData.systemOnly && cleanRow.modelData.commandHint.length > 0; text: qsTr("Copy Command"); flat: true; onClicked: backend.copyCommand(cleanRow.modelData.commandHint) }
                                            }
                                            Rectangle { visible: cleanRow.index < backend.cleanupItems.length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== DUPLICATES ====================
                        ColumnLayout {
                            visible: win.currentPage === "duplicates"
                            Layout.fillWidth: true; spacing: 14

                            GridLayout {
                                Layout.fillWidth: true; columns: win.compactMode ? 1 : 2; columnSpacing: 12; rowSpacing: 10
                                Text { Layout.fillWidth: true; text: backend.duplicateGroups.length > 0 ? qsTr("Potential savings: %1").arg(backend.formatSize(backend.duplicateSavingsBytes)) : qsTr("Find identical files in ~/Downloads (≥ 1 MB)."); color: win.textDim; font.pixelSize: 13; wrapMode: Text.WordWrap }
                                PillButton { enabled: !backend.scanningDuplicates; caption: backend.scanningDuplicates ? qsTr("Scanning...") : qsTr("Scan Duplicates"); onClicked: backend.scanDuplicates() }
                            }

                            BentoCard {
                                visible: backend.duplicateGroups.length === 0
                                Layout.fillWidth: true; implicitHeight: 120
                                Text { anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: backend.scanningDuplicates ? qsTr("Hashing candidate files...") : qsTr("No duplicate groups found yet."); color: win.textDim; font.pixelSize: 13 }
                            }

                            Repeater {
                                model: backend.duplicateGroups
                                BentoCard {
                                    id: dupCard; required property var modelData
                                    Layout.fillWidth: true; implicitHeight: dupCol.implicitHeight + 28
                                    ColumnLayout {
                                        id: dupCol; anchors.fill: parent; anchors.margins: 14; spacing: 8
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { Layout.fillWidth: true; text: qsTr("%1 each · save %2").arg(dupCard.modelData.sizeText).arg(dupCard.modelData.savingsText); color: win.textLight; font.pixelSize: 13; font.weight: Font.Bold }
                                            Text { text: dupCard.modelData.hash; color: win.textDim; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 10 }
                                        }
                                        Repeater {
                                            model: dupCard.modelData.files
                                            RowLayout {
                                                required property var modelData; Layout.fillWidth: true; spacing: 8
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 0
                                                    Text { text: modelData.name; color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: modelData.folder; color: win.textDim; font.pixelSize: 10; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                                }
                                                Button { text: qsTr("Open Folder"); flat: true; onClicked: backend.revealFile(modelData.path) }
                                                Button { text: qsTr("Trash"); flat: true; onClicked: { win.pendingTrashPath = modelData.path; win.pendingTrashName = modelData.name; win.pendingTrashIsDup = true; trashConfirmDialog.open() } }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== LARGE FILES ====================
                        ColumnLayout {
                            visible: win.currentPage === "files"
                            Layout.fillWidth: true; spacing: 14

                            GridLayout {
                                Layout.fillWidth: true; columns: win.compactMode ? 1 : 2; columnSpacing: 12; rowSpacing: 10
                                Text { Layout.fillWidth: true; text: qsTr("Files larger than %1 MB in your home folder").arg(backend.largeFilesThresholdMb); color: win.textDim; font.pixelSize: 13; wrapMode: Text.WordWrap }
                                RowLayout {
                                    spacing: 8
                                    ComboBox { Layout.preferredWidth: 112; model: ["50 MB", "100 MB", "250 MB", "500 MB"]; readonly property var vals: [50, 100, 250, 500]; currentIndex: Math.max(0, vals.indexOf(backend.largeFilesThresholdMb)); onActivated: function(idx) { backend.largeFilesThresholdMb = vals[idx] } }
                                    PillButton { enabled: !backend.scanningFiles; caption: backend.scanningFiles ? qsTr("Scanning...") : qsTr("Scan Files"); onClicked: backend.scanLargeFiles() }
                                }
                            }

                            BentoCard {
                                visible: backend.largeFiles.length === 0
                                Layout.fillWidth: true; implicitHeight: 120
                                Text { anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: backend.scanningFiles ? qsTr("Searching for large files...") : qsTr("No large files listed. Click Scan Files to start."); color: win.textDim; font.pixelSize: 13 }
                            }

                            BentoCard {
                                visible: backend.largeFiles.length > 0
                                Layout.fillWidth: true; implicitHeight: filesCol.implicitHeight
                                ColumnLayout {
                                    id: filesCol; anchors.fill: parent; spacing: 0
                                    Repeater {
                                        model: backend.largeFiles
                                        Item {
                                            id: fileRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: 60
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: fileRow.modelData.name; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: fileRow.modelData.folder; color: win.textDim; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                                }
                                                Rectangle {
                                                    implicitWidth: fszTxt.implicitWidth + 14; implicitHeight: 24; radius: 12; color: win.cardDarkRaised
                                                    Text { id: fszTxt; anchors.centerIn: parent; text: fileRow.modelData.sizeText; color: win.cyan; font.pixelSize: 11; font.weight: Font.Bold }
                                                }
                                                Button { text: qsTr("Open Folder"); flat: true; onClicked: backend.revealFile(fileRow.modelData.path) }
                                                Button { text: qsTr("Trash"); flat: true; onClicked: { win.pendingTrashPath = fileRow.modelData.path; win.pendingTrashName = fileRow.modelData.name; win.pendingTrashIsDup = false; trashConfirmDialog.open() } }
                                            }
                                            Rectangle { visible: fileRow.index < backend.largeFiles.length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== UNINSTALLER ====================
                        ColumnLayout {
                            visible: win.currentPage === "apps"
                            Layout.fillWidth: true; spacing: 14
                            RowLayout {
                                Layout.fillWidth: true; spacing: 10
                                TextField { Layout.fillWidth: true; placeholderText: qsTr("Filter installed packages..."); text: win.appSearchQuery; onTextChanged: win.appSearchQuery = text }
                                Button { text: qsTr("Refresh"); flat: true; onClicked: backend.refreshApps() }
                            }
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: appsCol.implicitHeight
                                ColumnLayout {
                                    id: appsCol; anchors.fill: parent; spacing: 0
                                    Text { visible: win.filteredApps().length === 0; padding: 26; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("No matching packages found."); color: win.textDim; font.pixelSize: 13 }
                                    Repeater {
                                        model: win.filteredApps()
                                        Item {
                                            id: appRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: 60
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: appRow.modelData.name + (appRow.modelData.residueCount > 0 ? "  · " + qsTr("%1 config/cache dirs").arg(appRow.modelData.residueCount) : ""); color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: appRow.modelData.description || appRow.modelData.uninstallCommand; color: win.textDim; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                Text { visible: appRow.modelData.sizeBytes > 0; text: appRow.modelData.sizeText; color: win.lime; font.pixelSize: 12; font.weight: Font.Bold }
                                                Button { text: qsTr("Copy Uninstall"); flat: true; onClicked: backend.copyCommand(appRow.modelData.uninstallCommand) }
                                            }
                                            Rectangle { visible: appRow.index < win.filteredApps().length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== STARTUP ====================
                        ColumnLayout {
                            visible: win.currentPage === "startup"
                            Layout.fillWidth: true; spacing: 14
                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: qsTr("Autostart entries in ~/.config/autostart"); color: win.textDim; font.pixelSize: 13; wrapMode: Text.WordWrap }
                                Button { text: qsTr("Refresh"); flat: true; onClicked: backend.refreshStartup() }
                            }
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: startupCol.implicitHeight
                                ColumnLayout {
                                    id: startupCol; anchors.fill: parent; spacing: 0
                                    Text { visible: backend.startupItems.length === 0; padding: 26; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("No autostart entries found."); color: win.textDim; font.pixelSize: 13 }
                                    Repeater {
                                        model: backend.startupItems
                                        Item {
                                            id: startRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: 60
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: startRow.modelData.name; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: startRow.modelData.comment || startRow.modelData.exec; color: win.textDim; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                Switch { checked: startRow.modelData.enabled; onToggled: backend.setAutostartEnabled(startRow.modelData.path, checked) }
                                            }
                                            Rectangle { visible: startRow.index < backend.startupItems.length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== PRIVACY ====================
                        ColumnLayout {
                            visible: win.currentPage === "privacy"
                            Layout.fillWidth: true; spacing: 14
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: clipRow.implicitHeight + 32
                                RowLayout {
                                    id: clipRow; anchors.fill: parent; anchors.margins: 16; spacing: 12
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 2
                                        Text { text: qsTr("Clipboard"); color: win.textLight; font.pixelSize: 14; font.weight: Font.Bold }
                                        Text { text: qsTr("Clear current text or image stored in clipboard"); color: win.textDim; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                    }
                                    PillButton { caption: qsTr("Clear"); fill: win.cardWhite; hoverFill: "#e2e6ec"; ink: win.textDark; onClicked: backend.clearClipboard() }
                                }
                            }
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: privCol.implicitHeight
                                ColumnLayout {
                                    id: privCol; anchors.fill: parent; spacing: 0
                                    Text { visible: backend.privacyItems.length === 0; padding: 26; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("No privacy traces detected."); color: win.textDim; font.pixelSize: 13 }
                                    Repeater {
                                        model: backend.privacyItems
                                        Item {
                                            id: privRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: 60
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: privRow.modelData.name; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: privRow.modelData.description; color: win.textDim; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                Text { text: privRow.modelData.sizeText; color: win.cyan; font.pixelSize: 12; font.weight: Font.Bold }
                                                Button { visible: privRow.modelData.cleanable; text: qsTr("Clean"); flat: true; onClicked: { win.pendingPrivacyId = privRow.modelData.id; win.pendingPrivacyName = privRow.modelData.name; privacyConfirmDialog.open() } }
                                            }
                                            Rectangle { visible: privRow.index < backend.privacyItems.length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== HEALTH ====================
                        ColumnLayout {
                            visible: win.currentPage === "health"
                            Layout.fillWidth: true; spacing: 14
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: sysCol.implicitHeight + 36
                                ColumnLayout {
                                    id: sysCol; anchors.fill: parent; anchors.margins: 18; spacing: 10
                                    Text { text: qsTr("System Status"); color: win.textLight; font.pixelSize: 15; font.weight: Font.Bold }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Load Average"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.loadSummary || "—"; color: win.textLight; font.pixelSize: 12 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Swap Usage"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.swapSummary || "—"; color: win.textLight; font.pixelSize: 12 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Boot Time"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.bootSummary || qsTr("Unavailable"); color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 420 } }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Failed Services"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true }
                                        Text { text: backend.failedUnits.length === 0 ? qsTr("None") : backend.failedUnits.join(", "); color: backend.failedUnits.length === 0 ? win.lime : win.coral; font.pixelSize: 12; font.weight: Font.Bold; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 420 }
                                    }
                                }
                            }
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: procCol.implicitHeight + 20
                                ColumnLayout {
                                    id: procCol; anchors.fill: parent; anchors.topMargin: 16; anchors.bottomMargin: 4; spacing: 0
                                    Text { leftPadding: 18; bottomPadding: 10; text: qsTr("Top Memory Processes"); color: win.textLight; font.pixelSize: 15; font.weight: Font.Bold }
                                    Repeater {
                                        model: backend.topProcesses
                                        Item {
                                            id: procRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: 46
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 14; spacing: 10
                                                Text { Layout.fillWidth: true; text: procRow.modelData.name + "  (" + procRow.modelData.pid + ")"; color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight }
                                                Text { visible: !win.compactMode; text: procRow.modelData.cpu.toFixed(1) + "% CPU"; color: win.textDim; font.pixelSize: 11 }
                                                Rectangle {
                                                    implicitWidth: rssTxt.implicitWidth + 12; implicitHeight: 22; radius: 11; color: win.cardDarkRaised
                                                    Text { id: rssTxt; anchors.centerIn: parent; text: procRow.modelData.rssText; color: win.cyan; font.pixelSize: 11; font.weight: Font.Bold }
                                                }
                                                Button { text: qsTr("Stop"); flat: true; onClicked: { win.pendingKillPid = procRow.modelData.pid; win.pendingKillName = procRow.modelData.name; killConfirmDialog.open() } }
                                            }
                                            Rectangle { visible: procRow.index < backend.topProcesses.length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 18; anchors.rightMargin: 18; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Floating toast pill
        Rectangle {
            visible: backend.statusText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 22
            implicitWidth: Math.min(parent.width - 36, toastLabel.implicitWidth + 38)
            implicitHeight: 38
            radius: 19
            color: backend.statusIsError ? win.coral : win.cardWhite
            Text {
                id: toastLabel; anchors.centerIn: parent; text: backend.statusText
                color: backend.statusIsError ? "#ffffff" : win.textDark
                font.pixelSize: 12; font.weight: Font.Bold; elide: Text.ElideRight
            }
        }
    }

    Dialog {
        id: cleanConfirmDialog; anchors.centerIn: Overlay.overlay; modal: true
        title: qsTr("Clean Selected Caches"); standardButtons: Dialog.Cancel | Dialog.Ok
        Text { LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft; text: qsTr("Remove %1 of selected user cache files?").arg(backend.formatSize(backend.selectedReclaimableBytes)); color: win.textLight; font.pixelSize: 13; wrapMode: Text.WordWrap }
        onAccepted: backend.cleanSelected()
    }
    Dialog {
        id: trashConfirmDialog; anchors.centerIn: Overlay.overlay; modal: true
        title: qsTr("Move to Trash"); standardButtons: Dialog.Cancel | Dialog.Ok
        Text { LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft; text: qsTr("Move \"%1\" to Trash?").arg(win.pendingTrashName); color: win.textLight; font.pixelSize: 13; wrapMode: Text.WordWrap }
        onAccepted: {
            if (win.pendingTrashPath.length > 0) {
                if (win.pendingTrashIsDup) backend.trashDuplicate(win.pendingTrashPath)
                else backend.trashFile(win.pendingTrashPath)
            }
            win.pendingTrashPath = ""; win.pendingTrashName = ""; win.pendingTrashIsDup = false
        }
    }
    Dialog {
        id: privacyConfirmDialog; anchors.centerIn: Overlay.overlay; modal: true
        title: qsTr("Clean Privacy Trace"); standardButtons: Dialog.Cancel | Dialog.Ok
        Text { LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft; text: qsTr("Clean \"%1\"?").arg(win.pendingPrivacyName); color: win.textLight; font.pixelSize: 13; wrapMode: Text.WordWrap }
        onAccepted: {
            if (win.pendingPrivacyId.length > 0) backend.cleanPrivacyItem(win.pendingPrivacyId)
            win.pendingPrivacyId = ""; win.pendingPrivacyName = ""
        }
    }
    Dialog {
        id: killConfirmDialog; anchors.centerIn: Overlay.overlay; modal: true
        title: qsTr("Stop Process"); standardButtons: Dialog.Cancel | Dialog.Ok
        Text { LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft; text: qsTr("Send SIGTERM to %1 (%2)?").arg(win.pendingKillName).arg(win.pendingKillPid); color: win.textLight; font.pixelSize: 13; wrapMode: Text.WordWrap }
        onAccepted: {
            if (win.pendingKillPid > 1) backend.terminateProcess(win.pendingKillPid, win.pendingKillName)
            win.pendingKillPid = -1; win.pendingKillName = ""
        }
    }

    Popup {
        id: helpPopup; objectName: "help"; anchors.centerIn: Overlay.overlay; modal: true; focus: true; padding: 22
        width: Math.min(370, win.width - 36); closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: BentoCard {}
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 12
            Text { text: qsTr("Keyboard Shortcuts"); color: win.textLight; font.pixelSize: 15; font.weight: Font.Bold }
            Repeater {
                model: [
                    { k: "Space", v: qsTr("Start scan") },
                    { k: "J / K", v: qsTr("Next / previous section") },
                    { k: "R / Ctrl+R", v: qsTr("Refresh system health") },
                    { k: "?", v: qsTr("Show or hide the shortcuts") },
                    { k: "Q", v: qsTr("Quit") }
                ]
                RowLayout {
                    required property var modelData; Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: modelData.v; color: win.textDim; font.pixelSize: 12 }
                    Rectangle {
                        implicitWidth: keyTxt.implicitWidth + 14; implicitHeight: 24; radius: 12; color: win.cardDarkRaised
                        Text { id: keyTxt; anchors.centerIn: parent; text: modelData.k; color: win.lime; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 11; font.weight: Font.Bold }
                    }
                }
            }
        }
    }
}
