import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.layershell 1.0 as LayerShell

// Cápsula flotante opcional (se activa en Configuraciones). Aparece mientras
// se dicta, en la posición elegida (esquina, borde o centro) y siguiendo el
// tema claro/oscuro del sistema.
Window {
    id: hud

    property string state: "idle"
    property string partialText: ""
    property string committedText: ""
    property real level: 0
    property string language: ""
    property bool showHud: false
    property string iconTheme: "aura"
    // top-left | top | top-right | left | center | right | bottom-left | bottom | bottom-right
    property string anchor: "bottom-right"

    readonly property bool active: state === "recording" || state === "transcribing"
    visible: showHud && active

    width: 460
    height: 78
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.Tool
    color: "transparent"

    // Anclada arriba-izquierda: los márgenes de layer-shell la posicionan en
    // cualquier coordenada calculada a partir del ancla elegida.
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.exclusionZone: -1

    function applyPosition() {
        const sw = (screen && screen.width) ? screen.width : 1920;
        const sh = (screen && screen.height) ? screen.height : 1080;
        const m = 18;
        let x;
        let y;
        switch (anchor) {
        case "top-left":
        case "left":
        case "bottom-left":
            x = m;
            break;
        case "top-right":
        case "right":
        case "bottom-right":
            x = sw - width - m;
            break;
        default:
            x = (sw - width) / 2;
        }
        switch (anchor) {
        case "top-left":
        case "top":
        case "top-right":
            y = m;
            break;
        case "bottom-left":
        case "bottom":
        case "bottom-right":
            y = sh - height - m;
            break;
        default:
            y = (sh - height) / 2;
        }
        x = Math.max(0, Math.min(x, Math.max(0, sw - width)));
        y = Math.max(0, Math.min(y, Math.max(0, sh - height)));
        LayerShell.Window.margins = ({ left: Math.round(x), top: Math.round(y), right: 0, bottom: 0 });
    }

    onAnchorChanged: applyPosition()
    onWidthChanged: applyPosition()
    onHeightChanged: applyPosition()
    onVisibleChanged: {
        if (visible) {
            applyPosition();
        }
    }
    onScreenChanged: applyPosition()
    Component.onCompleted: applyPosition()

    Rectangle {
        id: pill
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        anchors.rightMargin: 18
        radius: height / 2
        // Sigue el esquema claro/oscuro del sistema (Kirigami.Theme)
        color: Qt.rgba(Kirigami.Theme.backgroundColor.r, Kirigami.Theme.backgroundColor.g,
                       Kirigami.Theme.backgroundColor.b, 0.94)
        border.width: 1
        border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                              Kirigami.Theme.textColor.b, 0.18)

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
                // Mismo tema que el icono del panel/tray
                Loader {
                    anchors.centerIn: parent
                    width: 28
                    height: 24
                    sourceComponent: hud.iconTheme === "wave"
                        ? waveIcon
                        : (hud.iconTheme === "aura" ? auraIcon : barsIcon)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: hud.state === "recording" ? i18n("Escuchando…") : i18n("Transcribiendo…")
                    color: Kirigami.Theme.textColor
                    font.weight: Font.DemiBold
                    font.pointSize: 10
                    elide: Text.ElideRight
                }
                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: hud.liveLine()
                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                   Kirigami.Theme.textColor.b, 0.75)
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

    Component {
        id: barsIcon
        Waveform {
            anchors.fill: parent
            recording: hud.state === "recording"
            transcribing: hud.state === "transcribing"
            level: hud.level
            barColor: "white"
        }
    }
    Component {
        id: waveIcon
        DictaIcon {
            anchors.fill: parent
            theme: "wave"
            recording: hud.state === "recording"
            transcribing: hud.state === "transcribing"
            level: hud.level
            idleColor: "#ffffff"
            activeColor: "#ffffff"
        }
    }
    Component {
        id: auraIcon
        Item {
            Kirigami.Icon {
                anchors.centerIn: parent
                width: 18
                height: 18
                source: "audio-input-microphone-symbolic"
                color: "white"
            }
        }
    }
}
