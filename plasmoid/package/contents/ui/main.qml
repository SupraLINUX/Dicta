import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property string daemonState: "offline"
    property string partialText: ""
    property string committedText: ""
    property real micLevel: 0
    property string message: ""
    property string language: ""
    property bool modelLoaded: false
    property bool hudEnabled: false
    property real hudX: -1
    property real hudY: -1
    property string iconTheme: "aura"

    readonly property bool daemonBusy: daemonState === "recording" || daemonState === "transcribing"

    // Sin fullRepresentation, Plasma considera que el contenido directo de
    // main.qml es la única representación (no usa compactRepresentation).
    // Por eso el icono va acá como hijo directo: sin popup, clic = dictar/detener.
    // El clic derecho sigue mostrando el menú de Plasma con "Configurar Dicta…".
    implicitWidth: Kirigami.Units.iconSizes.medium
    implicitHeight: Kirigami.Units.iconSizes.medium
    Layout.minimumWidth: Kirigami.Units.iconSizes.medium
    Layout.minimumHeight: Kirigami.Units.iconSizes.medium
    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
    Layout.preferredHeight: Kirigami.Units.iconSizes.medium

    CompactRepresentation {
        anchors.fill: parent
        daemonState: root.daemonState
        level: root.micLevel
        iconTheme: root.iconTheme
    }

    Plasmoid.icon: "audio-input-microphone"
    Plasmoid.title: "Dicta"
    toolTipMainText: "Dicta"
    toolTipSubText: root.stateLabel()

    // Lectura del estado en /dev/shm con el engine "executable" (cat), porque
    // Qt 6 bloquea XMLHttpRequest sobre file:// salvo QML_XHR_ALLOW_FILE_READ=1.
    Plasma5Support.DataSource {
        id: stateSource
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            if (source !== "cat /dev/shm/dicta-state.json") {
                return;
            }
            const out = data && data.stdout ? data.stdout : "";
            try {
                const s = JSON.parse(out);
                root.daemonState = s.state || "offline";
                root.partialText = s.partial || "";
                root.committedText = s.committed || "";
                root.micLevel = s.level || 0;
                root.message = s.message || "";
                root.language = s.language || "";
                root.modelLoaded = !!s.model_loaded;
                root.hudEnabled = !!s.hud;
                root.hudX = (typeof s.hud_x === "number") ? s.hud_x : -1;
                root.hudY = (typeof s.hud_y === "number") ? s.hud_y : -1;
                root.iconTheme = s.icon_theme || "aura";
            } catch (e) {
                // salida vacía o archivo a medio escribir: se reintenta en el próximo tick
            }
            // el engine executable deja la fuente conectada tras terminar; la
            // desconectamos para poder volver a ejecutar el mismo comando
            stateSource.disconnectSource(source);
        }
        function poll() {
            connectSource("cat /dev/shm/dicta-state.json");
        }
    }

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

    Timer {
        interval: (root.daemonBusy || root.expanded) ? 90 : 500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: stateSource.poll()
    }

    Hud {
        id: hud
        showHud: root.hudEnabled
        savedX: root.hudX
        savedY: root.hudY
        iconTheme: root.iconTheme
        state: root.daemonState
        partialText: root.partialText
        committedText: root.committedText
        level: root.micLevel
        language: root.language
    }
}
