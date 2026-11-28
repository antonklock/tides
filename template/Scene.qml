// __NAME__: see scene.frag.

import QtQuick

ShaderEffect {
    // Shared uniforms: the runner (shell.qml) drives time, intro and revision.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    property vector2d resolution: Qt.vector2d(width, height)
    fragmentShader: Qt.resolvedUrl("scene.frag.qsb") + "?rev=" + revision

    // Scene uniforms: declare each here and in scene.frag's uniform block.
    // property real spin: 0

    // New random values: on every launch, and on R / click in the preview.
    function roll() {
        seed = Math.random() * 1000;
        // spin = Math.random() * 2 - 1;
    }
}
