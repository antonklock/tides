// Cross-platform player: the preview window without Quickshell, for
// Windows and macOS (and Linux). Started by play.py, which provides
// `tides` (scene list, current scene, shader errors, recompiles on save).
//
// No controls: it plays the scene it was started with.

import QtQuick
import QtQuick.Window

Window {
    id: win
    title: "tides: " + tides.scene
    color: "black"
    width: 1280
    height: 720
    visible: true

    Connections {
        target: tides
        // A shader was rebuilt or changed: load it again.
        function onReloaded() { loader.revision = Date.now(); }
    }

    SceneView {
        id: loader
        anchors.fill: parent
        focus: true
        name: tides.scene
    }

    // Hovering, for scenes that react to it.
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onPositionChanged: (mouse) => loader.pointAt(mouse.x, mouse.y)
        onExited: loader.pointAt(-1, -1)
    }

    // Compile errors, shown until the next good save.
    Text {
        visible: tides.error !== ""
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
        text: tides.error
        color: "#ff6b6b"
        font.family: "monospace"
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }
}
