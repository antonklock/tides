// ravine: flying down a layered ravine over a liquid horizon. See scene.frag.

import QtQuick

ShaderEffect {
    // Shared uniforms: the runner (shell.qml) drives time, intro and revision.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    property vector2d resolution: Qt.vector2d(width, height)
    fragmentShader: Qt.resolvedUrl("scene.frag.qsb") + "?rev=" + revision

    // New random values: on every launch, and on R / click in the preview.
    // seed picks the section shapes and the star layout.
    function roll() {
        seed = Math.random() * 1000;
    }
}
