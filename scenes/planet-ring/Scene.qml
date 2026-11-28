// planet-ring: ringed planet over a liquid horizon. See scene.frag.

import QtQuick

ShaderEffect {
    // Shared uniforms: the runner (shell.qml) drives time, intro and revision.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    property vector2d resolution: Qt.vector2d(width, height)
    fragmentShader: Qt.resolvedUrl("scene.frag.qsb") + "?rev=" + revision

    // Scene uniforms.
    property real ringTilt: 0.33  // radians, + = right side up
    property real ringFlat: 0.24  // ellipse height / width: lower = more edge-on

    // New random values: on every launch, and on R / click in the preview.
    function roll() {
        seed = Math.random() * 1000;
        // 3 - 29 degrees, either direction.
        ringTilt = (3 + Math.random() * 26) * Math.PI / 180 * (Math.random() < 0.5 ? -1 : 1);
        ringFlat = 0.16 + Math.random() * 0.16;
    }
}
