import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: shop
    spacing: 16
    readonly property var store: backend.store
    readonly property var categories: [
        { key: "all", title: qsTr("All") },
        { key: "featured", title: qsTr("Featured") },
        { key: "creative", title: qsTr("Creative") },
        { key: "media", title: qsTr("Media") },
        { key: "office", title: qsTr("Productivity") },
        { key: "internet", title: qsTr("Internet") },
        { key: "games", title: qsTr("Games") },
        { key: "science", title: qsTr("Science & Education") },
        { key: "dev", title: qsTr("Development") },
        { key: "security", title: qsTr("Security") },
        { key: "desktop", title: qsTr("Desktop") },
        { key: "system", title: qsTr("System & Drivers") },
        { key: "server", title: qsTr("Servers & Data") },
        { key: "fonts", title: qsTr("Fonts") },
        { key: "language", title: qsTr("Languages & Input") },
        { key: "libraries", title: qsTr("Libraries") },
        { key: "python", title: qsTr("Python") },
        { key: "modules", title: qsTr("Language Modules") },
        { key: "utilities", title: qsTr("Utilities") }
    ]
    readonly property string categoryKey: categories[category].key
    readonly property var counts: store.categoryCounts
    readonly property var featured: {
        const count = store.count
        return store.search("", Object.keys(picks))
    }
    function categoryCount(key) {
        return key === "all" ? store.count : key === "featured" ? featured.length : counts[key] || 0
    }
    // Display metadata only. Versions, availability and installation state
    // always come from pacman's current local catalog.
    readonly property var picks: ({
        "firefox": ["Firefox", "", "#ff956a", qsTr("Browse the web privately")],
        "blender": ["Blender", "󰂫", "#ffb45d", qsTr("Model, animate and render in 3D")],
        "code": ["Code - OSS", "󰨞", "#7abaff", qsTr("Write and debug code")],
        "krita": ["Krita", "󰏘", "#d79aff", qsTr("Paint and illustrate digitally")],
        "obs-studio": ["OBS Studio", "󰕧", "#bac9ef", qsTr("Record and stream your screen")],
        "keepassxc": ["KeePassXC", "󰌋", "#79dfb3", qsTr("Manage passwords locally")],
        "vlc": ["VLC", "󰕼", "#ffae70", qsTr("Play audio and video")],
        "inkscape": ["Inkscape", "󰈙", "#b7c8fe", qsTr("Design vector graphics")],
        "obsidian": ["Obsidian", "󰎞", "#b59aff", qsTr("Connect your Markdown notes")],
        "gimp": ["GIMP", "󰏘", "#ecbc95", qsTr("Edit and retouch photos")],
        "kdenlive": ["Kdenlive", "󰿎", "#8ad4fe", qsTr("Edit multitrack video")],
        "neovim": ["Neovim", "", "#86daa5", qsTr("Edit text in the terminal")],
        "audacity": ["Audacity", "󰓃", "#8ebaff", qsTr("Record and edit audio")],
        "godot": ["Godot", "󰊴", "#88c7ee", qsTr("Build 2D and 3D games")],
        "libreoffice-fresh": ["LibreOffice", "󰈙", "#86daa5", qsTr("Work with documents and sheets")],
        "thunderbird": ["Thunderbird", "󰇮", "#95bfff", qsTr("Manage mail and calendars")],
        "alacritty": ["Alacritty", "", "#ff997b", qsTr("GPU-accelerated terminal")],
        "darktable": ["Darktable", "󰄀", "#cad7ef", qsTr("Develop RAW photos")]
    })
    property int category: 0
    property var scroll
    readonly property alias categoryList: categoryFlick
    onQueryChanged: scroll?.resetScroll()

    property string query: ""
    readonly property var result: {
        const count = store.count
        if (query || categoryKey === "all") return store.search(query, [])
        if (categoryKey === "featured") return featured
        return store.categoryItems(categoryKey)
    }
    readonly property bool busy: backend.runningCommand || backend.cleaning || backend.scanning || backend.updates.checking || store.loading
    Timer {
        id: debounce; interval: 145
        onTriggered: { shop.query = search.text.trim() }
    }
    component Copy: Text {
        // Recycled cards cycle through thousands of CJK glyphs. Rasterize at
        // display size so glyphs never depend on the distance-field atlas.
        renderType: Text.NativeRendering
        font.family: Qt.application.font.family
        font.pixelSize: 13
        color: "#f2f4f8"
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }
    component Chip: AbstractButton {
        id: chip
        property bool chosen: false
        property bool positive: false
        implicitWidth: Math.max(34, label.implicitWidth + 26)
        implicitHeight: 32
        hoverEnabled: true
        scale: down ? .94 : hovered && enabled ? 1.035 : 1
        Behavior on scale { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
        background: Rectangle {
            radius: height/2
            color: chip.positive ? "#193cd9a1" : chip.chosen ? "#eff3f7" : chip.hovered && chip.enabled ? "#42474f" : "#303238"
            border.color: chip.visualFocus ? "#82cbff" : "#14ffffff"
            Behavior on color { ColorAnimation { duration: 150 } }
        }
        contentItem: Copy {
            id: label
            text: chip.text
            font.pixelSize: 12; font.weight: Font.DemiBold
            color: chip.positive ? "#82e6bc" : chip.chosen ? "#15181e" : chip.enabled ? "#dadfe6" : "#929aa7"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        HoverHandler { cursorShape: chip.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 44
        radius: 15
        color: "#af101115"
        border.color: search.activeFocus ? "#88c1fa" : "#27ffffff"
        Behavior on border.color { ColorAnimation { duration: 180 } }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 7
            spacing: 12
            Copy { text: ""; font.family: "JetBrainsMono Nerd Font"; color: "#b2b7c3" }
            TextInput {
                id: search
                objectName: "storeSearch"
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: TextInput.AlignVCenter
                font.family: Qt.application.font.family
                font.pixelSize: 13
                color: "#f5f6fa"
                clip: true
                selectByMouse: true
                onTextChanged: debounce.restart()
                Keys.onEscapePressed: clear()
                Copy {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !search.text && !search.preeditText
                    text: qsTr("Search all packages by name or description")
                    color: "#979eae"
                }
            }
            Chip { visible: search.text.length > 0; text: "×"; onClicked: search.clear() }
        }
    }
    Item {
        id: tabSlot
        Layout.fillWidth: true
        implicitHeight: Math.min(tabFlow.implicitHeight, Math.max(72, (shop.scroll?.height ?? 600) * .32)) + 16
        z: 4
        readonly property real startY: shop.parent.y + shop.y + y
        Rectangle {
            id: tabs
            objectName: "storeTabs"
            width: parent.width
            height: parent.height
            y: Math.max(0, (shop.scroll?.contentItem.contentY ?? 0) - tabSlot.startY)
            color: "#1d1e20"
            MouseArea { anchors.fill: parent }
            Flickable {
                id: categoryFlick
                anchors.fill: parent
                anchors.margins: 8
                anchors.leftMargin: 0
                clip: true
                contentWidth: width
                contentHeight: tabFlow.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Flow {
                    id: tabFlow
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: shop.categories
                        Chip {
                            required property int index
                            required property var modelData
                            objectName: "storeCategory" + index
                            text: modelData.title + "  " + shop.categoryCount(modelData.key)
                            chosen: !shop.query && shop.category === index
                            onClicked: {
                                const pinned = tabs.y > 0
                                search.clear()
                                shop.query = ""
                                shop.category = index
                                shop.scroll.resetScroll()
                                if (pinned) shop.scroll.contentItem.contentY = tabSlot.startY
                            }
                        }
                    }
                }
            }
            Rectangle { visible: tabs.y > 0; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#24ffffff" }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Copy {
            Layout.fillWidth: true
            font.pixelSize: 17; font.weight: Font.DemiBold
            text: shop.query ? qsTr("%1 results").arg(shop.result.length) : shop.categories[shop.category].title + "  ·  " + shop.result.length
        }
    }
    Copy {
        Layout.fillWidth: true
        visible: shop.result.length === 0
        text: shop.store.loading ? qsTr("Loading…") : !shop.store.count ? qsTr("Cannot read the pacman catalog. Check your repositories and refresh.") : qsTr("No matching packages")
        color: "#bcc2cd"
        wrapMode: Text.WordWrap
    }
    // Keep the outer ScrollView as the only scroll surface. Reserve the
    // entire grid height but populate just the viewport plus two rows each way.
    Item {
        id: grid
        objectName: "storeGrid"
        Layout.fillWidth: true
        readonly property int columns: shop.width >= 810 ? 3 : shop.width >= 530 ? 2 : 1
        readonly property int stride: 160
        readonly property int total: shop.result.length
        readonly property int rows: Math.ceil(total / columns)
        implicitHeight: Math.max(0, rows * stride - 12)
        readonly property real viewportTop: (shop.scroll?.contentItem.contentY ?? 0) - shop.parent.y - shop.y - y
        readonly property int first: Math.max(0, Math.floor(viewportTop / stride) - 2) * columns
        readonly property int capacity: (Math.ceil((shop.scroll?.height ?? 0) / stride) + 5) * columns
        Repeater {
            model: Math.max(0, Math.min(grid.capacity, shop.result.length - grid.first))
            delegate: Rectangle {
                id: card
                readonly property bool chinese: translator.language.startsWith("zh")
                readonly property string summary: info ? info[3] :
                    chinese && modelData.zh ? modelData.zh : modelData.description || ""
                required property int index
                readonly property int positionIndex: grid.first + index
                readonly property var modelData: {
                    const count = shop.store.count
                    const name = shop.result[positionIndex]
                    return name ? shop.store.details(name) : ({})
                }
                width: (grid.width + 12) / grid.columns - 12
                height: grid.stride - 12
                x: (positionIndex % grid.columns) * (width + 12)
                y: Math.floor(positionIndex / grid.columns) * grid.stride
                readonly property var info: shop.picks[modelData.name]
                readonly property color accent: info ? info[2] : "#9ec6ff"
                readonly property bool installing: shop.store.installing === modelData.name
                radius: 18
                color: hover.hovered ? "#34373d" : "#292c31"
                border.color: hover.hovered || installing ? Qt.alpha(accent, .55) : "#21ffffff"
                Behavior on color { ColorAnimation { duration: 190 } }
                Behavior on border.color { ColorAnimation { duration: 190 } }
                HoverHandler { id: hover }
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 15; spacing: 9
                    RowLayout {
                        Layout.fillWidth: true; spacing: 12
                        Rectangle {
                            width: 42; height: 42; radius: 13
                            color: Qt.alpha(card.accent,.13)
                            border.color: Qt.alpha(card.accent,.22)
                            scale: hover.hovered ? 1.07 : 1
                            Behavior on scale { NumberAnimation { duration: 235; easing.type: Easing.OutCubic } }
                            Copy {
                                anchors.centerIn: parent
                                text: card.info ? card.info[1] : "󰏖"
                                font.family: "JetBrainsMono Nerd Font"
                                font.pixelSize: 23; color: card.accent
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Copy {
                                Layout.fillWidth: true
                                font.pixelSize: 15; font.weight: Font.DemiBold
                                text: card.info ? card.info[0] : card.modelData.name
                            }
                            Copy {
                                Layout.fillWidth: true; font.pixelSize: 11; color: "#a2aaba"
                                text: card.modelData.repo + "/" + card.modelData.name
                            }
                        }
                    }
                    Copy {
                        Layout.fillWidth: true; Layout.fillHeight: true
                        font.pixelSize: 12; color: "#c6cbd4"
                        text: card.summary
                        maximumLineCount: 2; wrapMode: Text.WordWrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Copy {
                            Layout.fillWidth: true; color: "#aab1be"; font.pixelSize: 11
                            text: card.modelData.version
                        }
                        Chip {
                            objectName: "install-" + card.modelData.name
                            enabled: !shop.busy && !card.modelData.installed && !debounce.running
                            positive: card.modelData.installed
                            chosen: enabled
                            text: card.installing ? qsTr("Installing…") : positive ? qsTr("Installed") : qsTr("Install")
                            onClicked: backend.installPackage(card.modelData.name)
                        }
                    }
                }
            }
        }
    }
}
