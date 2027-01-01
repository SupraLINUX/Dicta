import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3

// Selector de posición tipo "Bordes de la pantalla" de KDE: un rectángulo que
// simula el monitor con 9 puntos (4 esquinas, 4 bordes y centro) clickeables.
Item {
    id: root

    property string value: "right"
    signal selected(string anchor)

    readonly property var anchorNames: [
        "top-left", "top", "top-right",
        "left", "center", "right",
        "bottom-left", "bottom", "bottom-right"
    ]

    implicitWidth: monitor.width
    implicitHeight: monitor.height + 6 + positionLabel.implicitHeight

    function labelFor(a) {
        switch (a) {
        case "top-left": return i18n("Arriba a la izquierda");
        case "top": return i18n("Arriba");
        case "top-right": return i18n("Arriba a la derecha");
        case "left": return i18n("Izquierda");
        case "center": return i18n("Centro");
        case "right": return i18n("Derecha");
        case "bottom-left": return i18n("Abajo a la izquierda");
        case "bottom": return i18n("Abajo");
        case "bottom-right": return i18n("Abajo a la derecha");
        }
        return a;
    }

    Rectangle {
        id: monitor
        width: 220
        height: 132
        radius: 10
        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                       Kirigami.Theme.textColor.b, 0.10)
        border.width: 1
        border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                              Kirigami.Theme.textColor.b, 0.28)

        Item {
            id: area
            anchors.fill: parent
            anchors.margins: 16

            Grid {
                anchors.fill: parent
                columns: 3

                Repeater {
                    model: 9
                    Item {
                        id: cell
                        required property int index
                        width: area.width / 3
                        height: area.height / 3

                        Rectangle {
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            radius: 5
                            color: root.anchorNames[cell.index] === root.value
                                ? Kirigami.Theme.highlightColor
                                : Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                           Kirigami.Theme.textColor.b, dotMouse.containsMouse ? 0.55 : 0.30)
                            Behavior on color { ColorAnimation { duration: 100 } }
                        }
                        MouseArea {
                            id: dotMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.selected(root.anchorNames[cell.index])
                        }
                    }
                }
            }
        }
    }

    PlasmaComponents3.Label {
        id: positionLabel
        anchors.top: monitor.bottom
        anchors.topMargin: 6
        anchors.horizontalCenter: monitor.horizontalCenter
        text: root.labelFor(root.value)
        opacity: 0.75
        font.pointSize: 9
    }
}
