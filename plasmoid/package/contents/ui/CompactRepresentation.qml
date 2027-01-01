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
    property string iconTheme: "aura"

    readonly property bool recording: daemonState === "recording"
    readonly property bool transcribing: daemonState === "transcribing"
    readonly property bool active: recording || transcribing
    // Desactivado: el color actual (texto del tema). Activado: más oscuro.
    readonly property color idleColor: Kirigami.Theme.textColor
    readonly property color activeColor: Qt.darker(Kirigami.Theme.textColor, 1.9)

    hoverEnabled: true

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            // el engine executable deja la fuente conectada; la desconectamos
            // para que el próximo clic vuelva a ejecutar el toggle
            exec.disconnectSource(source);
        }
    }

    DictaIcon {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.84
        height: Math.min(parent.width, parent.height) * 0.72
        theme: compact.iconTheme
        recording: compact.recording
        transcribing: compact.transcribing
        level: compact.level
        idleColor: compact.idleColor
        activeColor: compact.activeColor
        opacity: (compact.daemonState === "offline" || compact.daemonState === "unloaded") ? 0.45 : 1.0
    }

    onClicked: exec.connectSource("dicta toggle")
}
