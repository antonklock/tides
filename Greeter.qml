// Login screen for greetd: a tides scene behind a clock and a password field,
// styled like the qutebrowser start page (Share Tech Mono clock filled with
// the theme gradient, gradient-outlined field). No avatar, no session picker:
// one user, one session.
//
// fake: true runs it without greetd (tides greeter-preview). Any password
// logs in except "wrong", and "logging in" just resets after a moment.

import QtQuick
import Qt5Compat.GraphicalEffects
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd

Item {
    id: g

    property string user: Quickshell.env("TIDES_USER") || "klock"
    property string scene: Quickshell.env("TIDES_SCENE") || "planet-ring"
    property bool fake: false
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
        launching = true;   // fades to black, then launches
    }

    Connections {
        target: Greetd
        enabled: !g.fake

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

    // ---------------------------------------------------------------- scene
    Rectangle {
        anchors.fill: parent
        color: "black"
    }

    SceneView {
        anchors.fill: parent
        name: g.scene
    }

    // ---------------------------------------------------------------- clock
    property date now: new Date()
    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: g.now = new Date()
    }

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
                focus: true
                enabled: !g.busy && !g.launching
                onAccepted: g.submit()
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
