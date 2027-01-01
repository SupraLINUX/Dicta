import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami

// Icono del panel/tray: clic izquierdo = dictar/detener.
// Clic derecho = menú contextual de Plasma (incluye "Configurar Dicta…").
MouseArea {
    id: compact

    property string daemonState: "offline"
    property real level: 0

    readonly property bool recording: daemonState === "recording"
    readonly property bool transcribing: daemonState === "transcribing"
    readonly property bool active: recording || transcribing
    // Desactivado: el color actual (texto del tema). Activado: más oscuro.
    readonly property color idleColor: Kirigami.Theme.textColor
    readonly property color activeColor: Qt.darker(Kirigami.Theme.textColor, 1.9)

    Layout.minimumWidth: Kirigami.Units.iconSizes.medium
    Layout.minimumHeight: Kirigami.Units.iconSizes.medium
    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
    Layout.preferredHeight: Kirigami.Units.iconSizes.medium

    hoverEnabled: true

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: width / 2
        visible: compact.active
        color: Qt.rgba(compact.activeColor.r, compact.activeColor.g, compact.activeColor.b,
                       compact.recording ? 0.10 + 0.18 * compact.level : 0.14)
        border.width: 1
        border.color: Qt.rgba(compact.activeColor.r, compact.activeColor.g, compact.activeColor.b, 0.85)
    }

    Waveform {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.84
        height: Math.min(parent.width, parent.height) * 0.72
        recording: compact.recording
        transcribing: compact.transcribing
        level: compact.level
        barColor: compact.active ? compact.activeColor : compact.idleColor
        opacity: compact.daemonState === "offline" ? 0.45 : 1.0
    }

    onClicked: exec.connectSource("dicta toggle")
}
