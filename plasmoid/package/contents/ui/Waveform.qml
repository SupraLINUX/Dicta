import QtQuick
import org.kde.kirigami as Kirigami

// Icono de forma de onda (barras) que se mueve con el nivel del micrófono.
// Se usa en el icono del panel, en la cápsula HUD y en el popup.
Item {
    id: root

    property real level: 0
    property bool recording: false
    property bool transcribing: false
    property bool active: recording || transcribing
    property color barColor: Kirigami.Theme.textColor
    property int barCount: 7
    property real phase: 0
    property real shownLevel: 0

    readonly property real gap: Math.max(0.9, width / (barCount * 5.5))
    readonly property real barW: Math.max(1.0, (width - gap * (barCount - 1)) / barCount)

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
        interval: 70
        repeat: true
        running: root.active
        onTriggered: root.phase += 0.6
    }

    Row {
        anchors.centerIn: parent
        spacing: root.gap

        Repeater {
            model: root.barCount

            Item {
                id: slot
                required property int index
                width: root.barW
                height: root.height

                readonly property real centerFactor: {
                    const mid = (root.barCount - 1) / 2;
                    const dist = Math.abs(index - mid) / Math.max(1, mid);
                    return 0.42 + 0.58 * (1 - dist);
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: slot.width
                    radius: width / 2
                    color: root.barColor
                    opacity: root.active ? 1.0 : 0.75
                    height: {
                        const minH = root.height * 0.16;
                        const maxH = root.height;
                        if (!root.active) {
                            return Math.max(2, minH + (maxH - minH) * 0.22 * slot.centerFactor);
                        }
                        if (root.transcribing && !root.recording) {
                            const b = 0.24 + 0.10 * Math.sin(root.phase + slot.index * 1.3);
                            return Math.max(2, minH + (maxH - minH) * b * slot.centerFactor);
                        }
                        const wobble = 0.88 + 0.12 * Math.sin(root.phase * 1.6 + slot.index * 1.9);
                        const env = 0.14 + 0.86 * Math.max(0, Math.min(1, root.shownLevel));
                        return Math.max(2, minH + (maxH - minH) * env * slot.centerFactor * wobble);
                    }
                    Behavior on height {
                        NumberAnimation { duration: 90; easing.type: Easing.OutQuad }
                    }
                }
            }
        }
    }
}
