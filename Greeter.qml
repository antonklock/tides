// Login screen for greetd: a tides scene behind a clock and a password field,
// styled like the qutebrowser start page (Share Tech Mono clock filled with
// the theme gradient, gradient-outlined field). No avatar, no session picker:
// one user, one session.
//
// auth picks what the password is checked against:
//   greetd  the login screen (tides greeter)
//   pam     the lock screen (tides lock): checks the password with PAM and
//           emits unlocked() instead of starting a session
//   fake    previews (tides greeter-preview, lock-preview). Any password
//           works except "wrong", and success just resets after a moment.
//
// Screensaver state (idle): the saver scene plays full screen with no clock or
// field, and any key, click or mouse movement fades it out to the normal
// screen. It comes on after TIDES_SAVER_AFTER seconds without input (default
// 150, as hypridle; 0 turns it off), clearing the field. The lock screen also
// starts that way when it takes over from a running screensaver, and goes back
// to it when the screensaver is started while locked (see goIdle()). With
// TIDES_SAVER_DARK set to some seconds, the scene fades to plain black after
// that long in it and stops drawing; by default it keeps playing.
//
// Bluetooth: the "bluetooth" button (bottom right) or F13 runs `tides
// bt-reset`, which powers the adapters off and on again for when paired
// keyboards and mice stop reconnecting. F13 is meant for a macro key.

import QtQuick
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd
import Quickshell.Services.Pam

