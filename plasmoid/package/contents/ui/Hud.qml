import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.layershell 1.0 as LayerShell

// Cápsula flotante opcional: aparece del lado derecho de la pantalla mientras
// se dicta (si está activada en Configuraciones) y desaparece al soltar.
Window {
    id: hud

    property string state: "idle"
    property string partialText: ""
    property string committedText: ""
    property real level: 0
    property string language: ""
    property bool showHud: false

    readonly property bool active: state === "recording" || state === "transcribing"
    visible: showHud && active

    width: 460
    height: 78
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.Tool
    color: "transparent"

    // Solo anclado a la derecha: layer-shell la centra verticalmente.
    LayerShell.Window.anchors: LayerShell.Window.AnchorRight
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.exclusionZone: -1

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        anchors.rightMargin: 18
        radius: height / 2
        color: Qt.rgba(0.09, 0.09, 0.11, 0.90)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.16)

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 16
            spacing: 12

            Item {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    anchors.centerIn: parent
                    width: 44
                    height: 44
                    radius: 22
                    color: hud.state === "recording" ? "#ff453a" : "#0a84ff"
                    scale: hud.state === "recording" ? 1.0 + hud.level * 0.09 : 1.0
                    Behavior on scale { NumberAnimation { duration: 70 } }
                }
                Waveform {
                    anchors.centerIn: parent
                    width: 26
                    height: 22
                    recording: hud.state === "recording"
                    transcribing: hud.state === "transcribing"
                    level: hud.level
                    barColor: "white"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: hud.state === "recording" ? i18n("Escuchando…") : i18n("Transcribiendo…")
                    color: "white"
                    font.weight: Font.DemiBold
                    font.pointSize: 10
                    elide: Text.ElideRight
                }
                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: hud.liveLine()
                    color: Qt.rgba(1, 1, 1, 0.82)
                    font.pointSize: 10
                    elide: Text.ElideLeft
                    horizontalAlignment: Text.AlignLeft
                }
            }
        }
    }

    function liveLine() {
        var tail = committedText.length > 90 ? committedText.slice(committedText.length - 90) : committedText;
        var p = partialText || "";
        var line = p.length > 0 ? (tail.length > 0 ? tail + " " + p : p) : tail;
        return line.replace(/\s+/g, " ").trim();
    }
}
