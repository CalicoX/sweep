import QtQuick
import QtQuick.Shapes

// A shared 24-unit grid, independent of installed icon fonts.
Item {
    id: icon
    required property string name
    property color ink: "#c4c7d0"
    implicitWidth: 20
    implicitHeight: 20

    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: Math.min(icon.width, icon.height) / 24
        ShapePath {
            strokeColor: icon.ink
            strokeWidth: 1.8
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            fillColor: "transparent"
            PathSvg {
                path: {
                    switch (icon.name) {
                    case "shield": return "M12 2 L21 5 V11 Q21 18 12 22 Q3 18 3 11 V5 Z M8 12 L11 15 L16 9"
                    case "check": return "M5 12 L10 17 L20 7"
                    case "lock": return "M6 10 H18 Q20 10 20 12 V19 Q20 21 18 21 H6 Q4 21 4 19 V12 Q4 10 6 10 M7 10 V7 A5 5 0 0 1 17 7 V10 M12 14 V17"
                    case "alert": return "M10.2 4 Q12 1 13.8 4 L22 18 Q23 21 20 21 H4 Q1 21 2 18 Z M12 9 V13 M12 17 V17.2"
                    case "folder": return "M3 6 Q3 4 5 4 H10 L13 7 H19 Q21 7 21 9 V18 Q21 20 19 20 H5 Q3 20 3 18 Z M3 10 H21"
                    case "thumbnails": return "M6 3 H18 Q21 3 21 6 V18 Q21 21 18 21 H6 Q3 21 3 18 V6 Q3 3 6 3 M3 17 L8 12 L13 17 M11 15 L16 10 L21 15 M10 8 A1.5 1.5 0 1 1 7 8 A1.5 1.5 0 1 1 10 8"
                    case "browsers": return "M21 12 A9 9 0 1 1 3 12 A9 9 0 1 1 21 12 M3 12 H21 M12 3 Q4 12 12 21 Q20 12 12 3"
                    case "mise": return "M4 5 H20 M4 12 H20 M4 19 H20 M8 2 V8 M16 9 V15 M10 16 V22"
                    case "dev_tools": return "M7 6 L1 12 L7 18 M17 6 L23 12 L17 18 M14 3 L10 21"
                    case "uv": return "M8 8 V5 Q8 2 11 2 H15 Q18 2 18 5 V9 Q18 12 15 12 H9 Q6 12 6 15 V19 Q6 22 9 22 H13 Q16 22 16 19 V16 M12 7 H5 Q2 7 2 10 V14 Q2 17 6 17 M12 17 H19 Q22 17 22 14 V10 Q22 7 18 7 M12 4.5 H12.1 M12 19.5 H12.1"
                    case "omarchy": return "M3 7 L12 2 L21 7 L12 12 Z M3 12 L12 17 L21 12 M3 17 L12 22 L21 17"
                    case "arrow": return "M4 12 H20 M14 6 L20 12 L14 18"
                    case "down": return "M6 9 L12 15 L18 9"
                    case "download": return "M12 2 V15 M6 9 L12 15 L18 9 M3 15 V19 Q3 21 5 21 H19 Q21 21 21 19 V15"
                    case "refresh": return "M21 4 V10 H15 M21 10 A9 9 0 0 0 4 8 M3 20 V14 H9 M3 14 A9 9 0 0 0 20 16"
                    default: return "M12 2 L21 7 V17 L12 22 L3 17 V7 Z M3 7 L12 12 L21 7 M12 12 V22 M7.5 4.5 L16.5 9.5"
                    }
                }
            }
        }
    }
}