Item {
    id: g

    property string user: Quickshell.env("TIDES_USER") || "klock"
    property string scene: Quickshell.env("TIDES_SCENE") || "planet-ring"
    property string auth: "greetd"
    readonly property bool fake: auth === "fake"
    readonly property bool pamAuth: auth === "pam"

    // Screensaver state. saverScene "" turns it off; the seed and time
    // continue a scene another process was showing.
    property bool idle: false
    property bool dark: false
    property string saverScene: ""
    property real saverSeed: -1
    property real saverTime: 0
    readonly property int saverAfter: {
        const v = parseInt(Quickshell.env("TIDES_SAVER_AFTER"));
        return isNaN(v) ? 150 : v;
    }
    readonly property int darkAfter: {
        const v = parseInt(Quickshell.env("TIDES_SAVER_DARK"));
        return isNaN(v) ? 0 : v;
    }

    signal unlocked()

    function goIdle() {
        if (saverScene === "" || busy || launching) return;
        field.text = "";
        failed = false;
        message = "";
        dark = false;
        idle = true;
    }
    function wake() {
        if (!idle) return;
        idle = false;
        dark = false;
        field.forceActiveFocus();
        poke();
    }
    // What to start after login. greetd joins these arguments with spaces and
    // runs them through sh, so keep it to one plain path: greeter-install
    // points TIDES_SESSION at session.sh, which starts Hyprland quietly.
    property var sessionCommand: [Quickshell.env("TIDES_SESSION") || "/usr/bin/start-hyprland"]
    property var sessionEnv: [
        "XDG_SESSION_TYPE=wayland",
        "XDG_CURRENT_DESKTOP=Hyprland",
        "XDG_SESSION_DESKTOP=Hyprland",
    ]

    property bool busy: false
    property bool failed: false
    property bool launching: false
    property string message: ""

    // ---------------------------------------------------------------- theme
    // The theme's generated JSON (~/dotfiles/theme). The greeter can't read a
    // home folder, so `tides greeter-install` copies it next to this file.
    property var theme: ({})
    FileView {
        path: Quickshell.env("TIDES_THEME_JSON")
              || (Quickshell.env("HOME") + "/.config/theme/theme.json")
        blockLoading: true
        onLoaded: {
            try { g.theme = JSON.parse(text()); } catch (e) { g.theme = {}; }
        }
    }
    function col(role, fallback) {
        return (theme.color && theme.color[role]) || fallback;
    }
    readonly property color fg: col("fg", "#CBCED0")
    readonly property color muted: col("muted", "#6F6F70")
    readonly property color errorColor: col("error", "#E95678")
    // Three stops of the theme gradient: first, middle and last colour.
    readonly property var stops: {
        const c = (theme.gradient && theme.gradient.colors) || ["#59E1E3", "#26BBD9", "#29D398"];
        return [c[0], c[Math.floor((c.length - 1) / 2)], c[c.length - 1]];
    }

    readonly property string fontFamily: "ShureTechMono Nerd Font"
    // Sizes scale with the screen height (tuned at 1440p).
    readonly property real u: height / 1440

    // ---------------------------------------------------------------- auth
    function submit() {
        if (busy || launching || field.text === "") return;
        busy = true;
        failed = false;
        message = "";
        if (fake) {
            fakeAuth.start();
            return;
        }
        if (pamAuth) {
            pam.start();
            return;
        }
        Greetd.createSession(user);
    }

    function fail(text) {
        busy = false;
        failed = true;
        message = text;
        field.text = "";
        shake.restart();
    }

    function succeed() {
        busy = false;
        if (pamAuth) {      // the lock screen just goes away
            field.text = "";
            unlocked();
            return;
        }
        launching = true;   // fades to black, then launches
    }

    // Lock screen: the same PAM service hyprlock uses (/etc/pam.d/hyprlock,
    // which includes login).
    PamContext {
        id: pam
        config: "hyprlock"
        user: g.user
        onPamMessage: {
            if (responseRequired) respond(responseVisible ? g.user : field.text);
            else if (messageIsError) g.message = message;
        }
        onCompleted: (result) => {
            if (result === PamResult.Success) g.succeed();
            else if (result === PamResult.MaxTries) g.fail("too many attempts");
            else g.fail("wrong password");
        }
        onError: (error) => g.fail(PamError.toString(error))
    }

    Connections {
        target: Greetd
        enabled: g.auth === "greetd"

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (responseRequired) {
                // A hidden prompt is the password; a visible one is the user name.
                Greetd.respond(echoResponse ? g.user : field.text);
            } else if (error) {
                g.fail(message);
            }
        }
        function onAuthFailure(message) {
            g.fail("wrong password");
        }
        function onReadyToLaunch() {
            g.succeed();
        }
        function onError(error) {
            g.fail(error);
        }
    }

    Timer {
        id: fakeAuth
        interval: 400
        onTriggered: field.text === "wrong" ? g.fail("wrong password") : g.succeed()
    }

    // ---------------------------------------------------------------- bluetooth
    property bool btRestarting: false
    function btReset() {
        if (btRestarting) return;
        btRestarting = true;
        btDone.restart();
        wake();
        poke();
        const cmd = [Quickshell.shellDir + "/tides", "bt-reset"];
        if (fake) { console.log("would run", cmd.join(" ")); return; }
        Quickshell.execDetached(cmd);
    }
    // The label says so for a while; the devices take ~30 s to come back.
    Timer {
        id: btDone
        interval: 4000
        onTriggered: g.btRestarting = false
    }
    // xkeyboard-config maps the F13 key to the XF86Tools keysym, which Qt
    // reports as Key_Tools, so match both.
    Shortcut {
        sequences: ["F13", "Tools"]
        context: Qt.WindowShortcut
        onActivated: g.btReset()
    }

    // ---------------------------------------------------------------- scene
    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    SceneView {
        anchors.fill: parent
        name: g.scene
        // Hidden while the screensaver covers it, so it doesn't draw unseen.
        visible: !(g.idle && (g.dark || saverView.opacity >= 1))
    }

    // Screensaver state: the saver scene over the normal one. Hidden once
    // faded out, so it isn't drawn while the lock screen is in use.
    SceneView {
        id: saverView
        anchors.fill: parent
        active: g.saverScene !== ""
        name: g.saverScene
        seed: g.saverSeed
        startTime: g.saverTime
        playIntro: g.saverSeed < 0
        opacity: g.idle && !g.dark ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: g.dark ? 4000 : 700; easing.type: Easing.InOutQuad } }
    }

    property date now: new Date()
    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: g.now = new Date()
    }

    // Everything but the scene: hidden in the screensaver state.
    Item {
        id: ui
        anchors.fill: parent
        opacity: g.idle ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.InOutQuad } }

        // ---------------------------------------------------------------- clock

        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.36
            spacing: 6 * g.u

            // Clock text used as a mask over the gradient, like background-clip:
            // text on the start page.
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: clockText.implicitWidth
                height: clockText.implicitHeight

                Text {
                    id: clockText
                    visible: false
                    text: Qt.formatTime(g.now, "HH:mm")
                    font.family: g.fontFamily
                    font.pixelSize: 112 * g.u
                    font.letterSpacing: 3 * g.u
                }
                LinearGradient {
                    id: clockFill
                    anchors.fill: parent
                    visible: false
                    start: Qt.point(0, height)
                    end: Qt.point(width, 0)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: g.stops[0] }
                        GradientStop { position: 0.5; color: g.stops[1] }
                        GradientStop { position: 1.0; color: g.stops[2] }
                    }
                }
                OpacityMask {
                    anchors.fill: parent
                    source: clockFill
                    maskSource: clockText
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(g.now, "dddd d MMMM").toLowerCase()
                color: g.muted
                font.family: g.fontFamily
                font.pixelSize: 20 * g.u
                font.letterSpacing: 1 * g.u
            }
        }

        // ---------------------------------------------------------------- login
        Column {
            id: login
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.72
            spacing: 12 * g.u

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: g.user
                color: g.muted
                font.family: g.fontFamily
                font.pixelSize: 18 * g.u
                font.letterSpacing: 2 * g.u
            }

            // Gradient outline: the gradient fills the outer box and the field
            // covers all but a 2px edge (the start page's search box).
            Item {
                id: box
                width: 340 * g.u
                height: 54 * g.u
                anchors.horizontalCenter: parent.horizontalCenter

                Rectangle {
                    id: outline
                    anchors.fill: parent
                    radius: 6 * g.u
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: g.failed ? g.errorColor : g.stops[0] }
                        GradientStop { position: 0.5; color: g.failed ? g.errorColor : g.stops[1] }
                        GradientStop { position: 1.0; color: g.failed ? g.errorColor : g.stops[2] }
                    }
                    opacity: g.busy ? 0.5 : 1
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 2 * g.u
                    radius: 4 * g.u
                    color: col("bg", "#000000")
                }

                TextInput {
                    id: field
                    anchors.fill: parent
                    anchors.leftMargin: 18 * g.u
                    anchors.rightMargin: 18 * g.u
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: TextInput.AlignLeft
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    color: g.fg
                    selectionColor: g.stops[1]
                    font.family: g.fontFamily
                    font.pixelSize: 20 * g.u
                    font.letterSpacing: 4 * g.u
                    focus: !g.idle
                    enabled: !g.busy && !g.launching
                    onAccepted: g.submit()
                    Keys.onPressed: (event) => { g.poke(); event.accepted = false; }
                    onTextChanged: if (text !== "") g.failed = false

                    // Cursor: a thin bar in the theme gradient, blue at the top to
                    // green at the bottom, with a soft blink. Typing restarts it
                    // fully visible.
                    cursorDelegate: Rectangle {
                        id: caret
                        width: 2 * g.u
                        radius: width / 2
                        visible: field.cursorVisible
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: g.stops[1] }
                            GradientStop { position: 1.0; color: g.stops[2] }
                        }

                        SequentialAnimation on opacity {
                            id: blink
                            loops: Animation.Infinite
                            running: caret.visible
                            PropertyAction { value: 1 }
                            PauseAnimation { duration: 500 }
                            NumberAnimation { to: 0; duration: 180; easing.type: Easing.InOutQuad }
                            PauseAnimation { duration: 320 }
                            NumberAnimation { to: 1; duration: 180; easing.type: Easing.InOutQuad }
                        }
                        Connections {
                            target: field
                            function onTextChanged() { blink.restart(); }
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: field.text === ""
                        text: g.busy ? "…" : "password"
                        color: g.muted
                        font: field.font
                    }
                }

                SequentialAnimation {
                    id: shake
                    loops: 1
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: -10 * g.u; duration: 50 }
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: 10 * g.u; duration: 70 }
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: -6 * g.u; duration: 60 }
                    NumberAnimation { target: box; property: "anchors.horizontalCenterOffset"; to: 0; duration: 60 }
                }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: g.message
                opacity: g.message === "" ? 0 : 1
                color: g.errorColor
                font.family: g.fontFamily
                font.pixelSize: 16 * g.u
            }
        }

        // ---------------------------------------------------------------- power
        Row {
            anchors { right: parent.right; bottom: parent.bottom; margins: 28 * g.u }
            spacing: 28 * g.u

            Text {
                text: g.btRestarting ? "restarting bluetooth…" : "bluetooth"
                color: g.btRestarting || btHover.hovered ? g.stops[1] : g.muted
                font.family: g.fontFamily
                font.pixelSize: 16 * g.u
                font.letterSpacing: 1 * g.u
                Behavior on color { ColorAnimation { duration: 150 } }

                HoverHandler { id: btHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: g.btReset() }
            }

            Repeater {
                model: [
                    { label: "restart", cmd: ["systemctl", "reboot"] },
                    { label: "shut down", cmd: ["systemctl", "poweroff"] },
                ]

                Text {
                    required property var modelData
                    text: modelData.label
                    color: hover.hovered ? g.stops[1] : g.muted
                    font.family: g.fontFamily
                    font.pixelSize: 16 * g.u
                    font.letterSpacing: 1 * g.u
                    Behavior on color { ColorAnimation { duration: 150 } }

                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: {
                            if (g.fake) { console.log("would run", modelData.cmd.join(" ")); return; }
                            Quickshell.execDetached(modelData.cmd);
                        }
                    }
                }
            }
        }

    }

    // Screensaver state: any key, click, scroll or mouse movement wakes it.
    // The key that wakes it isn't typed into the field.
    Item {
        id: idleKeys
        anchors.fill: parent
        enabled: g.idle
        focus: g.idle
        Keys.onPressed: (event) => { event.accepted = true; g.wake(); }
    }
    // Hidden, not just disabled, outside the screensaver state: a disabled
    // item still sets the cursor, and this one would blank it everywhere.
    MouseArea {
        anchors.fill: parent
        visible: g.idle
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.BlankCursor
        // Movement counts once the pointer has gone a few pixels from where
        // it first showed up, so jitter doesn't wake it.
        property point start: Qt.point(-1, -1)
        onVisibleChanged: start = Qt.point(-1, -1)
        onPositionChanged: (mouse) => {
            if (start.x < 0) { start = Qt.point(mouse.x, mouse.y); return; }
            if (Math.abs(mouse.x - start.x) + Math.abs(mouse.y - start.y) > 6) g.wake();
        }
        onPressed: g.wake()
        onWheel: g.wake()
    }
    onIdleChanged: if (idle) idleKeys.forceActiveFocus()

    // Long screensaver: fade to plain black.
    Timer {
        interval: g.darkAfter * 1000
        running: g.idle && !g.dark && g.darkAfter > 0
        onTriggered: g.dark = true
    }

    // ---------------------------------------------------------------- idle
    // Any movement, scroll or key on the login screen restarts the countdown
    // to the screensaver state.
    function poke() {
        if (!g.idle && g.saverAfter > 0) idleTimer.restart();
    }

    Timer {
        id: idleTimer
        interval: g.saverAfter * 1000
        Component.onCompleted: if (g.saverAfter > 0 && !g.idle) start()
        onTriggered: {
            if (g.busy || g.launching) {
                restart();
                return;
            }
            g.goIdle();
        }
    }

    HoverHandler {
        id: anyHover
    }
    readonly property point pointer: anyHover.point.position
    onPointerChanged: poke()

    WheelHandler {
        onWheel: g.poke()
    }

    // ---------------------------------------------------------------- launch
    // Fade to black, then hand over to the session. The session's own tides
    // background starts from black too.
    Rectangle {
        id: curtain
        anchors.fill: parent
        color: "black"
        opacity: g.launching ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: 700
                easing.type: Easing.InOutQuad
                onRunningChanged: {
                    if (running || !g.launching) return;
                    if (g.fake) {
                        fakeReset.start();
                    } else {
                        Greetd.launch(g.sessionCommand, g.sessionEnv, true);
                    }
                }
            }
        }
    }

    Timer {
        id: fakeReset
        interval: 1200
        onTriggered: {
            g.launching = false;
            field.text = "";
            field.forceActiveFocus();
        }
    }
}
