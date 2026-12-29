import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ApplicationWindow {
    id: win
    width: 1180
    height: 780
    minimumWidth: 420
    minimumHeight: 520
    property bool backgroundStart: false
    visible: !backgroundStart
    title: qsTr("Manager")
    font.family: Qt.application.font.family
    color: "transparent"
    background: null

    Material.theme: Material.Dark
    Material.accent: win.titanium
    Material.background: win.bgCanvas
    Material.foreground: win.textLight

    readonly property bool compactMode: win.width < 972
    property bool mobileMenuOpen: false
    onCompactModeChanged: if (!compactMode) mobileMenuOpen = false

    readonly property color bgCanvas: "#1d1e20"
    readonly property string grainTile: "qrc:/grain.pgm"
    readonly property real grainOpacity: backend.grainStrength * 0.60
    readonly property color cardTint: "#2b2c2f"
    readonly property color cardDark: cardTint
    readonly property color cardDarkRaised: "#38393d"
    readonly property color cardInset: "#191a1d"
    readonly property color lineDark: Qt.rgba(1, 1, 1, 0.14)
    readonly property color lineStrong: Qt.rgba(1, 1, 1, 0.26)
    readonly property color titanium: "#F4F4F5"
    readonly property color titaniumHover: "#E4E4E7"
    readonly property color textLight: "#F5F6F8"
    readonly property color textSecondary: "#C4C7D0"
    readonly property color textDim: "#8F94A3"
    readonly property color textDark: "#111419"

    // Restrained mineral semantic data colors (used sparingly in data & 3D scenes)
    readonly property color emerald: "#34D399"
    readonly property color ice: "#68B5FF"
    readonly property color amber: "#E5A952"
    readonly property color rose: "#F0647A"

    property string currentPage: "overview"
    readonly property string monitorPage: visible && visibility !== Window.Minimized
            && !settingsPopup.visible && !helpPopup.visible ? currentPage : ""
    onMonitorPageChanged: backend.setMonitorPage(monitorPage)
    property string previewId: "cleanup"
    property string appSearchQuery: ""
    property bool showProtected: false
    readonly property int ordinaryCount: backend.installedApps.filter(app => app.removable).length
    readonly property bool storePage: currentPage === "store"
    readonly property bool diskPage: currentPage === "disk"
    readonly property bool updatesPage: currentPage === "updates"
    readonly property string updateSummary: {
        const u = backend.updates
        if (u.upgrading) return qsTr("Upgrading…")
        if (u.checking) return qsTr("Checking…")
        if (u.failed) return qsTr("Review required")
        if (!u.checkedAt) return qsTr("Not checked")
        return u.pending ? qsTr("%n updates", "", u.pending) : qsTr("Up to date")
    }
    onClosing: function(event) {
        if (backend.store.installing) {
            event.accepted = false
            win.navigateTo("store")
        } else if (backend.updates.upgrading) {
            event.accepted = false
            win.navigateTo("updates")
        } else {
            event.accepted = false
            win.hide()
        }
    }
    function quitManager() {
        if (!backend.runningCommand && !backend.cleaning) Qt.exit(0)
    }
    function activateManager(performance) {
        if (performance) navigateTo("performance")
        if (visibility === Window.Minimized) showNormal()
        else show()
        raise()
        requestActivate()
    }
    readonly property bool cleanupPage: currentPage === "cleanup"
    readonly property bool cacheBusy: backend.scanning || backend.cleaning || backend.runningCommand
    readonly property var userCaches: backend.cleanupItems.filter(item => !item.systemOnly)
    readonly property var chosenCaches: userCaches.filter(item => item.selected)
    readonly property bool hasPreviews: userCaches.some(item => item.impact === "low")
    readonly property bool recommendsOnly: chosenCaches.length > 0 && chosenCaches.every(item => item.impact === "low")
    readonly property bool networkSelected: chosenCaches.some(item => item.impact === "network")
    readonly property bool keepSelected: chosenCaches.some(item => item.impact === "keep")
    readonly property string chosenSize: backend.formatSize(backend.selectedReclaimableBytes)
    property bool showCachePaths: false
    property bool showMaintenance: false
    readonly property var maintenanceEffects: ({
        pacman: qsTr("Older packages may no longer be available for offline rollback."),
        journal: qsTr("Trims archived logs toward 200 MB. You may lose information needed for troubleshooting."),
        orphans: qsTr("Uninstalls orphan packages and unused dependencies. You may still use them directly."),
        drop_caches: qsTr("Reading files may slow down until the memory cache fills again."),
        flush_dns: qsTr("The next connection may need a new DNS lookup."),
        reset_failed: qsTr("Clears failure indicators without fixing or restarting services."),
        trim_ssd: qsTr("Tells mounted SSDs which blocks are unused. Recovery of deleted data may be impossible.")
    })
    property string pendingTrashPath: ""
    property string pendingTrashName: ""
    property bool pendingTrashIsDup: false
    property int pendingKillPid: -1
    property string pendingKillName: ""
    readonly property var privacyEffects: ({
        recent: qsTr("Removes the recent files list. Your files stay in place."),
        trash: qsTr("Permanently deletes everything in the home Trash. You cannot restore it afterwards."),
        clipboard: qsTr("Clears the current clipboard. Save anything you still need before continuing."),
        bash_history: qsTr("Read only. Your command history will stay in place.")
    })
    function reviewClipboard() {
        pendingPrivacyId = "clipboard"
        pendingPrivacyName = qsTr("Clipboard")
        privacyConfirmDialog.open()
    }

    property string pendingPrivacyId: ""
    property string pendingPrivacyName: ""
    property string pendingMaintId: ""
    property string pendingMaintLabel: ""
    property var pendingApp: ({})
    function appSource(source) {
        if (source === "Local") return qsTr("Local app")
        if (source === "Web") return qsTr("Web app")
        if (source === "Shortcut") return qsTr("Launcher only")
        return source || ""
    }
    function appSummary(app) {
        if (app.source === "Web") return qsTr("Opens in the browser")
        if (app.source === "Shortcut") return qsTr("Only the launcher is managed") + " · " + app.description
        if (app.zh && translator.language.startsWith("zh")) return app.zh
        return app.description || app.name
    }
    function removalMessage(app) {
        if (!app.name) return ""
        if (app.source === "pacman") {
            const warning = app.optional ? "\n\n" + qsTr("Other apps use this package for optional features. Those features may stop working.") : ""
            return qsTr("Uninstall only \"%1\"? Dependencies and personal settings will be kept.").arg(app.name) + warning
        }
        const note = app.source === "Web" ? qsTr("Only the Web app launcher will be moved to Trash. Browser data is kept.")
            : app.source === "Shortcut" ? qsTr("Only the shortcut will be moved to Trash. The original program is kept.")
            : qsTr("The following items, including any data inside the listed folders, will be moved to Trash.")
        return app.name + " · " + appSource(app.source) + "\n" + note + "\n\n" + app.paths.join("\n")
    }

    readonly property bool softwarePage: storePage || currentPage === "apps" || updatesPage
    readonly property var softwareItems: [
        { id: "store",      label: qsTr("App Store") },
        { id: "apps",       label: qsTr("Uninstaller") },
        { id: "updates",    label: qsTr("Software updates") }
    ]
    readonly property var navItems: [
        { id: "overview",   label: qsTr("Overview") },
        { id: "performance", label: qsTr("Performance") },
        { id: "cleanup",    label: qsTr("Cleanup") },
        { id: "disk",       label: qsTr("Disk Analysis") },
        { id: "duplicates", label: qsTr("Duplicates") },
        { id: "files",      label: qsTr("Large Files") },
        { id: "software",   label: qsTr("Software Management") },
        { id: "startup",    label: qsTr("Startup") },
        { id: "privacy",    label: qsTr("Privacy") },
        { id: "health",     label: qsTr("Health") }
    ]

    // Keep scan results live when switching language without rerunning a scan.
    readonly property var itemTitles: ({
        yay: qsTr("AUR build cache (yay)"),
        uv: qsTr("Python cache (uv)"),
        thumbnails: qsTr("Thumbnails"),
        browsers: qsTr("Browser caches"),
        mise: qsTr("Mise cache"),
        dev_tools: qsTr("Dev and app caches"),
        omarchy: qsTr("Omarchy cache"),
        pacman: qsTr("Package cache (pacman)"),
        journal: qsTr("System logs (journald)"),
        recent: qsTr("Recently Used Files"),
        trash: qsTr("Trash Bin"),
        bash_history: qsTr("Shell History (read-only)")
    })

    function pageTitle(id) {
        for (const tab of softwareItems) if (tab.id === id) return tab.label
        for (let i = 0; i < navItems.length; ++i)
            if (navItems[i].id === id) return navItems[i].label
        return qsTr("Manager")
    }

    function navigateTo(id) {
        if (id === "software") id = "store"
        if (id === "apps" && currentPage !== "apps") {
            showProtected = false
            appSearchQuery = ""
        }
        if (currentPage !== id) pageEntrance.restart()
        currentPage = id
        if (diskPage && !backend.diskMap.path) backend.analyzeDisk("")
        mobileMenuOpen = false
        if (typeof mainScroll !== "undefined" && mainScroll)
            mainScroll.resetScroll()
        if (storePage) backend.store.refresh()
        else if (id === "startup") backend.refreshStartup()
        else if (id === "apps") backend.refreshApps()
        else if (id === "privacy") backend.refreshPrivacy()
    }

    function stepPage(delta) {
        let idx = 0
        for (let i = 0; i < navItems.length; ++i)
            if (navItems[i].id === (softwarePage ? "software" : currentPage)) { idx = i; break }
        navigateTo(navItems[Math.max(0, Math.min(navItems.length - 1, idx + delta))].id)
    }

    function filteredApps() {
        const q = appSearchQuery.trim().toLowerCase()
        const apps = backend.installedApps
        const out = []
        for (let i = 0; i < apps.length; ++i) {
            const a = apps[i]
            if (a.removable === showProtected) continue
            if ([a.name, a.description, a.zh, appSource(a.source)].some(v => v && v.toLowerCase().includes(q)))
                out.push(a)
        }
        return out
    }

    function parsePercentPair(summary) {
        if (!summary) return 0
        const m = String(summary).match(/([\d.]+)\s*([KMGT]?B)\s*\/\s*([\d.]+)\s*([KMGT]?B)/i)
        if (!m) return 0
        function toMB(v, u) {
            u = u.toUpperCase()
            if (u === "TB") return v * 1024 * 1024
            if (u === "GB") return v * 1024
            if (u === "KB") return v / 1024
            if (u === "B") return v / (1024 * 1024)
            return v
        }
        const used = toMB(parseFloat(m[1]), m[2])
        const total = toMB(parseFloat(m[3]), m[4])
        if (total <= 0) return 0
        return Math.max(0, Math.min(100, (used / total) * 100))
    }

    function parseLoadTuple(summary) {
        if (!summary) return [0, 0, 0]
        const parts = String(summary).trim().split(/\s+/)
        return [
            parseFloat(parts[0]) || 0,
            parseFloat(parts[1]) || 0,
            parseFloat(parts[2]) || 0
        ]
    }

    function buildScenePayload(mode) {
        if (mode === "cleanup") {
            return {
                totalBytes: Number(backend.totalReclaimableBytes) || 0,
                selectedBytes: Number(backend.selectedReclaimableBytes) || 0,
                scanning: backend.scanning,
                cleaning: backend.cleaning,
                title: qsTr("User caches"),
                subtitle: qsTr("Selected")
            }
        }
        if (mode === "duplicates") {
            return {
                savingsBytes: Number(backend.duplicateSavingsBytes) || 0,
                scanning: backend.scanningDuplicates,
                groupCount: backend.duplicateGroupCount,
                title: qsTr("File groups"),
                subtitle: qsTr("Reclaimable")
            }
        }
        if (mode === "files") {
            const files = []
            const src = backend.largeFiles
            for (let i = 0; i < src.length && i < 20; ++i)
                files.push({ sizeBytes: Number(src[i].sizeBytes) || 0 })
            return {
                thresholdMb: Number(backend.largeFilesThresholdMb) || 50,
                scanning: backend.scanningFiles,
                totalCount: src.length,
                title: qsTr("Large Files"),
                subtitle: qsTr("Threshold"),
                files: files
            }
        }
        if (mode === "apps") {
            const apps = []
            const src = backend.installedApps
            let residueTotal = 0
            for (let i = 0; i < src.length; ++i) {
                const rc = Number(src[i].residueCount) || 0
                residueTotal += rc
                if (i < 17)
                    apps.push({ residueCount: rc })
            }
            return {
                totalCount: src.length,
                residueTotal: residueTotal,
                title: qsTr("Installed"),
                subtitle: qsTr("Residue dirs"),
                apps: apps
            }
        }
        if (mode === "startup") {
            const src = backend.startupItems
            let enabledCount = 0
            for (let i = 0; i < src.length; ++i)
                if (src[i].enabled) enabledCount++
            return {
                totalCount: src.length,
                enabledCount: enabledCount,
                title: qsTr("Enabled"),
                subtitle: qsTr("Startup")
            }
        }
        if (mode === "privacy") {
            const src = backend.privacyItems
            let cleanableCount = 0
            let totalBytes = 0
            for (let i = 0; i < src.length; ++i) {
                if (!src[i].cleanable) continue
                cleanableCount++
                totalBytes += Number(src[i].sizeBytes) || 0
            }
            return {
                traceCount: src.length,
                cleanableCount: cleanableCount,
                totalBytes: totalBytes,
                title: qsTr("Cleanable"),
                subtitle: qsTr("Reclaimable")
            }
        }
        if (mode === "health") {
            return {
                healthScore: Number(backend.healthScore) || 0,
                load1: parseLoadTuple(backend.loadSummary)[0],
                failedCount: backend.failedUnits.length,
                title: qsTr("Health Score"),
                subtitle: qsTr("1 min load")
            }
        }
        return {
            memPct: backend.memoryUsedPercent,
            diskPct: backend.diskUsedPercent,
            title: qsTr("Memory"),
            subtitle: qsTr("Disk (/)"),
            scanning: backend.scanning
        }
    }

    readonly property var currentScenePayload: buildScenePayload(currentPage)

    readonly property bool typingFocus: activeFocusItem !== null &&
        (activeFocusItem.toString().indexOf("TextInput") >= 0 ||
         activeFocusItem.toString().indexOf("TextField") >= 0)

    Shortcut { sequence: "Space"; enabled: !cleanConfirmDialog.visible && !(activeFocusItem instanceof AbstractButton); onActivated: if (!win.typingFocus) {
        if (win.updatesPage) backend.checkSystemUpdates()
        else if (win.diskPage || win.storePage) win.refreshCurrent()
        else if (win.currentPage === "files") backend.scanLargeFiles()
        else if (win.currentPage === "duplicates") backend.scanDuplicates()
        else backend.startScan()
    }}
    Shortcut { sequence: "J"; enabled: !cleanConfirmDialog.visible; onActivated: if (!win.typingFocus) win.stepPage(1) }
    Shortcut { sequence: "K"; enabled: !cleanConfirmDialog.visible; onActivated: if (!win.typingFocus) win.stepPage(-1) }
    function refreshCurrent() {
        if (updatesPage) backend.checkSystemUpdates()
        else if (storePage) backend.store.refresh()
        else if (diskPage) backend.analyzeDisk(backend.diskMap.relative || "")
        else backend.refreshHealth()
    }
    Shortcut { sequence: "R"; onActivated: if (!win.typingFocus) win.refreshCurrent() }
    Shortcut {
        sequence: "Ctrl+B"
        enabled: !win.compactMode && !settingsPopup.visible && !helpPopup.visible && !cleanConfirmDialog.visible && !splitter.pressed
        onActivated: backend.sidebarCollapsed = !backend.sidebarCollapsed
    }
    Shortcut { sequence: "Ctrl+R"; onActivated: win.refreshCurrent() }
    Shortcut { sequence: "Ctrl+,"; enabled: !cleanConfirmDialog.visible; onActivated: settingsPopup.opened ? settingsPopup.close() : settingsPopup.open() }
    Shortcut { sequence: "?"; enabled: !cleanConfirmDialog.visible; onActivated: if (!win.typingFocus) { helpPopup.opened ? helpPopup.close() : helpPopup.open() } }
    Shortcut { sequence: "Q"; onActivated: if (!win.typingFocus) win.quitManager() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: win.quitManager() }

    component BentoCard: Rectangle {
        id: card
        radius: 20
        color: win.cardTint
        border.color: win.lineDark
        border.width: 1
        clip: true

        // Subtle highlight on the solid card.
        Rectangle {
            anchors.fill: parent
            z: -1
            radius: card.radius
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.075) }
                GradientStop { position: 0.4; color: Qt.rgba(1, 1, 1, 0.018) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.08) }
            }
        }

        // Crisp specular top highlight rim
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 22
            anchors.rightMargin: 22
            height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.30) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    // The outer page owns scrolling. Move a viewport-sized, non-interactive
    // ListView through the card to recycle rows without a nested scroll area.
    component ResultCard: BentoCard {
        id: results
        required property var rows
        required property Component rowDelegate
        property string emptyText: ""
        readonly property int rowHeight: 58
        Layout.fillWidth: true
        implicitHeight: rows.length ? rows.length * rowHeight : 68
        visible: rows.length > 0 || emptyText.length > 0
        Text {
            visible: results.rows.length === 0
            anchors.centerIn: parent
            text: results.emptyText
            color: win.textDim
            font.pixelSize: 12
        }
        ListView {
            id: list
            objectName: results.objectName + "-list"
            readonly property int rowHeight: results.rowHeight
            model: results.rows
            delegate: results.rowDelegate
            reuseItems: true
            interactive: false
            clip: true
            cacheBuffer: results.rowHeight
            width: results.width
            height: Math.min(results.height, mainScroll.height + results.rowHeight * 2)
            y: {
                // Map to the scrolling content, not the Flickable viewport,
                // which has already applied contentY.
                const flick = mainScroll.contentItem
                const offset = flick.contentY - results.mapToItem(flick.contentItem, 0, 0).y
                return Math.max(0, Math.min(results.height - height, offset - results.rowHeight))
            }
            contentY: y
        }
    }

    // Catalyst-inspired segmented vertical tick meter (zero GPU cost!)
    component SegmentedMeter: Row {
        id: sm
        property real percent: 0
        property int count: 28
        property color activeColor: win.amber
        property color trackColor: Qt.rgba(1, 1, 1, 0.08)
        property real barHeight: 16
        spacing: 3

        readonly property int filledCount: Math.round(Math.max(0, Math.min(100, sm.percent)) / 100.0 * sm.count)

        Repeater {
            model: sm.count
            Rectangle {
                required property int index
                width: Math.max(2, Math.floor((sm.width - (sm.count - 1) * sm.spacing) / sm.count))
                height: sm.barHeight
                radius: 1.5
                color: index < sm.filledCount ? sm.activeColor : sm.trackColor
                opacity: index < sm.filledCount ? (0.65 + 0.35 * (index / Math.max(1, sm.filledCount))) : 1.0
            }
        }
    }

    // Minimal Titanium / Ghost pill CTA
    component PillButton: Button {
        id: pb
        property string caption: ""
        scale: down ? 0.95 : hovered && enabled ? 1.025 : 1
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        text: caption
        HoverHandler { cursorShape: pb.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        property color fill: win.titanium
        property color hoverFill: win.titaniumHover
        property color ink: win.textDark
        property color strokeColor: "transparent"
        Material.roundedScale: theme.radius
        leftPadding: 18
        rightPadding: 18
        hoverEnabled: true

        background: Rectangle {
            implicitWidth: Math.max(88, pbLabel.implicitWidth + 32)
            implicitHeight: 36
            radius: 18
            color: !pb.enabled ? Qt.rgba(1, 1, 1, 0.06) : (pb.hovered ? pb.hoverFill : pb.fill)
            border.color: pb.visualFocus ? win.ice : !pb.enabled ? win.lineDark : pb.strokeColor
            border.width: pb.visualFocus ? 2 : pb.strokeColor.a > 0 || !pb.enabled ? 1 : 0
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        contentItem: Text {
            id: pbLabel
            text: pb.caption
            color: pb.enabled ? pb.ink : win.textDim
            font.pixelSize: 12
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // Crisp monochrome badge chip
    component DataChip: Rectangle {
        property string label: ""
        property color ink: win.textSecondary
        property color bg: win.cardDarkRaised
        property color stroke: win.lineDark
        implicitWidth: chipTxt.implicitWidth + 14
        implicitHeight: 22
        radius: 11
        color: bg
        border.color: stroke
        border.width: 1
        Text {
            id: chipTxt
            anchors.centerIn: parent
            text: parent.label
            color: parent.ink
            font.pixelSize: 10
            font.weight: Font.Medium
        }
    }

    component NavigationIcon: Item {
        id: artwork
        required property string name
        property bool selected: false
        property real saturation: selected ? 1 : 0
        implicitWidth: 24
        implicitHeight: implicitWidth
        Behavior on saturation { NumberAnimation { duration: 185; easing.type: Easing.OutCubic } }
        Image {
            anchors.fill: parent
            source: "image://navigation/gray/" + artwork.name
            mipmap: true
            opacity: 1 - artwork.saturation
        }
        Image {
            anchors.fill: parent
            source: "image://navigation/" + artwork.name
            mipmap: true
            opacity: artwork.saturation
        }
    }

    // Minimal smoked-glass circular icon button
    component CircleIconBtn: Rectangle {
        property string glyph: ""
        property string tip: ""
        signal pressed()
        width: 36; height: 36; radius: 18
        color: cMouse.containsMouse ? win.cardDarkRaised : win.cardDark
        border.color: cMouse.containsMouse ? win.lineStrong : win.lineDark
        border.width: 1
        Behavior on color { ColorAnimation { duration: 120 } }

        Text {
            anchors.centerIn: parent
            text: parent.glyph
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 13
            color: cMouse.containsMouse ? win.textLight : win.textSecondary
        }
        MouseArea {
            id: cMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.pressed()
        }
        ToolTip.visible: tip.length > 0 && cMouse.containsMouse && !win.mobileMenuOpen
                         && !settingsPopup.visible && !helpPopup.visible
        ToolTip.delay: 350
        ToolTip.text: tip
    }

    // macOS-style tactile toggle switch (replaces clunky Material Switch)
    component MacSwitch: Item {
        id: ms
        property bool checked: false
        signal toggled(bool value)
        implicitWidth: 40
        implicitHeight: 22

        Rectangle {
            anchors.fill: parent
            radius: 11
            color: ms.checked ? Qt.rgba(52/255, 211/255, 153/255, 0.85) : "#202026"
            border.color: ms.checked ? Qt.rgba(52/255, 211/255, 153/255, 0.95) : Qt.rgba(1, 1, 1, 0.14)
            border.width: 1
            Behavior on color { ColorAnimation { duration: 160 } }

            Rectangle {
                width: 16; height: 16; radius: 8
                y: 3
                x: ms.checked ? parent.width - width - 3 : 3
                color: "#F8F8FA"
                border.color: Qt.rgba(0, 0, 0, 0.12)
                border.width: 0.5
                Behavior on x { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: ms.toggled(!ms.checked)
        }
    }

    // macOS-style precision rounded checkbox
    // Refined macOS ghost pill action button (replaces bare flat Material buttons)
    component GhostActionBtn: Rectangle {
        id: gab
        property string caption: ""
        property bool destructive: false
        signal clicked()
        implicitWidth: Math.max(60, gabTxt.implicitWidth + 22)
        implicitHeight: 28
        radius: 14
        color: gabMouse.containsMouse
               ? (gab.destructive ? Qt.rgba(240/255, 100/255, 122/255, 0.16) : Qt.rgba(1, 1, 1, 0.10))
               : Qt.rgba(1, 1, 1, 0.04)
        border.color: gabMouse.containsMouse
                      ? (gab.destructive ? Qt.rgba(240/255, 100/255, 122/255, 0.45) : win.lineStrong)
                      : win.lineDark
        border.width: 1
        Behavior on color { ColorAnimation { duration: 110 } }
        Behavior on border.color { ColorAnimation { duration: 110 } }

        Text {
            id: gabTxt
            anchors.centerIn: parent
            text: gab.caption
            color: gabMouse.containsMouse
                   ? (gab.destructive ? win.rose : win.textLight)
                   : win.textSecondary
            font.pixelSize: 11
            font.weight: Font.Medium
        }
        MouseArea {
            id: gabMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: gab.clicked()
        }
    }

    // macOS-style segmented control (replaces clunky ComboBox)
    component MacSegmentedControl: Rectangle {
        id: msc
        property var labels: []
        property int currentIndex: 0
        signal activated(int index)
        implicitHeight: 34
        implicitWidth: segRow.implicitWidth + 6
        radius: 17
        color: "#111115"
        activeFocusOnTab: true
        border.color: activeFocus ? win.titanium : win.lineDark
        border.width: 1
        Keys.onLeftPressed: if (currentIndex > 0) activated(currentIndex - 1)
        Keys.onRightPressed: if (currentIndex + 1 < labels.length) activated(currentIndex + 1)

        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 2
            Repeater {
                model: msc.labels
                Rectangle {
                    id: segItem
                    objectName: msc.objectName + "-" + index
                    required property var modelData
                    required property int index
                    readonly property bool active: msc.currentIndex === index
                    width: segTxt.implicitWidth + 20
                    height: 28
                    radius: 14
                    color: active ? win.titanium : (segMouse.containsMouse ? "#24262e" : "transparent")
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: segTxt.text
                    Accessible.checked: active
                    Accessible.onPressAction: msc.activated(segItem.index)
                    Text {
                        id: segTxt
                        anchors.centerIn: parent
                        text: segItem.modelData
                        color: segItem.active ? win.textDark : win.textSecondary
                        font.pixelSize: 12
                        font.weight: segItem.active ? Font.DemiBold : Font.Normal
                    }
                    MouseArea {
                        id: segMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: msc.activated(segItem.index)
                    }
                }
            }
        }
    }

    // Catalyst-inspired static multi-segment Donut Ring (zero animation CPU cost!)
    component DonutRing: Canvas {
        id: dr
        property real memPct: 0
        property real diskPct: 0
        property real swapPct: 0
        implicitWidth: 92
        implicitHeight: 92
        onMemPctChanged: requestPaint()
        onDiskPctChanged: requestPaint()
        onSwapPctChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const cx = width / 2, cy = height / 2
            const r = Math.min(cx, cy) - 9
            const lw = 8
            ctx.lineWidth = lw
            ctx.lineCap = "round"

            // Subtle base track
            ctx.strokeStyle = "rgba(255,255,255,0.07)"
            ctx.beginPath()
            ctx.arc(cx, cy, r, 0, Math.PI * 2)
            ctx.stroke()

            const total = Math.max(1, memPct + diskPct + Math.max(4, swapPct))
            const segs = [
                { val: memPct, color: "#34D399" },
                { val: diskPct, color: "#68B5FF" },
                { val: Math.max(4, swapPct), color: "#E5A952" }
            ]
            const gap = 0.14
            let a = -Math.PI / 2
            for (let i = 0; i < segs.length; ++i) {
                const sweep = Math.max(0.08, (segs[i].val / total) * (Math.PI * 2 - gap * segs.length))
                ctx.strokeStyle = segs[i].color
                ctx.beginPath()
                ctx.arc(cx, cy, r, a, a + sweep)
                ctx.stroke()
                a += sweep + gap
            }
        }
    }

    // Subtle status dot indicator
    component DotLabel: RowLayout {
        property color dotColor: win.emerald
        property string titleText: ""
        property string valueText: ""
        spacing: 6
        Rectangle { width: 6; height: 6; radius: 3; color: parent.dotColor }
        Text { text: parent.titleText; color: win.textSecondary; font.pixelSize: 11; font.weight: Font.Normal }
        Item { Layout.fillWidth: true }
        Text { text: parent.valueText; color: win.textLight; font.pixelSize: 11; font.weight: Font.Medium }
    }

    component Graphite: Rectangle {
        gradient: Gradient {
            GradientStop { position: 0; color: "#2d2e31" }
            GradientStop { position: 0.48; color: win.bgCanvas }
            GradientStop { position: 1; color: "#131416" }
        }
    }

    Item {
        id: rootCanvas
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        // Only the navigation column exposes the desktop behind the window.
        Rectangle {
            id: pageBackground
            objectName: "pageBackground"
            anchors.fill: parent
            anchors.leftMargin: win.compactMode ? 0 : sidebar.width
            z: -1
            color: win.bgCanvas
        }

        component Brand: RowLayout {
            spacing: 9
            Image {
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                source: "qrc:/sweep.svg"
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }
            Text {
                text: qsTr("Manager")
                color: win.textLight
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
        }

        component Utilities: Item {
            id: tools
            property real fold: 0
            // Rotate the row into a column without the buttons crossing.
            readonly property real dx: 46 * Math.cos(fold * Math.PI / 2)
            readonly property real dy: 42 * Math.sin(fold * Math.PI / 2)
            implicitWidth: Math.round(36 + 2 * dx)
            implicitHeight: Math.round(36 + 2 * dy)
            CircleIconBtn {
                glyph: ""
                tip: qsTr("Refresh")
                onPressed: win.refreshCurrent()
            }
            CircleIconBtn {
                x: tools.dx
                y: tools.dy
                NavigationIcon {
                    anchors.centerIn: parent
                    name: "settings"
                    selected: settingsPopup.visible
                    implicitWidth: 20
                }
                tip: qsTr("Settings")
                onPressed: settingsPopup.opened ? settingsPopup.close() : settingsPopup.open()
            }
            CircleIconBtn {
                x: 2 * tools.dx
                y: 2 * tools.dy
                glyph: "?"
                tip: qsTr("Shortcuts")
                onPressed: helpPopup.opened ? helpPopup.close() : helpPopup.open()
            }
        }

        Rectangle {
            z: 1
            anchors.fill: parent
            visible: win.mobileMenuOpen
            color: "#9905090e"
            MouseArea {
                anchors.fill: parent
                onClicked: win.mobileMenuOpen = false
                onWheel: wheel => wheel.accepted = true
            }
        }

        Item {
            id: sidebar
            objectName: "sidebar"
            z: 2
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            readonly property int maxWidth: win.compactMode ? backend.sidebarMax
                    : Math.max(backend.sidebarMin, Math.min(backend.sidebarMax, win.width - 780))
            readonly property int expandedWidth: Math.min(maxWidth, splitter.dragWidth >= 0 ? splitter.dragWidth : backend.sidebarWidth)
            readonly property bool collapsed: !win.compactMode && backend.sidebarCollapsed
            // Drive all moving parts from one fraction. Resizing the expanded
            // pane still tracks the pointer directly without animation lag.
            property real fold: collapsed ? 1 : 0
            Behavior on fold {
                enabled: !win.compactMode
                NumberAnimation { duration: 330; easing.type: Easing.InOutCubic }
            }
            readonly property real labelOpacity: Math.max(0, 1 - fold * 2.2)
            width: Math.round(expandedWidth + (68 - expandedWidth) * fold)
            visible: !win.compactMode || win.mobileMenuOpen
            clip: true

            // The narrow drawer overlays app content, so blur a local sample.
            // On desktop the compositor sees the window's actual alpha instead.
            ShaderEffectSource {
                id: drawerSource
                visible: false
                sourceItem: win.mobileMenuOpen && GraphicsInfo.api !== GraphicsInfo.Software ? contentLayout : null
                sourceRect: Qt.rect(0, -contentLayout.y, sidebar.width, sidebar.height)
                textureSize: Qt.size(Math.ceil(sidebar.width / 4), Math.ceil(sidebar.height / 4))
                smooth: true
                mipmap: true
            }
            ShaderEffect {
                visible: !!drawerSource.sourceItem
                anchors.fill: parent
                property var source: drawerSource
                property real corner: 0
                property size cardSize: Qt.size(width, height)
                property rect region: Qt.rect(0, 0, 1, 1)
                fragmentShader: "qrc:/frost.frag.qsb"
            }
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha("#17191e", win.compactMode ? Math.max(.88, backend.glassOpacity) : backend.glassOpacity)
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#10dce9ff" }
                    GradientStop { position: 0.55; color: "#030c1420" }
                    GradientStop { position: 1; color: "#18101622" }
                }
            }
            Image {
                anchors.fill: parent
                source: win.grainTile
                fillMode: Image.Tile
                smooth: false
                opacity: win.grainOpacity
            }
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 6 - 3 * sidebar.fold
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    Brand {
                        anchors.left: parent.left
                        anchors.leftMargin: 11
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: win.compactMode ? 1 : Math.min(sidebar.labelOpacity, Math.max(0, (toggleSidebar.x - x - width + 6) / 12))
                        visible: opacity > 0
                    }
                    AbstractButton {
                        id: toggleSidebar
                        objectName: "sidebarToggle"
                        visible: !win.compactMode
                        width: 34; height: 34
                        anchors.right: parent.right
                        anchors.rightMargin: 3 + 4 * sidebar.fold
                        anchors.verticalCenter: parent.verticalCenter
                        text: sidebar.collapsed ? qsTr("Expand sidebar") : qsTr("Collapse sidebar")
                        hoverEnabled: true
                        onClicked: backend.sidebarCollapsed = !backend.sidebarCollapsed
                        scale: down ? .90 : 1
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        background: Rectangle {
                            radius: 10
                            color: toggleSidebar.hovered ? "#20ffffff" : "transparent"
                            border.color: toggleSidebar.visualFocus ? win.ice : "transparent"
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }
                        contentItem: Item {
                            Rectangle {
                                anchors.centerIn: parent
                                width: 19; height: 16; radius: 4
                                color: "transparent"
                                border.color: toggleSidebar.hovered ? win.textLight : win.textSecondary
                                Rectangle { x: 6; y: 1; width: 1; height: 14; color: parent.border.color }
                                Text {
                                    x: 7; width: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: ""
                                    font.family: "JetBrainsMono Nerd Font"
                                    font.pixelSize: 11
                                    rotation: 180 * sidebar.fold
                                    color: parent.border.color
                                }
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        ToolTip.visible: hovered && (sidebar.fold === 0 || sidebar.fold === 1)
                        ToolTip.delay: 450
                        ToolTip.text: text + "  ·  Ctrl+B"
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.margins: 5
                    implicitHeight: 1
                    color: win.lineDark
                }
                Repeater {
                    model: win.navItems
                    delegate: AbstractButton {
                        id: navButton
                        required property var modelData
                        objectName: "nav-" + modelData.id
                        readonly property bool selected: (win.softwarePage ? "software" : win.currentPage) === modelData.id
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(44, (sidebar.height - 210 - 42 * sidebar.fold) / win.navItems.length)
                        Layout.minimumWidth: 0
                        readonly property bool showName: sidebar.fold === 1 && hovered && !settingsPopup.visible && !helpPopup.visible
                        ToolTip {
                            objectName: "navTip-" + navButton.modelData.id
                            x: navButton.width + 18
                            y: (navButton.height - height) / 2
                            visible: navButton.showName
                            delay: 180
                            text: navButton.text
                            padding: 9
                            background: Rectangle {
                                color: "#373a41"
                                border.color: win.lineDark
                                radius: 9
                            }
                            contentItem: Text {
                                text: navButton.text
                                color: win.textLight
                                font.family: Qt.application.font.family
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                        }
                        hoverEnabled: true
                        scale: down ? 0.965 : 1
                        Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
                        text: modelData.label
                        onClicked: win.navigateTo(modelData.id)
                        background: Rectangle {
                            radius: 13
                            color: navButton.selected ? win.titanium : navButton.hovered ? "#18ffffff" : "transparent"
                            border.color: navButton.visualFocus ? win.ice : "transparent"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                        contentItem: Item {
                            clip: true
                            NavigationIcon {
                                objectName: "navIcon-" + navButton.modelData.id
                                name: navButton.modelData.id === "software" ? "store" : navButton.modelData.id
                                selected: navButton.selected
                                width: Math.min(26, parent.height - 3)
                                height: width
                                x: Math.round(22 + 2 * sidebar.fold - width / 2)
                                anchors.verticalCenter: parent.verticalCenter
                                opacity: selected || navButton.hovered ? 1 : .84
                                scale: selected ? 1.06 : navButton.hovered ? 1.03 : .96
                                Behavior on opacity { NumberAnimation { duration: 140 } }
                                Behavior on scale { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
                            }
                            Text {
                                x: 42 + 6 * sidebar.fold
                                width: sidebar.expandedWidth - 66
                                anchors.verticalCenter: parent.verticalCenter
                                opacity: sidebar.labelOpacity
                                visible: opacity > 0
                                text: navButton.text
                                font.pixelSize: 13
                                font.weight: navButton.selected ? Font.DemiBold : Font.Medium
                                color: navButton.selected ? win.textDark : win.textLight
                                elide: Text.ElideRight
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
                Item { Layout.fillHeight: true }
                Utilities {
                    fold: sidebar.fold
                    visible: !win.compactMode
                    Layout.alignment: Qt.AlignHCenter
                    Layout.bottomMargin: 6
                }
            }
        }
        MouseArea {
            id: splitter
            objectName: "sidebarDivider"
            z: 3
            anchors.horizontalCenter: sidebar.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 10
            visible: !win.compactMode
            enabled: !sidebar.collapsed && sidebar.fold === 0
            cursorShape: Qt.SplitHCursor
            hoverEnabled: true
            preventStealing: true
            property int dragWidth: -1
            property real grabOffset: 0
            onPressed: mouse => {
                grabOffset = mapToItem(rootCanvas, mouse.x, mouse.y).x - sidebar.width
            }
            onPositionChanged: mouse => {
                if (!pressed) return
                const x = mapToItem(rootCanvas, mouse.x, mouse.y).x - grabOffset
                dragWidth = Math.max(backend.sidebarMin, Math.min(sidebar.maxWidth, Math.round(x)))
            }
            onReleased: {
                if (dragWidth >= 0) backend.sidebarWidth = dragWidth
                dragWidth = -1
            }
            onCanceled: dragWidth = -1
            onDoubleClicked: {
                dragWidth = -1
                backend.sidebarWidth = backend.sidebarDefault
            }
            Rectangle {
                anchors.centerIn: parent
                height: parent.height
                width: 1
                color: splitter.pressed ? "#90a6ceff" : splitter.containsMouse ? "#5cffffff" : "#22ffffff"
                Behavior on color { ColorAnimation { duration: 140 } }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 3; height: splitter.pressed ? 72 : 42; radius: 1.5
                color: splitter.pressed ? win.ice : win.textSecondary
                opacity: splitter.containsMouse || splitter.pressed ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
                Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            }
        }
        Shortcut {
            sequence: "Escape"
            enabled: win.mobileMenuOpen
            onActivated: win.mobileMenuOpen = false
        }

        ColumnLayout {
            id: contentLayout
            anchors.fill: pageBackground
            anchors.topMargin: 16
            spacing: 16
            RowLayout {
                visible: win.compactMode
                Layout.fillWidth: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                spacing: 12
                CircleIconBtn {
                    objectName: "menuButton"
                    glyph: "󰍜"
                    tip: qsTr("Menu")
                    onPressed: win.mobileMenuOpen = true
                }
                Brand {}
                Item { Layout.fillWidth: true }
                Utilities {}
            }

            RowLayout {
                visible: win.softwarePage
                Layout.fillWidth: true
                Layout.leftMargin: win.compactMode ? 14 : 26
                Layout.rightMargin: win.compactMode ? 14 : 26
                spacing: 6
                Repeater {
                    model: win.softwareItems
                    AbstractButton {
                        id: softwareTab
                        required property var modelData
                        objectName: "software-" + modelData.id
                        readonly property bool selected: win.currentPage === modelData.id
                        text: modelData.label
                        Layout.preferredWidth: win.compactMode ? 1 : Math.max(126, tabName.implicitWidth + 60)
                        Layout.fillWidth: win.compactMode
                        Layout.minimumWidth: 0
                        implicitHeight: 40
                        hoverEnabled: true
                        onClicked: if (!selected) win.navigateTo(modelData.id)
                        background: Rectangle {
                            radius: 12
                            color: softwareTab.selected ? win.titanium : softwareTab.hovered ? win.cardDarkRaised : win.cardDark
                            border.color: softwareTab.visualFocus ? win.ice : "transparent"
                        }
                        contentItem: Item {
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                NavigationIcon {
                                    width: 20; height: 20
                                    name: softwareTab.modelData.id
                                    selected: softwareTab.selected
                                }
                                Text {
                                    id: tabName
                                    width: Math.min(implicitWidth, Math.max(0, softwareTab.width - 34))
                                    height: 20
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    text: softwareTab.text
                                    color: softwareTab.selected ? win.textDark : win.textLight
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                    }
                }
                Item { visible: !win.compactMode; Layout.fillWidth: true }
            }

            // ==================== SCROLLABLE BODY ====================
            ScrollView {
                id: mainScroll
                objectName: "mainScroll"
                Layout.fillWidth: true
                Layout.fillHeight: true
                padding: 0
                leftPadding: 0
                rightPadding: 0
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                property real scrollTargetY: 0

                Component.onCompleted: {
                    if (contentItem && contentItem.hasOwnProperty("boundsBehavior")) {
                        contentItem.boundsBehavior = Flickable.StopAtBounds
                        contentItem.flickDeceleration = 3200
                        contentItem.maximumFlickVelocity = 4800
                    }
                }

                NumberAnimation {
                    id: smoothScrollAnim
                    target: mainScroll.contentItem
                    property: "contentY"
                    duration: 150
                    easing.type: Easing.OutCubic
                }

                function resetScroll() {
                    smoothScrollAnim.stop()
                    scrollTargetY = 0
                    if (contentItem) contentItem.contentY = 0
                }

                function scrollByWheel(angleY, pixelY) {
                    const flick = mainScroll.contentItem
                    if (!flick) return
                    const maxY = Math.max(0, flick.contentHeight - flick.height)
                    if (maxY <= 0) return

                    // High-precision touchpad: immediate, responsive 1.4x scroll
                    if (pixelY !== 0 && Math.abs(pixelY) < 120) {
                        smoothScrollAnim.stop()
                        const next = Math.max(0, Math.min(maxY, flick.contentY - pixelY * 1.4))
                        flick.contentY = next
                        scrollTargetY = next
                        return
                    }

                    // Mouse wheel: ~150px per notch with smooth ease-out accumulation
                    const step = (angleY !== 0 ? (angleY / 120.0) * 150 : pixelY * 1.4)
                    const base = smoothScrollAnim.running ? scrollTargetY : flick.contentY
                    scrollTargetY = Math.max(0, Math.min(maxY, base - step))
                    smoothScrollAnim.stop()
                    smoothScrollAnim.from = flick.contentY
                    smoothScrollAnim.to = scrollTargetY
                    smoothScrollAnim.start()
                }

                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: function(event) {
                        const list = win.storePage ? storeLoader.item?.categoryList : diskLoader.item?.directoryList
                        if (list && list.contentHeight > list.height &&
                                list.contains(list.mapFromItem(mainScroll, event.x, event.y))) {
                            event.accepted = false
                            return
                        }
                        mainScroll.scrollByWheel(event.angleDelta.y, event.pixelDelta.y)
                        event.accepted = true
                    }
                }

                ScrollBar.vertical: ScrollBar {
                    id: mainVBar
                    parent: mainScroll
                    x: mainScroll.width - width - 3
                    y: 2
                    height: Math.max(0, mainScroll.height - 10)
                    width: 10
                    padding: 0
                    policy: ScrollBar.AsNeeded
                    interactive: true
                    hoverEnabled: true
                    onPressedChanged: if (pressed) smoothScrollAnim.stop()

                    background: Item {}
                    contentItem: Item {
                        implicitWidth: 10
                        implicitHeight: 36
                        Rectangle {
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: parent.right
                            width: (mainVBar.hovered || mainVBar.pressed) ? 5 : 3
                            radius: width / 2
                            color: mainVBar.pressed
                                   ? Qt.rgba(1, 1, 1, 0.58)
                                   : (mainVBar.hovered ? Qt.rgba(1, 1, 1, 0.42) : Qt.rgba(1, 1, 1, 0.24))
                            opacity: (mainVBar.active || mainVBar.hovered || mainVBar.pressed) ? 1.0 : 0.42

                            Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }
                    }
                }

                Item {
                    width: mainScroll.width
                    implicitHeight: bodyCol.implicitHeight + 34

                    ColumnLayout {
                        id: bodyCol
                        ParallelAnimation {
                            id: pageEntrance
                            NumberAnimation { target: bodyCol; property: "opacity"; from: 0.45; to: 1; duration: 210; easing.type: Easing.OutCubic }
                            NumberAnimation { target: pageOffset; property: "y"; from: 9; to: 0; duration: 300; easing.type: Easing.OutQuart }
                        }
                        transform: Translate { id: pageOffset }
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: win.compactMode ? 14 : 26
                        anchors.rightMargin: win.compactMode ? 14 : 26
                        spacing: 16

                        // ==================== HEADER ROW (Overview & Subpages) ====================
                        GridLayout {
                            Layout.fillWidth: true
                            columns: win.compactMode && !win.cleanupPage && !win.updatesPage ? 1 : 2
                            columnSpacing: win.cleanupPage || win.updatesPage ? 10 : 24
                            rowSpacing: 12

                            ColumnLayout {
                                Layout.fillWidth: win.cleanupPage || win.updatesPage || win.diskPage || win.storePage
                                spacing: 3
                                Text {
                                    text: win.currentPage === "overview" ? qsTr("System Optimizer") : win.pageTitle(win.currentPage)
                                    color: win.textLight
                                    font.pixelSize: win.compactMode ? 24 : 30
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: -0.5
                                }
                                Text {
                                    color: win.cleanupPage || win.updatesPage ? win.textSecondary : win.textDim
                                    font.pixelSize: 12
                                    font.weight: Font.Normal
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                    text: {
                                        if (win.currentPage === "overview")
                                            return backend.hasScanned ? qsTr("Found %1 to review").arg(backend.formatSize(backend.totalReclaimableBytes)) : qsTr("Ready to optimize your system")
                                        if (win.updatesPage)
                                            return !backend.updates.checking && backend.updates.checkedAt
                                                ? qsTr("%1  ·  Last checked at %2").arg(win.updateSummary).arg(backend.updates.checkedAt) : win.updateSummary
                                        if (win.storePage)
                                            return backend.store.installing ? qsTr("Installing %1…").arg(backend.store.installing)
                                                : qsTr("Arch Linux · core & extra · %1 packages").arg(backend.store.count)
                                        if (win.currentPage === "performance") return backend.performance.cpu?.model || backend.cpuModel
                                        if (win.diskPage)
                                            return qsTr("Home folder · Logical sizes · Click a folder to explore")
                                        if (win.currentPage === "cleanup")
                                            return backend.statusText && !backend.statusIsError ? backend.statusText : qsTr("Scanning only measures space. Nothing is deleted until you confirm.")
                                        if (win.currentPage === "duplicates")
                                            return backend.duplicateGroupCount > 0 ? qsTr("Potential savings: %1").arg(backend.formatSize(backend.duplicateSavingsBytes)) : qsTr("Find identical files in ~/Downloads (≥ 1 MB).")
                                        if (win.currentPage === "files")
                                            return qsTr("Files larger than %1 MB in your home folder").arg(backend.largeFilesThresholdMb)
                                        if (win.currentPage === "apps")
                                            return qsTr("%1 pkgs").arg(backend.installedApps.length)
                                        if (win.currentPage === "startup")
                                            return qsTr("Autostart entries in ~/.config/autostart")
                                        if (win.currentPage === "privacy")
                                            return qsTr("Clear current text or image stored in clipboard")
                                        return qsTr("Uptime: %1").arg(backend.uptimeSummary || "—")
                                    }
                                }
                            }

                            // Right header KPI trio (shown cleanly on overview, concise actions on subpages)
                            GridLayout {
                                visible: win.currentPage === "overview"
                                Layout.fillWidth: true
                                Layout.alignment: win.compactMode ? Qt.AlignLeft : (Qt.AlignRight | Qt.AlignVCenter)
                                columns: win.width >= 500 ? 3 : 2
                                columnSpacing: 30
                                rowSpacing: 10

                                ColumnLayout {
                                    spacing: 2
                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            objectName: "sidebarScore"
                                            text: String(backend.healthScore)
                                            color: win.textLight
                                            font.pixelSize: 32
                                            font.weight: Font.Medium
                                            font.letterSpacing: -0.6
                                        }
                                        DataChip { label: "/ 100"; ink: win.emerald; bg: Qt.rgba(52/255, 211/255, 153/255, 0.12); stroke: Qt.rgba(52/255, 211/255, 153/255, 0.28) }
                                    }
                                    Text { text: qsTr("Health Score"); color: win.textDim; font.pixelSize: 11 }
                                }

                                ColumnLayout {
                                    spacing: 2
                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: Math.round(backend.memoryUsedPercent) + "%"
                                            color: win.textLight
                                            font.pixelSize: 32
                                            font.weight: Font.Medium
                                            font.letterSpacing: -0.6
                                        }
                                        DataChip {
                                            label: "RAM"
                                            ink: backend.memoryUsedPercent > 80 ? win.rose : win.ice
                                            bg: backend.memoryUsedPercent > 80 ? Qt.rgba(240/255, 100/255, 122/255, 0.12) : Qt.rgba(104/255, 181/255, 255/255, 0.12)
                                            stroke: backend.memoryUsedPercent > 80 ? Qt.rgba(240/255, 100/255, 122/255, 0.28) : Qt.rgba(104/255, 181/255, 255/255, 0.28)
                                        }
                                    }
                                    Text { text: backend.memorySummary || "—"; color: win.textDim; font.pixelSize: 11 }
                                }

                                ColumnLayout {
                                    spacing: 2
                                    Text {
                                        text: backend.hasScanned ? backend.formatSize(backend.totalReclaimableBytes) : String(backend.orphanCount)
                                        color: win.textLight
                                        font.pixelSize: 32
                                        font.weight: Font.Medium
                                        font.letterSpacing: -0.6
                                    }
                                    Text {
                                        text: backend.hasScanned ? qsTr("User caches") : qsTr("Orphan Packages")
                                        color: win.textDim
                                        font.pixelSize: 11
                                    }
                                }
                            }

                            // Right header compact context badge for subpages
                            RowLayout {
                                visible: win.currentPage !== "overview"
                                Layout.alignment: win.compactMode ? Qt.AlignLeft : (Qt.AlignRight | Qt.AlignVCenter)
                                spacing: 10

                                PillButton {
                                    visible: win.cleanupPage
                                    enabled: !win.cacheBusy
                                    caption: backend.scanning ? qsTr("Scanning...") : backend.hasScanned ? qsTr("Scan again") : qsTr("Scan")
                                    fill: win.cardDarkRaised; hoverFill: "#393c44"; ink: win.textLight; strokeColor: win.lineStrong
                                    onClicked: backend.startScan()
                                }

                                PillButton {
                                    visible: win.updatesPage
                                    objectName: "checkUpdates"
                                    enabled: !backend.runningCommand && !backend.updates.checking
                                    caption: qsTr("Check again")
                                    onClicked: backend.checkSystemUpdates()
                                }

                                PillButton {
                                    visible: win.storePage
                                    enabled: !backend.store.loading && !backend.runningCommand
                                    caption: backend.store.loading ? qsTr("Loading…") : qsTr("Refresh")
                                    fill: win.cardDarkRaised; hoverFill: "#393c44"; ink: win.textLight; strokeColor: win.lineStrong
                                    onClicked: backend.store.refresh()
                                }
                                PillButton {
                                    visible: win.diskPage
                                    caption: backend.analyzingDisk ? qsTr("Cancel") : qsTr("Scan again")
                                    onClicked: backend.analyzingDisk ? backend.cancelDiskAnalysis() : win.refreshCurrent()
                                }

                                // Duplicates control
                                PillButton {
                                    visible: win.currentPage === "duplicates"
                                    enabled: !backend.scanningDuplicates
                                    caption: backend.scanningDuplicates ? qsTr("Scanning...") : qsTr("Scan Duplicates")
                                    onClicked: backend.scanDuplicates()
                                }

                                // Large files controls (macOS segmented threshold picker)
                                MacSegmentedControl {
                                    visible: win.currentPage === "files"
                                    labels: ["50 MB", "100 MB", "250 MB", "500 MB"]
                                    readonly property var vals: [50, 100, 250, 500]
                                    currentIndex: Math.max(0, vals.indexOf(backend.largeFilesThresholdMb))
                                    onActivated: function(idx) { backend.largeFilesThresholdMb = vals[idx] }
                                }
                                PillButton {
                                    visible: win.currentPage === "files"
                                    enabled: !backend.scanningFiles
                                    caption: backend.scanningFiles ? qsTr("Scanning...") : qsTr("Scan Files")
                                    onClicked: backend.scanLargeFiles()
                                }

                                // Uninstaller / Startup / Privacy / Health refresh
                                PillButton {
                                    visible: win.currentPage === "apps" || win.currentPage === "startup" || win.currentPage === "health"
                                    caption: qsTr("Refresh")
                                    fill: win.cardDarkRaised; hoverFill: "#24242B"; ink: win.textLight; strokeColor: win.lineStrong
                                    onClicked: {
                                        if (win.currentPage === "apps") backend.refreshApps()
                                        else if (win.currentPage === "startup") backend.refreshStartup()
                                        else backend.refreshHealth()
                                    }
                                }
                                PillButton {
                                    visible: win.currentPage === "privacy"
                                    caption: qsTr("Clear clipboard")
                                    onClicked: win.reviewClipboard()
                                }
                            }
                        }

                        Loader {
                            id: storeLoader
                            active: win.storePage
                            visible: active
                            Layout.fillWidth: true
                            source: "StorePage.qml"
                            onLoaded: item.scroll = mainScroll
                        }
                        Loader {
                            id: diskLoader
                            active: win.diskPage
                            visible: active
                            Layout.fillWidth: true
                            source: "DiskMap.qml"
                        }

                        Loader {
                            active: win.currentPage === "performance"
                            visible: active
                            Layout.fillWidth: true
                            source: "Performance.qml"
                        }

                        // Native 3D viewport for monitoring and cleanup modules.
                        GridLayout {
                            visible: !win.softwarePage && !win.diskPage && win.currentPage !== "performance"
                            Layout.fillWidth: true
                            columns: win.cleanupPage ? 2 : win.compactMode ? 1 : 2
                            columnSpacing: 16
                            rowSpacing: 16

                            // Interactive scene and live readings
                            BentoCard {
                                visible: !win.cleanupPage || (win.width >= 720 && GraphicsInfo.api === GraphicsInfo.OpenGL && (!threeLoader.item || !threeLoader.item.failed))
                                Layout.fillWidth: true
                                Layout.preferredWidth: win.compactMode ? -1 : 620
                                implicitHeight: win.cleanupPage ? 172 : win.currentPage === "overview" ? 298 : 244

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: win.cleanupPage ? 9 : 14
                                    spacing: 6

                                    RowLayout {
                                        visible: !win.cleanupPage
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        Layout.rightMargin: 4
                                        Text {
                                            text: win.currentPage === "overview" ? qsTr("System Status") : win.pageTitle(win.currentPage)
                                            color: win.textSecondary
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: win.currentPage === "overview" ? qsTr("Uptime: %1").arg(backend.uptimeSummary || "—")
                                                : (win.currentPage === "health" ? (backend.loadSummary || "—") : "")
                                            color: win.textDim
                                            font.pixelSize: 11
                                        }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        Loader {
                                            id: threeLoader
                                            anchors.fill: parent
                                            active: win.visible && !win.softwarePage && !win.diskPage && win.currentPage !== "performance" && GraphicsInfo.api === GraphicsInfo.OpenGL
                                            visible: item !== null && !item.failed
                                            source: "qrc:/ThreeScene.qml"
                                            readonly property bool inViewport: {
                                                const scroll = mainScroll.contentItem.contentY
                                                const top = mapToItem(mainScroll.contentItem.contentItem, 0, 0).y
                                                return top + height > scroll && top < scroll + mainScroll.height
                                            }
                                            onLoaded: {
                                                item.sceneMode = Qt.binding(() => win.currentPage)
                                                item.payload = Qt.binding(() => win.currentScenePayload)
                                                item.paused = Qt.binding(() => !win.visible || win.visibility === Window.Minimized
                                                    || !threeLoader.inViewport || win.mobileMenuOpen || settingsPopup.visible || helpPopup.visible || cleanConfirmDialog.visible)
                                                item.wheelScrolled.connect((angleY, pixelY) => mainScroll.scrollByWheel(angleY, pixelY))
                                            }
                                        }

                                        // Keep readable gauges on software-only displays.
                                        Item {
                                            anchors.fill: parent
                                            visible: !threeLoader.item || threeLoader.item.failed
                                            ColumnLayout {
                                                anchors.centerIn: parent
                                                width: Math.min(parent.width - 40, 320)
                                                spacing: 12
                                                DotLabel { dotColor: win.emerald; titleText: qsTr("Memory"); valueText: Math.round(backend.memoryUsedPercent) + "%" }
                                                SegmentedMeter { width: parent.width; height: 14; percent: backend.memoryUsedPercent; activeColor: win.emerald; count: 24 }
                                                DotLabel { dotColor: win.ice; titleText: qsTr("Disk (/)"); valueText: Math.round(backend.diskUsedPercent) + "%" }
                                                SegmentedMeter { width: parent.width; height: 14; percent: backend.diskUsedPercent; activeColor: win.ice; count: 24 }
                                            }
                                        }
                                    }
                                }
                            }

                            BentoCard {
                                visible: win.cleanupPage
                                Layout.fillWidth: true
                                Layout.preferredWidth: 475
                                Layout.fillHeight: true
                                implicitHeight: Math.max(win.width < 720 ? 98 : 172, advice.implicitHeight + (win.width < 720 ? 26 : 36))
                                objectName: "cleanupAdvice"
                                color: win.keepSelected ? "#3b3026" : win.hasPreviews && !win.networkSelected ? "#1e3630" : "#253342"
                                ColumnLayout {
                                    id: advice
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.margins: win.width < 720 ? 14 : 20
                                    spacing: win.width < 720 ? 6 : 10
                                    RowLayout {
                                        visible: win.width >= 720
                                        spacing: 8
                                        LineIcon {
                                            name: win.keepSelected ? "alert" : "shield"
                                            ink: adviceTitle.color
                                        }
                                        Text {
                                            id: adviceTitle
                                            text: qsTr("Cleanup advice")
                                            color: win.keepSelected ? "#ffc17c" : win.hasPreviews && !win.networkSelected ? "#75e7bc" : "#a3ccff"
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.scanning ? qsTr("Checking your caches…")
                                            : !backend.hasScanned ? qsTr("Start with a scan")
                                            : win.keepSelected ? qsTr("Review before deleting")
                                            : win.networkSelected ? qsTr("You may need a connection")
                                            : win.hasPreviews ? qsTr("Just clear thumbnails")
                                            : qsTr("No low-impact items found")
                                        color: win.textLight
                                        font.pixelSize: win.width < 720 ? 17 : 21
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.Wrap
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: win.keepSelected ? qsTr("Your selection could affect working tools or local edits. Deselect anything you are unsure about.")
                                            : !backend.hasScanned || backend.scanning ? qsTr("Only standard thumbnail previews are preselected. Other caches stay unchecked.")
                                            : win.networkSelected ? qsTr("Close the affected apps first. Keep these caches if you are offline or using a metered connection.")
                                            : win.hasPreviews ? qsTr("Previews are rebuilt automatically. Leave the other caches alone if you need offline access or use development tools.")
                                            : qsTr("You can leave everything as it is. There is no need to clear caches routinely.")
                                        color: "#d3dce2"
                                        font.pixelSize: 13
                                        lineHeight: 1.2
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }

                            // RIGHT: Contextual Precision Summary Card
                            BentoCard {
                                visible: !win.cleanupPage
                                Layout.fillWidth: true
                                Layout.preferredWidth: win.compactMode ? -1 : 380
                                implicitHeight: win.currentPage === "overview" ? 298 : 244

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: 18
                                    spacing: 14

                                    // --- OVERVIEW RIGHT CARD ---
                                    ColumnLayout {
                                        visible: win.currentPage === "overview"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: 14

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                spacing: 2
                                                Text { text: backend.hasScanned ? qsTr("Selected") : qsTr("Smart Scan"); color: win.textDim; font.pixelSize: 11 }
                                                Text {
                                                    text: backend.hasScanned ? backend.formatSize(backend.selectedReclaimableBytes) : "0 B"
                                                    color: win.textLight
                                                    font.pixelSize: 30
                                                    font.weight: Font.Medium
                                                    font.letterSpacing: -0.5
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            PillButton {
                                                objectName: "scanButton"
                                                enabled: !win.cacheBusy
                                                caption: backend.scanning ? qsTr("Scanning...") : backend.hasScanned ? qsTr("Review") : qsTr("Smart Scan")
                                                fill: win.titanium
                                                hoverFill: win.titaniumHover
                                                ink: win.textDark
                                                onClicked: backend.hasScanned ? win.navigateTo("cleanup") : backend.startScan()
                                            }
                                        }

                                        // Catalyst-style segmented utilization strip
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 8

                                            DotLabel {
                                                dotColor: win.emerald
                                                titleText: qsTr("Memory")
                                                valueText: Math.round(backend.memoryUsedPercent) + "%"
                                            }
                                            SegmentedMeter {
                                                Layout.fillWidth: true
                                                height: 16
                                                barHeight: 16
                                                count: 28
                                                percent: backend.memoryUsedPercent
                                                activeColor: backend.memoryUsedPercent > 82 ? win.rose : win.emerald
                                            }

                                            DotLabel {
                                                dotColor: win.ice
                                                titleText: qsTr("Disk (/)")
                                                valueText: Math.round(backend.diskUsedPercent) + "%"
                                            }
                                            SegmentedMeter {
                                                Layout.fillWidth: true
                                                height: 10
                                                barHeight: 10
                                                count: 28
                                                percent: backend.diskUsedPercent
                                                activeColor: win.ice
                                            }
                                        }

                                        Item { Layout.fillHeight: true }

                                        // Crisp 3-node quick jump bar
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 62
                                            spacing: 8

                                            Repeater {
                                                model: [
                                                    { id: "cleanup",    label: qsTr("Cleanup") },
                                                    { id: "duplicates", label: qsTr("Duplicates") },
                                                    { id: "files",      label: qsTr("Large Files") }
                                                ]
                                                Rectangle {
                                                    id: qTile
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    radius: 12
                                                    color: qMouse.containsMouse ? win.cardDarkRaised : win.cardInset
                                                    border.color: qMouse.containsMouse ? win.lineStrong : win.lineDark
                                                    border.width: 1
                                                    Behavior on color { ColorAnimation { duration: 110 } }
                                                    ColumnLayout {
                                                        anchors.fill: parent
                                                        anchors.margins: 10
                                                        spacing: 2
                                                        NavigationIcon {
                                                            name: qTile.modelData.id
                                                            implicitWidth: 22
                                                            selected: qMouse.pressed
                                                        }
                                                        Item { Layout.fillHeight: true }
                                                        Text {
                                                            text: qTile.modelData.label
                                                            color: win.textLight
                                                            font.pixelSize: 11
                                                            font.weight: Font.Medium
                                                            elide: Text.ElideRight
                                                            Layout.fillWidth: true
                                                        }
                                                    }
                                                    MouseArea {
                                                        id: qMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.navigateTo(qTile.modelData.id)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // --- SUBPAGE RIGHT INSPECTOR CARD (Control AI inspired) ---
                                    ColumnLayout {
                                        visible: win.currentPage !== "overview"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: 12

                                        RowLayout {
                                            Layout.fillWidth: true
                                            ColumnLayout {
                                                spacing: 2
                                                Text {
                                                    color: win.textDim; font.pixelSize: 11
                                                    text: {
                                                        if (win.currentPage === "duplicates") return qsTr("Duplicates")
                                                        if (win.currentPage === "files") return qsTr("Large Files")
                                                        if (win.currentPage === "apps") return qsTr("Uninstaller")
                                                        if (win.currentPage === "startup") return qsTr("Startup")
                                                        if (win.currentPage === "privacy") return qsTr("Privacy")
                                                        return qsTr("Health Score")
                                                    }
                                                }
                                                Text {
                                                    color: win.textLight
                                                    font.pixelSize: 30
                                                    font.weight: Font.Medium
                                                    font.letterSpacing: -0.5
                                                    text: {
                                                        if (win.currentPage === "duplicates") return backend.formatSize(backend.duplicateSavingsBytes)
                                                        if (win.currentPage === "files") return String(backend.largeFiles.length)
                                                        if (win.currentPage === "apps") return String(backend.installedApps.length)
                                                        if (win.currentPage === "startup") return String(backend.startupItems.length)
                                                        if (win.currentPage === "privacy") return String(backend.privacyItems.length)
                                                        return backend.healthScore + " / 100"
                                                    }
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            DataChip {
                                                label: {
                                                    if (win.currentPage === "duplicates") return qsTr("%1 groups").arg(backend.duplicateGroupCount)
                                                    if (win.currentPage === "files") return backend.largeFilesThresholdMb + " MB+"
                                                    if (win.currentPage === "apps") return qsTr("%1 pkgs").arg(backend.installedApps.length)
                                                    if (win.currentPage === "startup") return qsTr("%1 items").arg(backend.startupItems.length)
                                                    if (win.currentPage === "privacy") return qsTr("Clipboard")
                                                    return backend.failedUnits.length === 0 ? qsTr("None") : String(backend.failedUnits.length)
                                                }
                                                ink: win.currentPage === "health" && backend.failedUnits.length > 0 ? win.rose : win.textSecondary
                                            }
                                        }

                                        SegmentedMeter {
                                            Layout.fillWidth: true
                                            height: 14
                                            barHeight: 14
                                            count: 26
                                            activeColor: {
                                                if (win.currentPage === "duplicates") return win.ice
                                                if (win.currentPage === "files") return win.amber
                                                if (win.currentPage === "startup") return win.emerald
                                                if (win.currentPage === "privacy") return win.ice
                                                if (win.currentPage === "health") return backend.healthScore >= 75 ? win.emerald : win.rose
                                                return win.titanium
                                            }
                                            percent: {
                                                if (win.currentPage === "duplicates") return Math.min(100, backend.duplicateGroupCount * 14)
                                                if (win.currentPage === "files") return Math.min(100, backend.largeFiles.length * 8)
                                                if (win.currentPage === "apps") return Math.min(100, backend.installedApps.length * 0.4)
                                                if (win.currentPage === "startup") {
                                                    let en = 0
                                                    for (let i = 0; i < backend.startupItems.length; ++i) if (backend.startupItems[i].enabled) en++
                                                    return backend.startupItems.length > 0 ? (en / backend.startupItems.length) * 100 : 0
                                                }
                                                if (win.currentPage === "privacy") return Math.min(100, backend.privacyItems.length * 25)
                                                return backend.healthScore
                                            }
                                        }

                                        Item { Layout.fillHeight: true }

                                        // Two recessed mini KPI tiles (Control AI reference style)
                                        GridLayout {
                                            Layout.fillWidth: true
                                            columns: 2
                                            columnSpacing: 10
                                            Rectangle {
                                                Layout.fillWidth: true; implicitHeight: 64; radius: 12
                                                color: win.cardInset; border.color: win.lineDark; border.width: 1
                                                ColumnLayout {
                                                    anchors.fill: parent; anchors.margins: 10; spacing: 2
                                                    Text { text: qsTr("Disk (/)"); color: win.textDim; font.pixelSize: 10 }
                                                    Text { text: backend.diskSummary || "—"; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true; implicitHeight: 64; radius: 12
                                                color: win.cardInset; border.color: win.lineDark; border.width: 1
                                                ColumnLayout {
                                                    anchors.fill: parent; anchors.margins: 10; spacing: 2
                                                    Text { text: qsTr("Swap Usage"); color: win.textDim; font.pixelSize: 10 }
                                                    Text { text: backend.swapSummary || "—"; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== OVERVIEW LOWER PANELS (Rich Bento Grid) ====================
                        GridLayout {
                            visible: win.currentPage === "overview"
                            Layout.fillWidth: true
                            columns: win.compactMode ? 1 : 2
                            columnSpacing: 16
                            rowSpacing: 16

                            // Left: Module Navigator + Resource Distribution Ring (Catalyst style)
                            BentoCard {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: win.compactMode ? -1 : 580
                                implicitHeight: overviewLeftCol.implicitHeight + 32
                                radius: 20

                                ColumnLayout {
                                    id: overviewLeftCol
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 14

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        spacing: 16

                                        // Module quick list
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            spacing: 4
                                            Repeater {
                                                model: [
                                                    { id: "cleanup",    label: qsTr("Cleanup"),     meta: backend.hasScanned ? backend.formatSize(backend.totalReclaimableBytes) : qsTr("Caches") },
                                                    { id: "duplicates", label: qsTr("Duplicates"),  meta: qsTr("%1 groups").arg(backend.duplicateGroupCount) },
                                                    { id: "apps",       label: qsTr("Uninstaller"), meta: qsTr("%1 pkgs").arg(backend.installedApps.length) },
                                                    { id: "startup",    label: qsTr("Startup"),     meta: qsTr("%1 items").arg(backend.startupItems.length) },
                                                    { id: "privacy",    label: qsTr("Privacy"),     meta: qsTr("Clipboard") }
                                                ]

                                                Rectangle {
                                                    id: navPreviewRow
                                                    required property var modelData
                                                    readonly property bool active: win.previewId === modelData.id
                                                    Layout.fillWidth: true
                                                    Layout.fillHeight: true
                                                    Layout.minimumHeight: 42
                                                    implicitHeight: 42
                                                    radius: 11
                                                    color: active ? win.cardDarkRaised : (wMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.04) : "transparent")
                                                    border.color: active ? win.lineStrong : "transparent"
                                                    border.width: 1

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 12
                                                        anchors.rightMargin: 10
                                                        spacing: 9
                                                        NavigationIcon {
                                                            name: navPreviewRow.modelData.id
                                                            implicitWidth: 20
                                                            selected: navPreviewRow.active
                                                        }
                                                        Text {
                                                            Layout.fillWidth: true
                                                            text: navPreviewRow.modelData.label
                                                            color: navPreviewRow.active ? win.textLight : win.textSecondary
                                                            font.pixelSize: 12
                                                            font.weight: navPreviewRow.active ? Font.DemiBold : Font.Normal
                                                        }
                                                        DataChip {
                                                            label: navPreviewRow.modelData.meta
                                                            ink: navPreviewRow.active ? win.textDark : win.textSecondary
                                                            bg: navPreviewRow.active ? win.titanium : Qt.rgba(1, 1, 1, 0.06)
                                                            stroke: "transparent"
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: wMouse
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: win.previewId = navPreviewRow.modelData.id
                                                        onDoubleClicked: win.navigateTo(navPreviewRow.modelData.id)
                                                    }
                                                }
                                            }
                                        }

                                        // Catalyst-inspired Resource Distribution Ring
                                        Rectangle {
                                            visible: win.width >= 640
                                            Layout.preferredWidth: 215
                                            Layout.fillHeight: true
                                            radius: 14
                                            color: win.cardInset
                                            border.color: win.lineDark
                                            border.width: 1

                                            ColumnLayout {
                                                anchors.fill: parent
                                                anchors.margins: 14
                                                spacing: 10
                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Text { text: qsTr("Distribution"); color: win.textLight; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                                    GhostActionBtn { caption: qsTr("Scan"); onClicked: win.navigateTo(win.previewId) }
                                                }
                                                Item { Layout.fillHeight: true }
                                                DonutRing {
                                                    Layout.alignment: Qt.AlignHCenter
                                                    memPct: backend.memoryUsedPercent
                                                    diskPct: backend.diskUsedPercent
                                                    swapPct: win.parsePercentPair(backend.swapSummary)
                                                }
                                                Item { Layout.fillHeight: true }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 5
                                                    DotLabel { dotColor: win.emerald; titleText: qsTr("Memory"); valueText: Math.round(backend.memoryUsedPercent) + "%" }
                                                    DotLabel { dotColor: win.ice; titleText: qsTr("Disk (/)"); valueText: Math.round(backend.diskUsedPercent) + "%" }
                                                    DotLabel { dotColor: win.amber; titleText: qsTr("Swap Usage"); valueText: Math.round(win.parsePercentPair(backend.swapSummary)) + "%" }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Right: Top Memory Processes Live Preview + System Load
                            BentoCard {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: win.compactMode ? -1 : 420
                                implicitHeight: overviewRightCol.implicitHeight + 32
                                radius: 20

                                ColumnLayout {
                                    id: overviewRightCol
                                    anchors.fill: parent
                                    anchors.margins: 16
                                    spacing: 10

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text {
                                            Layout.fillWidth: true
                                            text: qsTr("Top Memory Processes")
                                            color: win.textLight
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                        GhostActionBtn {
                                            caption: qsTr("View All")
                                            onClicked: win.navigateTo("health")
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Repeater {
                                            model: Math.min(4, backend.topProcesses.length)
                                            Rectangle {
                                                id: miniProc
                                                required property int index
                                                readonly property var proc: backend.topProcesses[index]
                                                Layout.fillWidth: true
                                                height: 36
                                                radius: 10
                                                color: miniProcMouse.containsMouse ? win.cardDarkRaised : win.cardInset
                                                border.color: win.lineDark
                                                border.width: 1
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 10
                                                    anchors.rightMargin: 10
                                                    spacing: 8
                                                    Rectangle { width: 5; height: 5; radius: 2.5; color: miniProc.index === 0 ? win.amber : win.ice }
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: miniProc.proc ? miniProc.proc.name : ""
                                                        color: win.textLight
                                                        font.pixelSize: 12
                                                        font.weight: Font.Medium
                                                        elide: Text.ElideRight
                                                    }
                                                    Text {
                                                        text: miniProc.proc ? miniProc.proc.cpu.toFixed(1) + "%" : ""
                                                        color: win.textDim
                                                        font.pixelSize: 10
                                                    }
                                                    DataChip {
                                                        label: miniProc.proc ? miniProc.proc.rssText : ""
                                                        ink: win.ice
                                                        bg: Qt.rgba(104/255, 181/255, 255/255, 0.10)
                                                        stroke: Qt.rgba(104/255, 181/255, 255/255, 0.22)
                                                    }
                                                }
                                                MouseArea {
                                                    id: miniProcMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.navigateTo("health")
                                                }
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
                                        DataChip {
                                            label: backend.failedUnits.length === 0 ? qsTr("None") : String(backend.failedUnits.length)
                                            ink: backend.failedUnits.length === 0 ? win.emerald : win.rose
                                            bg: backend.failedUnits.length === 0 ? Qt.rgba(52/255, 211/255, 153/255, 0.10) : Qt.rgba(240/255, 100/255, 122/255, 0.12)
                                            stroke: backend.failedUnits.length === 0 ? Qt.rgba(52/255, 211/255, 153/255, 0.24) : Qt.rgba(240/255, 100/255, 122/255, 0.28)
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== LIVE HARDWARE TELEMETRY & SYSTEM TOOLKIT (Overview) ====================
                        GridLayout {
                            visible: win.currentPage === "overview"
                            Layout.fillWidth: true
                            columns: win.compactMode ? 2 : 4
                            columnSpacing: 12
                            rowSpacing: 12

                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: 84; radius: 16
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 14; spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("CPU Load"); color: win.textDim; font.pixelSize: 11; Layout.fillWidth: true }
                                        DataChip { label: backend.cpuTempText; ink: win.amber; bg: Qt.rgba(229/255, 169/255, 82/255, 0.14); stroke: Qt.rgba(229/255, 169/255, 82/255, 0.30) }
                                    }
                                    Text { text: Math.round(backend.cpuUsedPercent) + "%"; color: win.textLight; font.pixelSize: 22; font.weight: Font.Medium }
                                }
                            }

                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: 84; radius: 16
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 14; spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("GPU Status"); color: win.textDim; font.pixelSize: 11; Layout.fillWidth: true }
                                        DataChip { label: Math.round(backend.gpuUsedPercent) + "%"; ink: win.emerald; bg: Qt.rgba(52/255, 211/255, 153/255, 0.14); stroke: Qt.rgba(52/255, 211/255, 153/255, 0.30) }
                                    }
                                    Text { text: backend.gpuSummary || "—"; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                            }

                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: 84; radius: 16
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 14; spacing: 4
                                    Text { text: qsTr("Network Traffic"); color: win.textDim; font.pixelSize: 11 }
                                    Text { text: "↓ " + backend.netDownText + "   ↑ " + backend.netUpText; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                }
                            }

                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: 84; radius: 16
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 14; spacing: 4
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("System Updates"); color: win.textDim; font.pixelSize: 11; Layout.fillWidth: true }
                                        GhostActionBtn { caption: qsTr("View All"); onClicked: win.navigateTo("updates") }
                                    }
                                    Text {
                                        text: win.updateSummary
                                        color: backend.updates.failed ? win.rose : backend.updates.pending > 0 ? win.amber : win.emerald
                                        font.pixelSize: 15; font.weight: Font.DemiBold
                                    }
                                }
                            }
                        }

                        // One-Click System Toolkit
                        BentoCard {
                            visible: win.currentPage === "overview"
                            Layout.fillWidth: true
                            implicitHeight: toolkitCol.implicitHeight + 28
                            radius: 18
                            ColumnLayout {
                                id: toolkitCol
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 12
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: qsTr("System Toolkit"); color: win.textLight; font.pixelSize: 14; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                    Text {
                                        text: backend.autoScanMinutes > 0 ? qsTr("Auto-scan every %1m").arg(backend.autoScanMinutes) : qsTr("Manual scan")
                                        color: win.textDim; font.pixelSize: 11
                                    }
                                }
                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: win.compactMode ? 1 : 4
                                    columnSpacing: 10
                                    rowSpacing: 10
                                    Repeater {
                                        model: [
                                            { id: "drop_caches",  icon: "󰍛", title: qsTr("Free RAM Cache"),  desc: qsTr("Drop Linux page cache") },
                                            { id: "flush_dns",    icon: "󰖟", title: qsTr("Flush DNS"),       desc: qsTr("Clear resolver cache") },
                                            { id: "trim_ssd",     icon: "󰋊", title: qsTr("SSD TRIM"),        desc: qsTr("Optimize SSD blocks") },
                                            { id: "reset_failed", icon: "󰑐", title: qsTr("Reset Services"),  desc: qsTr("Clear failed units") }
                                        ]
                                        Rectangle {
                                            id: tkCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 74
                                            radius: 14
                                            color: tkMouse.containsMouse ? win.cardDarkRaised : win.cardInset
                                            border.color: tkMouse.containsMouse ? win.lineStrong : win.lineDark
                                            border.width: 1
                                            Behavior on color { ColorAnimation { duration: 120 } }
                                            MouseArea { id: tkMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                            RowLayout {
                                                anchors.fill: parent; anchors.margins: 12; spacing: 10
                                                ColumnLayout {
                                                    Layout.fillWidth: true; spacing: 2
                                                    Text { text: tkCard.modelData.title; color: win.textLight; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: tkCard.modelData.desc; color: win.textDim; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                                }
                                                GhostActionBtn {
                                                    caption: qsTr("Run")
                                                    onClicked: {
                                                        win.pendingMaintId = tkCard.modelData.id
                                                        win.pendingMaintLabel = tkCard.modelData.title
                                                        maintConfirmDialog.open()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            id: updatePanel
                            visible: win.updatesPage
                            Layout.fillWidth: true
                            spacing: 16
                            readonly property var packages: {
                                const list = []
                                for (const source of backend.updates.sources)
                                    for (const pkg of source.items)
                                        list.push({ pkg: pkg, sourceId: source.id })
                                return list
                            }

                            GridLayout {
                                id: updateGrid
                                Layout.fillWidth: true
                                columns: width < 685 ? 1 : width >= 1000 ? backend.updates.sources.length : 2
                                columnSpacing: 14; rowSpacing: 14
                                Repeater {
                                    model: backend.updates.sources.length
                                    BentoCard {
                                        id: updateCard
                                        required property int index
                                        readonly property var source: backend.updates.sources[index]
                                        readonly property bool system: source.id === "system"
                                        readonly property bool error: ["failed", "error", "remaining"].includes(source.state)
                                        readonly property bool busy: ["installing", "checking"].includes(source.state)
                                        readonly property bool locked: system && !busy && !source.authorized && source.items.length > 0
                                        readonly property color tint: error ? "#ffa09e" : locked ? "#f4c37e" : system ? "#95caff" : "#79e7be"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.preferredWidth: 380
                                        implicitHeight: updateInfo.implicitHeight + 40
                                        objectName: "updateCard-" + source.id
                                        color: system ? "#233141" : "#1c352f"

                                        ColumnLayout {
                                            id: updateInfo
                                            anchors.fill: parent
                                            anchors.margins: 20
                                            spacing: 12
                                            RowLayout {
                                                spacing: 10
                                                Rectangle {
                                                    implicitWidth: 40; implicitHeight: 40; radius: 12
                                                    color: "#14ffffff"
                                                    LineIcon {
                                                        anchors.centerIn: parent
                                                        name: updateCard.system ? "omarchy" : updateCard.source.id === "mise" ? "dev_tools" : "box"
                                                        ink: updateCard.system ? "#a3cdff" : "#80e3c2"
                                                        implicitWidth: 23; implicitHeight: 23
                                                    }
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 1
                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: updateCard.system ? qsTr("System software") : updateCard.source.id === "mise" ? qsTr("User tools") : qsTr("User apps")
                                                        font.pixelSize: 16; font.weight: Font.DemiBold; color: win.textLight; wrapMode: Text.Wrap
                                                    }
                                                    Text {
                                                        text: updateCard.system ? "Omarchy" : updateCard.source.id === "mise" ? "Mise" : "Flatpak"
                                                        font.pixelSize: 12; color: win.textSecondary
                                                    }
                                                }
                                                DataChip {
                                                    visible: !updateCard.busy && updateCard.source.state !== "error" && (!updateCard.system || updateCard.source.items.length > 0)
                                                    label: updateCard.locked ? qsTr("Authorization required") : qsTr("No password")
                                                    ink: updateCard.tint
                                                    bg: Qt.rgba(ink.r, ink.g, ink.b, .11)
                                                    stroke: "transparent"
                                                }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: {
                                                    const s = updateCard.source
                                                    if (s.state === "idle") return qsTr("Not checked")
                                                    if (s.state === "installing") return qsTr("Upgrading…")
                                                    if (s.state === "checking") return s.installed ? qsTr("Verifying versions…") : qsTr("Checking…")
                                                    if (s.state === "error") return qsTr("Check failed")
                                                    if (s.state === "failed") return qsTr("Upgrade failed")
                                                    if (s.state === "remaining") return qsTr("Updates still available")
                                                    if (s.state === "current") return s.installed ? qsTr("Upgrade complete") : qsTr("Up to date")
                                                    return qsTr("%n updates", "", s.items.length)
                                                }
                                                font.pixelSize: 23
                                                font.weight: Font.DemiBold
                                                color: updateCard.error ? updateCard.tint : win.textLight
                                                wrapMode: Text.Wrap
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: {
                                                    const s = updateCard.source
                                                    if (s.state === "remaining") return qsTr("Some updates remain after verification. Check the list again before retrying.")
                                                    if (s.state === "failed") return updateCard.system
                                                        ? qsTr("Check the Omarchy update log before retrying.")
                                                        : qsTr("Some tools may have changed. Check again before retrying.")
                                                    if (s.state === "error") return qsTr("Could not get the update list. Check the connection and try again.")
                                                    if (s.state === "installing") return qsTr("Keep Manager open. Versions will be checked when the upgrade finishes.")
                                                    if (s.state === "checking" || s.state === "idle") return qsTr("Checking available versions without installing anything.")
                                                    if (updateCard.locked) return qsTr("Authorize in the terminal to upgrade Omarchy. Save your work first. The update may remove orphan packages and restart your browser.")
                                                    if (updateCard.system) return s.items.length ? qsTr("Full Omarchy update. May remove orphan packages and restart your browser. Save your work first.")
                                                        : qsTr("No newer repository packages were found.")
                                                    return s.id === "mise" ? qsTr("Updates installed global tools within your configured versions. Keeps older versions and leaves project settings alone.")
                                                        : qsTr("Only updates apps and runtimes installed for your account.")
                                                }
                                                font.pixelSize: 13
                                                color: "#d3dce2"
                                                wrapMode: Text.Wrap
                                                lineHeight: 1.2
                                            }
                                            Item { Layout.fillHeight: true }
                                            RowLayout {
                                                Layout.fillWidth: true
                                                visible: updateCard.busy || updateCard.source.items.length > 0 || updateCard.error
                                                ProgressBar {
                                                    visible: updateCard.busy
                                                    Layout.fillWidth: true
                                                    indeterminate: visible
                                                    Material.accent: updateCard.tint
                                                }
                                                PillButton {
                                                    visible: updateCard.error
                                                    caption: qsTr("Check again")
                                                    enabled: !backend.updates.checking && !win.cacheBusy
                                                    onClicked: backend.checkSystemUpdates()
                                                }
                                                PillButton {
                                                    objectName: "upgrade-" + updateCard.source.id
                                                    visible: updateCard.source.state === "ready"
                                                    enabled: visible && !backend.updates.checking && !win.cacheBusy
                                                    caption: updateCard.system ? qsTr("Upgrade system") : qsTr("Upgrade all")
                                                    fill: updateCard.tint
                                                    hoverFill: Qt.lighter(fill, 1.12)
                                                    onClicked: backend.upgradeSoftware(updateCard.source.id)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                visible: updatePanel.packages.length > 0
                                Layout.fillWidth: true
                                Layout.topMargin: 5
                                Layout.leftMargin: 3; Layout.rightMargin: 3
                                spacing: 9
                                Text { text: qsTr("Available versions"); color: win.textLight; font.pixelSize: 17; font.weight: Font.DemiBold }
                                DataChip { label: String(updatePanel.packages.length) }
                                Item { Layout.fillWidth: true }
                                Text { visible: updatePanel.width > 550; text: qsTr("Installed  →  Available"); color: win.textSecondary; font.pixelSize: 12 }
                            }
                            ResultCard {
                                objectName: "updateResults"
                                rows: win.updatesPage ? updatePanel.packages : []
                                rowDelegate: Item {
                                    id: packageRow
                                    required property var modelData
                                    required property int index
                                    readonly property var pkg: modelData.pkg
                                    readonly property bool narrow: width < 560
                                    width: ListView.view.width
                                    height: ListView.view.rowHeight
                                    GridLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 18; anchors.rightMargin: 18
                                        columns: packageRow.narrow ? 1 : 2
                                        rowSpacing: 2; columnSpacing: 16
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            LineIcon { visible: !packageRow.narrow; name: "box"; ink: "#99c7fb" }
                                            Text {
                                                Layout.fillWidth: true
                                                id: pkgName
                                                text: packageRow.pkg.name
                                                textFormat: Text.PlainText
                                                color: win.textLight; font.pixelSize: 14; font.weight: Font.Medium
                                                elide: Text.ElideMiddle
                                            }
                                            Text {
                                                text: packageRow.modelData.sourceId === "system" ? "Omarchy" : packageRow.modelData.sourceId === "mise" ? "Mise" : "Flatpak"
                                                color: win.textSecondary; font.pixelSize: 11
                                            }
                                        }
                                        RowLayout {
                                            Layout.preferredWidth: packageRow.narrow ? -1 : Math.min(460, packageRow.width * 0.54)
                                            Layout.fillWidth: packageRow.narrow
                                            spacing: 14
                                            Text {
                                                Layout.fillWidth: true; Layout.preferredWidth: 150
                                                horizontalAlignment: packageRow.narrow ? Text.AlignLeft : Text.AlignRight
                                                id: oldVersion; text: packageRow.pkg.from; textFormat: Text.PlainText
                                                font.pixelSize: 13; color: win.textSecondary; elide: Text.ElideMiddle
                                            }
                                            LineIcon { name: packageRow.pkg.from ? "arrow" : "download"; implicitWidth: 16; implicitHeight: 16 }
                                            Text {
                                                Layout.fillWidth: true; Layout.preferredWidth: 150
                                                id: newVersion; text: packageRow.pkg.to || qsTr("Update available")
                                                textFormat: Text.PlainText
                                                font.pixelSize: 13; font.weight: Font.DemiBold; color: "#80e3c2"; elide: Text.ElideMiddle
                                            }
                                        }
                                    }
                                    Rectangle {
                                        visible: packageRow.index > 0
                                        anchors.left: parent.left; anchors.right: parent.right
                                        anchors.leftMargin: 18; anchors.rightMargin: 18
                                        height: 1; color: win.lineDark
                                    }
                                    HoverHandler { id: versionHover }
                                    ToolTip.visible: versionHover.hovered && (pkgName.truncated || oldVersion.truncated || newVersion.truncated)
                                    ToolTip.delay: 600
                                    ToolTip.text: packageRow.pkg.name + "  " + packageRow.pkg.from + " → " + packageRow.pkg.to
                                }
                            }
                        }

                        // The system maintenance actions are never part of the cache selection.
                        ColumnLayout {
                            visible: win.cleanupPage
                            Layout.fillWidth: true
                            spacing: 14

                            BentoCard {
                                visible: win.userCaches.length === 0
                                Layout.fillWidth: true
                                implicitHeight: 136
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: parent.width - 36
                                    spacing: 12
                                    LineIcon {
                                        Layout.alignment: Qt.AlignHCenter
                                        name: backend.hasScanned && !backend.scanning ? "check" : "folder"
                                        ink: win.emerald
                                        implicitWidth: 30; implicitHeight: 30
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        wrapMode: Text.Wrap
                                        text: backend.scanning ? qsTr("Scanning caches...")
                                            : backend.hasScanned ? qsTr("No user caches to clean.") : qsTr("Press Space or click Scan to check your caches.")
                                        color: win.textLight
                                        font.pixelSize: 14
                                        font.weight: Font.Medium
                                    }
                                }
                            }

                            BentoCard {
                                visible: win.userCaches.length > 0
                                Layout.fillWidth: true
                                implicitHeight: cleanupCol.implicitHeight + 10
                                objectName: "cacheResults"
                                ColumnLayout {
                                    id: cleanupCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    spacing: 0
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 18
                                        Layout.rightMargin: 12
                                        Layout.preferredHeight: win.width < 560 ? 42 : 54
                                        spacing: 8
                                        Text {
                                            text: qsTr("User caches")
                                            font.pixelSize: 16
                                            font.weight: Font.DemiBold
                                            color: win.textLight
                                        }
                                        DataChip { label: String(win.userCaches.length) }
                                        Item { Layout.fillWidth: true }
                                        PillButton {
                                            objectName: "cachePaths"
                                            caption: win.showCachePaths ? qsTr("Hide paths") : qsTr("Show paths")
                                            onClicked: win.showCachePaths = !win.showCachePaths
                                            fill: "transparent"; hoverFill: "#12ffffff"; ink: win.textSecondary
                                        }
                                    }
                                    Repeater {
                                        model: win.userCaches.length
                                        ColumnLayout {
                                            required property int index
                                            Layout.fillWidth: true
                                            spacing: 0
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 16
                                                Layout.rightMargin: 16
                                                implicitHeight: 1
                                                color: "#18ffffff"
                                            }
                                            CacheRow {
                                                Layout.fillWidth: true
                                                ui: win
                                                entry: win.userCaches[parent.index] || ({ id: "", paths: [], sizeText: "", selected: false })
                                                showPaths: win.showCachePaths
                                                enabled: !win.cacheBusy
                                                onClicked: backend.toggleCleanupItem(entry.id, !entry.selected)
                                            }
                                        }
                                    }
                                }
                            }

                            BentoCard {
                                Layout.fillWidth: true
                                implicitHeight: maintenance.implicitHeight + 20
                                ColumnLayout {
                                    id: maintenance
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 10
                                    spacing: 8
                                    AbstractButton {
                                        id: maintenanceSwitch
                                        objectName: "systemMaintenance"
                                        Layout.fillWidth: true
                                        hoverEnabled: true
                                        padding: 9
                                        text: qsTr("System maintenance")
                                        onClicked: win.showMaintenance = !win.showMaintenance
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        background: Rectangle { radius: 12; color: maintenanceSwitch.hovered || maintenanceSwitch.visualFocus ? "#12ffffff" : "transparent" }
                                        contentItem: RowLayout {
                                            spacing: 12
                                            LineIcon { name: "lock"; ink: win.textSecondary }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                Text { text: qsTr("System maintenance"); color: win.textLight; font.pixelSize: 14; font.weight: Font.DemiBold }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: qsTr("Requires administrator access. Excluded from cache cleanup.")
                                                    color: win.textSecondary
                                                    font.pixelSize: 12
                                                    wrapMode: Text.Wrap
                                                }
                                            }
                                            LineIcon {
                                                name: "down"
                                                rotation: win.showMaintenance ? 180 : 0
                                                Behavior on rotation { NumberAnimation { duration: 150 } }
                                            }
                                        }
                                    }
                                    Repeater {
                                        model: win.showMaintenance ? ["pacman", "journal", "orphans"] : []
                                        RowLayout {
                                            id: maintenanceRow
                                            required property string modelData
                                            readonly property string label: modelData === "orphans" ? qsTr("Orphan Packages") : win.itemTitles[modelData]
                                            readonly property var measured: backend.cleanupItems.find(item => item.id === modelData)
                                            Layout.fillWidth: true
                                            Layout.margins: 8
                                            spacing: 12
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                spacing: 4
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: maintenanceRow.label + (maintenanceRow.measured ? "  ·  " + maintenanceRow.measured.sizeText : "")
                                                    color: win.textLight; font.pixelSize: 13; font.weight: Font.DemiBold; wrapMode: Text.Wrap
                                                }
                                                Text {
                                                    Layout.fillWidth: true
                                                    text: win.maintenanceEffects[maintenanceRow.modelData]
                                                    wrapMode: Text.Wrap; color: win.textSecondary; font.pixelSize: 12
                                                }
                                            }
                                            PillButton {
                                                enabled: !win.cacheBusy
                                                caption: qsTr("Review")
                                                fill: win.cardDarkRaised; hoverFill: "#41444e"; ink: win.textLight
                                                onClicked: {
                                                    win.pendingMaintId = maintenanceRow.modelData
                                                    win.pendingMaintLabel = maintenanceRow.label
                                                    maintConfirmDialog.open()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== DUPLICATES LIST ====================
                        ColumnLayout {
                            visible: win.currentPage === "duplicates"
                            Layout.fillWidth: true; spacing: 14

                            BentoCard {
                                visible: backend.duplicateGroupCount === 0
                                Layout.fillWidth: true; implicitHeight: 136
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 48, 460)
                                    spacing: 8
                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 38; height: 38; radius: 19
                                        color: win.cardDarkRaised; border.color: win.lineStrong; border.width: 1
                                        Text { anchors.centerIn: parent; text: "󰆏"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15; color: win.ice }
                                    }
                                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: backend.scanningDuplicates ? qsTr("Hashing candidate files...") : qsTr("No duplicate groups found yet."); color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium }
                                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: qsTr("SHA-256 content matching inside ~/Downloads for files ≥ 1 MB."); color: win.textDim; font.pixelSize: 11 }
                                }
                            }

                            ResultCard {
                                objectName: "duplicateResults"
                                rows: win.currentPage === "duplicates" ? backend.duplicateRows : []
                                rowDelegate: Rectangle {
                                    id: dupRow
                                    required property var modelData
                                    readonly property bool isHeader: !!modelData.hash
                                    width: ListView.view.width
                                    height: ListView.view.rowHeight
                                    color: isHeader ? win.cardInset : "transparent"
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 16
                                        anchors.rightMargin: 16
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                Layout.fillWidth: true
                                                text: dupRow.isHeader
                                                    ? qsTr("%1 each · save %2").arg(dupRow.modelData.sizeText).arg(dupRow.modelData.savingsText)
                                                    : dupRow.modelData.name
                                                elide: Text.ElideRight
                                                color: win.textLight
                                                font.pixelSize: 13
                                                font.weight: dupRow.isHeader ? Font.DemiBold : Font.Medium
                                            }
                                            Text {
                                                visible: !dupRow.isHeader
                                                Layout.fillWidth: true
                                                text: dupRow.modelData.folder || ""
                                                elide: Text.ElideMiddle
                                                color: win.textDim
                                                font.pixelSize: 11
                                            }
                                        }
                                        Text {
                                            visible: dupRow.isHeader
                                            text: dupRow.modelData.hash || ""
                                            color: win.textSecondary
                                            font.family: Qt.application.font.family
                                            font.pixelSize: 11
                                        }
                                        GhostActionBtn {
                                            visible: !dupRow.isHeader
                                            caption: qsTr("Open Folder")
                                            onClicked: backend.revealFile(dupRow.modelData.path)
                                        }
                                        GhostActionBtn {
                                            visible: !dupRow.isHeader
                                            caption: qsTr("Trash")
                                            destructive: true
                                            onClicked: {
                                                win.pendingTrashPath = dupRow.modelData.path
                                                win.pendingTrashName = dupRow.modelData.name
                                                win.pendingTrashIsDup = true
                                                trashConfirmDialog.open()
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ==================== LARGE FILES LIST ====================
                        ColumnLayout {
                            visible: win.currentPage === "files"
                            Layout.fillWidth: true; spacing: 14

                            BentoCard {
                                visible: backend.largeFiles.length === 0
                                Layout.fillWidth: true; implicitHeight: 136
                                ColumnLayout {
                                    anchors.centerIn: parent
                                    width: Math.min(parent.width - 48, 460)
                                    spacing: 8
                                    Rectangle {
                                        Layout.alignment: Qt.AlignHCenter
                                        width: 38; height: 38; radius: 19
                                        color: win.cardDarkRaised; border.color: win.lineStrong; border.width: 1
                                        Text { anchors.centerIn: parent; text: "󰋊"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 15; color: win.amber }
                                    }
                                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: backend.scanningFiles ? qsTr("Searching for large files...") : qsTr("No large files listed. Click Scan Files to start."); color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium }
                                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: qsTr("Recursively scans your home directory and ranks the largest files."); color: win.textDim; font.pixelSize: 11 }
                                }
                            }

                            ResultCard {
                                objectName: "filesResults"
                                rows: win.currentPage === "files" ? backend.largeFiles : []
                                rowDelegate: Rectangle {
                                    id: fileRow; required property var modelData; required property int index
                                    width: ListView.view.width; height: ListView.view.rowHeight
                                    color: fileRowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
                                    MouseArea { id: fileRowMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { text: fileRow.modelData.name; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text { text: fileRow.modelData.folder; color: win.textDim; font.pixelSize: 11; elide: Text.ElideMiddle; Layout.fillWidth: true }
                                        }
                                        DataChip {
                                            label: fileRow.modelData.sizeText
                                            ink: win.amber
                                            bg: Qt.rgba(229/255, 169/255, 82/255, 0.12)
                                            stroke: Qt.rgba(229/255, 169/255, 82/255, 0.28)
                                        }
                                        GhostActionBtn { caption: qsTr("Open Folder"); onClicked: backend.revealFile(fileRow.modelData.path) }
                                        GhostActionBtn { caption: qsTr("Trash"); destructive: true; onClicked: { win.pendingTrashPath = fileRow.modelData.path; win.pendingTrashName = fileRow.modelData.name; win.pendingTrashIsDup = false; trashConfirmDialog.open() } }
                                    }
                                    Rectangle { visible: fileRow.index < fileRow.ListView.view.count - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                }
                            }
                        }

                        // ==================== UNINSTALLER LIST (macOS Search Pill) ====================
                        ColumnLayout {
                            visible: win.currentPage === "apps"
                            Layout.fillWidth: true; spacing: 12

                            MacSegmentedControl {
                                objectName: "appProtection"
                                labels: [qsTr("Standalone apps") + "  " + win.ordinaryCount, qsTr("Protected") + "  " + (backend.installedApps.length - win.ordinaryCount)]
                                currentIndex: win.showProtected ? 1 : 0
                                onActivated: index => { win.showProtected = index === 1; win.appSearchQuery = "" }
                            }
                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                color: win.textSecondary
                                font.pixelSize: 13
                                text: win.showProtected
                                    ? qsTr("System components, dependencies and unverified packages are read-only.")
                                    : qsTr("Review the source and removal details before confirming. Personal settings are not cleaned separately.")
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 40
                                radius: 20
                                color: "#111115"
                                border.color: appSearchInput.activeFocus ? win.lineStrong : win.lineDark
                                border.width: 1
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 12
                                    spacing: 8
                                    Text { text: ""; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 12; color: win.textDim }
                                    TextInput {
                                        id: appSearchInput
                                        Layout.fillWidth: true
                                        color: win.textLight
                                        selectionColor: Qt.rgba(104/255, 181/255, 255/255, 0.35)
                                        font.pixelSize: 12
                                        text: win.appSearchQuery
                                        onTextChanged: win.appSearchQuery = text
                                        clip: true
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: qsTr("Search by app name, source or purpose")
                                            color: win.textDim
                                            font.pixelSize: 12
                                            visible: !appSearchInput.text
                                        }
                                    }
                                    Rectangle {
                                        visible: win.appSearchQuery.length > 0
                                        width: 18; height: 18; radius: 9
                                        color: Qt.rgba(1, 1, 1, 0.12)
                                        Text { anchors.centerIn: parent; text: "✕"; color: win.textLight; font.pixelSize: 9 }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.appSearchQuery = "" }
                                    }
                                }
                            }

                            ResultCard {
                                objectName: "appsResults"
                                rows: win.currentPage === "apps" ? win.filteredApps() : []
                                emptyText: qsTr("No matching apps.")
                                rowDelegate: Rectangle {
                                    id: appRow; required property var modelData; required property int index
                                    width: ListView.view.width; height: ListView.view.rowHeight
                                    color: appRowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
                                    MouseArea { id: appRowMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; spacing: 10
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { textFormat: Text.PlainText; text: appRow.modelData.name + (appRow.modelData.residueCount > 0 ? "  · " + qsTr("%1 config/cache dirs").arg(appRow.modelData.residueCount) : ""); color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text { textFormat: Text.PlainText; text: win.appSummary(appRow.modelData); color: win.textSecondary; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                        DataChip {
                                            label: win.appSource(appRow.modelData.source)
                                            ink: win.textSecondary
                                            bg: win.cardDarkRaised
                                            stroke: win.lineDark
                                        }
                                        DataChip {
                                            visible: appRow.modelData.sizeBytes > 0 && appRow.width > 490
                                            label: appRow.modelData.sizeText
                                            ink: win.ice
                                            bg: Qt.rgba(104/255, 181/255, 255/255, 0.12)
                                            stroke: Qt.rgba(104/255, 181/255, 255/255, 0.28)
                                        }
                                        GhostActionBtn {
                                            visible: appRow.modelData.removable
                                            enabled: !win.cacheBusy
                                            caption: appRow.modelData.source === "Shortcut" ? qsTr("Remove shortcut") : qsTr("Uninstall")
                                            destructive: true
                                            onClicked: {
                                                win.pendingApp = appRow.modelData
                                                uninstallConfirmDialog.open()
                                            }
                                        }
                                    }
                                    Rectangle { visible: appRow.index < appRow.ListView.view.count - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                }
                            }
                        }

                        // ==================== STARTUP LIST + BOOT BREAKDOWN ====================
                        ColumnLayout {
                            visible: win.currentPage === "startup"
                            Layout.fillWidth: true; spacing: 14

                            ResultCard {
                                objectName: "startupResults"
                                rows: win.currentPage === "startup" ? backend.startupItems : []
                                emptyText: qsTr("No autostart entries found.")
                                rowDelegate: Rectangle {
                                    id: startRow; required property var modelData; required property int index
                                    width: ListView.view.width; height: ListView.view.rowHeight
                                    color: startRowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
                                    MouseArea { id: startRowMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 12
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 2
                                            Text { text: startRow.modelData.name; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                            Text { text: startRow.modelData.comment || startRow.modelData.exec; color: win.textDim; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                        }
                                        DataChip {
                                            label: startRow.modelData.enabled ? qsTr("Enabled") : qsTr("Disabled")
                                            ink: startRow.modelData.enabled ? win.emerald : win.textDim
                                            bg: startRow.modelData.enabled ? Qt.rgba(52/255, 211/255, 153/255, 0.10) : win.cardDarkRaised
                                            stroke: startRow.modelData.enabled ? Qt.rgba(52/255, 211/255, 153/255, 0.24) : win.lineDark
                                        }
                                        MacSwitch { checked: startRow.modelData.enabled; onToggled: function(val) { backend.setAutostartEnabled(startRow.modelData.path, val) } }
                                    }
                                    Rectangle { visible: startRow.index < startRow.ListView.view.count - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                }
                            }

                            // Boot Breakdown Card
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: bootCardCol.implicitHeight + 28
                                ColumnLayout {
                                    id: bootCardCol; anchors.fill: parent; anchors.margins: 16; spacing: 8
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Boot Breakdown"); color: win.textLight; font.pixelSize: 13; font.weight: Font.DemiBold; Layout.fillWidth: true }
                                        Text { text: qsTr("Scan Scope") + ": " + qsTr("%1 items").arg(backend.startupItems.length); color: win.textDim; font.pixelSize: 11 }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: backend.bootSummary || qsTr("Unavailable")
                                        color: win.textSecondary
                                        font.family: win.font.family
                                        font.pixelSize: 11
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }
                        }

                        // ==================== PRIVACY LIST + PROTECTION NOTE ====================
                        ColumnLayout {
                            visible: win.currentPage === "privacy"
                            Layout.fillWidth: true; spacing: 14

                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: privCol.implicitHeight
                                ColumnLayout {
                                    id: privCol; anchors.fill: parent; spacing: 0
                                    Text { visible: backend.privacyItems.length === 0; padding: 26; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("No privacy traces detected."); color: win.textDim; font.pixelSize: 12 }
                                    Repeater {
                                        model: backend.privacyItems
                                        Rectangle {
                                            id: privRow; required property var modelData; required property int index
                                            readonly property string displayName: win.itemTitles[modelData.id] || modelData.name
                                            Layout.fillWidth: true; implicitHeight: Math.max(68, privInfo.implicitHeight + 22)
                                            color: privRowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
                                            MouseArea { id: privRowMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 10
                                                ColumnLayout {
                                                    id: privInfo
                                                    Layout.fillWidth: true; spacing: 3
                                                    Text { text: privRow.displayName; color: win.textLight; font.pixelSize: 13; font.weight: Font.Medium; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: win.privacyEffects[privRow.modelData.id] || privRow.modelData.description; color: privRow.modelData.id === "trash" ? "#ffc17c" : win.textSecondary; font.pixelSize: 12; wrapMode: Text.Wrap; Layout.fillWidth: true }
                                                }
                                                DataChip {
                                                    label: privRow.modelData.sizeText
                                                    ink: win.ice
                                                    bg: Qt.rgba(104/255, 181/255, 255/255, 0.12)
                                                    stroke: Qt.rgba(104/255, 181/255, 255/255, 0.28)
                                                }
                                                GhostActionBtn { visible: privRow.modelData.cleanable; caption: qsTr("Clean"); destructive: true; onClicked: { win.pendingPrivacyId = privRow.modelData.id; win.pendingPrivacyName = privRow.displayName; privacyConfirmDialog.open() } }
                                            }
                                            Rectangle { visible: privRow.index < backend.privacyItems.length - 1; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 16; anchors.rightMargin: 16; height: 1; color: win.lineDark }
                                        }
                                    }
                                }
                            }

                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: privNoteCol.implicitHeight + 28
                                RowLayout {
                                    id: privNoteCol; anchors.fill: parent; anchors.margins: 16; spacing: 12
                                    Rectangle {
                                        width: 34; height: 34; radius: 17
                                        color: win.cardDarkRaised; border.color: win.lineStrong; border.width: 1
                                        Text { anchors.centerIn: parent; text: "󰒃"; font.family: "JetBrainsMono Nerd Font"; font.pixelSize: 14; color: win.ice }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 2
                                        Text { text: qsTr("Privacy Protection"); color: win.textLight; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Text { text: qsTr("Local traces stay on your machine. Shell history is read-only for safety."); color: win.textDim; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                                    }
                                    GhostActionBtn { caption: qsTr("Clear"); onClicked: win.reviewClipboard() }
                                }
                            }
                        }

                        // ==================== HEALTH LIST ====================
                        ColumnLayout {
                            visible: win.currentPage === "health"
                            Layout.fillWidth: true; spacing: 14
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: sysCol.implicitHeight + 34
                                ColumnLayout {
                                    id: sysCol; anchors.fill: parent; anchors.margins: 18; spacing: 10
                                    Text { text: qsTr("System Status"); color: win.textLight; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Processor"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: (backend.cpuModel || "—") + "  · " + backend.cpuTempText; color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 620 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("GPU & VRAM"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: (backend.gpuSummary || "—") + "  (" + (backend.gpuVramSummary || "—") + ")"; color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 620 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Kernel"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.kernelVersion || "—"; color: win.textLight; font.pixelSize: 12 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Load Average"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.loadSummary || "—"; color: win.textLight; font.pixelSize: 12 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Swap Usage"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.swapSummary || "—"; color: win.textLight; font.pixelSize: 12 } }
                                    RowLayout { Layout.fillWidth: true; Text { text: qsTr("Boot Time"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true } Text { text: backend.bootSummary || qsTr("Unavailable"); color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 620 } }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: qsTr("Failed Services"); color: win.textDim; font.pixelSize: 12; Layout.fillWidth: true }
                                        Text { text: backend.failedUnits.length === 0 ? qsTr("None") : backend.failedUnits.join(", "); color: backend.failedUnits.length === 0 ? win.emerald : win.rose; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight; Layout.maximumWidth: win.compactMode ? 180 : 620 }
                                    }
                                }
                            }

                            // Mounted Disk Partitions
                            BentoCard {
                                visible: backend.diskPartitions.length > 0
                                Layout.fillWidth: true; implicitHeight: diskPartCol.implicitHeight + 32
                                ColumnLayout {
                                    id: diskPartCol; anchors.fill: parent; anchors.margins: 18; spacing: 10
                                    Text { text: qsTr("Storage Volumes"); color: win.textLight; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    Repeater {
                                        model: win.currentPage === "health" ? backend.diskPartitions : []
                                        ColumnLayout {
                                            required property var modelData
                                            Layout.fillWidth: true; spacing: 4
                                            RowLayout {
                                                Layout.fillWidth: true; spacing: 8
                                                Text { text: modelData.mount + "  (" + modelData.fs + ")"; color: win.textLight; font.pixelSize: 12; font.weight: Font.Medium; Layout.fillWidth: true }
                                                Text { text: modelData.summary; color: win.textDim; font.pixelSize: 11 }
                                                DataChip { label: Math.round(modelData.usedPercent) + "%"; ink: modelData.usedPercent > 85 ? win.rose : win.ice }
                                            }
                                            SegmentedMeter {
                                                Layout.fillWidth: true; height: 8; barHeight: 8; count: 36
                                                percent: modelData.usedPercent
                                                activeColor: modelData.usedPercent > 85 ? win.rose : win.ice
                                            }
                                        }
                                    }
                                }
                            }

                            // Active Listening Ports
                            BentoCard {
                                visible: backend.listeningPorts.length > 0
                                Layout.fillWidth: true; implicitHeight: portCol.implicitHeight + 30
                                ColumnLayout {
                                    id: portCol; anchors.fill: parent; anchors.margins: 18; spacing: 8
                                    Text { text: qsTr("Listening Ports"); color: win.textLight; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    GridLayout {
                                        Layout.fillWidth: true; columns: win.compactMode ? 1 : 2; columnSpacing: 10; rowSpacing: 6
                                        Repeater {
                                            model: win.currentPage === "health" ? backend.listeningPorts : []
                                            Rectangle {
                                                required property var modelData
                                                Layout.fillWidth: true; implicitHeight: 34; radius: 10
                                                color: win.cardInset; border.color: win.lineDark; border.width: 1
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; spacing: 8
                                                    DataChip { label: modelData.proto; ink: win.emerald }
                                                    Text { text: modelData.address; color: win.textLight; font.family: Qt.application.font.family; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: modelData.process; color: win.textDim; font.pixelSize: 11; elide: Text.ElideRight }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            BentoCard {
                                Layout.fillWidth: true; implicitHeight: procCol.implicitHeight + 32
                                ColumnLayout {
                                    id: procCol; anchors.fill: parent; anchors.topMargin: 16; anchors.bottomMargin: 16; spacing: 0
                                    Text { leftPadding: 18; bottomPadding: 10; text: qsTr("Top Memory Processes"); color: win.textLight; font.pixelSize: 15; font.weight: Font.DemiBold }
                                    Repeater {
                                        model: win.currentPage === "health" ? backend.topProcesses : []
                                        Rectangle {
                                            id: procRow; required property var modelData; required property int index
                                            Layout.fillWidth: true; implicitHeight: 46
                                            color: procRowMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.03) : "transparent"
                                            MouseArea { id: procRowMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 14; spacing: 10
                                                Text { Layout.fillWidth: true; text: procRow.modelData.name + "  (" + procRow.modelData.pid + ")"; color: win.textLight; font.pixelSize: 12; elide: Text.ElideRight }
                                                Text { visible: !win.compactMode; text: procRow.modelData.cpu.toFixed(1) + "% CPU"; color: win.textDim; font.pixelSize: 11 }
                                                DataChip {
                                                    label: procRow.modelData.rssText
                                                    ink: win.ice
                                                    bg: Qt.rgba(104/255, 181/255, 255/255, 0.12)
                                                    stroke: Qt.rgba(104/255, 181/255, 255/255, 0.28)
                                                }
                                                GhostActionBtn { caption: qsTr("Stop"); destructive: true; onClicked: { win.pendingKillPid = procRow.modelData.pid; win.pendingKillName = procRow.modelData.name; killConfirmDialog.open() } }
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

            BentoCard {
                id: cleanupBar
                visible: win.cleanupPage && win.userCaches.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: win.compactMode ? 14 : 26
                Layout.rightMargin: Layout.leftMargin
                Layout.bottomMargin: 16
                implicitHeight: footerGrid.implicitHeight + 24
                objectName: "cleanupBar"
                GridLayout {
                    id: footerGrid
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: win.width < 560 ? 12 : 16
                    readonly property bool tight: width < 525
                    columns: 2
                    columnSpacing: 8
                    GridLayout {
                        columns: footerGrid.tight ? 1 : 4
                        rowSpacing: 0
                        columnSpacing: 10
                        Layout.fillWidth: true
                        LineIcon {
                            visible: !footerGrid.tight
                            name: win.recommendsOnly ? "shield" : win.chosenCaches.length ? "alert" : "folder"
                            ink: win.recommendsOnly ? win.emerald : win.chosenCaches.length ? win.amber : win.textSecondary
                        }
                        Text {
                            text: qsTr("%1 selected").arg(win.chosenCaches.length)
                            font.pixelSize: 13; color: win.textSecondary
                        }
                        Rectangle { visible: !footerGrid.tight; implicitWidth: 1; implicitHeight: 15; color: win.lineStrong }
                        Text {
                            text: win.chosenSize
                            color: win.textLight; font.pixelSize: footerGrid.tight ? 15 : 18; font.weight: Font.DemiBold
                        }
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: 10
                        PillButton {
                            objectName: "cacheRecommend"
                            enabled: !win.cacheBusy && (win.chosenCaches.length > 0 || win.hasPreviews)
                            caption: !win.hasPreviews || win.recommendsOnly ? qsTr("Deselect all") : qsTr("Low impact only")
                            fill: "transparent"; hoverFill: "#16ffffff"; ink: win.textSecondary; strokeColor: win.lineDark
                            onClicked: backend.selectLowImpactOnly(win.hasPreviews && !win.recommendsOnly)
                        }
                        PillButton {
                            objectName: "cacheReview"
                            enabled: !win.cacheBusy && win.chosenCaches.length > 0
                            caption: backend.cleaning ? qsTr("Cleaning...") : qsTr("Review cleanup")
                            fill: win.recommendsOnly ? "#75e7bc" : win.titanium
                            hoverFill: win.recommendsOnly ? "#9af7d4" : win.titaniumHover
                            onClicked: cleanConfirmDialog.open()
                        }
                    }
                }
            }
        }

        // Floating toast pill
        Rectangle {
            visible: backend.statusText.length > 0 && (!win.cleanupPage || backend.statusIsError)
            anchors.horizontalCenter: pageBackground.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: cleanupBar.visible ? cleanupBar.height + 34 : 22
            implicitWidth: Math.min(pageBackground.width - 36, toastLabel.implicitWidth + 36)
            implicitHeight: Math.max(36, toastLabel.implicitHeight + 18)
            radius: 18
            color: backend.statusIsError ? "#692a35" : win.titanium
            Text {
                id: toastLabel; textFormat: Text.PlainText; anchors.centerIn: parent; width: parent.width - 32; horizontalAlignment: Text.AlignHCenter; text: backend.statusText
                color: backend.statusIsError ? "#ffffff" : win.textDark
                font.pixelSize: 12; font.weight: Font.Medium; wrapMode: Text.Wrap
            }
        }
    }

    component ConfirmationDialog: Dialog {
        id: confirmation
        anchors.centerIn: Overlay.overlay
        modal: true
        implicitWidth: Math.min(424, win.width - 32)
        standardButtons: Dialog.Cancel | Dialog.Ok
        required property string message
        property string actionLabel: qsTr("OK")
        contentItem: Text {
            text: confirmation.message
            textFormat: Text.PlainText
            color: win.textLight
            font.pixelSize: 13
            wrapMode: Text.Wrap
        }
        onAboutToShow: {
            standardButton(Dialog.Cancel).text = qsTr("Cancel")
            standardButton(Dialog.Ok).text = actionLabel
        }
    }
    Popup {
        id: cleanConfirmDialog
        objectName: "cleanupReview"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape
        padding: win.width < 560 ? 16 : 24
        width: Math.min(640, win.width - 32)
        height: Math.min(win.height - 36, reviewLayout.implicitHeight + topPadding + bottomPadding)
        Overlay.modal: ModalBackdrop {}
        background: BentoCard { radius: 22; border.color: win.lineStrong }
        onAboutToShow: {
            riskConsent.checked = false
            reviewScroll.contentItem.contentY = 0
            backend.setReviewingCleanup(true)
        }
        onClosed: backend.setReviewingCleanup(false)
        onOpened: reviewBack.forceActiveFocus()
        contentItem: ColumnLayout {
            id: reviewLayout
            spacing: 16
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Review cleanup")
                    color: win.textLight; font.pixelSize: 21; font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }
                Text { text: win.chosenSize; font.pixelSize: 21; font.weight: Font.DemiBold; color: win.textLight }
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("Only the items below will be permanently removed. They will not go to Trash.")
                wrapMode: Text.Wrap; color: "#ffd297"; font.pixelSize: 13
            }
            ScrollView {
                id: reviewScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 60
                Layout.preferredHeight: reviewItems.implicitHeight
                contentWidth: availableWidth
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                background: Rectangle { radius: 14; color: "#42000000" }
                ColumnLayout {
                    id: reviewItems
                    width: reviewScroll.availableWidth
                    spacing: 0
                    Repeater {
                        model: win.chosenCaches
                        CacheRow {
                            required property var modelData
                            Layout.fillWidth: true
                            ui: win
                            entry: modelData
                            review: true
                        }
                    }
                }
            }
            CheckBox {
                id: riskConsent
                objectName: "riskConsent"
                visible: win.keepSelected
                Layout.fillWidth: true
                text: qsTr("I also want to delete the items marked “Keep if unsure”.")
                Material.accent: win.amber
                contentItem: Text {
                    leftPadding: riskConsent.indicator.width + 8
                    text: riskConsent.text
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap
                    font.pixelSize: 13
                    color: "#ffd297"
                }
            }
            RowLayout {
                Layout.fillWidth: true
                PillButton {
                    id: reviewBack
                    objectName: "cleanupBack"
                    caption: qsTr("Go back")
                    fill: "transparent"; hoverFill: "#16ffffff"; ink: win.textLight; strokeColor: win.lineStrong
                    onClicked: cleanConfirmDialog.close()
                }
                Item { Layout.fillWidth: true }
                PillButton {
                    objectName: "confirmCleanup"
                    caption: qsTr("Delete permanently")
                    fill: "#ff98a5"; hoverFill: "#ffadb6"
                    enabled: !win.cacheBusy && win.chosenCaches.length > 0 && (!win.keepSelected || riskConsent.checked)
                    onClicked: {
                        cleanConfirmDialog.close()
                        backend.setReviewingCleanup(false)
                        backend.cleanSelected(riskConsent.checked)
                    }
                }
            }
        }
    }

    ConfirmationDialog {
        id: trashConfirmDialog
        title: qsTr("Move to Trash")
        message: qsTr("Move \"%1\" to Trash?").arg(win.pendingTrashName)
        onAccepted: {
            if (win.pendingTrashPath.length > 0) {
                if (win.pendingTrashIsDup) backend.trashDuplicate(win.pendingTrashPath)
                else backend.trashFile(win.pendingTrashPath)
            }
            win.pendingTrashPath = ""; win.pendingTrashName = ""; win.pendingTrashIsDup = false
        }
    }
    ConfirmationDialog {
        id: privacyConfirmDialog
        title: qsTr("Clean Privacy Trace")
        message: qsTr("Clean \"%1\"?").arg(win.pendingPrivacyName) + "\n\n" + (win.privacyEffects[win.pendingPrivacyId] || "")
        actionLabel: win.pendingPrivacyId === "trash" ? qsTr("Delete permanently") : qsTr("Clear")
        onAccepted: {
            if (win.pendingPrivacyId === "clipboard") backend.clearClipboard()
            else if (win.pendingPrivacyId.length > 0) backend.cleanPrivacyItem(win.pendingPrivacyId)
            win.pendingPrivacyId = ""; win.pendingPrivacyName = ""
        }
    }
    ConfirmationDialog {
        id: killConfirmDialog
        title: qsTr("Stop Process")
        message: qsTr("Send SIGTERM to %1 (%2)?").arg(win.pendingKillName).arg(win.pendingKillPid)
        onAccepted: {
            if (win.pendingKillPid > 1) backend.terminateProcess(win.pendingKillPid, win.pendingKillName)
            win.pendingKillPid = -1; win.pendingKillName = ""
        }
    }
    ConfirmationDialog {
        id: maintConfirmDialog
        title: qsTr("Run Maintenance")
        actionLabel: qsTr("Run")
        message: qsTr("Run \"%1\" with administrator privileges?").arg(win.pendingMaintLabel)
                 + "\n\n" + (win.maintenanceEffects[win.pendingMaintId] || "")
        onAccepted: {
            if (win.pendingMaintId.length > 0) backend.runMaintenance(win.pendingMaintId, win.pendingMaintLabel)
            win.pendingMaintId = ""; win.pendingMaintLabel = ""
        }
    }
    ConfirmationDialog {
        id: uninstallConfirmDialog
        implicitHeight: Math.min(win.height - 48, Math.max(232, reviewText.implicitHeight + 162))
        implicitWidth: Math.min(550, win.width - 32)
        title: qsTr("Review removal")
        actionLabel: win.pendingApp.source === "pacman" ? qsTr("Uninstall") : qsTr("Move to Trash")
        message: win.removalMessage(win.pendingApp)
        contentItem: ScrollView {
            clip: true
            contentWidth: availableWidth
            Text {
                id: reviewText
                width: Math.max(100, uninstallConfirmDialog.implicitWidth - 60)
                text: uninstallConfirmDialog.message
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: win.textLight
                font.pixelSize: 13
            }
        }
        onAccepted: if (win.pendingApp.id) backend.uninstallPackage(win.pendingApp.id)
        onClosed: win.pendingApp = ({})
    }

    // Created by the overlay only while a modal is open. Capture the page
    // alone, so the dialog, including text and controls, stays sharp.
    component ModalBackdrop: Item {
        id: backdrop
        readonly property bool accelerated: GraphicsInfo.api !== GraphicsInfo.Software
        ShaderEffectSource {
            id: pageTexture
            sourceItem: backdrop.accelerated ? rootCanvas : null
            textureSize: Qt.size(Math.max(1, Math.ceil(backdrop.width / 3)),
                                 Math.max(1, Math.ceil(backdrop.height / 3)))
            visible: false
            smooth: true
            mipmap: true
        }
        ShaderEffect {
            anchors.fill: parent
            visible: backdrop.accelerated
            property var source: pageTexture
            property size viewport: Qt.size(width, height)
            fragmentShader: "qrc:/modal.frag.qsb"
        }
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha("#0b0c0e", backdrop.accelerated ? 0.58 : 0.96)
        }
    }

    Popup {
        id: settingsPopup
        objectName: "settings"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: win.width < 560 ? 16 : 24
        width: Math.min(540, win.width - 36)
        height: Math.min(win.height - 32, settingsColumn.implicitHeight + topPadding + bottomPadding)
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: ModalBackdrop { objectName: "settingsBackdrop" }
        background: BentoCard { border.color: win.lineStrong }
        contentItem: ScrollView {
            id: settingsScroll
            contentWidth: availableWidth
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                id: settingsColumn
                width: settingsScroll.availableWidth
                LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
                LayoutMirroring.childrenInherit: true
                spacing: 16

                RowLayout {
                    Layout.fillWidth: true
                    Text { text: qsTr("Settings"); color: win.textLight; font.pixelSize: 18; font.weight: Font.DemiBold; Layout.fillWidth: true }
                    GhostActionBtn { caption: qsTr("Close"); onClicked: settingsPopup.close() }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        objectName: "languageLabel"
                        text: qsTr("Language")
                        color: win.textLight
                        font.pixelSize: 13
                        font.weight: Font.Medium
                        Layout.fillWidth: true
                    }
                    MacSegmentedControl {
                        objectName: "languageChoice"
                        labels: [qsTr("System"), "简体中文", "English"]
                        readonly property var codes: ["", "zh-CN", "en"]
                        currentIndex: codes.indexOf(backend.uiLanguage)
                        onActivated: idx => backend.uiLanguage = codes[idx]
                    }
                }

                // The modal blurs the page, so preview the texture here at its real scale.
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 20
                    Graphite {
                        id: preview
                        objectName: "grainPreview"
                        Layout.preferredWidth: Math.min(144, settingsColumn.width * .30)
                        Layout.fillHeight: true
                        radius: 18
                        border.color: win.lineDark
                        // Clip just this small sample, including on software renderers.
                        // Slider changes only adjust opacity, never repaint the canvas.
                        Canvas {
                            anchors.fill: parent
                            anchors.margins: 1
                            opacity: win.grainOpacity
                            Component.onCompleted: loadImage(win.grainTile)
                            onImageLoaded: requestPaint()
                            onPaint: {
                                if (!isImageLoaded(win.grainTile)) return
                                const ctx = getContext("2d")
                                ctx.reset()
                                ctx.roundedRect(0, 0, width, height, preview.radius - 1, preview.radius - 1)
                                ctx.clip()
                                ctx.drawImage(win.grainTile, 0, 0)
                            }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width - 32
                            height: Math.min(width, 86)
                            radius: 15
                            color: Qt.alpha("#17191e", backend.glassOpacity)
                            border.color: win.lineDark
                            Image {
                                anchors.centerIn: parent
                                source: "qrc:/sweep.svg"
                                width: 32; height: 32
                                mipmap: true
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            Text { id: grainLabel; text: qsTr("Sidebar grain"); color: win.textLight; font.pixelSize: 13; Layout.fillWidth: true }
                            Text { text: Math.round(backend.grainStrength * 100) + "%"; color: win.textSecondary; font.pixelSize: 12 }
                        }
                        Slider {
                            objectName: "grainSlider"
                            Accessible.name: grainLabel.text
                            Layout.fillWidth: true
                            from: 0; to: 1; stepSize: 0.01
                            value: backend.grainStrength
                            onMoved: backend.grainStrength = value
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { id: glassLabel; text: qsTr("Sidebar opacity"); color: win.textLight; font.pixelSize: 13; Layout.fillWidth: true }
                            Text { text: Math.round(backend.glassOpacity * 100) + "%"; color: win.textSecondary; font.pixelSize: 12 }
                        }
                        Slider {
                            objectName: "glassSlider"
                            Accessible.name: glassLabel.text
                            Layout.fillWidth: true
                            from: 0.28; to: 0.85; stepSize: 0.01
                            value: backend.glassOpacity
                            onMoved: backend.glassOpacity = value
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true; spacing: 10
                    GridLayout {
                        Layout.fillWidth: true
                        columns: settingsColumn.width < 390 ? 1 : 2
                        Text { text: qsTr("Auto-Scan Frequency"); color: win.textLight; font.pixelSize: 13; Layout.fillWidth: true }
                        MacSegmentedControl {
                            labels: [qsTr("Manual"), "15m", "1h", "6h", "24h"]
                            readonly property var vals: [0, 15, 60, 360, 1440]
                            currentIndex: Math.max(0, vals.indexOf(backend.autoScanMinutes))
                            onActivated: function(idx) { backend.autoScanMinutes = vals[idx] }
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: settingsColumn.width < 390 ? 1 : 2
                        Text { text: qsTr("Monitor Refresh Rate"); color: win.textLight; font.pixelSize: 13; Layout.fillWidth: true }
                        MacSegmentedControl {
                            labels: ["2s", "5s", "10s", "30s"]
                            readonly property var vals: [2, 5, 10, 30]
                            currentIndex: Math.max(0, vals.indexOf(backend.refreshIntervalSec))
                            onActivated: function(idx) { backend.refreshIntervalSec = vals[idx] }
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: helpPopup; objectName: "help"; anchors.centerIn: Overlay.overlay; modal: true; focus: true; padding: 22
        width: Math.min(370, win.width - 36); closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: ModalBackdrop {}
        background: BentoCard { border.color: win.lineStrong }
        contentItem: ColumnLayout {
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
            LayoutMirroring.childrenInherit: true
            spacing: 12
            Text { text: qsTr("Keyboard Shortcuts"); color: win.textLight; font.pixelSize: 15; font.weight: Font.DemiBold }
            Repeater {
                model: [
                    { k: "Space", v: qsTr("Start scan or check for updates") },
                    { k: "Ctrl+B", v: qsTr("Toggle sidebar") },
                    { k: "J / K", v: qsTr("Next / previous section") },
                    { k: "R / Ctrl+R", v: qsTr("Refresh health or check for updates") },
                    { k: "?", v: qsTr("Show or hide the shortcuts") },
                    { k: "Q", v: qsTr("Quit") }
                ]
                RowLayout {
                    required property var modelData; Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: modelData.v; color: win.textDim; font.pixelSize: 12 }
                    Rectangle {
                        implicitWidth: keyTxt.implicitWidth + 14; implicitHeight: 24; radius: 12; color: win.cardDarkRaised
                        Text { id: keyTxt; anchors.centerIn: parent; text: modelData.k; color: win.textLight; font.family: win.font.family; font.pixelSize: 11; font.weight: Font.Medium }
                    }
                }
            }
        }
    }
}
