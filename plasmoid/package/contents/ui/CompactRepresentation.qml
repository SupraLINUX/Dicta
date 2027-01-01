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
        color: compact.recording
            ? Qt.rgba(1.0, 0.27, 0.23, 0.18 + 0.40 * compact.level)
            : Qt.rgba(0.04, 0.52, 1.0, 0.28)
        border.width: 1
        border.color: compact.recording ? "#ff453a" : "#0a84ff"
    }

    Waveform {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.84
        height: Math.min(parent.width, parent.height) * 0.72
        recording: compact.recording
        transcribing: compact.transcribing
        level: compact.level
        barColor: compact.recording
            ? "#ff453a"
            : (compact.transcribing ? "#0a84ff" : Kirigami.Theme.textColor)
        opacity: compact.daemonState === "offline" ? 0.45 : 1.0
    }

    onClicked: exec.connectSource("dicta toggle")
}
