import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

AbstractButton {
    id: row
    required property var entry
    required property var ui
    property bool review: false
    property bool showPaths: review
    readonly property bool narrow: width < 560
    readonly property color accent: entry.impact === "low" ? "#69e4b7"
        : entry.impact === "network" ? "#94caff" : "#f5c17b"
    readonly property string impactLabel: entry.impact === "low" ? qsTr("Low impact")
        : entry.impact === "network" ? qsTr("Redownload") : qsTr("Keep if unsure")
    readonly property string effect: {
        switch (entry.id) {
        case "thumbnails": return qsTr("Previews rebuild when you browse folders. Original photos stay in place.")
        case "browsers": return qsTr("Close your browser first. Pages may load more slowly next time.")
        case "mise": return qsTr("Mise may need to fetch tool information again. Installed versions stay in place.")
        case "yay": return qsTr("Local edits to build scripts may be lost. Packages may need rebuilding.")
        case "uv": return qsTr("Python environments linked to this cache may stop working.")
        case "dev_tools": return qsTr("Some tools may stop working until you reinstall their runtimes.")
        default: return qsTr("Desktop assets may need to be restored. Keep this if you are unsure.")
        }
    }
    objectName: (review ? "review-" : "cache-") + entry.id
    text: ui.itemTitles[entry.id] || entry.id
    Accessible.role: review ? Accessible.StaticText : Accessible.CheckBox
    Accessible.name: text + ", " + impactLabel + ", " + entry.sizeText
    Accessible.description: effect
    Accessible.checked: entry.selected
    focusPolicy: review ? Qt.NoFocus : Qt.StrongFocus
    hoverEnabled: !review
    leftPadding: narrow ? 12 : 20
    rightPadding: leftPadding
    topPadding: review ? 14 : 11
    bottomPadding: topPadding
    implicitHeight: Math.max(62, contentItem.implicitHeight + topPadding + bottomPadding)
    background: Rectangle {
        color: row.review ? "transparent" : row.entry.selected
            ? Qt.rgba(row.accent.r, row.accent.g, row.accent.b, row.hovered ? 0.14 : 0.09) : row.hovered ? "#0cffffff" : "transparent"
        border.color: row.visualFocus ? row.ui.ice : "transparent"
        Behavior on color { ColorAnimation { duration: 110 } }
    }
    contentItem: RowLayout {
        spacing: row.narrow ? 10 : 15
        Rectangle {
            visible: !row.review
            implicitWidth: 19
            implicitHeight: 19
            radius: 6
            color: row.entry.selected ? row.accent : "#36101318"
            border.color: row.entry.selected ? row.accent : row.hovered ? row.ui.textLight : "#88abb1bf"
            LineIcon { anchors.fill: parent; anchors.margins: 1; visible: row.entry.selected; name: "check"; ink: "#101717" }
        }
        LineIcon {
            visible: !row.narrow && !row.review
            name: row.entry.id
            ink: row.entry.selected ? row.accent : row.ui.textSecondary
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: row.text
                    color: row.ui.textLight
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    Layout.fillWidth: row.narrow
                    Layout.minimumWidth: 0
                    wrapMode: Text.Wrap
                }
                Text {
                    visible: row.narrow
                    text: row.entry.sizeText
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: row.ui.textLight
                }
            }
            Text {
                visible: row.narrow
                text: row.impactLabel
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: row.accent
            }
            Text {
                Layout.fillWidth: true
                text: row.effect
                color: row.ui.textSecondary
                font.pixelSize: 12
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: row.showPaths
                textFormat: Text.PlainText
                text: (row.entry.displayPaths || []).join("\n")
                color: row.ui.textSecondary
                font.family: Qt.application.font.family
                font.pixelSize: 11
                wrapMode: Text.WrapAnywhere
            }
        }
        Rectangle {
            visible: !row.narrow
            implicitWidth: badge.implicitWidth + 22
            implicitHeight: 25
            radius: 12
            color: Qt.rgba(row.accent.r, row.accent.g, row.accent.b, 0.10)
            Text {
                id: badge
                anchors.centerIn: parent
                text: row.impactLabel
                color: row.accent
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }
        Text {
            visible: !row.narrow
            Layout.preferredWidth: 85
            horizontalAlignment: Text.AlignRight
            text: row.entry.sizeText
            font.pixelSize: 14
            font.weight: Font.DemiBold
            color: row.ui.textLight
        }
    }
    HoverHandler { enabled: !row.review; cursorShape: Qt.PointingHandCursor }
}
