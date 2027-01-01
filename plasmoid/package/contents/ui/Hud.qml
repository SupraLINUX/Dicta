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
    // grosor de los paneles en cada borde: el HUD siempre queda fuera de ellos
    property int panelTop: 0
    property int panelBottom: 0
    property int panelLeft: 0
    property int panelRight: 0

    readonly property bool active: state === "recording" || state === "transcribing"
    visible: showHud && active

    width: 460
    height: 78
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.Tool
    color: "transparent"

    // Anclas nativas de layer-shell: el compositor posiciona la superficie
    // pegada a los bordes/esquinas (y respeta la zona reservada del panel).
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.exclusionZone: -1

    function applyPosition() {
        const m = 18;
        let a = 0;
        let margins = ({ left: 0, top: 0, right: 0, bottom: 0 });
        if (anchor === "center") {
            // centrada en el área libre (descontando los paneles)
            const sw = (screen && screen.width) ? screen.width : 1920;
            const sh = (screen && screen.height) ? screen.height : 1080;
            a = LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft;
            margins.left = Math.max(0, panelLeft + Math.round((sw - panelLeft - panelRight - width) / 2));
            margins.top = Math.max(0, panelTop + Math.round((sh - panelTop - panelBottom - height) / 2));
        } else {
            if (anchor === "top-left" || anchor === "top" || anchor === "top-right") {
                a |= LayerShell.Window.AnchorTop;
                margins.top = m + panelTop;
            }
            if (anchor === "bottom-left" || anchor === "bottom" || anchor === "bottom-right") {
                a |= LayerShell.Window.AnchorBottom;
                margins.bottom = m + panelBottom;
            }
            if (anchor === "top-left" || anchor === "left" || anchor === "bottom-left") {
                a |= LayerShell.Window.AnchorLeft;
                margins.left = m + panelLeft;
            }
            if (anchor === "top-right" || anchor === "right" || anchor === "bottom-right") {
                a |= LayerShell.Window.AnchorRight;
                margins.right = m + panelRight;
            }
        }
        LayerShell.Window.anchors = a;
        LayerShell.Window.margins = margins;
    }

    onAnchorChanged: applyPosition()
    onPanelTopChanged: applyPosition()
    onPanelBottomChanged: applyPosition()
    onPanelLeftChanged: applyPosition()
    onPanelRightChanged: applyPosition()
    onWidthChanged: applyPosition()
    onHeightChanged: applyPosition()
    onScreenChanged: applyPosition()
    onVisibleChanged: {
        if (visible) {
            applyPosition();
        }
    }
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
