import QtQuick
import org.kde.kirigami as Kirigami

// Icono del panel con tres temas elegibles en Configuraciones:
//   bars — barras (por defecto)
//   wave — línea de onda continua
//   aura — círculo con icono y halo suave que respira/brilla al hablar
Item {
    id: root

    property string theme: "aura"
    property bool recording: false
    property bool transcribing: false
    readonly property bool active: recording || transcribing
    property real level: 0

    property color idleColor: Kirigami.Theme.textColor
    property color activeColor: Qt.darker(Kirigami.Theme.textColor, 1.9)
    // En reposo, una versión más clara/gris del color del tema; activo, oscuro.
    readonly property color idleTint: Qt.rgba(idleColor.r, idleColor.g, idleColor.b, 0.62)
    readonly property color stateColor: active ? activeColor : idleTint
    readonly property color onColor: {
        const c = stateColor;
        const lum = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
        return lum > 0.55 ? "#000000" : "#ffffff";
    }

    property real shownLevel: 0
    property real phase: 0

    onLevelChanged: {
        if (recording) {
            shownLevel = level;
        }
    }
    onRecordingChanged: {
        if (!recording) {
            shownLevel = 0;
        }
    }
    Behavior on shownLevel {
        NumberAnimation { duration: 110; easing.type: Easing.OutQuad }
    }

    Timer {
        interval: 55
        repeat: true
        running: root.active
        onTriggered: root.phase += 0.5
    }

    function colorCss(c, alpha) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
            + Math.round(c.b * 255) + "," + alpha + ")";
    }

    // ── Barras ──────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: root.theme === "bars"
        sourceComponent: Component {
            Waveform {
                anchors.fill: parent
                recording: root.recording
                transcribing: root.transcribing
                level: root.level
                barColor: root.active ? root.activeColor : root.idleColor
            }
        }
    }

    // ── Onda ────────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: root.theme === "wave"
        sourceComponent: Component {
            Canvas {
                id: waveCanvas
                anchors.fill: parent
                property real ph: root.phase
                property real lvl: root.shownLevel
                // apagado: gris bien claro; encendido: oscuro
                property color col: root.active
                    ? root.activeColor
                    : Qt.rgba(root.idleColor.r, root.idleColor.g, root.idleColor.b, 0.45)
                property bool act: root.active
                property bool rec: root.recording
                onPhChanged: requestPaint()
                onLvlChanged: requestPaint()
                onColChanged: requestPaint()
                onActChanged: requestPaint()
                onRecChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                Component.onCompleted: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const mid = height / 2;
                    let amp;
                    if (!act) {
                        amp = height * 0.10;
                    } else if (!rec) {
                        amp = height * (0.14 + 0.05 * Math.sin(ph * 0.8));
                    } else {
                        const env = 0.10 + 0.34 * Math.min(1, lvl);
                        amp = height * env * (0.85 + 0.15 * Math.sin(ph * 0.5));
                    }
                    ctx.strokeStyle = root.colorCss(col, col.a);
                    // trazo fino: ~1.4 px en reposo, ~1.8 px cuando está activo
                    ctx.lineWidth = Math.max(1.1, height * (act ? 0.085 : 0.065));
                    ctx.lineCap = "round";
                    ctx.lineJoin = "round";
                    ctx.beginPath();
                    const n = 32;
                    for (let i = 0; i <= n; i++) {
                        const t = i / n;
                        const x = t * width;
                        const envelope = Math.sin(Math.PI * t); // 0 en bordes, 1 al centro
                        const y = mid + Math.sin(t * Math.PI * 2 * 1.5 + ph * 1.3)
                            * amp * (0.25 + 0.75 * envelope);
                        if (i === 0) {
                            ctx.moveTo(x, y);
                        } else {
                            ctx.lineTo(x, y);
                        }
                    }
                    ctx.stroke();
                }
            }
        }
    }

    // ── Aura ────────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: root.theme === "aura"
        sourceComponent: Component {
            Item {
                anchors.fill: parent

                Canvas {
                    id: auraCanvas
                    anchors.centerIn: parent
                    width: Math.min(root.width, root.height) * 1.85
                    height: width
                    property real ph: root.phase
                    property real lvl: root.shownLevel
                    property color col: Kirigami.Theme.highlightColor
                    property bool act: root.active
                    property bool rec: root.recording
                    onPhChanged: requestPaint()
                    onLvlChanged: requestPaint()
                    onColChanged: requestPaint()
                    onActChanged: requestPaint()
                    onRecChanged: requestPaint()
                    onVisibleChanged: requestPaint()
                    Component.onCompleted: requestPaint()

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        // El halo nace recién con la voz: nada en reposo ni en
                        // silencio mientras se graba.
                        if (!rec) {
                            return;
                        }
                        const r = width / 2;
                        // umbral por encima del ruido ambiente: el halo solo
                        // aparece cuando hay voz de verdad
                        const voice = Math.max(0, Math.min(1, (lvl - 0.20) / 0.45));
                        if (voice <= 0.02) {
                            return;
                        }
                        const breath = 0.5 + 0.5 * Math.sin(ph * 0.55);
                        const inten = voice * (0.72 + 0.28 * breath);
                        const a = 0.06 + 0.42 * inten;
                        const rr = r * (0.70 + 0.30 * inten);
                        const grad = ctx.createRadialGradient(r, r, rr * 0.20, r, r, rr);
                        grad.addColorStop(0.0, root.colorCss(col, a));
                        grad.addColorStop(0.5, root.colorCss(col, a * 0.45));
                        grad.addColorStop(1.0, root.colorCss(col, 0));
                        ctx.fillStyle = grad;
                        ctx.beginPath();
                        ctx.arc(r, r, rr, 0, Math.PI * 2);
                        ctx.fill();
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    // ~22 px: el mismo tamaño que los iconos de la bandeja de Plasma
                    width: Math.min(root.width, root.height) * 0.98
                    height: width
                    radius: width / 2
                    color: root.stateColor

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: parent.width * 0.62
                        height: width
                        source: "audio-input-microphone-symbolic"
                        color: root.onColor
                    }
                }
            }
        }
    }
}
