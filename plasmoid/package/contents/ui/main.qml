import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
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
    property string hudAnchor: "bottom-right"
    property string iconTheme: "aura"
    // grosor de los paneles/barras de tareas en cada borde (para que el HUD
    // nunca se superponga: siempre queda dentro del área libre)
    property int panelTop: 0
    property int panelBottom: 0
    property int panelLeft: 0
    property int panelRight: 0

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

    // Acción en el menú contextual (clic derecho): liberar / recargar el modelo
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: root.daemonState === "unloaded"
                ? i18n("Cargar modelo en la memoria")
                : i18n("Liberar modelo de la memoria")
            icon.name: root.daemonState === "unloaded" ? "download" : "edit-clear"
            enabled: root.daemonState === "unloaded"
                || (root.modelLoaded && root.daemonState !== "recording" && root.daemonState !== "transcribing")
            onTriggered: actionSource.connectSource(root.daemonState === "unloaded" ? "dicta toggle" : "dicta unload")
        }
    ]

    // Atajo global de Plasma (página "Atajos de teclado" del diálogo de
    // configuración): activa el widget igual que un clic izquierdo.
    Connections {
        target: Plasmoid
        function onActivated() {
            actionSource.connectSource("dicta toggle");
        }
    }

    Plasma5Support.DataSource {
        id: actionSource
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            actionSource.disconnectSource(source);
        }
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
                root.hudAnchor = s.hud_anchor || "bottom-right";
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

    // Grosor de los paneles de Plasma en los 4 bordes ("top,bottom,left,right").
    readonly property string panelEdgesCmd: "dicta panel-edges"
    Plasma5Support.DataSource {
        id: panelSource
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            if (source !== root.panelEdgesCmd) {
                return;
            }
            const txt = (data && data.stdout ? data.stdout : "").trim();
            const parts = txt.split(",").map(function(s) { return parseInt(s, 10); });
            if (parts.length === 4 && parts.every(function(n) { return !isNaN(n) && n >= 0 && n < 400; })) {
                root.panelTop = parts[0];
                root.panelBottom = parts[1];
                root.panelLeft = parts[2];
                root.panelRight = parts[3];
            }
            panelSource.disconnectSource(source);
        }
    }
    function pollPanelEdges() {
        panelSource.connectSource(root.panelEdgesCmd);
    }
    onHudAnchorChanged: pollPanelEdges()
    Component.onCompleted: pollPanelEdges()
    Timer {
        interval: 4000
        repeat: true
        running: root.hudEnabled
        triggeredOnStart: true
        onTriggered: root.pollPanelEdges()
    }

    function stateLabel() {
        switch (daemonState) {
        case "recording": return i18n("Grabando…");
        case "transcribing": return i18n("Transcribiendo…");
        case "no-model": return i18n("Sin modelo de voz");
        case "unloaded": return i18n("Modelo liberado (clic para cargar)");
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
        anchor: root.hudAnchor
        panelTop: root.panelTop
        panelBottom: root.panelBottom
        panelLeft: root.panelLeft
        panelRight: root.panelRight
        iconTheme: root.iconTheme
        state: root.daemonState
        partialText: root.partialText
        committedText: root.committedText
        level: root.micLevel
        language: root.language
    }
}
