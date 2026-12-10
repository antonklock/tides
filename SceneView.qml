// Loads scenes/<name>/Scene.qml and drives its shared uniforms: time, intro
// (the reveal, replayed on reroll) and revision (bumped after a recompile so
// Qt loads the new shader instead of its cached copy; a timestamp keeps it
// unique across QML reloads too). Used by shell.qml and Greeter.qml.
//
// seed / startTime / playIntro let a view pick up a scene that another
// process was showing (the lock screen taking over from the screensaver):
// same random values, same moment, already revealed.

import QtQuick

Loader {
    id: view

    property string name
    property real revision: Date.now()
    property real seed: -1          // -1: roll new random values
    property real startTime: 0
    property bool playIntro: true

    source: Qt.resolvedUrl("scenes/" + name + "/Scene.qml")

    // Pointer position for scenes that react to hovering (a `pointer`
    // property); x < 0 = the pointer left. Others ignore it.
    function pointAt(x, y) {
        if (item && item.pointer !== undefined) item.pointer = Qt.point(x, y);
    }

    function reroll() {
        if (!item) return;
        item.roll();
        introAnim.restart();
    }

    onLoaded: {
        item.revision = Qt.binding(() => view.revision);
        if (seed < 0 && playIntro) { reroll(); return; }
        if (seed >= 0) item.seed = seed; else item.roll();
        if (playIntro) introAnim.restart(); else item.intro = 1;
    }

    NumberAnimation {
        target: view.item
        property: "time"
        from: view.startTime; to: view.startTime + 100000; duration: 100000000; loops: Animation.Infinite
        running: view.status === Loader.Ready
    }
    NumberAnimation {
        id: introAnim
        target: view.item
        property: "intro"
        from: 0; to: 1; duration: 2200; easing.type: Easing.OutCubic
    }
}
