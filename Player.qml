// Cross-platform player: the preview window without Quickshell, for
// Windows and macOS (and Linux). Started by play.py, which provides
// `tides` (scene list, current scene, shader errors, recompiles on save).
//
// Click or R: new random values + replay the intro. [ and ]: previous /
// next scene. F or F11: full screen. Esc: leave full screen, or quit.

import QtQuick
import QtQuick.Window

Window {
    id: win
    title: "tides: " + tides.scene
    color: "black"
    width: 1280
    height: 720
    visible: true

    function step(delta) {
        const list = tides.scenes;
        const n = list.length;
        if (n === 0) return;
        const i = Math.max(0, list.indexOf(tides.scene));
        tides.scene = list[(i + delta + n) % n];
        hint.flash();
    }

    function toggleFullScreen() {
        win.visibility = win.visibility === Window.FullScreen ? Window.Windowed : Window.FullScreen;
    }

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

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_R) loader.reroll();
            else if (event.key === Qt.Key_BracketRight) win.step(1);
            else if (event.key === Qt.Key_BracketLeft) win.step(-1);
            else if (event.key === Qt.Key_F || event.key === Qt.Key_F11) win.toggleFullScreen();
            else if (event.key === Qt.Key_Escape) {
                if (win.visibility === Window.FullScreen) win.visibility = Window.Windowed;
                else Qt.quit();
            }
            else return;
            event.accepted = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onClicked: loader.reroll()
        onDoubleClicked: win.toggleFullScreen()
        onPositionChanged: (mouse) => loader.pointAt(mouse.x, mouse.y)
        onExited: loader.pointAt(-1, -1)
    }

    // Scene name and keys, shown for a few seconds after a switch.
    Text {
        id: hint
        anchors { left: parent.left; bottom: parent.bottom; margins: 14 }
        text: tides.scene + "   ·   R new roll   ·   [ ] switch scene   ·   F full screen"
        color: "#8a9199"
        font.family: "monospace"
        font.pixelSize: 12
        opacity: 0

        function flash() { fade.restart(); }

        SequentialAnimation {
            id: fade
            running: true
            NumberAnimation { target: hint; property: "opacity"; to: 1; duration: 200 }
            PauseAnimation { duration: 2500 }
            NumberAnimation { target: hint; property: "opacity"; to: 0; duration: 800 }
        }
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
