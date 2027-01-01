import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3

// Cápsula flotante opcional (se activa en Configuraciones). Usa PlasmaCore.Dialog
// para heredar del tema de Plasma el fondo (color/transparencia), el
// desenfoque detrás (si el tema lo tiene activado) y la sombra.
PlasmaCore.Dialog {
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

    location: PlasmaCore.Types.Floating
    type: PlasmaCore.Dialog.Tooltip
    backgroundHints: PlasmaCore.Dialog.StandardBackground
    hideOnWindowDeactivate: false
    flags: Qt.WindowDoesNotAcceptFocus

    mainItem: Item {
        id: content
        width: 430
        height: 48

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            spacing: 12

            Item {
                Layout.preferredWidth: 40
                Layout.preferredHeight: 40
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    anchors.centerIn: parent
                    width: 40
                    height: 40
                    radius: 20
                    color: hud.state === "recording" ? "#ff453a" : "#0a84ff"
                    scale: hud.state === "recording" ? 1.0 + hud.level * 0.09 : 1.0
                    Behavior on scale { NumberAnimation { duration: 70 } }
                }
                Loader {
                    anchors.centerIn: parent
                    width: 26
                    height: 22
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
                // Siempre presente (aunque esté vacío) para reservar la segunda
                // línea y que "Escuchando…" no se mueva al aparecer el texto.
                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    text: hud.liveLine()
                    color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                                   Kirigami.Theme.textColor.b, 0.75)
                    font.pointSize: 10
                    elide: Text.ElideLeft
                    horizontalAlignment: Text.AlignLeft
                }
            }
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

    function applyPosition() {
        const sw = (screen && screen.width) ? screen.width : 1920;
        const sh = (screen && screen.height) ? screen.height : 1080;
        const w = width;
        const h = height;
        const m = 18;
        let x;
        let y;
        if (anchor === "top-left" || anchor === "left" || anchor === "bottom-left") {
            x = m + panelLeft;
        } else if (anchor === "top-right" || anchor === "right" || anchor === "bottom-right") {
            x = sw - w - m - panelRight;
        } else {
            x = panelLeft + (sw - panelLeft - panelRight - w) / 2;
        }
        if (anchor === "top-left" || anchor === "top" || anchor === "top-right") {
            y = m + panelTop;
        } else if (anchor === "bottom-left" || anchor === "bottom" || anchor === "bottom-right") {
            y = sh - h - m - panelBottom;
        } else {
            y = panelTop + (sh - panelTop - panelBottom - h) / 2;
        }
        x = Math.max(0, Math.min(Math.round(x), Math.max(0, sw - w)));
        y = Math.max(0, Math.min(Math.round(y), Math.max(0, sh - h)));
        hud.x = x;
        hud.y = y;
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
            Qt.callLater(applyPosition);
        }
    }
    Component.onCompleted: Qt.callLater(applyPosition)

    function liveLine() {
        var tail = committedText.length > 90 ? committedText.slice(committedText.length - 90) : committedText;
        var p = partialText || "";
        var line = p.length > 0 ? (tail.length > 0 ? tail + " " + p : p) : tail;
        return line.replace(/\s+/g, " ").trim();
    }
}
