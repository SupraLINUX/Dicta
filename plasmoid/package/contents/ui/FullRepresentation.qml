import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami

// Popup del widget: estado, texto en vivo, botón Dictar/Detener y Configuraciones.
Item {
    id: full

    property string daemonState: "offline"
    property string partialText: ""
    property string committedText: ""
    property string message: ""
    property string language: ""
    property real micLevel: 0

    readonly property bool recording: daemonState === "recording"
    readonly property bool transcribing: daemonState === "transcribing"
    readonly property bool busy: recording || transcribing

    Layout.minimumWidth: Kirigami.Units.gridUnit * 21
    Layout.preferredWidth: Kirigami.Units.gridUnit * 21
    Layout.minimumHeight: content.implicitHeight + Kirigami.Units.gridUnit * 1.6
    Layout.preferredHeight: content.implicitHeight + Kirigami.Units.gridUnit * 1.6

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: Kirigami.Units.gridUnit
        spacing: Kirigami.Units.smallSpacing * 1.5

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.gridUnit * 0.7

            Rectangle {
                width: 44
                height: 44
                radius: 22
                color: full.recording
                    ? "#ff453a"
                    : (full.transcribing
                        ? "#0a84ff"
                        : (full.daemonState === "idle" || full.daemonState === "no-model"
                            ? Kirigami.Theme.highlightColor
                            : Kirigami.Theme.disabledTextColor))
                Waveform {
                    anchors.centerIn: parent
                    width: 28
                    height: 24
                    recording: full.recording
                    transcribing: full.transcribing
                    level: full.micLevel
                    barColor: "white"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                PlasmaComponents3.Label {
                    text: "Dicta"
                    font.weight: Font.Bold
                    font.pointSize: 13
                }
                PlasmaComponents3.Label {
                    text: full.statusText()
                    opacity: 0.75
                    font.pointSize: 9
                }
            }

            PlasmaComponents3.Label {
                visible: full.language.length > 0
                text: full.language.toUpperCase()
                font.bold: true
                font.pointSize: 9
                opacity: 0.6
            }
        }

        PlasmaComponents3.Label {
            Layout.fillWidth: true
            visible: text.length > 0
            text: full.message
            color: Kirigami.Theme.negativeTextColor
            wrapMode: Text.WordWrap
            font.pointSize: 9
        }

        Rectangle {
            Layout.fillWidth: true
            visible: full.busy
            implicitHeight: liveLabel.implicitHeight + 16
            radius: 10
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.08)

            PlasmaComponents3.Label {
                id: liveLabel
                anchors.fill: parent
                anchors.margins: 8
                text: full.liveLine()
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
                font.pointSize: 10
            }
        }

        PlasmaComponents3.Button {
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            icon.name: full.busy ? "process-stop-symbolic" : "audio-input-microphone-symbolic"
            text: full.recording
                ? i18n("Detener")
                : (full.transcribing ? i18n("Transcribiendo…") : i18n("Dictar"))
            enabled: full.daemonState !== "transcribing" && full.daemonState !== "offline"
            onClicked: exec.connectSource("dicta toggle")
        }

        PlasmaComponents3.Button {
            Layout.fillWidth: true
            icon.name: "preferences-system-symbolic"
            text: i18n("Configuraciones")
            onClicked: full.openConfig()
        }
    }

    function openConfig() {
        Plasmoid.expanded = false;
        var a = Plasmoid.internalAction("configure");
        if (a) {
            a.trigger();
        }
    }

    function statusText() {
        switch (daemonState) {
        case "recording": return i18n("Grabando…");
        case "transcribing": return i18n("Transcribiendo…");
        case "no-model": return i18n("Sin modelo de voz");
        case "error": return i18n("Error");
        case "offline": return i18n("El servicio no está corriendo");
        default: return i18n("Listo");
        }
    }

    function liveLine() {
        var tail = committedText.length > 240 ? committedText.slice(committedText.length - 240) : committedText;
        var p = partialText || "";
        var line = p.length > 0 ? (tail.length > 0 ? tail + " " + p : p) : tail;
        return line.replace(/\s+/g, " ").trim();
    }
}
