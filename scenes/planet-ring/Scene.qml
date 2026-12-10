// planet-ring: ringed planet over a liquid horizon. See scene.frag.
//
// Hovering a satellite (where the runner passes the pointer in: the preview
// and the wallpaper) shows a leader line to a box about a real spacecraft
// that went to Saturn. The shader can't say where it drew anything, so the
// satellites' orbits are rolled here and passed to it, and their positions
// are worked out here with the same maths as satPos() / satShown() there.

import QtQuick

ShaderEffect {
    id: scene

    // Shared uniforms: the runner (shell.qml) drives time, intro and revision.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    property vector2d resolution: Qt.vector2d(width, height)
    fragmentShader: Qt.resolvedUrl("scene.frag.qsb") + "?rev=" + revision

    // Scene uniforms.
    property real ringTilt: 0.33  // radians, + = right side up
    property real ringFlat: 0.24  // ellipse height / width: lower = more edge-on
    // Satellite orbits: (radius in planet radii, tilt, squash, direction)
    // each; satTiming holds the three periods and a phase (0-1).
    property vector4d sat0: Qt.vector4d(1.10, 0.40, 0.25, 1)
    property vector4d sat1: Qt.vector4d(1.18, -0.70, 0.15, -1)
    property vector4d sat2: Qt.vector4d(1.22, 0.10, 0.35, 1)
    property vector4d satTiming: Qt.vector4d(170, 190, 200, 0.3)

    // Pointer position in this item, set by the runner; x < 0 = none.
    property point pointer: Qt.point(-1, -1)

    // New random values: on every launch, and on R / click in the preview.
    function roll() {
        seed = Math.random() * 1000;
        // 3 - 29 degrees, either direction.
        ringTilt = (3 + Math.random() * 26) * Math.PI / 180 * (Math.random() < 0.5 ? -1 : 1);
        ringFlat = 0.16 + Math.random() * 0.16;

        // Satellites. Every orbit is built so the middle of its near half is
        // over the visible planet: within the disc (radius * squash < 1) and
        // above the horizon (its height there, -radius * squash * cos(tilt),
        // stays above the horizon with a margin). Each gets a period within
        // satSpread of satPeriod; their first passes through that middle
        // point are spread evenly, so two or more keep one on the near side
        // almost all the time. With different speeds they slowly drift out of
        // step, so the spread is kept moderate.
        const sats = [];
        const periods = [];
        for (let k = 0; k < 3; k++) {
            const a = 1.08 + 0.17 * Math.random();             // low orbit, inside the ring
            const tilt = (Math.random() * 2 - 1) * 75 * Math.PI / 180;
            const maxFlat = Math.min((planetLift - 0.12) / (a * Math.cos(tilt)), 0.9 / a);
            const squash = 0.05 + (maxFlat - 0.05) * Math.random();
            const dir = Math.random() < 0.5 ? -1 : 1;
            sats.push(Qt.vector4d(a, tilt, squash, dir));
            periods.push(satPeriod * (1 + satSpread * (Math.random() * 2 - 1)));
        }
        sat0 = sats[0];
        sat1 = sats[1];
        sat2 = sats[2];
        satTiming = Qt.vector4d(periods[0], periods[1], periods[2], Math.random());

        // Three different spacecraft for the three satellites.
        const order = [...Array(spacecraft.length).keys()];
        for (let i = order.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [order[i], order[j]] = [order[j], order[i]];
        }
        craftOf = order.slice(0, 3);
        hovered = -1;
        tracked = -1;
        reveal = 0;
    }

    // ------------------------------------------------------------ geometry
    // These match the constants in scene.frag.
    readonly property real horizon: -0.14
    readonly property real planetR: 0.5390625
    readonly property real planetLift: 0.35
    readonly property real planetY: horizon + planetLift * planetR
    readonly property real satPeriod: 180
    readonly property real satSpread: 0.25

    // Satellite k now: screen position in pixels, and whether it can be seen
    // (not behind the planet or the front of the ring, not below the horizon).
    function satState(k) {
        const o = k === 0 ? sat0 : (k === 1 ? sat1 : sat2);
        const period = k === 0 ? satTiming.x : (k === 1 ? satTiming.y : satTiming.z);
        const tMid = (satTiming.w + k / 3) * satPeriod;
        const th = -0.5 * Math.PI + o.w * 2 * Math.PI * (time - tMid) / period;
        // satPos(): planet radii, relative to the planet centre.
        const rx = o.x * Math.cos(th), ry = o.x * o.z * Math.sin(th);
        const c = Math.cos(o.y), s = Math.sin(o.y);
        const sx = c * rx - s * ry, sy = s * rx + c * ry;
        // satShown(): the planet hides the far half.
        let visible = !(Math.sin(th) >= 0 && Math.hypot(sx, sy) < 1);
        // ring(): the front of the ring hides it.
        const rc = Math.cos(ringTilt), rs = Math.sin(ringTilt);
        const ex = rc * sx + rs * sy, ey = (-rs * sx + rc * sy) / ringFlat;
        const rho = Math.hypot(ex, ey);
        const inBand = rho > 1.30 && rho < 2.05 && !(rho > 1.62 && rho < 1.72);
        if (inBand && ey < 0) visible = false;
        // Only the sky is drawn above the horizon; below it is the reflection.
        const y = planetY + sy * planetR;
        if (y < horizon) visible = false;
        return {
            x: width / 2 + sx * planetR * height,
            y: height * (0.5 - y),
            visible: visible
        };
    }

    // ------------------------------------------------------------- hovering
    // Real spacecraft that went to Saturn; roll() gives each satellite one.
    readonly property var spacecraft: [
        { name: "CASSINI", agency: "NASA · ESA · ASI", role: "Saturn orbiter · 2004–2017",
          fact: "Circled Saturn 294 times with 127 Titan flybys, then dived into its atmosphere on 15 Sep 2017." },
        { name: "HUYGENS", agency: "ESA", role: "Titan lander · 2005",
          fact: "Rode with Cassini and landed on Titan on 14 Jan 2005, sending 72 minutes of data from the surface." },
        { name: "PIONEER 11", agency: "NASA", role: "Flyby · 1 Sep 1979",
          fact: "The first spacecraft at Saturn. Passed about 21,000 km above the clouds and found the F ring." },
        { name: "VOYAGER 1", agency: "NASA", role: "Flyby · 12 Nov 1980",
          fact: "Passed 6,490 km from Titan, then 126,000 km above Saturn's cloud tops." },
        { name: "VOYAGER 2", agency: "NASA", role: "Flyby · 25 Aug 1981",
          fact: "Came within 100,800 km of the cloud tops, on its way to Uranus and Neptune." }
    ]
    property var craftOf: [0, 1, 2]

    // Scale for the overlay: 1 at 1080p, growing slowly with the screen so
    // the callout stays small.
    readonly property real u: Math.max(0.9, Math.sqrt(height / 1080))
    // Hover radius around a satellite, much bigger than the dot; a little
    // bigger again to let go, so it doesn't flicker at the edge.
    readonly property real hitR: 30 * u
    readonly property real holdR: 46 * u

    property int hovered: -1           // satellite under the pointer, -1 = none
    property int tracked: -1           // satellite the callout follows (also while it fades out)
    property int shownCraft: 0         // what the box shows (kept while it fades out)
    property real satX: 0              // the hovered satellite, in pixels
    property real satY: 0

    function updateHover() {
        let best = -1, bestD = 1e9, bx = 0, by = 0;
        for (let k = 0; pointer.x >= 0 && intro >= 0.9 && k < 3; k++) {
            const st = satState(k);
            if (!st.visible) continue;
            const d = Math.hypot(st.x - pointer.x, st.y - pointer.y);
            if (d < (k === hovered ? holdR : hitR) && d < bestD) {
                best = k; bestD = d; bx = st.x; by = st.y;
            }
        }
        if (best >= 0) {
            satX = bx;
            satY = by;
            if (best !== hovered) {
                shownCraft = craftOf[best];
                tracked = best;
                revealIn.restart();
            }
        } else if (tracked >= 0 && reveal > 0) {
            // Fading out: keep following the satellite.
            const st = satState(tracked);
            satX = st.x;
            satY = st.y;
        }
        hovered = best;
    }
    onTimeChanged: if (pointer.x >= 0 || reveal > 0) updateHover()
    onPointerChanged: updateHover()

    // 0 -> 1 as the callout draws in: ring and line, then the box.
    property real reveal: 0
    NumberAnimation {
        id: revealIn
        target: scene; property: "reveal"
        from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic
    }
    NumberAnimation {
        target: scene; property: "reveal"
        to: 0; duration: 300; easing.type: Easing.InQuad
        running: scene.hovered < 0 && scene.reveal > 0
    }

    // ------------------------------------------------------------- callout
    // A ring around the satellite, a diagonal line out to an elbow, a short
    // level line, and the box. Goes up and to the right, flipping near the
    // screen edges.
    Item {
        id: callout
        anchors.fill: parent
        visible: scene.reveal > 0

        readonly property color blue: "#26BBD9"
        readonly property color green: "#29D398"
        readonly property color cyan: "#59E1E3"
        readonly property string fontFamily: "ShureTechMono Nerd Font"
        readonly property real thin: Math.max(1, Math.round(scene.u))

        readonly property real ringR: 5 * scene.u
        readonly property real diag: 24 * scene.u
        readonly property real level: Math.round(14 * scene.u)
        readonly property real boxW: Math.round(184 * scene.u)
        readonly property real dirX: scene.satX + diag + level + boxW + 16 * scene.u > scene.width ? -1 : 1
        readonly property real dirY: scene.satY - diag - box.height < 16 * scene.u ? 1 : -1
        // Line start (on the ring), elbow, and where it meets the box. The
        // ring and the diagonal follow the satellite smoothly; from the elbow
        // on, everything sits on whole pixels. Otherwise the thin lines and
        // the small text land between pixels in a slightly different place
        // each frame as the satellite moves, and shimmer.
        readonly property real x0: scene.satX + dirX * ringR * Math.SQRT1_2
        readonly property real y0: scene.satY + dirY * ringR * Math.SQRT1_2
        readonly property real x1: Math.round(scene.satX + dirX * diag)
        readonly property real y1: Math.round(scene.satY + dirY * diag)
        readonly property real x2: x1 + dirX * level

        // Draw-in progress of each part.
        readonly property real p1: Math.min(1, scene.reveal / 0.45)
        readonly property real p2: Math.max(0, Math.min(1, (scene.reveal - 0.45) / 0.25))
        readonly property real pBox: Math.max(0, (scene.reveal - 0.6) / 0.4)

        Rectangle {
            x: scene.satX - width / 2
            y: scene.satY - height / 2
            width: 2 * callout.ringR * (0.6 + 0.4 * callout.p1)
            height: width
            radius: width / 2
            color: "transparent"
            border.color: callout.cyan
            border.width: callout.thin
            opacity: callout.p1
        }

        // Diagonal: a thin bar from (x0, y0), rotated to point at the elbow.
        Rectangle {
            readonly property real ey: callout.y1 + callout.thin / 2
            readonly property real len: Math.hypot(callout.x1 - callout.x0, ey - callout.y0)
            x: callout.x0
            y: callout.y0 - height / 2
            width: len * callout.p1
            height: callout.thin
            transformOrigin: Item.Left
            rotation: Math.atan2(ey - callout.y0, callout.x1 - callout.x0) * 180 / Math.PI
            antialiasing: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: callout.cyan }
                GradientStop { position: 1; color: callout.blue }
            }
        }

        // Level line from the elbow to the box.
        Rectangle {
            x: callout.dirX > 0 ? callout.x1 : callout.x1 - width
            y: callout.y1
            width: Math.round(callout.level * callout.p2)
            height: callout.thin
            color: callout.blue
        }

        // The box: a gradient outline (the gradient fills the outer box and
        // the dark inner box covers all but its edge), as in the greeter.
        Rectangle {
            id: box
            readonly property real pad: Math.round(7 * scene.u)
            readonly property real reach: Math.round(12 * scene.u)
            x: callout.dirX > 0 ? callout.x2 : callout.x2 - width
            // The line meets the box near its edge nearest the satellite.
            y: callout.dirY < 0 ? callout.y1 - height + reach : callout.y1 - reach
            width: callout.boxW
            height: Math.ceil(info.implicitHeight) + 2 * pad
            opacity: callout.pBox
            // Fade as one image: otherwise the gradient under the inner box
            // shows through it while both are half transparent.
            layer.enabled: opacity < 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: callout.blue }
                GradientStop { position: 1; color: callout.green }
            }

            Rectangle {
                anchors { fill: parent; margins: callout.thin }
                color: "#05090b"
            }

            Column {
                id: info
                readonly property var craft: scene.spacecraft[scene.shownCraft]
                x: box.pad
                y: box.pad
                width: box.width - 2 * box.pad
                spacing: Math.round(2 * scene.u)

                Text {
                    text: info.craft.name
                    color: callout.cyan
                    font.family: callout.fontFamily
                    renderType: Text.NativeRendering
                    font.pixelSize: Math.round(11 * scene.u)
                    font.letterSpacing: Math.round(1.6 * scene.u)
                }
                Text {
                    text: info.craft.agency + "   " + info.craft.role
                    color: "#6F6F70"
                    font.family: callout.fontFamily
                    renderType: Text.NativeRendering
                    font.pixelSize: Math.round(8 * scene.u)
                    font.letterSpacing: Math.round(0.8 * scene.u)
                    width: parent.width
                    wrapMode: Text.Wrap
                }
                Item { width: 1; height: Math.round(scene.u) }
                Text {
                    text: info.craft.fact
                    color: "#CBCED0"
                    font.family: callout.fontFamily
                    renderType: Text.NativeRendering
                    font.pixelSize: Math.round(9 * scene.u)
                    lineHeight: 1.2
                    width: parent.width
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
