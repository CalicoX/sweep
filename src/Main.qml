import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1000
    height: 670
    minimumWidth: 420
    minimumHeight: 480
    visible: true
    title: qsTr("Sweep")
    color: win.bgCanvas

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: win.bgCanvas
    Material.foreground: theme.foreground

    readonly property bool compactMode: win.width < 720
    property bool showingSidebarInCompact: false
    onCompactModeChanged: {
        if (!compactMode)
            showingSidebarInCompact = false
    }

    // Layered macOS / Lemon-inspired palette anchored to the live Omarchy theme.
    readonly property bool isDark: !theme.light
    readonly property color bgCanvas: isDark ? "#0d0e11" : "#f2f3f7"
    readonly property color bgSidebar: isDark ? "#131419" : "#e8eaf0"
    readonly property color cardTop: isDark ? "#1d1f26" : "#ffffff"
    readonly property color cardBottom: isDark ? "#171920" : "#f7f8fb"
    readonly property color cardHover: isDark ? "#232630" : "#f0f2f7"
    readonly property color hairline: isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
    readonly property color topSheen: isDark ? Qt.rgba(1, 1, 1, 0.11) : Qt.rgba(1, 1, 1, 0.90)
    readonly property color textPrimary: isDark ? "#f5f6f8" : "#111318"
    readonly property color textSecondary: isDark ? "#9aa0ae" : "#5a6272"
    readonly property color textMuted: isDark ? "#6b7280" : "#808899"
    readonly property color accentColor: theme.accent
    readonly property color accentSoft: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, isDark ? 0.16 : 0.12)
    readonly property color accentBorder: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, isDark ? 0.36 : 0.28)
    readonly property color scoreGood: "#30d158"
    readonly property color scoreWarn: "#ff9f0a"
    readonly property color scoreBad: "#ff453a"
    readonly property color statusColor: backend.healthScore >= 85 ? scoreGood
                                       : backend.healthScore >= 60 ? scoreWarn : scoreBad

    readonly property int cardRadius: 14
    readonly property int controlRadius: 9

    property string currentPage: "overview"
    property string appSearchQuery: ""
    property string pendingTrashPath: ""
    property string pendingTrashName: ""
    property bool pendingTrashIsDup: false
    property int pendingKillPid: -1
    property string pendingKillName: ""
    property string pendingPrivacyId: ""
    property string pendingPrivacyName: ""

    readonly property var navItems: [
        { id: "overview",   icon: "󰓅", label: qsTr("Overview"),    tint: "#0a84ff", tint2: "#3b82f6" },
        { id: "cleanup",    icon: "󰃢", label: qsTr("Cleanup"),     tint: "#30d158", tint2: "#10b981" },
        { id: "duplicates", icon: "󰆏", label: qsTr("Duplicates"),  tint: "#bf5af2", tint2: "#8b5cf6" },
        { id: "files",      icon: "󰋊", label: qsTr("Large Files"), tint: "#ff9f0a", tint2: "#f97316" },
        { id: "apps",       icon: "󰏖", label: qsTr("Uninstaller"), tint: "#64d2ff", tint2: "#06b6d4" },
        { id: "startup",    icon: "󰐥", label: qsTr("Startup"),     tint: "#ff375f", tint2: "#ec4899" },
        { id: "privacy",    icon: "󰒃", label: qsTr("Privacy"),     tint: "#5e5ce6", tint2: "#6366f1" },
        { id: "health",     icon: "󰍛", label: qsTr("Health"),      tint: "#32ade6", tint2: "#0ea5e9" }
    ]

    function pageTitle(id) {
        for (let i = 0; i < navItems.length; ++i)
            if (navItems[i].id === id) return navItems[i].label
        return qsTr("Sweep")
    }

    function pageMeta(id) {
        for (let i = 0; i < navItems.length; ++i)
            if (navItems[i].id === id) return navItems[i]
        return navItems[0]
    }

    function navigateTo(id) {
        currentPage = id
        if (compactMode)
            showingSidebarInCompact = false
        if (id === "health") backend.refreshHealth()
        else if (id === "startup") backend.refreshStartup()
        else if (id === "apps") backend.refreshApps()
        else if (id === "privacy") backend.refreshPrivacy()
    }

    function stepPage(delta) {
        let idx = 0
        for (let i = 0; i < navItems.length; ++i) {
            if (navItems[i].id === currentPage) { idx = i; break }
        }
        const next = Math.max(0, Math.min(navItems.length - 1, idx + delta))
        navigateTo(navItems[next].id)
    }

    function filteredApps() {
        const q = appSearchQuery.trim().toLowerCase()
        if (q.length === 0) return backend.installedApps
        const out = []
        for (let i = 0; i < backend.installedApps.length; ++i) {
            const a = backend.installedApps[i]
            if (a.name.toLowerCase().indexOf(q) >= 0 ||
                a.description.toLowerCase().indexOf(q) >= 0) {
                out.push(a)
            }
        }
        return out
    }

    readonly property bool typingFocus: activeFocusItem !== null &&
        (activeFocusItem.toString().indexOf("TextInput") >= 0 ||
         activeFocusItem.toString().indexOf("TextField") >= 0)

    // Keyboard shortcuts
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

    // Reusable elevated surface card with subtle gradient and top specular sheen.
    component GlassCard: Rectangle {
        radius: win.cardRadius
        border.color: win.hairline
        border.width: 1
        gradient: Gradient {
            GradientStop { position: 0.0; color: win.cardTop }
            GradientStop { position: 1.0; color: win.cardBottom }
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            height: 1
            color: win.topSheen
            opacity: win.isDark ? 0.55 : 0.9
        }
    }

    // Reusable macOS/Lemon style gradient icon badge.
    component IconBadge: Rectangle {
        property string iconGlyph: ""
        property color c1: "#0a84ff"
        property color c2: "#3b82f6"
        property int badgeSize: 32
        property int glyphSize: 15
        width: badgeSize
        height: badgeSize
        radius: Math.round(badgeSize * 0.28)
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: c1 }
            GradientStop { position: 1.0; color: c2 }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: "transparent"
            border.color: Qt.rgba(1, 1, 1, 0.22)
            border.width: 1
        }
        Text {
            anchors.centerIn: parent
            text: parent.iconGlyph
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: parent.glyphSize
            color: "#ffffff"
        }
    }

    // Reusable sleek primary pill button.
    component PrimaryPill: Button {
        id: pillBtn
        property string caption: ""
        Material.roundedScale: theme.radius
        leftPadding: 20
        rightPadding: 20
        topPadding: 9
        bottomPadding: 9
        hoverEnabled: true

        background: Rectangle {
            implicitWidth: Math.max(122, pillLabel.implicitWidth + 40)
            implicitHeight: 40
            radius: 20
            border.width: 1
            border.color: pillBtn.enabled ? Qt.rgba(1, 1, 1, 0.20) : win.hairline
            opacity: pillBtn.enabled ? (pillBtn.down ? 0.88 : 1.0) : 0.45
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: pillBtn.enabled
                        ? (pillBtn.hovered ? Qt.lighter(win.accentColor, 1.14) : Qt.lighter(win.accentColor, 1.06))
                        : win.cardTop
                }
                GradientStop {
                    position: 1.0
                    color: pillBtn.enabled
                        ? (pillBtn.hovered ? win.accentColor : Qt.darker(win.accentColor, 1.10))
                        : win.cardBottom
                }
            }
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }

        contentItem: Text {
            id: pillLabel
            text: pillBtn.caption
            color: theme.accentForeground
            font.pixelSize: 13
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // Reusable slim rounded progress track.
    component SleekProgress: Rectangle {
        property real value: 0 // 0..100
        property color fillColor: win.accentColor
        height: 6
        radius: 3
        color: win.isDark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
        clip: true

        Rectangle {
            height: parent.height
            radius: parent.radius
            width: Math.max(parent.value > 0 ? 6 : 0, parent.width * Math.min(1, Math.max(0, parent.value / 100.0)))
            color: parent.fillColor
            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // ==================== SIDEBAR ====================
            Rectangle {
                visible: !win.compactMode || win.showingSidebarInCompact
                Layout.preferredWidth: win.compactMode ? -1 : 232
                Layout.fillWidth: win.compactMode
                Layout.fillHeight: true
                color: win.bgSidebar

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 16
                    anchors.bottomMargin: 14
                    spacing: 4

                    // Brand lockup
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        Layout.bottomMargin: 14
                        spacing: 11

                        Image {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            source: "qrc:/sweep.svg"
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                            mipmap: true
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: qsTr("Sweep")
                                color: win.textPrimary
                                font.pixelSize: 15
                                font.weight: Font.Bold
                            }
                            Text {
                                text: qsTr("System Optimizer")
                                color: win.textSecondary
                                font.pixelSize: 10
                            }
                        }

                        ToolButton {
                            visible: win.compactMode
                            text: "✕"
                            onClicked: win.showingSidebarInCompact = false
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
                            radius: 10
                            color: active
                                ? win.accentSoft
                                : (navMouse.containsMouse
                                   ? (win.isDark ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(0, 0, 0, 0.05))
                                   : "transparent")
                            border.color: active ? win.accentBorder : "transparent"
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 120 } }

                            // Left active indicator pill
                            Rectangle {
                                visible: navBtn.active
                                width: 3
                                height: 18
                                radius: 2
                                anchors.left: parent.left
                                anchors.leftMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                color: win.accentColor
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 10

                                IconBadge {
                                    badgeSize: 22
                                    glyphSize: 11
                                    iconGlyph: navBtn.modelData.icon
                                    c1: navBtn.modelData.tint
                                    c2: navBtn.modelData.tint2
                                    opacity: navBtn.active || navMouse.containsMouse ? 1.0 : 0.88
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: navBtn.modelData.label
                                    color: navBtn.active ? win.textPrimary : win.textSecondary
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
                                onClicked: win.navigateTo(navBtn.modelData.id)
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }

                    // Bottom Health Score card
                    GlassCard {
                        Layout.fillWidth: true
                        implicitHeight: scoreCol.implicitHeight + 22

                        ColumnLayout {
                            id: scoreCol
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 7

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("Health Score")
                                    color: win.textSecondary
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                Rectangle {
                                    width: 7; height: 7; radius: 4
                                    color: win.statusColor
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                Text {
                                    objectName: "sidebarScore"
                                    text: String(backend.healthScore)
                                    color: win.textPrimary
                                    font.pixelSize: 22
                                    font.weight: Font.Bold
                                }
                                Text {
                                    text: "/ 100"
                                    color: win.textMuted
                                    font.pixelSize: 12
                                    Layout.alignment: Qt.AlignBottom
                                    Layout.bottomMargin: 3
                                }
                            }

                            SleekProgress {
                                Layout.fillWidth: true
                                value: backend.healthScore
                                fillColor: win.statusColor
                            }

                            Text {
                                text: backend.hasScanned
                                    ? qsTr("Reclaimable: %1").arg(backend.formatSize(backend.totalReclaimableBytes))
                                    : qsTr("Not scanned yet")
                                color: win.textMuted
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }

            Rectangle {
                visible: !win.compactMode
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: win.hairline
            }

            // ==================== MAIN CONTENT ====================
            ColumnLayout {
                visible: !win.compactMode || !win.showingSidebarInCompact
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Subtle header bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 58
                    color: win.bgCanvas

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: win.compactMode ? 10 : 26
                        anchors.rightMargin: 16
                        spacing: 10

                        ToolButton {
                            visible: win.compactMode
                            objectName: "menuButton"
                            text: "󰍜"
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 16
                            onClicked: win.showingSidebarInCompact = true
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Menu")
                        }

                        IconBadge {
                            visible: !win.compactMode
                            badgeSize: 26
                            glyphSize: 13
                            iconGlyph: win.pageMeta(win.currentPage).icon
                            c1: win.pageMeta(win.currentPage).tint
                            c2: win.pageMeta(win.currentPage).tint2
                        }

                        Text {
                            Layout.fillWidth: true
                            text: win.pageTitle(win.currentPage)
                            color: win.textPrimary
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            width: 32; height: 32; radius: 8
                            color: refreshMouse.containsMouse ? win.cardHover : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: ""
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 13
                                color: win.textSecondary
                            }
                            MouseArea {
                                id: refreshMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: backend.refreshHealth()
                            }
                            ToolTip.visible: refreshMouse.containsMouse
                            ToolTip.text: qsTr("Refresh")
                        }

                        Rectangle {
                            width: 32; height: 32; radius: 8
                            color: helpMouse.containsMouse ? win.cardHover : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "?"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: win.textSecondary
                            }
                            MouseArea {
                                id: helpMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: helpPopup.opened ? helpPopup.close() : helpPopup.open()
                            }
                            ToolTip.visible: helpMouse.containsMouse
                            ToolTip.text: qsTr("Shortcuts")
                        }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: win.hairline
                    }
                }

                // Scrollable body
                ScrollView {
                    id: mainScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                    Item {
                        width: mainScroll.availableWidth
                        implicitHeight: contentColumn.implicitHeight + 48

                        ColumnLayout {
                            id: contentColumn
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: win.compactMode ? 16 : 26
                            anchors.rightMargin: win.compactMode ? 16 : 26
                            anchors.topMargin: 22
                            spacing: 18

                            // ==================== OVERVIEW ====================
                            ColumnLayout {
                                visible: win.currentPage === "overview"
                                Layout.fillWidth: true
                                spacing: 18

                                // Ambient Hero Card
                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: heroGrid.implicitHeight + 48
                                    clip: true

                                    // True soft radial ambient glow behind the score ring
                                    Canvas {
                                        anchors.fill: parent
                                        property color c1: win.accentColor
                                        property color c2: win.statusColor
                                        property bool dark: win.isDark
                                        property bool wide: win.width >= 560
                                        onC1Changed: requestPaint()
                                        onC2Changed: requestPaint()
                                        onDarkChanged: requestPaint()
                                        onWideChanged: requestPaint()
                                        onPaint: {
                                            const ctx = getContext("2d")
                                            ctx.reset()
                                            const gx = wide ? 92 : width / 2
                                            const gy = wide ? height / 2 : 90
                                            const g1 = ctx.createRadialGradient(gx, gy, 0, gx, gy, 210)
                                            g1.addColorStop(0.0, Qt.rgba(c1.r, c1.g, c1.b, dark ? 0.20 : 0.12).toString())
                                            g1.addColorStop(0.55, Qt.rgba(c1.r, c1.g, c1.b, dark ? 0.06 : 0.03).toString())
                                            g1.addColorStop(1.0, "rgba(0,0,0,0)")
                                            ctx.fillStyle = g1
                                            ctx.fillRect(0, 0, width, height)

                                            const g2 = ctx.createRadialGradient(width - 40, 20, 0, width - 40, 20, 190)
                                            g2.addColorStop(0.0, Qt.rgba(c2.r, c2.g, c2.b, dark ? 0.12 : 0.08).toString())
                                            g2.addColorStop(1.0, "rgba(0,0,0,0)")
                                            ctx.fillStyle = g2
                                            ctx.fillRect(0, 0, width, height)
                                        }
                                    }

                                    GridLayout {
                                        id: heroGrid
                                        anchors.fill: parent
                                        anchors.margins: 24
                                        columns: win.width >= 560 ? 2 : 1
                                        columnSpacing: 28
                                        rowSpacing: 18

                                        // Multi-layered score ring
                                        Item {
                                            Layout.preferredWidth: 132
                                            Layout.preferredHeight: 132
                                            Layout.alignment: win.width >= 560 ? Qt.AlignVCenter : Qt.AlignHCenter

                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: 100; height: 100; radius: 50
                                                color: win.isDark ? Qt.rgba(0, 0, 0, 0.25) : Qt.rgba(0, 0, 0, 0.03)
                                                border.color: win.hairline
                                                border.width: 1
                                            }

                                            Canvas {
                                                id: ringCanvas
                                                anchors.fill: parent
                                                property real score: backend.healthScore / 100.0
                                                property color strokeCol: win.accentColor
                                                onScoreChanged: requestPaint()
                                                onStrokeColChanged: requestPaint()
                                                onPaint: {
                                                    const ctx = getContext("2d")
                                                    ctx.reset()
                                                    const cx = width / 2
                                                    const cy = height / 2
                                                    const r = Math.min(cx, cy) - 10

                                                    // Outer faint track
                                                    ctx.lineWidth = 9
                                                    ctx.lineCap = "round"
                                                    ctx.strokeStyle = win.isDark ? "rgba(255,255,255,0.08)" : "rgba(0,0,0,0.08)"
                                                    ctx.beginPath()
                                                    ctx.arc(cx, cy, r, 0, Math.PI * 2)
                                                    ctx.stroke()

                                                    // Subtle glowing arc
                                                    ctx.save()
                                                    ctx.lineWidth = 14
                                                    ctx.globalAlpha = 0.22
                                                    ctx.strokeStyle = strokeCol.toString()
                                                    ctx.beginPath()
                                                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.02, score))
                                                    ctx.stroke()
                                                    ctx.restore()

                                                    // Crisp foreground gradient arc
                                                    const grad = ctx.createLinearGradient(0, 0, width, height)
                                                    grad.addColorStop(0.0, Qt.lighter(strokeCol, 1.25).toString())
                                                    grad.addColorStop(1.0, strokeCol.toString())
                                                    ctx.lineWidth = 9
                                                    ctx.lineCap = "round"
                                                    ctx.strokeStyle = grad
                                                    ctx.beginPath()
                                                    ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.max(0.02, score))
                                                    ctx.stroke()
                                                }
                                            }

                                            Column {
                                                anchors.centerIn: parent
                                                spacing: 1
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: backend.healthScore
                                                    color: win.textPrimary
                                                    font.pixelSize: 34
                                                    font.weight: Font.Bold
                                                }
                                                Text {
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    text: qsTr("Health")
                                                    color: win.textSecondary
                                                    font.pixelSize: 10
                                                    font.weight: Font.Medium
                                                    font.letterSpacing: 0.6
                                                }
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 10

                                            Text {
                                                text: backend.scanning ? qsTr("Scanning your system...")
                                                    : backend.hasScanned ? qsTr("Found %1 to review").arg(backend.formatSize(backend.totalReclaimableBytes))
                                                    : qsTr("Ready to optimize your system")
                                                color: win.textPrimary
                                                font.pixelSize: win.compactMode ? 19 : 22
                                                font.weight: Font.Bold
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }

                                            Text {
                                                text: backend.hasScanned
                                                    ? qsTr("Selected user caches ready for safe cleanup: %1").arg(backend.formatSize(backend.selectedReclaimableBytes))
                                                    : qsTr("Scan caches, orphan packages, logs, and system health without touching personal files.")
                                                color: win.textSecondary
                                                font.pixelSize: 13
                                                lineHeight: 1.35
                                                wrapMode: Text.WordWrap
                                                Layout.fillWidth: true
                                            }

                                            RowLayout {
                                                spacing: 10
                                                Layout.topMargin: 6

                                                PrimaryPill {
                                                    objectName: "scanButton"
                                                    enabled: !backend.scanning && !backend.cleaning
                                                    caption: backend.scanning ? qsTr("Scanning...") : qsTr("Smart Scan")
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

                                // KPI Trio
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.width >= 820 ? 3 : (win.width >= 520 ? 2 : 1)
                                    columnSpacing: 14
                                    rowSpacing: 14

                                    GlassCard {
                                        Layout.fillWidth: true
                                        implicitHeight: 104
                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 16
                                            spacing: 8
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: qsTr("Memory"); color: win.textSecondary; font.pixelSize: 12; font.weight: Font.Medium }
                                                Text {
                                                    text: Math.round(backend.memoryUsedPercent) + "%"
                                                    color: win.textPrimary
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                }
                                            }
                                            Text { text: backend.memorySummary || "—"; color: win.textPrimary; font.pixelSize: 17; font.weight: Font.Bold; elide: Text.ElideRight; Layout.fillWidth: true }
                                            SleekProgress {
                                                Layout.fillWidth: true
                                                value: backend.memoryUsedPercent
                                                fillColor: backend.memoryUsedPercent > 85 ? win.scoreBad : win.accentColor
                                            }
                                        }
                                    }

                                    GlassCard {
                                        Layout.fillWidth: true
                                        implicitHeight: 104
                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 16
                                            spacing: 8
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text { Layout.fillWidth: true; text: qsTr("Disk (/)"); color: win.textSecondary; font.pixelSize: 12; font.weight: Font.Medium }
                                                Text {
                                                    text: Math.round(backend.diskUsedPercent) + "%"
                                                    color: win.textPrimary
                                                    font.pixelSize: 11
                                                    font.weight: Font.DemiBold
                                                }
                                            }
                                            Text { text: backend.diskSummary || "—"; color: win.textPrimary; font.pixelSize: 17; font.weight: Font.Bold; elide: Text.ElideRight; Layout.fillWidth: true }
                                            SleekProgress {
                                                Layout.fillWidth: true
                                                value: backend.diskUsedPercent
                                                fillColor: backend.diskUsedPercent > 85 ? win.scoreWarn : "#32ade6"
                                            }
                                        }
                                    }

                                    GlassCard {
                                        Layout.fillWidth: true
                                        implicitHeight: 104
                                        ColumnLayout {
                                            anchors.fill: parent
                                            anchors.margins: 16
                                            spacing: 8
                                            Text { text: qsTr("Orphan Packages"); color: win.textSecondary; font.pixelSize: 12; font.weight: Font.Medium }
                                            Text { text: String(backend.orphanCount); color: win.textPrimary; font.pixelSize: 20; font.weight: Font.Bold }
                                            Text { text: qsTr("Uptime: %1").arg(backend.uptimeSummary || "—"); color: win.textMuted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                    }
                                }

                                // Lemon Quick Toolkit Grid with gradient icon badges
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.width >= 820 ? 4 : 2
                                    columnSpacing: 14
                                    rowSpacing: 14

                                    Repeater {
                                        model: [
                                            { id: "duplicates", icon: "󰆏", label: qsTr("Duplicates"),  c1: "#bf5af2", c2: "#8b5cf6" },
                                            { id: "apps",       icon: "󰏖", label: qsTr("Uninstaller"), c1: "#64d2ff", c2: "#0284c7" },
                                            { id: "startup",    icon: "󰐥", label: qsTr("Startup"),     c1: "#ff375f", c2: "#db2777" },
                                            { id: "privacy",    icon: "󰒃", label: qsTr("Privacy"),     c1: "#5e5ce6", c2: "#4f46e5" }
                                        ]

                                        GlassCard {
                                            id: quickTile
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 74
                                            color: quickMouse.containsMouse ? win.cardHover : win.cardTop
                                            border.color: quickMouse.containsMouse ? win.accentBorder : win.hairline

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 15
                                                anchors.rightMargin: 15
                                                spacing: 12

                                                IconBadge {
                                                    badgeSize: 36
                                                    glyphSize: 17
                                                    iconGlyph: quickTile.modelData.icon
                                                    c1: quickTile.modelData.c1
                                                    c2: quickTile.modelData.c2
                                                }

                                                Text {
                                                    Layout.fillWidth: true
                                                    text: quickTile.modelData.label
                                                    color: win.textPrimary
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                    elide: Text.ElideRight
                                                }

                                                Text {
                                                    text: "›"
                                                    color: win.textMuted
                                                    font.pixelSize: 18
                                                    opacity: quickMouse.containsMouse ? 1.0 : 0.45
                                                }
                                            }

                                            MouseArea {
                                                id: quickMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: win.navigateTo(quickTile.modelData.id)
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
                                    columnSpacing: 12
                                    rowSpacing: 10

                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.hasScanned
                                            ? qsTr("Selected: %1").arg(backend.formatSize(backend.selectedReclaimableBytes))
                                            : qsTr("Run a scan to inspect reclaimable caches.")
                                        color: win.textSecondary
                                        font.pixelSize: 13
                                        wrapMode: Text.WordWrap
                                    }

                                    RowLayout {
                                        spacing: 8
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
                                        PrimaryPill {
                                            enabled: !backend.cleaning && backend.selectedReclaimableBytes > 0
                                            caption: backend.cleaning ? qsTr("Cleaning...") : qsTr("Clean Selected")
                                            onClicked: cleanConfirmDialog.open()
                                        }
                                    }
                                }

                                GlassCard {
                                    visible: backend.cleanupItems.length === 0
                                    Layout.fillWidth: true
                                    implicitHeight: 112
                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 40
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: backend.scanning ? qsTr("Scanning caches...") : qsTr("Nothing to clean yet. Click Smart Scan or press Space.")
                                        color: win.textSecondary
                                        font.pixelSize: 13
                                    }
                                }

                                GlassCard {
                                    visible: backend.cleanupItems.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: cleanupCol.implicitHeight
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
                                                implicitHeight: Math.max(62, cleanRowInner.implicitHeight + 16)

                                                RowLayout {
                                                    id: cleanRowInner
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
                                                        Text { text: cleanRow.modelData.name; color: win.textPrimary; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                        Text {
                                                            text: cleanRow.modelData.systemOnly ? cleanRow.modelData.commandHint : cleanRow.modelData.description
                                                            color: win.textMuted
                                                            font.pixelSize: 11
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    Text { text: cleanRow.modelData.sizeText; color: win.textPrimary; font.pixelSize: 12; font.weight: Font.DemiBold }

                                                    Button {
                                                        visible: cleanRow.modelData.systemOnly && cleanRow.modelData.commandHint.length > 0
                                                        text: qsTr("Copy Command")
                                                        flat: true
                                                        onClicked: backend.copyCommand(cleanRow.modelData.commandHint)
                                                    }
                                                }

                                                Rectangle {
                                                    visible: cleanRow.index < backend.cleanupItems.length - 1
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: win.hairline
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ==================== DUPLICATES ====================
                            ColumnLayout {
                                visible: win.currentPage === "duplicates"
                                Layout.fillWidth: true
                                spacing: 14

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.compactMode ? 1 : 2
                                    columnSpacing: 12
                                    rowSpacing: 10

                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.duplicateGroups.length > 0
                                            ? qsTr("Potential savings: %1").arg(backend.formatSize(backend.duplicateSavingsBytes))
                                            : qsTr("Find identical files in ~/Downloads (≥ 1 MB).")
                                        color: win.textSecondary
                                        font.pixelSize: 13
                                        wrapMode: Text.WordWrap
                                    }

                                    PrimaryPill {
                                        enabled: !backend.scanningDuplicates
                                        caption: backend.scanningDuplicates ? qsTr("Scanning...") : qsTr("Scan Duplicates")
                                        onClicked: backend.scanDuplicates()
                                    }
                                }

                                GlassCard {
                                    visible: backend.duplicateGroups.length === 0
                                    Layout.fillWidth: true
                                    implicitHeight: 112
                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 40
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: backend.scanningDuplicates ? qsTr("Hashing candidate files...") : qsTr("No duplicate groups found yet.")
                                        color: win.textSecondary
                                        font.pixelSize: 13
                                    }
                                }

                                Repeater {
                                    model: backend.duplicateGroups
                                    GlassCard {
                                        id: dupCard
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: dupCol.implicitHeight + 24

                                        ColumnLayout {
                                            id: dupCol
                                            anchors.fill: parent
                                            anchors.margins: 14
                                            spacing: 8

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: qsTr("%1 each · save %2").arg(dupCard.modelData.sizeText).arg(dupCard.modelData.savingsText)
                                                    color: win.textPrimary
                                                    font.pixelSize: 13
                                                    font.weight: Font.DemiBold
                                                }
                                                Text {
                                                    text: dupCard.modelData.hash
                                                    color: win.textMuted
                                                    font.family: "JetBrainsMono Nerd Font"
                                                    font.pixelSize: 10
                                                }
                                            }

                                            Repeater {
                                                model: dupCard.modelData.files
                                                RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 8
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 0
                                                        Text { text: modelData.name; color: win.textPrimary; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                                                        Text { text: modelData.folder; color: win.textMuted; font.pixelSize: 10; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                                    }
                                                    Button { text: qsTr("Open Folder"); flat: true; onClicked: backend.revealFile(modelData.path) }
                                                    Button {
                                                        text: qsTr("Trash")
                                                        flat: true
                                                        onClicked: {
                                                            win.pendingTrashPath = modelData.path
                                                            win.pendingTrashName = modelData.name
                                                            win.pendingTrashIsDup = true
                                                            trashConfirmDialog.open()
                                                        }
                                                    }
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

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.compactMode ? 1 : 2
                                    columnSpacing: 12
                                    rowSpacing: 10

                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Files larger than %1 MB in your home folder").arg(backend.largeFilesThresholdMb)
                                        color: win.textSecondary
                                        font.pixelSize: 13
                                        wrapMode: Text.WordWrap
                                    }

                                    RowLayout {
                                        spacing: 8
                                        ComboBox {
                                            Layout.preferredWidth: 112
                                            model: ["50 MB", "100 MB", "250 MB", "500 MB"]
                                            readonly property var vals: [50, 100, 250, 500]
                                            currentIndex: Math.max(0, vals.indexOf(backend.largeFilesThresholdMb))
                                            onActivated: function(idx) { backend.largeFilesThresholdMb = vals[idx] }
                                        }
                                        PrimaryPill {
                                            enabled: !backend.scanningFiles
                                            caption: backend.scanningFiles ? qsTr("Scanning...") : qsTr("Scan Files")
                                            onClicked: backend.scanLargeFiles()
                                        }
                                    }
                                }

                                GlassCard {
                                    visible: backend.largeFiles.length === 0
                                    Layout.fillWidth: true
                                    implicitHeight: 112
                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 40
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.WordWrap
                                        text: backend.scanningFiles ? qsTr("Searching for large files...") : qsTr("No large files listed. Click Scan Files to start.")
                                        color: win.textSecondary
                                        font.pixelSize: 13
                                    }
                                }

                                GlassCard {
                                    visible: backend.largeFiles.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: filesCol.implicitHeight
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
                                                implicitHeight: 60

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 12
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text { text: fileRow.modelData.name; color: win.textPrimary; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                        Text { text: fileRow.modelData.folder; color: win.textMuted; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                                    }
                                                    Text { text: fileRow.modelData.sizeText; color: win.textPrimary; font.pixelSize: 12; font.weight: Font.DemiBold }
                                                    Button { text: qsTr("Open Folder"); flat: true; onClicked: backend.revealFile(fileRow.modelData.path) }
                                                    Button {
                                                        text: qsTr("Trash")
                                                        flat: true
                                                        onClicked: {
                                                            win.pendingTrashPath = fileRow.modelData.path
                                                            win.pendingTrashName = fileRow.modelData.name
                                                            win.pendingTrashIsDup = false
                                                            trashConfirmDialog.open()
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    visible: fileRow.index < backend.largeFiles.length - 1
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: win.hairline
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ==================== UNINSTALLER ====================
                            ColumnLayout {
                                visible: win.currentPage === "apps"
                                Layout.fillWidth: true
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    TextField {
                                        Layout.fillWidth: true
                                        placeholderText: qsTr("Filter installed packages...")
                                        text: win.appSearchQuery
                                        onTextChanged: win.appSearchQuery = text
                                    }
                                    Button { text: qsTr("Refresh"); flat: true; onClicked: backend.refreshApps() }
                                }

                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: appsCol.implicitHeight
                                    ColumnLayout {
                                        id: appsCol
                                        anchors.fill: parent
                                        spacing: 0

                                        Text {
                                            visible: win.filteredApps().length === 0
                                            padding: 24
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: qsTr("No matching packages found.")
                                            color: win.textSecondary
                                            font.pixelSize: 13
                                        }

                                        Repeater {
                                            model: win.filteredApps()
                                            Item {
                                                id: appRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                implicitHeight: 60

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 12
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text {
                                                            text: appRow.modelData.name + (appRow.modelData.residueCount > 0 ? "  · " + qsTr("%1 config/cache dirs").arg(appRow.modelData.residueCount) : "")
                                                            color: win.textPrimary; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true
                                                        }
                                                        Text {
                                                            text: appRow.modelData.description || appRow.modelData.uninstallCommand
                                                            color: win.textMuted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true
                                                        }
                                                    }
                                                    Text { visible: appRow.modelData.sizeBytes > 0; text: appRow.modelData.sizeText; color: win.textPrimary; font.pixelSize: 12; font.weight: Font.DemiBold }
                                                    Button { text: qsTr("Copy Uninstall"); flat: true; onClicked: backend.copyCommand(appRow.modelData.uninstallCommand) }
                                                }

                                                Rectangle {
                                                    visible: appRow.index < win.filteredApps().length - 1
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: win.hairline
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ==================== STARTUP ====================
                            ColumnLayout {
                                visible: win.currentPage === "startup"
                                Layout.fillWidth: true
                                spacing: 14

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: qsTr("Autostart entries in ~/.config/autostart"); color: win.textSecondary; font.pixelSize: 13; wrapMode: Text.WordWrap }
                                    Button { text: qsTr("Refresh"); flat: true; onClicked: backend.refreshStartup() }
                                }

                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: startupCol.implicitHeight
                                    ColumnLayout {
                                        id: startupCol
                                        anchors.fill: parent
                                        spacing: 0

                                        Text {
                                            visible: backend.startupItems.length === 0
                                            padding: 24
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: qsTr("No autostart entries found.")
                                            color: win.textSecondary
                                            font.pixelSize: 13
                                        }

                                        Repeater {
                                            model: backend.startupItems
                                            Item {
                                                id: startRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                implicitHeight: 60

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text { text: startRow.modelData.name; color: win.textPrimary; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                        Text { text: startRow.modelData.comment || startRow.modelData.exec; color: win.textMuted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    }
                                                    Switch {
                                                        checked: startRow.modelData.enabled
                                                        onToggled: backend.setAutostartEnabled(startRow.modelData.path, checked)
                                                    }
                                                }

                                                Rectangle {
                                                    visible: startRow.index < backend.startupItems.length - 1
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: win.hairline
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ==================== PRIVACY ====================
                            ColumnLayout {
                                visible: win.currentPage === "privacy"
                                Layout.fillWidth: true
                                spacing: 14

                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: clipRow.implicitHeight + 28
                                    RowLayout {
                                        id: clipRow
                                        anchors.fill: parent
                                        anchors.margins: 14
                                        spacing: 12
                                        IconBadge { badgeSize: 32; glyphSize: 15; iconGlyph: "󰅌"; c1: "#5e5ce6"; c2: "#4f46e5" }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text { text: qsTr("Clipboard"); color: win.textPrimary; font.pixelSize: 13; font.weight: Font.DemiBold }
                                            Text { text: qsTr("Clear current text or image stored in clipboard"); color: win.textMuted; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                        }
                                        Button { text: qsTr("Clear"); flat: true; onClicked: backend.clearClipboard() }
                                    }
                                }

                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: privCol.implicitHeight
                                    ColumnLayout {
                                        id: privCol
                                        anchors.fill: parent
                                        spacing: 0

                                        Text {
                                            visible: backend.privacyItems.length === 0
                                            padding: 24
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignHCenter
                                            text: qsTr("No privacy traces detected.")
                                            color: win.textSecondary
                                            font.pixelSize: 13
                                        }

                                        Repeater {
                                            model: backend.privacyItems
                                            Item {
                                                id: privRow
                                                required property var modelData
                                                required property int index
                                                Layout.fillWidth: true
                                                implicitHeight: 60

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 14
                                                    anchors.rightMargin: 14
                                                    spacing: 10
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        Text { text: privRow.modelData.name; color: win.textPrimary; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                        Text { text: privRow.modelData.description; color: win.textMuted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    }
                                                    Text { text: privRow.modelData.sizeText; color: win.textPrimary; font.pixelSize: 12; font.weight: Font.DemiBold }
                                                    Button {
                                                        visible: privRow.modelData.cleanable
                                                        text: qsTr("Clean")
                                                        flat: true
                                                        onClicked: {
                                                            win.pendingPrivacyId = privRow.modelData.id
                                                            win.pendingPrivacyName = privRow.modelData.name
                                                            privacyConfirmDialog.open()
                                                        }
                                                    }
                                                }

                                                Rectangle {
                                                    visible: privRow.index < backend.privacyItems.length - 1
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 14; anchors.rightMargin: 14; height: 1; color: win.hairline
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

                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: sysCol.implicitHeight + 32
                                    ColumnLayout {
                                        id: sysCol
                                        anchors.fill: parent
                                        anchors.margins: 16
                                        spacing: 10

                                        Text { text: qsTr("System Status"); color: win.textPrimary; font.pixelSize: 14; font.weight: Font.DemiBold }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Load Average"); color: win.textSecondary; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text { text: backend.loadSummary || "—"; color: win.textPrimary; font.pixelSize: 12; font.weight: Font.Medium }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Swap Usage"); color: win.textSecondary; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text { text: backend.swapSummary || "—"; color: win.textPrimary; font.pixelSize: 12; font.weight: Font.Medium }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Boot Time"); color: win.textSecondary; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text { text: backend.bootSummary || qsTr("Unavailable"); color: win.textPrimary; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 420 }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text { text: qsTr("Failed Services"); color: win.textSecondary; font.pixelSize: 12; Layout.fillWidth: true }
                                            Text {
                                                text: backend.failedUnits.length === 0 ? qsTr("None") : backend.failedUnits.join(", ")
                                                color: backend.failedUnits.length === 0 ? win.scoreGood : win.scoreBad
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                                Layout.maximumWidth: win.compactMode ? 180 : 420
                                            }
                                        }
                                    }
                                }

                                GlassCard {
                                    Layout.fillWidth: true
                                    implicitHeight: procCol.implicitHeight + 18
                                    ColumnLayout {
                                        id: procCol
                                        anchors.fill: parent
                                        anchors.topMargin: 14
                                        anchors.bottomMargin: 4
                                        spacing: 0

                                        Text {
                                            leftPadding: 16
                                            bottomPadding: 10
                                            text: qsTr("Top Memory Processes")
                                            color: win.textPrimary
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
                                                implicitHeight: 46

                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 16
                                                    anchors.rightMargin: 12
                                                    spacing: 10

                                                    Rectangle {
                                                        width: 6; height: 6; radius: 3
                                                        color: procRow.modelData.cpu > 20 ? win.scoreWarn : win.accentColor
                                                        opacity: 0.85
                                                    }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: procRow.modelData.name + "  (" + procRow.modelData.pid + ")"
                                                        color: win.textPrimary
                                                        font.pixelSize: 12
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        visible: !win.compactMode
                                                        text: procRow.modelData.cpu.toFixed(1) + "% CPU"
                                                        color: win.textMuted
                                                        font.pixelSize: 11
                                                    }
                                                    Text {
                                                        text: procRow.modelData.rssText
                                                        color: win.textPrimary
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
                                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                                    anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.hairline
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

        // Status toast pill
        Rectangle {
            visible: backend.statusText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 20
            implicitWidth: Math.min(parent.width - 36, toastLabel.implicitWidth + 36)
            implicitHeight: 38
            radius: 19
            color: backend.statusIsError ? "#611f24" : win.cardTop
            border.color: backend.statusIsError ? win.scoreBad : win.hairline
            border.width: 1

            Text {
                id: toastLabel
                anchors.centerIn: parent
                text: backend.statusText
                color: backend.statusIsError ? "#ffffff" : win.textPrimary
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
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
            color: win.textPrimary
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
            color: win.textPrimary
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        onAccepted: {
            if (win.pendingTrashPath.length > 0) {
                if (win.pendingTrashIsDup) backend.trashDuplicate(win.pendingTrashPath)
                else backend.trashFile(win.pendingTrashPath)
            }
            win.pendingTrashPath = ""
            win.pendingTrashName = ""
            win.pendingTrashIsDup = false
        }
    }

    // Confirm privacy dialog
    Dialog {
        id: privacyConfirmDialog
        anchors.centerIn: Overlay.overlay
        modal: true
        title: qsTr("Clean Privacy Trace")
        standardButtons: Dialog.Cancel | Dialog.Ok
        Text {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            text: qsTr("Clean \"%1\"?").arg(win.pendingPrivacyName)
            color: win.textPrimary
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        onAccepted: {
            if (win.pendingPrivacyId.length > 0) backend.cleanPrivacyItem(win.pendingPrivacyId)
            win.pendingPrivacyId = ""
            win.pendingPrivacyName = ""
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
            color: win.textPrimary
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
        onAccepted: {
            if (win.pendingKillPid > 1) backend.terminateProcess(win.pendingKillPid, win.pendingKillName)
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
        padding: 22
        width: Math.min(370, win.width - 36)
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        background: GlassCard {}

        contentItem: ColumnLayout {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 12

            Text {
                text: qsTr("Keyboard Shortcuts")
                color: win.textPrimary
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
                    Text { Layout.fillWidth: true; text: modelData.v; color: win.textSecondary; font.pixelSize: 12 }
                    Rectangle {
                        implicitWidth: keyTxt.implicitWidth + 14
                        implicitHeight: 24
                        radius: 6
                        color: win.bgSidebar
                        border.color: win.hairline
                        border.width: 1
                        Text {
                            id: keyTxt
                            anchors.centerIn: parent
                            text: modelData.k
                            color: win.textPrimary
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 11
                        }
                    }
                }
            }
        }
    }
}
