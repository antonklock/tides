// tides runner (Quickshell). Started by the `tides` script, which sets:
//   TIDES_MODE   preview | splash | background | greeter | greeter-preview
//   TIDES_SCENE  folder name under scenes/
//
// preview     a normal window. Recompiles and reloads the scene's shader on
//             save. Click or R: new random values + replay the intro.
//             [ and ]: previous / next scene.
// splash      full screen on every monitor, above the wallpaper and below
//             windows. Fades out on `tides done` (or after 20 s).
// background  like splash but stays up: an animated wallpaper.
// screensaver full screen on every monitor, above windows. Fades in over the
//             desktop; any key, click, scroll or mouse movement fades it out
//             and quits.
// greeter     the greetd login screen (Greeter.qml), run inside cage.
// greeter-preview  the login screen in a normal window, with pretend logins.
// lock        the lock screen: the login screen on a Wayland session lock,
//             unlocked with PAM. TIDES_SAVER_SCENE is its screensaver state;
//             TIDES_LOCK_IDLE=1 starts in it, continuing the screensaver
//             from TIDES_SAVER_SEED / TIDES_SAVER_TIME.
// lock-preview  the lock screen in a normal window, with pretend unlocks.

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property string mode: Quickshell.env("TIDES_MODE") || "preview"
    property string scene: Quickshell.env("TIDES_SCENE") || "planet-ring"
    property bool leaving: false

    // The screensaver's scene item, so `state` can report where it is.
    property var saverItem: null
    signal saverRequested()

    function localPath(rel) {
        return Qt.resolvedUrl(rel).toString().replace(/^file:\/\//, "");
    }

    IpcHandler {
        target: "tides"
        function done(): void { root.leaving = true; }
        // Screensaver: "<scene> <seed> <time>", for the lock screen to
        // carry on from.
        function state(): string {
            const it = root.saverItem;
            return it ? root.scene + " " + it.seed + " " + it.time : "";
        }
        // Lock screen: go to the screensaver state.
        function saver(): void { root.saverRequested(); }
    }

    // Safety net: a splash never stays up if nobody says done.
    Timer {
        interval: 20000
        running: root.mode === "splash"
        onTriggered: root.leaving = true
    }

    // splash / background: one full-screen layer per monitor.
    Variants {
        model: root.mode === "splash" || root.mode === "background" ? Quickshell.screens : []

        PanelWindow {
            required property var modelData
            screen: modelData

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            // Bottom, not Background: the wallpaper tool (hyprpaper) also
            // draws on Background and would cover the scene.
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "tides-" + root.mode
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "black"

            SceneView {
                anchors.fill: parent
                name: root.scene
                opacity: root.leaving ? 0 : 1
                Behavior on opacity {
                    NumberAnimation {
                        duration: 900
                        easing.type: Easing.InOutQuad
                        onRunningChanged: if (!running && root.leaving) Qt.quit()
                    }
                }
            }
        }
    }

    // screensaver: one full-screen overlay per monitor that takes the
    // keyboard, so the key that dismisses it doesn't reach the window below.
    // Input is ignored for the first second: the layer opening under the
    // pointer reports a hover, and a key may still be in flight.
    Timer {
        id: saverGrace
        interval: 1000
        running: root.mode === "screensaver"
    }

    Variants {
        model: root.mode === "screensaver" ? Quickshell.screens : []

        PanelWindow {
            id: saver
            required property var modelData
            screen: modelData

            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "tides-screensaver"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: "transparent"

            function wake() {
                if (!saverGrace.running) root.leaving = true;
            }

            // In: black fades in over the desktop, then the scene plays its
            // intro. Out (on wake): the intro plays backwards to black, then
            // the black fades out. The scene is driven here rather than by
            // SceneView, which starts the intro as soon as it loads.
            Rectangle {
                id: black
                anchors.fill: parent
                color: "black"
                opacity: 0
            }

            Loader {
                id: scene
                anchors.fill: parent
                visible: false
                source: Qt.resolvedUrl("scenes/" + root.scene + "/Scene.qml")
                onLoaded: { item.roll(); root.saverItem = item; }
            }

            NumberAnimation {
                id: sceneTime
                target: scene.item
                property: "time"
                from: 0; to: 100000; duration: 100000000; loops: Animation.Infinite
            }

            SequentialAnimation {
                id: enter
                running: true
                NumberAnimation { target: black; property: "opacity"; to: 1; duration: 750; easing.type: Easing.InOutQuad }
                ScriptAction { script: { scene.visible = true; sceneTime.start(); } }
                NumberAnimation { target: scene.item; property: "intro"; from: 0; to: 1; duration: 2200; easing.type: Easing.OutCubic }
            }

            SequentialAnimation {
                id: leave
                NumberAnimation { target: scene.item; property: "intro"; to: 0; duration: 700; easing.type: Easing.InQuad }
                ScriptAction { script: scene.visible = false }
                NumberAnimation { target: black; property: "opacity"; to: 0; duration: 200; easing.type: Easing.InOutQuad }
                ScriptAction { script: Qt.quit() }
            }

            Connections {
                target: root
                function onLeavingChanged() {
                    if (!root.leaving) return;
                    enter.stop();
                    leave.start();
                }
            }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: (event) => { event.accepted = true; saver.wake(); }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
                cursorShape: Qt.BlankCursor
                // Movement counts once the pointer has gone a few pixels from
                // where it first showed up, so jitter doesn't wake it.
                property point start: Qt.point(-1, -1)
                onPositionChanged: (mouse) => {
                    if (start.x < 0 || saverGrace.running) { start = Qt.point(mouse.x, mouse.y); return; }
                    if (Math.abs(mouse.x - start.x) + Math.abs(mouse.y - start.y) > 6) saver.wake();
                }
                onPressed: saver.wake()
                onWheel: saver.wake()
            }
        }
    }

    // preview: an ordinary window that tiles next to your terminal.
    LazyLoader {
        active: root.mode === "preview"

        FloatingWindow {
            id: win
            title: "tides: " + root.scene
            color: "black"
            implicitWidth: 1280
            implicitHeight: 720
            onVisibleChanged: if (!visible) Qt.quit()

            property string error: ""

            // Step through the scenes/ folders in name order.
            function step(delta) {
                const n = scenes.count;
                if (n === 0) return;
                let i = 0;
                for (let k = 0; k < n; k++)
                    if (scenes.get(k, "fileName") === root.scene) i = k;
                root.scene = scenes.get((i + delta + n) % n, "fileName");
                win.error = "";
                hint.flash();
            }

            FolderListModel {
                id: scenes
                folder: Qt.resolvedUrl("scenes")
                showFiles: false
                showDirs: true
                sortField: FolderListModel.Name
            }

            // Recompile on save and swap the new shader in without reloading.
            FileView {
                path: root.localPath("scenes/" + root.scene + "/scene.frag")
                watchChanges: true
                onFileChanged: compile.running = true
            }

            Process {
                id: compile
                command: [root.localPath("tides"), "build", root.scene]
                stderr: StdioCollector { id: compileErr }
                onExited: (code) => {
                    if (code === 0) {
                        win.error = "";
                        loader.revision = Date.now();
                    } else {
                        win.error = compileErr.text;
                    }
                }
            }

            SceneView {
                id: loader
                anchors.fill: parent
                focus: true
                name: root.scene

                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_R) loader.reroll();
                    else if (event.key === Qt.Key_BracketRight) win.step(1);
                    else if (event.key === Qt.Key_BracketLeft) win.step(-1);
                    else return;
                    event.accepted = true;
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: loader.reroll()
            }

            // Scene name and keys, shown for a few seconds after a switch.
            Text {
                id: hint
                anchors { left: parent.left; bottom: parent.bottom; margins: 14 }
                text: root.scene + "   ·   R new roll   ·   [ ] switch scene"
                color: "#8a9199"
                font.family: "monospace"
                font.pixelSize: 12
                opacity: 0

                function flash() {
                    fade.restart();
                }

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
                visible: win.error !== ""
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                text: win.error
                color: "#ff6b6b"
                font.family: "monospace"
                font.pixelSize: 13
                wrapMode: Text.Wrap
            }
        }
    }

    // greeter / greeter-preview. Under greetd, cage shows the one window
    // full screen; as a preview it's an ordinary window.
    LazyLoader {
        active: root.mode === "greeter" || root.mode === "greeter-preview"

        FloatingWindow {
            title: "tides: login"
            color: "black"
            implicitWidth: 1280
            implicitHeight: 720
            onVisibleChanged: if (!visible) Qt.quit()

            Greeter {
                anchors.fill: parent
                scene: root.scene
                auth: root.mode === "greeter-preview" ? "fake" : "greetd"
            }
        }
    }
    // lock / lock-preview: the login screen (Greeter.qml) with PAM.
    readonly property bool lockIdle: Quickshell.env("TIDES_LOCK_IDLE") === "1"
    readonly property string saverScene: Quickshell.env("TIDES_SAVER_SCENE") || ""
    readonly property real saverSeed: parseFloat(Quickshell.env("TIDES_SAVER_SEED") || "-1")
    readonly property real saverTime: parseFloat(Quickshell.env("TIDES_SAVER_TIME") || "0")

    component LockScreen: Greeter {
        id: lockScreen
        scene: root.scene
        saverScene: root.saverScene
        saverSeed: root.saverSeed
        saverTime: root.saverTime
        idle: root.lockIdle && root.saverScene !== ""
        Connections {
            target: root
            function onSaverRequested() { lockScreen.goIdle(); }
        }
    }

    LazyLoader {
        active: root.mode === "lock"

        WlSessionLock {
            id: sessionLock
            locked: true

            // Once the compositor confirms the lock: tell `tides lock` it
            // worked (it falls back to hyprlock otherwise), and close the
            // screensaver underneath, which the lock now stands in for.
            onSecureStateChanged: {
                if (!secure) return;
                Quickshell.execDetached(["touch", Quickshell.env("TIDES_LOCK_READY")]);
                const saverPid = Quickshell.env("TIDES_SAVER_PID");
                if (saverPid) Quickshell.execDetached(["kill", saverPid]);
            }

            WlSessionLockSurface {
                color: "black"

                LockScreen {
                    anchors.fill: parent
                    auth: "pam"
                    user: Quickshell.env("TIDES_USER") || Quickshell.env("USER")
                    onUnlocked: {
                        sessionLock.locked = false;
                        quitAfterUnlock.start();
                    }
                }
            }
        }
    }

    // Give the unlock a moment to reach the compositor before quitting.
    Timer {
        id: quitAfterUnlock
        interval: 150
        onTriggered: Qt.quit()
    }

    LazyLoader {
        active: root.mode === "lock-preview"

        FloatingWindow {
            title: "tides: lock"
            color: "black"
            implicitWidth: 1280
            implicitHeight: 720
            onVisibleChanged: if (!visible) Qt.quit()

            LockScreen {
                anchors.fill: parent
                auth: "fake"
            }
        }
    }
}
