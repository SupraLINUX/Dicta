import QtQuick
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami
import org.kde.kirigami.dialogs as KDialogs
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as Plasma5Support

// Página de configuración de Dicta (KCM.SimpleKCM). La fuente de verdad es
// ~/.config/dicta/config.json; se lee/escribe con el CLI `dicta`.
// El idioma se elige en un diálogo aparte con buscador (nada de ComboBox
// gigantes dentro del scroll de la página).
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
    property bool hud: false
    property string hudAnchor: "bottom-right"
    property string iconTheme: "aura"
    property string modelLoad: "always"

    property bool loading: true
    property bool wantSyncSelection: false

    // --- diálogo de idiomas ---
    property string dialogLang: "es"
    property string dialogSearch: ""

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

    readonly property var selectedPack: packForLanguage(selectedLang)
    readonly property var dialogPack: packForLanguage(dialogLang)
    readonly property bool dialogInstalled: dialogPack ? dialogPack.installed : false
    readonly property var filteredLanguages: {
        const q = dialogSearch.trim().toLowerCase();
        if (!q) {
            return languageList;
        }
        return languageList.filter(function(e) {
            return e.name.toLowerCase().indexOf(q) >= 0
                || e.code.toLowerCase().indexOf(q) >= 0
                || e.pack.toLowerCase().indexOf(q) >= 0;
        });
    }
    readonly property var dialogPackOtherLangs: {
        const names = [];
        const p = dialogPack;
        if (!p || !p.installed) {
            return names;
        }
        for (let i = 0; i < p.languages.length; i++) {
            const l = p.languages[i];
            if (l.code !== dialogLang) {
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
            // el engine executable deja la fuente conectada tras terminar;
            // la desconectamos para poder repetir el mismo comando
            exec.disconnectSource(source);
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

    function packForLanguage(lang) {
        if (!modelsData || !modelsData.packs || !lang) {
            return null;
        }
        const l = lang.toLowerCase();
        const base = l.split("-")[0];
        for (let i = 0; i < modelsData.packs.length; i++) {
            const p = modelsData.packs[i];
            if (p.languages.some(function(x) { return x.code.toLowerCase() === l; })) {
                return p;
            }
        }
        for (let i = 0; i < modelsData.packs.length; i++) {
            const p = modelsData.packs[i];
            if (p.languages.some(function(x) { return x.code.toLowerCase().split("-")[0] === base; })) {
                return p;
            }
        }
        return null;
    }

    function languageLabel(code) {
        const e = languageList.find(function(x) { return x.code === code; });
        return e ? e.name + " (" + e.code + ")" : code;
    }

    function selectedLanguageText() {
        let s = languageLabel(selectedLang);
        if (selectedPack && !selectedPack.installed) {
            s += " · " + i18n("sin modelo");
        }
        return s;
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
        } else if (source === "cat /dev/shm/dicta-download.json") {
            onDownloadStatus(out);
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
        hud = parsed.hud === "true";
        hudAnchor = parsed.hud_anchor || "bottom-right";
        iconTheme = parsed.icon_theme || "aura";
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
                    pack: p.id,
                    installed: p.installed,
                    sizeMiB: p.size_mib
                });
            }
        }
        languageList = list;
        if (!list.some(function(e) { return e.code === selectedLang; })) {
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
        hudCheck.checked = hud;
        iconThemeCombo.currentIndex = iconTheme === "wave" ? 1 : (iconTheme === "aura" ? 2 : 0);
        if (sourcesList.length > 0) {
            let mi = sourcesList.findIndex(function(s) { return s.name === mic; });
            if (mi < 0) {
                mi = 0;
            }
            micCombo.currentIndex = mi;
        }
    }

    function pollDownload() {
        // XHR sobre file:// está bloqueado por defecto en Qt 6; leemos con cat.
        exec.connectSource("cat /dev/shm/dicta-download.json");
    }

    function onDownloadStatus(text) {
        try {
            const st = JSON.parse(text);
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
            // archivo a medio escribir o inexistente
        }
    }

    function openLanguageDialog() {
        dialogLang = selectedLang;
        dialogSearch = "";
        langDialog.open();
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
        run("dicta download " + shq(dialogLang));
    }

    function removeModel() {
        run("dicta remove " + shq(dialogLang));
    }

    function useDialogLanguage() {
        if (!dialogInstalled) {
            return;
        }
        if (selectedLang !== dialogLang) {
            selectedLang = dialogLang;
            configurationChanged();
        }
        langDialog.close();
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
        if (hud !== (cfg.hud === "true")) {
            run("dicta config set hud " + shq(hud ? "true" : "false"));
        }
        if (hudAnchor !== (cfg.hud_anchor || "bottom-right")) {
            run("dicta config set hud_anchor " + shq(hudAnchor));
        }
        if (iconTheme !== (cfg.icon_theme || "aura")) {
            run("dicta config set icon_theme " + shq(iconTheme));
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
            hud: hud ? "true" : "false",
            hud_anchor: hudAnchor,
            icon_theme: iconTheme,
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

        RowLayout {
            Kirigami.FormData.label: i18n("Idioma del dictado:")
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.Label {
                text: page.selectedLanguageText()
                font.weight: Font.DemiBold
                Layout.maximumWidth: Kirigami.Units.gridUnit * 12
                elide: Text.ElideRight
            }
            PlasmaComponents3.Button {
                text: i18n("Cambiar…")
                icon.name: "configure-symbolic"
                enabled: !page.loading
                onClicked: page.openLanguageDialog()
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
            id: iconThemeCombo
            Kirigami.FormData.label: i18n("Tema del icono:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            model: [i18n("Barras"), i18n("Onda"), i18n("Aura (círculo con halo, por defecto)")]
            enabled: !page.loading
            onActivated: function(index) {
                page.iconTheme = index === 1 ? "wave" : (index === 2 ? "aura" : "bars");
                page.configurationChanged();
            }
        }

        PlasmaComponents3.CheckBox {
            id: hudCheck
            Kirigami.FormData.label: i18n("Cápsula en pantalla:")
            text: i18n("Mostrar la cápsula flotante al dictar")
            enabled: !page.loading
            onToggled: {
                page.hud = checked;
                page.configurationChanged();
            }
        }

        ScreenPositionPicker {
            Kirigami.FormData.label: i18n("Posición de la cápsula:")
            enabled: page.hud
            opacity: page.hud ? 1.0 : 0.45
            value: page.hudAnchor
            onSelected: function(a) {
                page.hudAnchor = a;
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

    // ── Diálogo para elegir idioma / descargar / borrar packs ──────────────
    KDialogs.Dialog {
        id: langDialog
        title: i18n("Elegir idioma")
        preferredWidth: Kirigami.Units.gridUnit * 24
        padding: 0

        onOpened: {
            page.dialogLang = page.selectedLang;
            page.dialogSearch = "";
            searchField.text = "";
        }

        ColumnLayout {
            spacing: 0

            PlasmaComponents3.TextField {
                id: searchField
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.smallSpacing
                placeholderText: i18n("Buscar idioma…")
                onTextChanged: page.dialogSearch = text
            }

            Kirigami.Separator { Layout.fillWidth: true }

            ListView {
                id: langList
                Layout.fillWidth: true
                implicitHeight: Kirigami.Units.gridUnit * 15
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: page.filteredLanguages
                PlasmaComponents3.ScrollBar.vertical: PlasmaComponents3.ScrollBar {
                    policy: PlasmaComponents3.ScrollBar.AsNeeded
                }

                delegate: PlasmaComponents3.ItemDelegate {
                    id: langItem
                    required property var modelData
                    // gutter a la derecha para que la barra de scroll no pise el contenido
                    width: langList.width - Kirigami.Units.gridUnit * 0.8
                    highlighted: modelData.code === page.dialogLang
                    onClicked: page.dialogLang = modelData.code

                    contentItem: RowLayout {
                        spacing: Kirigami.Units.smallSpacing
                        PlasmaComponents3.Label {
                            text: langItem.modelData.name
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            font.weight: langItem.modelData.code === page.dialogLang ? Font.DemiBold : Font.Normal
                        }
                        PlasmaComponents3.Label {
                            text: langItem.modelData.code
                            opacity: 0.55
                            font.pointSize: 8
                        }
                        PlasmaComponents3.Label {
                            text: langItem.modelData.installed ? "✓" : i18n("%1 MiB", langItem.modelData.sizeMiB)
                            color: langItem.modelData.installed ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
                            opacity: langItem.modelData.installed ? 1.0 : 0.55
                            font.pointSize: 8
                        }
                    }
                }
            }

            Kirigami.Separator { Layout.fillWidth: true }

            // Panel inferior: estado del idioma elegido + acciones
            ColumnLayout {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        PlasmaComponents3.Label {
                            text: page.languageLabel(page.dialogLang)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        PlasmaComponents3.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font.pointSize: 8
                            opacity: 0.7
                            text: {
                                if (!page.dialogPack) {
                                    return "";
                                }
                                if (page.downloading) {
                                    return page.dlState === "unpacking"
                                        ? i18n("Descomprimiendo %1…", page.dlFile)
                                        : i18n("Descargando %1 — %2 % (%3 / %4 MiB)", page.dlFile, Math.round(page.dlPercent), page.dlDoneMiB.toFixed(1), page.dlTotalMiB.toFixed(1));
                                }
                                if (page.dialogInstalled) {
                                    let s = i18n("Instalado (%1 MiB)", page.dialogPack.size_mib);
                                    if (page.dialogPackOtherLangs.length > 0) {
                                        s += " · " + i18n("también: %1", page.dialogPackOtherLangs.join(", "));
                                    }
                                    return s;
                                }
                                return i18n("No descargado (%1 MiB)", page.dialogPack.size_mib);
                            }
                        }
                    }

                    // Descargar (si no está) / Usar (si está)
                    PlasmaComponents3.Button {
                        visible: !page.downloading && !page.dialogInstalled
                        text: page.dlState === "error" ? i18n("Reintentar") : i18n("Descargar")
                        icon.name: "folder-download-symbolic"
                        onClicked: page.startDownload()
                    }
                    PlasmaComponents3.Button {
                        visible: !page.downloading && page.dialogInstalled
                        text: i18n("Usar")
                        icon.name: "dialog-ok-apply-symbolic"
                        onClicked: page.useDialogLanguage()
                    }
                    PlasmaComponents3.Button {
                        visible: !page.downloading && page.dialogInstalled
                        text: i18n("Borrar modelo")
                        icon.name: "edit-delete-symbolic"
                        onClicked: page.removeModel()
                    }
                }

                PlasmaComponents3.ProgressBar {
                    Layout.fillWidth: true
                    visible: page.downloading
                    from: 0
                    to: 100
                    value: page.dlPercent
                }

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    visible: page.dlState === "error" && page.dlError.length > 0 && !page.downloading
                    text: page.dlError
                    color: Kirigami.Theme.negativeTextColor
                    wrapMode: Text.WordWrap
                    font.pointSize: 8
                }
            }
        }
    }
}
