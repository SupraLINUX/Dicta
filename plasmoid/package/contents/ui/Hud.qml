import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.layershell 1.0 as LayerShell

// Cápsula flotante opcional (se activa en Configuraciones). Aparece mientras
// se dicta y se puede arrastrar con el mouse a cualquier lugar de la pantalla;
// la posición queda guardada en la config (hud_x / hud_y).
Window {
    id: hud

    property string state: "idle"
    property string partialText: ""
    property string committedText: ""
    property real level: 0
    property string language: ""
    property bool showHud: false
    property string iconTheme: "aura"

    // posición guardada desde la config (-1 = automática: derecha, centrada)
    property real savedX: -1
    property real savedY: -1
    property real posX: -1
    property real posY: -1
    property bool dragging: false

    readonly property bool active: state === "recording" || state === "transcribing"
    visible: showHud && active

    width: 460
    height: 78
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.Tool
    color: "transparent"

    // Anclada arriba-izquierda: los márgenes de layer-shell la posicionan en
    // cualquier coordenada (x, y) y el arrastre los va actualizando.
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.exclusionZone: -1

    Plasma5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function(source, data) {
            exec.disconnectSource(source);
        }
    }

    function clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v));
    }

    function applyPosition() {
        const sw = (screen && screen.width) ? screen.width : 1920;
        const sh = (screen && screen.height) ? screen.height : 1080;
        if (posX < 0) {
            posX = Math.round(sw - width - 18);
        }
        if (posY < 0) {
            posY = Math.round((sh - height) / 2);
        }
        posX = clamp(posX, 0, Math.max(0, sw - width));
        posY = clamp(posY, 0, Math.max(0, sh - height));
        LayerShell.Window.margins = ({ left: Math.round(posX), top: Math.round(posY), right: 0, bottom: 0 });
    }

    function savePosition() {
        exec.connectSource("dicta config set hud_x " + Math.round(posX));
        exec.connectSource("dicta config set hud_y " + Math.round(posY));
    }

    onPosXChanged: applyPosition()
    onPosYChanged: applyPosition()
    onWidthChanged: applyPosition()
    onHeightChanged: applyPosition()
    onSavedXChanged: {
        if (!dragging && savedX >= 0) {
            posX = savedX;
            applyPosition();
        }
    }
    onSavedYChanged: {
        if (!dragging && savedY >= 0) {
            posY = savedY;
            applyPosition();
        }
    }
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

        // Arrastrar con el mouse para mover la cápsula. Los eventos se
        // agrupan una vez por frame (~16 ms): mover la superficie en Wayland
        // es asíncrono y aplicar cada evento por separado la hacía saltar.
        MouseArea {
            id: dragArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real grabDX: 0
            property real grabDY: 0
            property real lastX: 0
            property real lastY: 0
            property bool hasPending: false

            Timer {
                id: dragTick
                interval: 16
                repeat: false
                onTriggered: {
                    if (!dragArea.pressed || !dragArea.hasPending) {
                        return;
                    }
                    dragArea.hasPending = false;
                    const dx = dragArea.lastX - dragArea.grabDX;
                    const dy = dragArea.lastY - dragArea.grabDY;
                    if (dx !== 0) {
                        hud.posX = hud.posX + dx;
                    }
                    if (dy !== 0) {
                        hud.posY = hud.posY + dy;
                    }
                }
            }

            onPressed: function(mouse) {
                grabDX = mouse.x;
                grabDY = mouse.y;
                lastX = mouse.x;
                lastY = mouse.y;
                hasPending = false;
                dragTick.stop();
                hud.dragging = true;
            }
            onPositionChanged: function(mouse) {
                if (!pressed) {
                    return;
                }
                lastX = mouse.x;
                lastY = mouse.y;
                hasPending = true;
                if (!dragTick.running) {
                    dragTick.start();
                }
            }
            onReleased: {
                if (hasPending) {
                    hud.posX = hud.posX + (lastX - grabDX);
                    hud.posY = hud.posY + (lastY - grabDY);
                    hasPending = false;
                }
                dragTick.stop();
                hud.dragging = false;
                hud.applyPosition();
                hud.savePosition();
            }
            onCanceled: {
                dragTick.stop();
                hasPending = false;
                hud.dragging = false;
            }
        }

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
