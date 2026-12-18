import QtQuick
import QtQuick.Effects

// Pill-shaped dictation overlay: status dot, mirrored level bars, and a
// state label. Colors come from the package manifest's [colors] table.
Item {
    id: root

    // Set by the Voxtype Quickshell host.
    property string daemonState: "idle"
    property var audio: null
    property var theme: null
    property var recipe: null
    property string assetRoot: ""

    readonly property int barCount: 24
    readonly property bool processing: daemonState === "transcribing"
    readonly property color accent: _color("accent", "#7aa2f7")
    readonly property color secondary: _color("secondary", "#7dcfff")
    readonly property color busy: _color("transcribing", "#bb9af7")
    readonly property color stateColor: processing ? busy : accent
    readonly property color gradientEnd: processing ? accent : secondary

    property var samples: []
    property real phase: 0.0

    function _color(role, fallback) {
        return theme && theme.color ? theme.color(role, fallback) : fallback;
    }

    function _config(key, fallback) {
        return theme && theme.config && theme.config[key] !== undefined ? theme.config[key] : fallback;
    }

    function _alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    Connections {
        target: root.audio
        enabled: root.audio !== null

        function onFrameReceived(peak, rms, vad, tsMs) {
            const next = root.samples.slice();
            next.push(Math.max(0, Math.min(1, peak)));
            while (next.length > root.barCount)
                next.shift();
            root.samples = next;
        }

        function onDisconnected() {
            root.samples = [];
        }
    }

    onDaemonStateChanged: {
        if (daemonState === "idle" || daemonState === "")
            samples = [];
    }

    Timer {
        interval: 16
        running: root.visible
        repeat: true
        onTriggered: {
            root.phase += 0.016;
            bars.requestPaint();
        }
    }

    Rectangle {
        id: pill

        readonly property string position: String(root._config("position", "bottom-center"))
        readonly property real margin: Math.max(0, Number(root._config("margin_px", 24)))

        width: content.implicitWidth + 30
        height: 40
        radius: height / 2
        x: position.indexOf("left") >= 0 ? margin : position.indexOf("right") >= 0 ? root.width - width - margin : (root.width - width) / 2
        y: position.indexOf("top") === 0 ? margin : root.height - height - margin
        color: root._color("background", "#d916161e")
        border.width: 1
        border.color: root._alpha(root.stateColor, 0.4)

        Behavior on border.color {
            ColorAnimation {
                duration: 200
            }
        }

        Row {
            id: content

            anchors.centerIn: parent
            spacing: 10

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: 10
                radius: 5
                color: root.stateColor
                opacity: root.processing ? 0.55 + 0.45 * Math.abs(Math.sin(root.phase * 3)) : 1
            }

            Canvas {
                id: bars

                anchors.verticalCenter: parent.verticalCenter
                width: 150
                height: 24
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const n = root.barCount;
                    const barWidth = 3;
                    const gap = (width - n * barWidth) / (n - 1);
                    const gradient = ctx.createLinearGradient(0, 0, width, 0);
                    gradient.addColorStop(0, root.stateColor);
                    gradient.addColorStop(1, root.gradientEnd);
                    ctx.fillStyle = gradient;
                    const s = root.samples;
                    for (let i = 0; i < n; i++) {
                        // Newest audio sits in the middle and spreads outward.
                        const fromCenter = Math.abs(i - (n - 1) / 2);
                        let level;
                        if (root.processing) {
                            level = 0.18 + 0.5 * Math.pow(Math.max(0, Math.sin(root.phase * 4 - i * 0.45)), 3);
                        } else {
                            const sample = s.length > 0 ? s[Math.max(0, s.length - 1 - Math.round(fromCenter * 2))] || 0 : 0;
                            const weight = 1.5 - fromCenter / n;
                            level = Math.max(0.12, Math.min(1, Math.sqrt(sample) * weight));
                        }
                        const h = Math.max(3, level * height);
                        ctx.beginPath();
                        ctx.roundedRect(i * (barWidth + gap), (height - h) / 2, barWidth, h, 1.5, 1.5);
                        ctx.fill();
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 76
                text: root.processing ? "Processing" : "Listening"
                color: root._color("foreground", "#c0caf5")
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }
    }

    MultiEffect {
        source: pill
        anchors.fill: pill
        z: -1
        shadowEnabled: true
        shadowBlur: 1.0
        shadowColor: root._alpha(root.stateColor, 0.45)
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
    }
}
