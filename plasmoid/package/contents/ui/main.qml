import QtQuick
import org.kde.plasma.plasmoid

PlasmoidItem {
    id: root

    property string daemonState: "offline"
    property string partialText: ""
    property string committedText: ""
    property real micLevel: 0
    property string message: ""
    property string language: ""
    property bool modelLoaded: false

    readonly property bool daemonBusy: daemonState === "recording" || daemonState === "transcribing"

    preferredRepresentation: compactRepresentation

    compactRepresentation: CompactRepresentation {
        daemonState: root.daemonState
        level: root.micLevel
    }

    fullRepresentation: FullRepresentation {
        daemonState: root.daemonState
        partialText: root.partialText
        committedText: root.committedText
        message: root.message
        language: root.language
        micLevel: root.micLevel
    }

    Plasmoid.icon: "audio-input-microphone"
    Plasmoid.title: "Dicta"
    toolTipMainText: "Dicta"
    toolTipSubText: root.stateLabel()

    function stateLabel() {
        switch (daemonState) {
        case "recording": return i18n("Grabando…");
        case "transcribing": return i18n("Transcribiendo…");
        case "no-model": return i18n("Sin modelo de voz");
        case "error": return i18n("Error");
        case "offline": return i18n("El servicio no está corriendo");
        default: return language.length > 0 ? i18n("Listo (%1)", language.toUpperCase()) : i18n("Listo");
        }
    }

    function refreshState() {
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            if (xhr.status === 0 || xhr.status === 200) {
                try {
                    var s = JSON.parse(xhr.responseText);
                    root.daemonState = s.state || "offline";
                    root.partialText = s.partial || "";
                    root.committedText = s.committed || "";
                    root.micLevel = s.level || 0;
                    root.message = s.message || "";
                    root.language = s.language || "";
                    root.modelLoaded = !!s.model_loaded;
                } catch (e) {
                    // archivo a medio escribir: se reintenta en el próximo tick
                }
            } else {
                root.daemonState = "offline";
            }
        };
        xhr.open("GET", "file:///dev/shm/dicta-state.json", true);
        xhr.send();
    }

    Timer {
        interval: (root.daemonBusy || root.expanded) ? 120 : 500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshState()
    }

    Hud {
        id: hud
        state: root.daemonState
        partialText: root.partialText
        committedText: root.committedText
        level: root.micLevel
        language: root.language
    }
}
