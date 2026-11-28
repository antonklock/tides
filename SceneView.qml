// Loads scenes/<name>/Scene.qml and drives its shared uniforms: time, intro
// (the reveal, replayed on reroll) and revision (bumped after a recompile so
// Qt loads the new shader instead of its cached copy; a timestamp keeps it
// unique across QML reloads too). Used by shell.qml and Greeter.qml.

import QtQuick

Loader {
    id: view

    property string name
    property real revision: Date.now()

    source: Qt.resolvedUrl("scenes/" + name + "/Scene.qml")

    function reroll() {
        if (!item) return;
        item.roll();
        introAnim.restart();
    }

    onLoaded: {
        item.revision = Qt.binding(() => view.revision);
        reroll();
    }

    NumberAnimation {
        target: view.item
        property: "time"
        from: 0; to: 100000; duration: 100000000; loops: Animation.Infinite
        running: view.status === Loader.Ready
    }
    NumberAnimation {
        id: introAnim
        target: view.item
        property: "intro"
        from: 0; to: 1; duration: 2200; easing.type: Easing.OutCubic
    }
}
