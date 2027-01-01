import QtQuick
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as Plasma5Support

// Página de configuración de Dicta (KCM.SimpleKCM): idioma/packs, tecla PTT,
// modo, micrófono, salida y carga del modelo. La fuente de verdad es
// ~/.config/dicta/config.json; se lee/escribe con el CLI `dicta`.
KCM.SimpleKCM {
    id: page

    signal configurationChanged

    property var cfg: ({ language: "es", ptt_key: "67", ptt_mode: "hold", output_mode: "type", mic: "", model_load: "always" })
    property var modelsData: null
    property var languageList: []
    property var sourcesList: []

    property string selectedLang: "es"
    property int pttKey: 67
    property string pttMode: "hold"
    property string outputMode: "type"
    property string mic: ""
    property string modelLoad: "always"

    property bool loading: true
    property bool wantSyncSelection: false

    // --- estado de descarga ---
    property bool downloading: false
    property double dlStartedMs: 0
    property string dlState: "idle"
    property string dlFile: ""
    property double dlPercent: 0
    property double dlDone: 0
    property double dlTotal: 0
    property string dlError: ""

    readonly property var keyChoices: [
        { code: 59, label: "F1" },
        { code: 60, label: "F2" },
        { code: 61, label: "F3" },
        { code: 62, label: "F4" },
        { code: 63, label: "F5" },
        { code: 64, label: "F6" },
        { code: 65, label: "F7" },
        { code: 66, label: "F8" },
        { code: 67, label: "F9 (recomendado)" },
        { code: 68, label: "F10" },
        { code: 87, label: "F11" },
        { code: 88, label: "F12" },
        { code: 119, label: "Pausa" },
        { code: 70, label: "Bloq Despl" }
    ]

    readonly property var packForSelected: {
        if (!modelsData || !modelsData.packs) {
            return null;
        }
        const lang = selectedLang.toLowerCase();
        const base = lang.split("-")[0];
        for (let i = 0; i < modelsData.packs.length; i++) {
            const p = modelsData.packs[i];
            if (p.languages.some(l => l.code.toLowerCase() === lang)) {
                return p;
            }
        }
        for (let i = 0; i < modelsData.packs.length; i++) {
            const p = modelsData.packs[i];
            if (p.languages.some(l => l.code.toLowerCase().split("-")[0] === base)) {
                return p;
            }
        }
        return null;
    }
    readonly property bool packInstalled: packForSelected ? packForSelected.installed : false
    readonly property var packOtherLangs: {
        const names = [];
        const p = packForSelected;
        if (!p || !p.installed) {
            return names;
        }
        for (let i = 0; i < p.languages.length; i++) {
            const l = p.languages[i];
            if (l.code !== selectedLang) {
                names.push(l.name);
            }
        }
        return names;
    }
    readonly property real dlDoneMiB: dlDone / 1048576.0
    readonly property real dlTotalMiB: dlTotal / 1048576.0

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            page.handleOutput(source, data && data.stdout ? data.stdout : "");
        }
    }

    Timer {
        interval: 300
        running: page.downloading
        repeat: true
        onTriggered: page.pollDownload()
    }

    Component.onCompleted: {
        exec.connectSource("dicta config shell");
        exec.connectSource("dicta sources");
    }

    function shq(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    function run(cmd) {
        exec.connectSource(cmd);
    }

    function handleOutput(source, out) {
        if (source === "dicta config shell") {
            onConfigLoaded(out);
        } else if (source === "dicta models --json") {
            onModelsLoaded(out);
        } else if (source === "dicta sources") {
            onSourcesLoaded(out);
        } else if (source.indexOf("dicta download ") === 0) {
            downloading = false;
            pollDownload();
            run("dicta models --json");
        } else if (source.indexOf("dicta remove ") === 0) {
            wantSyncSelection = true;
            run("dicta config shell");
        }
    }

    function onConfigLoaded(text) {
        const parsed = {};
        text.split("\n").forEach(function(line) {
            const i = line.indexOf("=");
            if (i > 0) {
                parsed[line.substring(0, i)] = line.substring(i + 1);
            }
        });
        cfg = parsed;
        if (wantSyncSelection || loading) {
            selectedLang = parsed.language || "es";
            wantSyncSelection = false;
        }
        pttKey = parseInt(parsed.ptt_key || "67");
        pttMode = parsed.ptt_mode || "hold";
        outputMode = parsed.output_mode || "type";
        mic = parsed.mic || "";
        modelLoad = parsed.model_load || "always";
        loading = false;
        syncSelections();
        run("dicta models --json");
    }

    function onModelsLoaded(text) {
        let data = null;
        try {
            data = JSON.parse(text);
        } catch (e) {
            return;
        }
        modelsData = data;
        const list = [];
        for (let pi = 0; pi < data.packs.length; pi++) {
            const p = data.packs[pi];
            for (let li = 0; li < p.languages.length; li++) {
                const l = p.languages[li];
                list.push({
                    code: l.code,
                    name: l.name,
                    label: l.name + " (" + l.code + ")" + (p.installed ? "  ✓" : ""),
                    pack: p.id,
                    installed: p.installed
                });
            }
        }
        languageList = list;
        if (!list.some(e => e.code === selectedLang)) {
            selectedLang = cfg.language || "es";
        }
        syncSelections();
    }

    function onSourcesLoaded(text) {
        let list = [];
        try {
            list = JSON.parse(text);
        } catch (e) {
            list = [];
        }
        if (mic && !list.some(function(s) { return s.name === mic; })) {
            list.push({ name: mic, description: mic });
        }
        sourcesList = list;
        syncSelections();
    }

    function indexOfKey(code) {
        for (let i = 0; i < keyChoices.length; i++) {
            if (keyChoices[i].code === code) {
                return i;
            }
        }
        return 8; // F9
    }

    function syncSelections() {
        if (loading) {
            return;
        }
        keyCombo.currentIndex = indexOfKey(pttKey);
        modeCombo.currentIndex = pttMode === "toggle" ? 1 : 0;
        outputCombo.currentIndex = outputMode === "paste" ? 1 : 0;
        loadCombo.currentIndex = modelLoad === "ondemand" ? 1 : 0;
        if (languageList.length > 0) {
            let li = languageList.findIndex(function(e) { return e.code === selectedLang; });
            if (li < 0) {
                li = 0;
            }
            langCombo.currentIndex = li;
        }
        if (sourcesList.length > 0) {
            let mi = sourcesList.findIndex(function(s) { return s.name === mic; });
            if (mi < 0) {
                mi = 0;
            }
            micCombo.currentIndex = mi;
        }
    }

    function pollDownload() {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            if (xhr.status !== 0 && xhr.status !== 200) {
                return;
            }
            try {
                const st = JSON.parse(xhr.responseText);
                if ((st.updated_ms || 0) < dlStartedMs - 500) {
                    return; // estado viejo de una descarga anterior
                }
                dlState = st.state || "idle";
                dlFile = st.file || "";
                dlPercent = st.percent || 0;
                dlDone = st.downloaded || 0;
                dlTotal = st.total || 0;
                dlError = st.error || "";
                if (dlState === "error") {
                    downloading = false;
                } else if (dlState === "done" && downloading) {
                    downloading = false;
                    run("dicta models --json");
                }
            } catch (e) {
                // archivo a medio escribir
            }
        };
        xhr.open("GET", "file:///dev/shm/dicta-download.json", true);
        xhr.send();
    }

    function startDownload() {
        dlError = "";
        dlState = "starting";
        dlFile = "";
        dlPercent = 0;
        dlDone = 0;
        dlTotal = 0;
        dlStartedMs = Date.now();
        downloading = true;
        run("dicta download " + shq(selectedLang));
    }

    function removeModel() {
        run("dicta remove " + shq(selectedLang));
    }

    function selectLanguage(index) {
        if (index < 0 || index >= languageList.length) {
            return;
        }
        selectedLang = languageList[index].code;
        dlError = "";
        configurationChanged();
    }

    function saveConfig() {
        if (selectedLang !== cfg.language) {
            run("dicta config set language " + shq(selectedLang));
        }
        if (String(pttKey) !== String(cfg.ptt_key)) {
            run("dicta config set ptt_key " + shq(String(pttKey)));
        }
        if (pttMode !== cfg.ptt_mode) {
            run("dicta config set ptt_mode " + shq(pttMode));
        }
        if (outputMode !== cfg.output_mode) {
            run("dicta config set output_mode " + shq(outputMode));
        }
        if (mic !== (cfg.mic || "")) {
            run("dicta config set mic " + shq(mic));
        }
        if (modelLoad !== cfg.model_load) {
            run("dicta config set model_load " + shq(modelLoad));
        }
        cfg = {
            language: selectedLang,
            ptt_key: String(pttKey),
            ptt_mode: pttMode,
            output_mode: outputMode,
            mic: mic,
            model_load: modelLoad
        };
    }

    Kirigami.FormLayout {
        wideMode: true

        // ── Idioma ────────────────────────────────────────────────
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Idioma")
        }

        PlasmaComponents3.ComboBox {
            id: langCombo
            Kirigami.FormData.label: i18n("Idioma del dictado:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: page.languageList
            textRole: "label"
            enabled: !page.loading && page.languageList.length > 0
            onActivated: function(index) {
                page.selectLanguage(index);
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            // No instalado → botón Descargar
            RowLayout {
                visible: page.packForSelected !== null && !page.packInstalled && !page.downloading
                spacing: Kirigami.Units.smallSpacing
                PlasmaComponents3.Label {
                    text: page.packForSelected
                        ? i18n("El modelo de %1 no está descargado (%2 MiB).", page.languageList.length > 0 && langCombo.currentIndex >= 0 ? langCombo.text : page.selectedLang, page.packForSelected.size_mib)
                        : ""
                    opacity: 0.8
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                }
                PlasmaComponents3.Button {
                    text: page.dlState === "error" ? i18n("Reintentar") : i18n("Descargar")
                    icon.name: "folder-download-symbolic"
                    onClicked: page.startDownload()
                }
            }

            // Error de descarga
            PlasmaComponents3.Label {
                visible: page.dlState === "error" && page.dlError.length > 0 && !page.downloading
                text: page.dlError
                color: Kirigami.Theme.negativeTextColor
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                font.pointSize: 9
            }

            // Descargando → barra de progreso
            ColumnLayout {
                visible: page.downloading
                Layout.fillWidth: true
                spacing: 2
                PlasmaComponents3.Label {
                    text: page.dlState === "unpacking"
                        ? i18n("Descomprimiendo %1…", page.dlFile)
                        : (page.dlFile.length > 0
                            ? i18n("Descargando %1 — %2 % (%3 / %4 MiB)", page.dlFile, Math.round(page.dlPercent), page.dlDoneMiB.toFixed(1), page.dlTotalMiB.toFixed(1))
                            : i18n("Iniciando descarga…"))
                    font.pointSize: 9
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                }
                PlasmaComponents3.ProgressBar {
                    Layout.fillWidth: true
                    from: 0
                    to: 100
                    value: page.dlPercent
                }
            }

            // Instalado → borrar (cualquier pack se puede borrar)
            RowLayout {
                visible: page.packInstalled && !page.downloading
                spacing: Kirigami.Units.smallSpacing
                PlasmaComponents3.Label {
                    text: page.packInstalled && page.packForSelected
                        ? i18n("Modelo instalado (%1 MiB).", page.packForSelected.size_mib)
                        : ""
                    opacity: 0.8
                    Layout.fillWidth: true
                }
                PlasmaComponents3.Button {
                    text: i18n("Borrar modelo")
                    icon.name: "edit-delete-symbolic"
                    onClicked: page.removeModel()
                }
            }

            PlasmaComponents3.Label {
                visible: page.packOtherLangs.length > 0
                text: i18n("Este pack también incluye: %1", page.packOtherLangs.join(", "))
                opacity: 0.55
                font.pointSize: 8
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
            }
        }

        // ── Dictado ───────────────────────────────────────────────
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Dictado")
        }

        PlasmaComponents3.ComboBox {
            id: keyCombo
            Kirigami.FormData.label: i18n("Tecla de dictado:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: page.keyChoices
            textRole: "label"
            enabled: !page.loading
            onActivated: function(index) {
                page.pttKey = page.keyChoices[index].code;
                page.configurationChanged();
            }
        }

        PlasmaComponents3.ComboBox {
            id: modeCombo
            Kirigami.FormData.label: i18n("Modo:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: [i18n("Mantener apretada"), i18n("Alternar (toggle)")]
            enabled: !page.loading
            onActivated: function(index) {
                page.pttMode = index === 1 ? "toggle" : "hold";
                page.configurationChanged();
            }
        }

        PlasmaComponents3.ComboBox {
            id: outputCombo
            Kirigami.FormData.label: i18n("Escribir:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: [i18n("En el cursor (teclado virtual)"), i18n("Pegar desde portapapeles")]
            enabled: !page.loading
            onActivated: function(index) {
                page.outputMode = index === 1 ? "paste" : "type";
                page.configurationChanged();
            }
        }

        PlasmaComponents3.ComboBox {
            id: micCombo
            Kirigami.FormData.label: i18n("Micrófono:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: page.sourcesList
            textRole: "description"
            enabled: !page.loading && page.sourcesList.length > 0
            onActivated: function(index) {
                page.mic = page.sourcesList[index].name;
                page.configurationChanged();
            }
        }

        PlasmaComponents3.ComboBox {
            id: loadCombo
            Kirigami.FormData.label: i18n("Modelo en memoria:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: [
                i18n("Siempre listo (en RAM, ~120 MiB)"),
                i18n("Al dictar (carga y libera al terminar)")
            ]
            enabled: !page.loading
            onActivated: function(index) {
                page.modelLoad = index === 1 ? "ondemand" : "always";
                page.configurationChanged();
            }
        }
    }

}
