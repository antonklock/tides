// The screensaver: black fades in over whatever is below, then the scene plays
// its intro. On wake the intro plays backwards to black, then the black fades
// out. Used by shell.qml (screensaver mode, one per monitor). The login and
// lock screens have their own screensaver state instead (Greeter.qml).
//
// enter() starts it. Any key, click, scroll or mouse movement emits
// wakeRequested (input in the first second is ignored: the overlay appearing
// under the pointer reports a hover, and a key may still be in flight); the
// owner then calls leave(), and `gone` fires once it's gone. The key that
// wakes it is swallowed, so it doesn't reach whatever is below.
//
// It plays until something wakes it (on the desktop hypridle turns the monitor
// off meanwhile). With TIDES_SAVER_DARK set to some seconds, the scene fades
// out to plain black after that long and stops drawing.

import QtQuick
import Quickshell

Item {
    id: saver

    property string scene
    property bool shown: false
    // The scene item, so shell.qml's `state` can report its seed and time.
    readonly property var item: view.item
    // Fully black: what's below can stop drawing.
    readonly property bool covering: shown && black.opacity >= 1
    readonly property int darkAfter: {
        const v = parseInt(Quickshell.env("TIDES_SAVER_DARK"));
        return isNaN(v) ? 0 : v;
    }

    signal wakeRequested
    signal gone

    visible: shown

    function enter() {
        if (shown && !leaveAnim.running) return;
        leaveAnim.stop();
        darkAnim.stop();
        shown = true;
        mouse.start = Qt.point(-1, -1);
        grace.restart();
        keys.forceActiveFocus();
        enterAnim.restart();
        if (darkAfter > 0) darkTimer.restart();
    }

    function leave() {
        if (!shown || leaveAnim.running) return;
        enterAnim.stop();
        darkTimer.stop();
        darkAnim.stop();
        leaveAnim.start();
    }

    function request() {
        if (!grace.running) wakeRequested();
    }

    Timer {
        id: grace
        interval: 1000
    }

    Timer {
        id: darkTimer
        interval: saver.darkAfter * 1000
        onTriggered: darkAnim.start()
    }

    Rectangle {
        id: black
        anchors.fill: parent
        color: "black"
        opacity: 0
    }

    // Driven here rather than by SceneView, which starts the intro as soon
    // as it loads.
    Loader {
        id: view
        anchors.fill: parent
        visible: false
        source: Qt.resolvedUrl("scenes/" + saver.scene + "/Scene.qml")
    }

    NumberAnimation {
        id: sceneTime
        target: view.item
        property: "time"
        from: 0; to: 100000; duration: 100000000; loops: Animation.Infinite
    }

    SequentialAnimation {
        id: enterAnim
        NumberAnimation { target: black; property: "opacity"; to: 1; duration: 750; easing.type: Easing.InOutQuad }
        ScriptAction {
            script: {
                if (view.item) {
                    view.item.roll();
                    view.item.intro = 0;
                }
                view.opacity = 1;
                view.visible = true;
                sceneTime.restart();
            }
        }
        NumberAnimation { target: view.item; property: "intro"; from: 0; to: 1; duration: 2200; easing.type: Easing.OutCubic }
    }

    // Long screensaver: fade the scene to black and stop rendering it.
    SequentialAnimation {
        id: darkAnim
        NumberAnimation { target: view; property: "opacity"; to: 0; duration: 4000; easing.type: Easing.InOutQuad }
        ScriptAction { script: { view.visible = false; sceneTime.stop(); } }
    }

    SequentialAnimation {
        id: leaveAnim
        NumberAnimation { target: view.item; property: "intro"; to: 0; duration: 700; easing.type: Easing.InQuad }
        ScriptAction { script: { view.visible = false; sceneTime.stop(); } }
        NumberAnimation { target: black; property: "opacity"; to: 0; duration: 200; easing.type: Easing.InOutQuad }
        ScriptAction { script: { saver.shown = false; saver.gone(); } }
    }

    Item {
        id: keys
        anchors.fill: parent
        Keys.onPressed: (event) => { event.accepted = true; saver.request(); }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.BlankCursor
        // Movement counts once the pointer has gone a few pixels from where
        // it first showed up, so jitter doesn't wake it.
        property point start: Qt.point(-1, -1)
        onPositionChanged: (m) => {
            if (start.x < 0 || grace.running) { start = Qt.point(m.x, m.y); return; }
            if (Math.abs(m.x - start.x) + Math.abs(m.y - start.y) > 6) saver.request();
        }
        onPressed: saver.request()
        onWheel: saver.request()
    }
}
