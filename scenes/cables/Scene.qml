// cables: travelling down the inside of an endless network of pipes. Now and
// then the pipe opens into a round junction chamber where it splits into
// two, three or four new pipes; the camera takes one of them at random and
// carries on. Energy stripes run along the pipe walls.
//
// Work in progress: the pipe shell and junctions first; the energy is a
// rudimentary placeholder (stripes with pulses running along them).
//
// Drawn with Qt Quick 3D, like ribbons. Every pipe and every junction is the
// same grid mesh: wall.vert bends it into a tube along the pipe's centre line,
// or into a sphere for a junction chamber; wall.frag shades it.
//
// The network: a pipe segment runs from one node to the next. Its centre line
// is a straight lead, a cubic Bezier and another straight lead (8 units long
// at a junction, so the pipes there are straight cylinders). A node is either
// a plain joint (the next pipe carries straight on) or a junction: a sphere
// with the incoming pipe and 2-4 outgoing ones, its "arms". The inside of a
// junction is the union of the sphere and the arm cylinders, so wall.frag
// throws away each surface where it lies inside one of the others: what's
// left is a chamber with a round hole into every pipe.
//
// Only the path the camera takes is built on: the pipes it doesn't take run
// on until they're lost in the dark, then end.
//
// Now and then a pipe leads out into space instead: it opens on the outside
// of a huge black planet, and the ship flies straight out, arches over and
// dives into another of its openings (see "space" below).
//
// The cockpit (cockpit.png, transparent windows) is laid over the view,
// drifting a little with the ship's turns so the ride has some weight.
//
// Precision: the network lives in absolute coordinates here (doubles), and
// everything handed to Quick3D is relative to `origin`, the start of the pipe
// the camera is in, so the numbers on the GPU stay small however far it goes.

import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

Item {
    id: root
    clip: true

    // Shared properties: the runner (SceneView) drives time, intro and
    // revision. revision reloads the shaders after an edit.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    // Watched by the preview: saving one reloads the shaders.
    readonly property var shaderFiles: ["wall.vert", "wall.frag", "pipes.vert", "pipes.frag", "space.vert", "space.frag"]

    function roll() { scene.roll(); }

    // ------------------------------------------------- glow and film grain
    // Over everything, the cockpit too (effect.frag): a glow round the
    // lights, and a new frame of grain 24 times a second, strongest in the
    // midtones.
    property real glow: 0.6                // the glow's strength (0: none)
    property real grain: 0.12              // the grain's strength (0: none)
    property real grainSize: 1.6           // a grain's size, in pixels
    property real grainColour: 0.25        // how coloured it is (0: grey)
    layer.enabled: grain > 0 || glow > 0
    layer.mipmap: glow > 0                 // the glow blurs through the mipmaps
    layer.smooth: true
    // Half floats, here and in the view: the lights (the pulses most) go
    // past white, and the glow spreads them by how far past.
    layer.format: ShaderEffectSource.RGBA16F
    layer.effect: ShaderEffect {
        property real glow: root.glow
        property real time: root.time
        property real grain: root.grain
        property real grainSize: root.grainSize
        property real grainColour: root.grainColour
        property vector2d resolution: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("effect.frag.qsb") + "?rev=" + root.revision
    }

    // ------------------------------------------------------- the cockpit
    property real cockpitZoom: 1.22        // drawn this much over size (pushes in; moving never shows its edges)
    property real cockpitDrop: 0.06        // moved down this far, in screen heights, to open up the middle
    // The drop used: no more than keeps the image's top edge 0.05 screen
    // heights off the top, room for it to sway.
    readonly property real drop: Math.min(cockpitDrop, (cockpitZoom - 1) / 2 - 0.05)
    property real cockpitShift: 0.14       // drift per rad/s of pitch or yaw, in screen heights
    property real cockpitTilt: 5.0         // tilt per rad/s of roll, degrees
    property real cockpitSpring: 2.4       // how quickly it settles (rad/s); lower is heavier
    property real cockpitDamping: 0.45     // under 1 it overshoots and swings back a little before settling
    property real cockpitBob: 0.006        // a slow drift up and down and about, in screen heights
    property real cockpitSmooth: 0.25      // seconds the turn rates it follows are smoothed over
    property real cockpitReach: 0.06       // how far it can go (softly), in screen heights; its tilt to 3 degrees
    property real windowCentre: 0.30       // middle of the windscreen, down the image (0 top, 1 bottom)
    property real viewAngle: 55            // vertical field of view on screen, degrees (lower zooms in)

    // The cockpit's size and resting place. It covers the screen at
    // cockpitZoom, anchored at the top middle: its top edge sits the same
    // way above the screen whatever the shape, and on a screen wider than
    // the image it grows downwards (cropping the dashboard, not the
    // canopy). Centred left to right.
    readonly property real imageScale: {
        const iw = cockpit.implicitWidth || 1672, ih = cockpit.implicitHeight || 941;
        return Math.max(width * cockpitZoom / iw, height * cockpitZoom / ih);
    }
    readonly property real cockpitTop: ((1 - cockpitZoom) / 2 + drop) * height
    // Where the windscreen's middle is on screen (the cockpit at rest): the
    // view is centred there, so the tunnel runs out through the windscreen.
    readonly property real windowY: cockpitTop + windowCentre * (cockpit.implicitHeight || 941) * imageScale

    View3D {
        id: scene
        renderFormat: ShaderEffectSource.RGBA16F
        // Taller than the screen and centred on the windscreen, running off
        // the top (it's clipped there).
        x: 0
        width: parent.width
        height: 2 * Math.max(parent.height - root.windowY, root.windowY)
        y: root.windowY - height / 2

        property real time: root.time
        property real intro: root.intro
        property real seed: root.seed
        property real revision: root.revision

        // ------------------------------------------------------------- tweaks
        property real speed: 1.8               // camera, world units per second
        property real tubeRadius: 1.0          // the pipes
        property real hubRadius: 1.75          // the junction chambers
        property real continueChance: 0.35     // a node is a plain joint, not a junction
        property real flowSpeed: 7.0           // energy pulses, units per second
        // The ship spins about its own axis as it flies, all the time, at
        // about rollSpeed (drifting between
        // (1 - rollVariation) and (1 + rollVariation) times that). It times the
        // spin so that at the middle of each turn (a bend in a pipe, or the way
        // it takes through a junction) the inside of the turn is straight above
        // or below it, so it pitches up or down round it like a ship turning on
        // its thrusters (up, mostly: see planRoll), and slows its spin through
        // the turn (turnHold) to keep the pitch clean. Now and then it eases to a stop in a turn and spins
        // back the other way (reverseChance per turn, at least two turns
        // apart, never into a flair). It only ever moves forward along the centre line,
        // never off it.
        property real rollSpeed: 0.15          // radians per second
        property real rollVariation: 0.5
        property real turnHold: 0.35           // spin through a turn's middle, against its pace (0 stops)
        property real reverseChance: 0.2
        property real maxPitchRate: 0.9        // it rolls up to this fast (rad/s) to pitch up round a turn
        property real pitchDownChance: 0.1     // a turn it pitches down round even so
        property real minBend: 8               // degrees: gentler bends aren't lined up for
        property real maxRollRate: 0.5         // nor bends it would have to roll faster than this
                                               // (on average, rad/s) to line up for in time
        property real maxFlairRate: 0.9        // a flair can roll this fast (on average, rad/s)
        // Flair: now and then the ship throws in an extra half roll on the way
        // into a junction, ending somewhere between entering the chamber and
        // just after leaving it (flairEnd, units from the centre). It rolls the
        // way it always spins, and comes out pitching the other way.
        property real flairChance: 0.3
        property var flairEnd: [-1.75, 2.75]   // chamber entrance .. just past its exit
        property real smoothing: 0.5           // heading blur along a pipe, units (sigma)
        property real cornerCut: 5.5           // camera's curve through a junction, units each side (< lead)
        property real fogDensity: 0.14         // how fast the pipe fades into the dark
        property color fogColor: "black"       // the fog everything sinks into with distance
        property real fogStart: 1.5            // clear up to here (units)
        property real fogRange: 7.0            // then thickening: 63% at start + range, 98% at start + 2 range
        property color fogLight: "#123c78"     // the fog lit by the light ahead (scattered towards the ship)
        property real fogWisps: 0.8            // how uneven the fog is (0: even)
        property real fogNear: 0.022           // a thin fog right up to the ship, per unit (fogStart only holds back the thick part)
        property real fogGlowNear: 2.0         // the fog is dark up to here (units),
        property real fogGlowFar: 12.0         // and glows in full from here
        // The dark near the ship, as if the lights there were off: surfaces
        // and lights are down to these fractions up to darkNear, and come
        // back in full by darkFar.
        property real darkNear: 2.0            // units
        property real darkFar: 11.0
        property real nearSurfaces: 0.015      // 1: no darker near the ship
        property real nearLights: 0.06
        // Contrast: a few lights (some windows, masts' tips, lamps) stay
        // bright however near, and the darkest tones are pressed to black.
        property real brightLights: 2.0        // their strength
        property real cityLight: 2.0           // pools of light on the buildings, from their own lights
        property real grimeBump: 2.2           // how rough the pipes' grime is
        property real grimeAmount: 0.9         // and how dark (0: clean brown pipes)
        property real crush: 0.0022            // how deep the blacks are pressed (linear light; 0: not)

        // ----------------------------------------------------------- space
        // Now and then a pipe comes out on a huge black planet, under the
        // stars. The flight from there to another opening is a piece of
        // the path like a pipe is, only with nothing round it: straight
        // out, an arch over (its turn eased in and out), straight in. The
        // pipes are all inside the planet, and so is the fog, so out here
        // it's clear and the openings glow. Space.vert and space.frag draw
        // the sky and the planet.
        property real spaceChance: 0.14        // a pipe leads out there
        property int spaceApart: 4             // with at least this many pipes in between
        property real planetRadius: 260
        property var flightSpan: [22, 31]      // how far apart the two openings are
        property real flightLead: 5.0          // straight out (and in) this far
        property real flightFlair: 0.5         // chance of a half roll over the top
        property real mouthLight: 1.0          // the light round the openings
        property real starLight: 1.0
        // The planet by the ship (its flight), or null.
        property var planet: null
        readonly property vector4d planetBall: {
            origin;
            if (!planet) return Qt.vector4d(0, 0, 0, 0);
            const c = local(planet.centre);
            return Qt.vector4d(c.x, c.y, c.z, planetRadius);
        }
        property vector2d openReal: Qt.vector2d(1, 0)   // the way out's and way in's pipes are drawn (0..1)

        // ---------------------------------------------------------- biomes
        // What a pipe is like. Every way on from a junction picks its own at
        // random (by weight), but with a chance of biomeStay just keeps that
        // of the pipe it comes from, so the ride holds together. A pipe
        // carrying straight on through a plain joint keeps its biome, and a
        // junction's chamber has that of the pipe leading into it.
        //   energy     the light cables, and the stations they end in
        //   city       the buildings, with all that's on them, and the traffic
        //   pipeLight  how much the lining itself is lit, in pools (the
        //              city has lights of its own)
        //   mouth      the light where it opens into space
        readonly property var biomes: [
            { name: "pipes",  weight: 1, energy: false, city: false, pipeLight: 4.5, mouth: "#ff8a3c" },
            { name: "energy", weight: 1, energy: true,  city: false, pipeLight: 4.0, mouth: "#2fd0e0" },
            { name: "city",   weight: 1, energy: true,  city: true,  pipeLight: 0.0, mouth: "#ffd09a" }
        ]
        property real biomeStay: 0.25
        property string onlyBiome: ""          // a biome's name: every pipe is that (to work on one)

        // The biome after `last` (null: the first).
        function pickBiome(r, last) {
            const x = r(), y = r();            // always two, so the stream stays in step
            const only = biomes.find(b => b.name === onlyBiome);
            if (only) return only;
            if (last && x < biomeStay) return last;
            let at = y * biomes.reduce((sum, b) => sum + b.weight, 0);
            for (const b of biomes) {
                at -= b.weight;
                if (at < 0) return b;
            }
            return biomes[biomes.length - 1];
        }

        function setBiome(seg, biome) {
            seg.biome = biome;
            if (seg.endHub) seg.endHub.biome = biome;
        }

        // Straight length of a pipe at a junction. The arms only overlap near
        // the centre (branches at least ~50 degrees apart part within 2.5 radii),
        // and wall.frag tests the arms as straight cylinders this long.
        readonly property real lead: 8.0
        // Wrap for distances along the path in the shaders: a multiple of the
        // wall pattern's spacings (wall.frag) so the wrap doesn't show.
        readonly property real wrapLength: 96.0

        // ---------------------------------------------------------- the network
        // What's drawn: the pipe segments and junctions near the camera. Slots
        // past the end of these lists are hidden.
        property var tubes: []
        property var hubs: []
        // For each of tubes, how its traffic meets its ends (pipes.vert's
        // traffic), and for a junction's arm the way in's frame there.
        property var tubeTraffic: []
        property var tubeTrafficUp: []
        property var origin: [0, 0, 0]
        property real shipAt: 0                // how far along the path the ship is, in whole lots
        readonly property real lotLength: wrapLength / 23 / cityAlong
        readonly property real blockLength: wrapLength / 23   // the lining's and city's (pipes.vert's BLOCK)
        readonly property int tubeSlots: 24
        readonly property int hubSlots: 8

        // Everything else: the path being followed (chain), the random stream
        // that grows it, the camera's up vector. Not properties of their own, so
        // changing them doesn't set off bindings.
        property var net: null

        function rng(s) {
            // mulberry32: the same seed always gives the same network.
            let a = Math.floor(s * 7919) >>> 0;
            return function () {
                a = (a + 0x6D2B79F5) >>> 0;
                let t = a;
                t = Math.imul(t ^ (t >>> 15), t | 1);
                t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
                return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
            };
        }

        // Vectors as [x, y, z] arrays, in double precision.
        function add(a, b) { return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]; }
        function sub(a, b) { return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]; }
        function mul(a, k) { return [a[0] * k, a[1] * k, a[2] * k]; }
        function dot(a, b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
        function cross(a, b) {
            return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
        }
        function norm(a) { const l = Math.hypot(a[0], a[1], a[2]) || 1; return mul(a, 1 / l); }
        // Rotate v about the unit axis k (Rodrigues).
        function rotate(v, k, ang) {
            const c = Math.cos(ang), s = Math.sin(ang);
            return add(add(mul(v, c), mul(cross(k, v), s)), mul(k, dot(k, v) * (1 - c)));
        }
        // v with its part along unit d taken out, made unit length.
        function perpTo(v, d) { return norm(sub(v, mul(d, dot(v, d)))); }
        // Any unit vector at right angles to unit d.
        function anyPerp(d) { return perpTo(Math.abs(d[1]) < 0.9 ? [0, 1, 0] : [1, 0, 0], d); }
        function vec3(a) { return Qt.vector3d(a[0], a[1], a[2]); }
        function vec4(a, w) { return Qt.vector4d(a[0], a[1], a[2], w); }

        // A cubic Bezier and its derivative.
        function bez(b, t) {
            const m = 1 - t;
            return add(add(mul(b[0], m * m * m), mul(b[1], 3 * m * m * t)),
                       add(mul(b[2], 3 * m * t * t), mul(b[3], t * t * t)));
        }

        // A new pipe segment from p0 heading d0. `up` is any vector at right
        // angles to d0: the wall pattern's frame starts from it (wall.vert keeps
        // it at right angles to the pipe all the way along). startHub/startArm:
        // the junction it leaves from and which of its arms it is, or null.
        // endKind: 0 open end (a pipe not taken), 1 plain joint, 2-4 a junction
        // with that many ways on, -1 out into space. fromSpace: it's entered
        // from there.
        function makeSegment(r, p0, d0, up, startHub, startArm, sOffset, endKind, fromSpace) {
            const range = (a, b) => a + (b - a) * r();
            const leadA = startHub || fromSpace ? lead : 0.5;
            const leadB = endKind >= 2 || endKind < 0 ? lead : 0.5;
            const length = endKind === 0 ? range(20, 26) : endKind < 0 || fromSpace ? range(20, 25) : range(12, 22);

            // Turn by 10-50 degrees about a random axis, and keep from climbing
            // or diving too steeply for long.
            const axis = rotate(anyPerp(d0), d0, r() * 2 * Math.PI);
            let d1 = rotate(d0, axis, range(10, 50) * Math.PI / 180);
            if (Math.abs(d1[1]) > 0.6) d1 = norm([d1[0], d1[1] * 0.4, d1[2]]);

            // Bezier between the leads, local to p0.
            const mid = Math.max(6, length - leadA - leadB);
            const b0 = mul(d0, leadA);
            const b3 = add(b0, mul(norm(add(d0, d1)), mid));
            const k = mid / 3;
            const b = [b0, add(b0, mul(d0, k)), sub(b3, mul(d1, k)), b3];
            let bezLen = 0, prev = b0;
            for (let i = 1; i <= 48; i++) {
                const q = bez(b, i / 48);
                bezLen += Math.hypot(...sub(q, prev));
                prev = q;
            }
            const endLocal = add(b3, mul(d1, leadB));

            const seg = {
                p0: p0, d0: d0, d1: d1, up: up, b: b,
                leadA: leadA, leadB: leadB, bezLen: bezLen,
                len: leadA + bezLen + leadB,
                p1: add(p0, endLocal), endLocal: endLocal,
                sOffset: sOffset, startHub: startHub, startArm: startArm,
                endKind: endKind, fromSpace: !!fromSpace, endHub: null, start: 0
            };
            // The frame's up vector where it ends (wall.vert's, at the end).
            seg.endUp = perpTo(up, d1);
            // The bend is a planar turn (the Bezier lies in the plane of d0 and
            // d1), so the ship can pitch round it.
            if (Math.acos(Math.max(-1, Math.min(1, dot(d0, d1)))) > minBend * Math.PI / 180)
                seg.bend = makeTurn(r, perpTo(d1, d0), false);
            if (endKind >= 2) seg.endHub = makeHub(r, seg.p1, d1, endKind);
            seg.u = tubeUniforms(seg);
            return seg;
        }

        // A junction at p, entered heading dIn, with n ways on spread evenly
        // round a cone about dIn (a wider cone for more ways, so they stay
        // apart). Arm 0 is the way in, pointing back up the incoming pipe.
        function makeHub(r, p, dIn, n) {
            const range = (a, b) => a + (b - a) * r();
            const cone = (n === 2 ? range(30, 38) : n === 3 ? range(36, 44) : range(42, 50)) * Math.PI / 180;
            const e1 = rotate(anyPerp(dIn), dIn, r() * 2 * Math.PI);
            const arms = [mul(dIn, -1)];
            for (let i = 0; i < n; i++) {
                const az = (i + range(-0.08, 0.08)) * 2 * Math.PI / n;
                const side = rotate(e1, dIn, az);
                arms.push(norm(add(mul(dIn, Math.cos(cone)), mul(side, Math.sin(cone)))));
            }
            const hub = { pos: p, arms: arms, taken: 1 + Math.floor(r() * n), stubs: [],
                          // Its lining's own pattern, from where it is.
                          seed: Math.floor(Math.abs(p[0] * 12.9898 + p[1] * 78.233 + p[2] * 37.719) % 397) * 2 };
            hub.turn = makeTurn(r, perpTo(arms[hub.taken], dIn), true);
            hub.u = { arms: armUniforms(arms) };
            return hub;
        }

        // A turn the ship lines up for: which way it turns (`dir`, square to
        // the heading coming in), and for a junction perhaps a flair roll.
        function makeTurn(r, dir, junction) {
            const t = { dir: dir, junction: junction, extraRoll: 0 };
            if (junction && r() < flairChance) {
                t.extraRoll = Math.PI;
                t.flairEnd = flairEnd[0] + (flairEnd[1] - flairEnd[0]) * r();
            }
            return t;
        }

        function armUniforms(arms) {
            const out = [];
            for (let i = 0; i < 5; i++)
                out.push(i < arms.length ? vec4(arms[i], 1) : Qt.vector4d(0, 0, 1, 0));
            return out;
        }

        // The material values for a segment, made once.
        function tubeUniforms(seg) {
            const none = armUniforms([]);
            return {
                b0: vec3(seg.b[0]), b1: vec3(seg.b[1]), b2: vec3(seg.b[2]), b3: vec3(seg.b[3]),
                d0: vec3(seg.d0), d1: vec3(seg.d1), refUp: vec3(seg.up),
                endPos: vec3(seg.endLocal),
                hubA: seg.startHub ? Qt.vector4d(0, 0, 0, 1) : Qt.vector4d(0, 0, 0, 0),
                armsA: seg.startHub ? seg.startHub.u.arms : none,
                hubB: seg.endHub ? vec4(seg.endLocal, 1) : Qt.vector4d(0, 0, 0, 0),
                armsB: seg.endHub ? seg.endHub.u.arms : none,
                // Where it opens into space: nothing of the city this near
                // its start and end (0: it doesn't).
                opens: Qt.vector2d(seg.fromSpace ? 3.5 : 0, seg.endKind < 0 ? 3.5 : 0)
            };
        }

        // The next end for the path: a plain joint, or a junction with 2-4 ways
        // (2 most often).
        function pickEnd(r) {
            if (net && ++net.sinceSpace > spaceApart && net.rs() < spaceChance) {
                net.sinceSpace = 0;
                return -1;
            }
            if (r() < continueChance) return 1;
            const x = r();
            return x < 0.45 ? 2 : x < 0.8 ? 3 : 4;
        }

        // Where (0..1) on a segment's Bezier the distance s along it is, so
        // the ship keeps its pace round a bend.
        function bendAt(seg, s) {
            const n = 64;
            if (!seg.bendLen) {
                const l = [0];
                let prev = seg.b[0];
                for (let i = 1; i <= n; i++) {
                    const p = bez(seg.b, i / n);
                    l.push(l[i - 1] + Math.hypot(...sub(p, prev)));
                    prev = p;
                }
                seg.bendLen = l;
            }
            const l = seg.bendLen, want = Math.max(0, Math.min(1, s / seg.bezLen)) * l[n];
            let lo = 0, hi = n;
            while (hi - lo > 1) {
                const m = (lo + hi) >> 1;
                if (l[m] <= want) lo = m; else hi = m;
            }
            return (lo + (want - l[lo]) / (l[hi] - l[lo])) / n;
        }

        // Point on segment seg at distance s along it, absolute.
        function segPoint(seg, s) {
            let q;
            if (seg.curve && s > seg.leadA && s < seg.len - seg.leadB) {
                const at = (s - seg.leadA) / seg.bezLen * (seg.curve.length - 1);
                const i = Math.min(Math.floor(at), seg.curve.length - 2);
                q = add(mul(seg.curve[i], 1 - at + i), mul(seg.curve[i + 1], at - i));
            } else if (s <= seg.leadA) q = mul(seg.d0, s);
            else if (s >= seg.len - seg.leadB) q = sub(seg.endLocal, mul(seg.d1, seg.len - s));
            else q = bez(seg.b, bendAt(seg, s - seg.leadA));
            return add(seg.p0, q);
        }

        // The flight from the end of pipe `last`, out of its planet and back
        // into it. The planet's surface is square to both pipes. The heading
        // turns from straight out to straight in, in one plane, the same way
        // in as out, so its second half is the mirror image of the first; its
        // length is what brings the middle of it out over the point halfway
        // between the two openings.
        function makeFlight(last) {
            const r = net.rs;
            const range = (a, b) => a + (b - a) * r();
            const out = last.d1, R = planetRadius;
            const side = rotate(anyPerp(out), out, r() * 2 * Math.PI);
            const apart = range(flightSpan[0], flightSpan[1]) / R;      // an angle, from the centre
            const turn = Math.PI + apart;
            const ease = (t) => t * t * (3 - 2 * t);
            const n = 600, dirs = [];
            let x = 0, y = 0;
            for (let i = 0; i < n; i++) {
                const a = turn * ease((i + 0.5) / n);
                dirs.push(add(mul(out, Math.cos(a)), mul(side, Math.sin(a))));
                if (i < n / 2) { x += Math.sin(a) / n; y += Math.cos(a) / n; }
            }
            const tan = Math.tan(apart / 2);
            const length = (R + flightLead) * tan / (x - y * tan);
            const curve = [mul(out, flightLead)];
            for (const d of dirs) curve.push(add(curve[curve.length - 1], mul(d, length / n)));
            const d1 = add(mul(out, Math.cos(turn)), mul(side, Math.sin(turn)));
            const centre = sub(last.p1, mul(out, R));
            const p1 = sub(centre, mul(d1, R));

            // The ship lines up for the arch as it starts and stays so, but
            // perhaps for a half roll over the top.
            const turns = [], lineUp = (u, extraRoll, steady) => {
                const a = turn * ease(u);
                turns.push({ u: u, turn: { dir: sub(mul(side, Math.cos(a)), mul(out, Math.sin(a))),
                                           junction: true, extraRoll: extraRoll, steady: steady, reverse: false } });
            };
            lineUp(0.2, 0, false);
            if (r() < flightFlair) {
                const at = range(0.32, 0.5);
                lineUp(at, 0, true);
                lineUp(at + 10 / length, Math.PI, true);
            }
            lineUp(0.92, 0, true);

            const flight = {
                flight: true, from: last.start, p0: last.p1, d0: out, d1: d1, up: last.endUp, curve: curve, turns: turns,
                leadA: flightLead, leadB: flightLead, bezLen: length, len: length + 2 * flightLead,
                p1: p1, endLocal: sub(p1, last.p1), endUp: perpTo(last.endUp, d1), sOffset: 0,
                endKind: 1, endHub: null, start: 0,
                centre: centre, seed: Math.floor(r() * 500), east: side,
                top: norm(sub(out, d1)),
                next: pickBiome(net.rb, last.biome)
            };
            // The openings: the way out, the way in, and others round about.
            const all = [{ dir: out, biome: last.biome }, { dir: mul(d1, -1), biome: flight.next }];
            const north = cross(flight.top, side);
            for (let tries = 0; tries < 80 && all.length < 12; tries++) {
                const far = (6 + 66 * Math.pow(r(), 1.6)) / R, az = range(0, 2 * Math.PI);
                const dir = norm(add(mul(flight.top, Math.cos(far)),
                                     mul(add(mul(side, Math.cos(az)), mul(north, Math.sin(az))), Math.sin(far))));
                const biome = pickBiome(r, null);
                if (all.every(m => Math.hypot(...sub(m.dir, dir)) * R > 11)) all.push({ dir: dir, biome: biome });
            }
            flight.mouths = [];
            for (let i = 0; i < 12; i++)
                flight.mouths.push(i < all.length ? vec4(all[i].dir, biomes.indexOf(all[i].biome)) : Qt.vector4d(0, 1, 0, -1));
            return flight;
        }

        // Grow the path by one segment, off the end of the last.
        function extend() {
            const r = net.r;
            const last = net.chain[net.chain.length - 1];
            const off = (last.sOffset + last.len) % wrapLength;
            let next;
            if (last.endKind < 0) {
                next = makeFlight(last);
            } else if (last.flight) {
                next = makeSegment(r, last.p1, last.d1, last.endUp, null, -1, 0, pickEnd(r), true);
                setBiome(next, last.next);
            } else if (last.endHub) {
                const hub = last.endHub;
                for (let i = 1; i < hub.arms.length; i++) {
                    const d = hub.arms[i];
                    const up = perpTo(last.endUp, d);
                    const way = makeSegment(r, hub.pos, d, up, hub, i, off, i === hub.taken ? pickEnd(r) : 0);
                    setBiome(way, pickBiome(net.rb, last.biome));
                    if (i === hub.taken) next = way;
                    else hub.stubs.push(way);
                }
                // (For the traffic across it.)
                hub.inCity = !!last.biome.city;
                hub.inUp = last.endUp;
                hub.next = next;
            } else {
                next = makeSegment(r, last.p1, last.d1, last.endUp, null, -1, off, pickEnd(r));
                setBiome(next, last.biome);
            }
            // (The ship cuts the corner in a junction, so it's that much sooner
            // on the next pipe.)
            next.start = last.start + last.len;
            if (last.endHub) next.start -= 2 * cornerCut - hubCurve(last.endHub).length;
            net.chain.push(next);
        }

        // Start the network afresh around distance D. It starts at the last
        // multiple of 500 before D and is grown from there, so the same seed and
        // time always give the same pipes (the lock screen taking over from the
        // screensaver picks up where it was).
        function rebuild(D) {
            const epoch = Math.floor(D / 500);
            const r = rng(seed + 1 + epoch * 0.618);
            net = null;
            const first = makeSegment(r, [0, 0, 0], [0, 0, -1], [0, 1, 0], null, -1, 0, pickEnd(r));
            first.start = epoch * 500;
            // Its own random stream, so biomes don't change the pipes.
            const rb = rng(seed + 3.77 + epoch * 0.618);
            setBiome(first, pickBiome(rb, null));
            net = { r: r, rb: rb, rs: rng(seed + 5.19 + epoch * 0.618), sinceSpace: 0, chain: [first], current: null, up: [0, 1, 0], keys: [] };
            grow(D);
        }

        // Build the path out to 80 units ahead of D (the roll is planned that
        // far ahead), and drop what's 25 behind.
        function grow(D) {
            const chain = net.chain;
            let changed = false;
            while (chain[chain.length - 1].start + chain[chain.length - 1].len < D + 80) {
                extend();
                while (chain.length > 1 && chain[0].start + chain[0].len < D - 25) chain.shift();
                changed = true;
            }
            while (chain.length > 1 && chain[0].start + chain[0].len < D - 25) {
                chain.shift();
                changed = true;
            }
            if (changed || tubes.length === 0) publish(D);
        }

        // Hand the segments and junctions to the slots: those starting within
        // 60 units (past that it's all fog).
        function publish(D) {
            const t = [], h = [];
            for (const seg of net.chain) {
                if (seg.start > D + 60) break;
                if (seg.flight) continue;
                t.push(seg);
                if (seg.endHub) {
                    seg.endHub.at = seg.start + seg.len;
                    h.push(seg.endHub);
                    for (const stub of seg.endHub.stubs) {
                        stub.start = seg.endHub.at;
                        t.push(stub);
                    }
                }
            }
            if (t.length > tubeSlots) console.warn("cables: more pipes than slots:", t.length);
            if (h.length > hubSlots) console.warn("cables: more junctions than slots:", h.length);
            tubes = t;
            hubs = h;
            tubeTraffic = t.map(trafficEnds);
            tubeTrafficUp = t.map((seg) => seg.startHub ? vec3(seg.startHub.inUp) : Qt.vector3d(0, 1, 0));
        }

        // How a city pipe's traffic meets its ends (pipes.vert's traffic):
        // at its start and its end, U-turn (0, 4 in a junction), on to the
        // next pipe (1), across a junction to a city (2: z which arm), out
        // into space (3).
        function trafficEnds(seg) {
            const hubIn = seg.startHub, hubOut = seg.endHub;
            const a = seg.fromSpace ? 3 : !hubIn ? 1 : seg.startArm === hubIn.taken && hubIn.inCity ? 2 : 0;
            let b = 1, arm = 0;
            if (seg.endKind === 0) b = 0;
            else if (seg.endKind < 0) b = 3;
            else if (hubOut) {
                if (hubOut.next && hubOut.next.biome.city) {
                    b = 2;
                    arm = hubOut.taken;
                } else b = 4;
            }
            return Qt.vector4d(a, b, arm, 0);
        }

        // Where the path is at distance D, absolute.
        function pathAt(D) {
            const chain = net.chain;
            let seg = chain[0];
            for (const c of chain) if (c.start <= D) seg = c;
            return segPoint(seg, Math.max(0, Math.min(seg.len, D - seg.start)));
        }

        function local(p) { return Qt.vector3d(p[0] - origin[0], p[1] - origin[1], p[2] - origin[2]); }

        function advance() {
            const D = speed * time;
            shipAt = Math.floor(D / lotLength) * lotLength;
            if (!net || D < net.chain[0].start || D > net.chain[net.chain.length - 1].start + 200)
                rebuild(D);
            else
                grow(D);

            // The pipe the camera is in sets the origin.
            let cur = net.chain[0];
            for (const c of net.chain) if (c.start <= D) cur = c;
            if (net.current !== cur) {
                net.current = cur;
                origin = cur.p0;
            }

            // The planet is there from the start of the pipe leading out of
            // it (its end's still lost in the fog) until well back inside.
            let flight = null;
            for (const f of net.chain) {
                if (f.flight && D >= f.from && D < f.start + f.len + 8) flight = f;
            }
            if (planet !== flight) planet = flight;
            if (flight) {
                const left = flight.start + flight.len - D;
                openReal = Qt.vector2d(D < flight.start + 3 ? 1 : 0, Math.max(0, Math.min(1, (30 - left) / 8)));
            }

            // The camera rides exactly on the centre line (rounded through the
            // junctions, see cameraPath) and faces the way it moves, so it only
            // ever moves forward: nothing pushes it up, down or sideways. Its
            // up vector is carried along, kept square to the heading; the
            // ship's own roll goes on top.
            const pos = cameraPath(D);
            const F = headingAt(D);
            const up0 = perpTo(net.up, F);
            net.up = up0;
            const right0 = norm(cross(F, up0));
            planRoll(D, F);

            // The spin: planned ahead as keyframes (see planRoll), read off here.
            const spin = rollAt(D);
            const up = add(mul(up0, Math.cos(spin)), mul(right0, Math.sin(spin)));
            const right = norm(cross(F, up));

            cam.position = local(pos);
            cam.rotation = basisQuat(right, up, mul(F, -1));
            pulseLights(pos);
            swayCockpit(F, up, right);
        }

        // The line the camera rides at distance D, absolute: the pipes' centre
        // line, except through a junction, where it comes in along one arm and
        // leaves along another. There it takes a curve from cornerCut units
        // before the centre to cornerCut after, whose heading eases round from
        // the one arm to the other (smootherstep), so the turn rate starts and
        // ends at nothing. It's the heading integrated, its length set so it
        // ends exactly on the outgoing arm (the curve is symmetric about the
        // centre, so the sideways parts cancel). It's a little shorter than the
        // 2 * cornerCut of pipe it cuts across, so the next pipe starts that
        // much sooner (extend()) and the ship keeps its pace. It stays within
        // 0.25 of the pipes' axes.
        function cameraPath(D) {
            const c = junctionCurve(D);
            if (!c) return pathAt(D);
            const n = 24;
            let sx = 0, sy = 0;
            for (let i = 0; i < n; i++) {
                const a = c.theta * smoother((i + 0.5) / n * c.u);
                sx += Math.cos(a);
                sy += Math.sin(a);
            }
            const k = c.length * c.u / n;
            return add(c.start, add(mul(c.dIn, sx * k), mul(c.side, sy * k)));
        }

        // The camera line's exact direction at D, inside a junction's curve.
        function curveHeading(c) {
            const a = c.theta * smoother(c.u);
            return add(mul(c.dIn, Math.cos(a)), mul(c.side, Math.sin(a)));
        }

        function smoother(t) { return t * t * t * (t * (6 * t - 15) + 10); }

        // The junction curve D is on, if any: where it starts, the turn (theta,
        // in the plane of dIn and side), its length and how far along D is (u).
        function junctionCurve(D) {
            for (const seg of net.chain) {
                if (!seg.endHub) continue;
                const s = D - (seg.start + seg.len - cornerCut);
                if (s <= 0 || s > 2 * cornerCut) continue;
                const c = hubCurve(seg.endHub);
                if (s >= c.length) continue;
                return { dIn: c.dIn, side: c.side, theta: c.theta, start: c.start,
                         length: c.length, u: s / c.length };
            }
            return null;
        }

        function hubCurve(hub) {
            if (!hub.curve) {
                const dIn = mul(hub.arms[0], -1), dOut = hub.arms[hub.taken];
                const theta = Math.acos(Math.max(-1, Math.min(1, dot(dIn, dOut))));
                // Mean of cos(heading - theta/2) over the curve: the length
                // that brings it out on the bisector at the right distance.
                let m = 0;
                for (let i = 0; i < 64; i++) m += Math.cos(theta * smoother((i + 0.5) / 64) - theta / 2);
                m /= 64;
                hub.curve = { dIn: dIn, side: perpTo(dOut, dIn), theta: theta,
                              start: sub(hub.pos, mul(dIn, cornerCut)),
                              length: 2 * cornerCut * Math.cos(theta / 2) / m };
            }
            return hub.curve;
        }

        // The camera line's direction at distance D: exact through a junction,
        // and along a pipe blurred a little (Gaussian, sigma `smoothing`) to
        // soften where its straight ends meet its bend.
        function headingAt(D) {
            const c = junctionCurve(D);
            if (c) return curveHeading(c);
            let d = [0, 0, 0];
            for (let i = -4; i <= 4; i++) {
                const x = i / 2;                      // in sigmas
                const at = D + x * smoothing;
                d = add(d, mul(sub(pathAt(at + 0.1), pathAt(at - 0.1)), Math.exp(-0.5 * x * x)));
            }
            return norm(d);
        }

        // How fast the ship spins about its own axis, given no turns to time
        // it for: rollSpeed * (1 + rollVariation * sin(f t + phase)). The
        // direction is picked per seed.
        function rollDirection() { return Math.floor(seed) % 2 === 0 ? 1 : -1; }
        function rollPace(t) {
            return rollSpeed * (1 + rollVariation * Math.sin(0.06 * t + seed * 1.7));
        }

        function posMod(a, m) { return a - m * Math.floor(a / m); }

        // The turns along the path, in order, each at the distance where the
        // ship should be lined up for it: the middle of a bend; the centre of
        // a junction, or where its flair roll ends if it has one.
        function turnsAhead() {
            const out = [];
            for (const seg of net.chain) {
                if (seg.bend && !seg.bend.skip)
                    out.push({ turn: seg.bend, at: seg.start + seg.leadA + seg.bezLen / 2 });
                if (seg.flight)
                    for (const t of seg.turns) out.push({ turn: t.turn, at: seg.start + seg.leadA + t.u * seg.bezLen });
                if (seg.endHub) {
                    const t = seg.endHub.turn;
                    out.push({ turn: t, at: seg.start + seg.len + (t.extraRoll ? t.flairEnd : 0) });
                }
            }
            return out;
        }

        // The roll keyframes: { at: distance, roll: unwrapped angle (from the
        // carried-along up vector towards right), hold: slowed there }. The
        // first is wherever the ship is when the network is (re)built.
        //
        // Each turn's key is the roll that puts its inside straight above the
        // ship (so it pitches up round it), and of those the one on ahead in
        // the spin direction that's nearest what spinning at rollPace since
        // the last key would give: so it spins the same way, at about its own
        // pace, and hits every turn lined up. Where that would mean rolling
        // faster than maxPitchRate it rolls back the other way to it instead
        // if that's quick enough, or else puts the inside below (pitching
        // down). A flair adds a half turn more, and comes out pitching down. A bend it would have to roll faster than maxRollRate
        // to make is let go by (and so, if a junction needs more time, is the
        // bend before it). Where there's no turn for a long way, plain keys
        // keep it spinning at its pace.
        function planRoll(D, F) {
            const keys = net.keys;
            if (keys.length === 0) {
                keys.push({ at: D, roll: posMod(seed * 2.39, 2 * Math.PI), hold: false });
                // Its own random stream, so reversing doesn't change the pipes.
                net.rk = rng(seed + 7.31);
                net.dir = rollDirection();
                net.sinceReverse = 0;
            }
            const turns = turnsAhead();
            const horizon = net.chain[net.chain.length - 1].start + net.chain[net.chain.length - 1].len - 5;
            // Enough keys to read the roll (and its slope) a while ahead.
            while (keys[keys.length - 1].at < D + 30) {
                const last = keys[keys.length - 1];
                let next = null;
                for (const t of turns) if (!t.turn.skip && t.at > last.at + 1) { next = t; break; }
                const dir = net.dir;
                const paceStep = (at) => rollPace((last.at + at) / 2 / speed) * (at - last.at) / speed;
                if (!next || (next.at - last.at > 24 && !next.turn.steady)) {
                    const at = Math.min(last.at + 12, horizon);
                    if (at <= last.at + 1) break;
                    keys.push({ at: at, roll: last.roll + dir * paceStep(at), hold: false });
                    continue;
                }
                // The camera's frame at the turn: carry the up vector along
                // from here, the way advance() will.
                let up = net.up, Fk = F;
                for (let d = D; d < next.at; d += 0.5) {
                    Fk = headingAt(Math.min(d + 0.5, next.at));
                    up = perpTo(up, Fk);
                }
                const right = norm(cross(Fk, up));
                const v = perpTo(next.turn.dir, Fk);
                const target = Math.atan2(dot(v, right), dot(v, up));
                // Now and then turn the spin round here (the cubic eases it to
                // a stop at this key and away the other way). Decided once per
                // turn, so a retry below doesn't roll again.
                if (next.turn.reverse === undefined)
                    next.turn.reverse = !next.turn.extraRoll && net.sinceReverse >= 2
                                        && net.rk() < reverseChance;
                if (next.turn.reverse0 === undefined) next.turn.reverse0 = next.turn.reverse;
                let kdir = next.turn.reverse0 ? -dir : dir;
                const dt = (next.at - last.at) / speed;
                const want = paceStep(next.at);
                let step, limit = maxRollRate;
                if (next.turn.steady || next.turn.extraRoll) {
                    // Ahead of the last key, the way it spins, by 0 .. pi.
                    const step0 = posMod(kdir * (target - last.roll), Math.PI);
                    let k = Math.max(0, Math.round((want - step0) / Math.PI));
                    if (next.turn.extraRoll) k += 1;
                    // Steady: it stays as it is (but for its extra half roll).
                    if (next.turn.steady) k = (step0 > Math.PI / 2 ? -1 : 0) + (next.turn.extraRoll ? 1 : 0);
                    step = step0 + k * Math.PI;
                    if (next.turn.extraRoll) limit = maxFlairRate;
                } else {
                    // Mostly it pitches up round a turn (its inside overhead):
                    // on round the way it spins if it can make it in time,
                    // else back the other way (a reverse) if that's near,
                    // else it pitches down. Now and then (pitchDownChance)
                    // it pitches down anyway.
                    if (next.turn.down === undefined) next.turn.down = net.rk() < pitchDownChance;
                    const ahead = (a) => {
                        const s0 = posMod(kdir * (a - last.roll), 2 * Math.PI);
                        return s0 + Math.max(0, Math.round((want - s0) / (2 * Math.PI))) * 2 * Math.PI;
                    };
                    const up = ahead(target), down = ahead(target + Math.PI);
                    const back = posMod(-kdir * (target - last.roll), 2 * Math.PI);
                    const okUp = up / dt <= maxPitchRate, okDown = down / dt <= maxRollRate;
                    const okBack = net.sinceReverse >= 1 && back / dt <= maxPitchRate;
                    if (next.turn.down && okDown) step = down;
                    else if (okUp) { step = up; limit = maxPitchRate; }
                    else if (okBack) { kdir = -kdir; step = back; limit = maxPitchRate; }
                    else if (okDown || down < up) step = down;
                    else { step = up; limit = maxPitchRate; }
                }
                next.turn.reverse = kdir !== dir;
                const rate = step / dt;
                if (rate > limit) {
                    // Too quick. A bend: let it go by. A junction (always lined
                    // up for): let the bend before it go by instead, for more
                    // time; failing that drop its flair; failing that, roll
                    // quicker.
                    if (!next.turn.junction) {
                        next.turn.skip = true;
                        continue;
                    }
                    // (The curve either side of a key depends on it, so only
                    // while the key two before is still ahead.)
                    if (last.turn && !last.turn.junction && keys.length >= 3
                            && keys[keys.length - 3].at > D) {
                        last.turn.skip = true;
                        keys.pop();
                        net.dir = last.dirBefore;
                        net.sinceReverse = last.sinceBefore;
                        continue;
                    }
                    if (next.turn.extraRoll) {
                        next.turn.extraRoll = 0;
                        continue;
                    }
                }
                keys.push({ at: next.at, roll: last.roll + kdir * step, hold: true, turn: next.turn,
                            dirBefore: net.dir, sinceBefore: net.sinceReverse });
                net.dir = kdir;
                net.sinceReverse = next.turn.reverse ? 0 : net.sinceReverse + 1;
            }
            while (keys.length > 3 && keys[1].at < D - 30) keys.shift();
        }

        // The roll at D: a monotone cubic through the keys (it never
        // overshoots or turns back), slowed to turnHold of its pace at a turn.
        function rollAt(D) {
            const k = net.keys;
            if (k.length < 2) return k.length ? k[0].roll : 0;
            let i = 0;
            while (i < k.length - 2 && k[i + 1].at <= D) i++;
            const slope = (a) => (k[a + 1].roll - k[a].roll) / (k[a + 1].at - k[a].at);
            const tangent = (j) => {
                let m;
                if (j === 0) m = slope(0);
                else if (j === k.length - 1) m = slope(j - 1);
                else {
                    const s0 = slope(j - 1), s1 = slope(j);
                    m = s0 * s1 <= 0 ? 0 : 2 / (1 / s0 + 1 / s1);
                }
                return k[j].hold ? m * turnHold : m;
            };
            const h = k[i + 1].at - k[i].at;
            const t = Math.max(0, Math.min(1, (D - k[i].at) / h));
            const t2 = t * t, t3 = t2 * t;
            return (2 * t3 - 3 * t2 + 1) * k[i].roll + (t3 - 2 * t2 + t) * h * tangent(i)
                 + (-2 * t3 + 3 * t2) * k[i + 1].roll + (t3 - t2) * h * tangent(i + 1);
        }

        // The cockpit has weight: it drifts the way the ship turns (up as it
        // pitches up, right as it yaws right, tilting with its roll), as if the
        // view lagged the ship a little, on a soft spring that overshoots and
        // swings back before it settles (cockpitDamping). The turn rates it
        // follows are smoothed first (over cockpitSmooth seconds), so uneven
        // frames don't shake it. On top it bobs slowly, so it's never quite
        // still. It goes
        // no further than cockpitReach (and 3 degrees), easing into it, and
        // up and tilted together no more than the room above the image's top
        // edge (see drop), so its edges never show. Its offsets go to the Image over the
        // view, in screen heights and degrees.
        property real cockpitX: 0
        property real cockpitY: 0
        property real cockpitRot: 0
        function swayCockpit(F, up, right) {
            const c = net.cockpit || (net.cockpit = { x: [0, 0, 0], v: [0, 0, 0] });
            const dt = c.time === undefined ? 0 : Math.max(0, Math.min(0.1, time - c.time));
            let target = [0, 0, 0];
            if (dt > 0 && c.F) {
                const dF = sub(F, c.F), dU = sub(up, c.up);
                target = [root.cockpitShift * dot(dF, right) / dt,     // yaw: right
                          -root.cockpitShift * dot(dF, up) / dt,       // pitch: up (screen y is down)
                          root.cockpitTilt * dot(dU, right) / dt];     // roll
            }
            c.time = time; c.F = F; c.up = up;
            // Smoothed (a frame's rate is noisy), then a spring towards it.
            if (!c.tg) c.tg = [0, 0, 0];
            const a = 1 - Math.exp(-dt / root.cockpitSmooth);
            if (dt > 0) for (let i = 0; i < 3; i++) c.tg[i] += (target[i] - c.tg[i]) * a;
            // (A little under-damped.)
            const k = root.cockpitSpring, z = root.cockpitDamping;
            for (let i = 0; i < 3; i++) {
                c.v[i] += dt * (k * k * (c.tg[i] - c.x[i]) - 2 * z * k * c.v[i]);
                c.x[i] += dt * c.v[i];
            }
            // The bob: slow and uneven.
            const t = time + seed * 3.7;
            const wave = (a, b, c3) => Math.sin(a * t) * 0.5 + Math.sin(b * t + 1.3) * 0.3 + Math.sin(c3 * t + 4.1) * 0.2;
            const bob = root.cockpitBob;
            const bx = bob * 0.7 * wave(0.41, 0.97, 1.63);
            const by = bob * wave(0.53, 1.21, 2.07);
            const br = bob * 40.0 * wave(0.37, 0.83, 1.49);
            // Softly up to its reach.
            const soft = (v, m) => m * Math.tanh(v / m);
            cockpitRot = soft(c.x[2] + br, 3.0);
            cockpitX = soft(c.x[0] + bx, root.cockpitReach);
            // (Tilted, a top corner comes down about half a screen width times
            // the angle: up to 2.4 wide, that's at most 1.2 screen heights.)
            const room = Math.max(0.005, 0.048 - 1.2 * Math.abs(cockpitRot) * Math.PI / 180);
            const y = c.x[1] + by;
            cockpitY = y < 0 ? soft(y, Math.min(room, root.cockpitReach)) : soft(y, root.cockpitReach);
        }

        // The rotation taking the camera's axes (x right, y up, z back) to X, Y, Z.
        function basisQuat(X, Y, Z) {
            const m00 = X[0], m01 = Y[0], m02 = Z[0];
            const m10 = X[1], m11 = Y[1], m12 = Z[1];
            const m20 = X[2], m21 = Y[2], m22 = Z[2];
            const tr = m00 + m11 + m22;
            let w, x, y, z;
            if (tr > 0) {
                const s = 0.5 / Math.sqrt(tr + 1);
                w = 0.25 / s; x = (m21 - m12) * s; y = (m02 - m20) * s; z = (m10 - m01) * s;
            } else if (m00 > m11 && m00 > m22) {
                const s = 2 * Math.sqrt(1 + m00 - m11 - m22);
                w = (m21 - m12) / s; x = 0.25 * s; y = (m01 + m10) / s; z = (m02 + m20) / s;
            } else if (m11 > m22) {
                const s = 2 * Math.sqrt(1 + m11 - m00 - m22);
                w = (m02 - m20) / s; x = (m01 + m10) / s; y = 0.25 * s; z = (m12 + m21) / s;
            } else {
                const s = 2 * Math.sqrt(1 + m22 - m00 - m11);
                w = (m10 - m01) / s; x = (m02 + m20) / s; y = (m12 + m21) / s; z = 0.25 * s;
            }
            return Qt.quaternion(w, x, y, z);
        }

        // Energy pulses: how far they've moved, wrapped (double precision here).
        readonly property real flow: (flowSpeed * time) % wrapLength
        // The traffic's clock (pipes.vert's traffic): half a unit a second, wrapped.
        readonly property real trafficFlow: (0.5 * time) % wrapLength

        // ------------------------------------------------- the pulses' light
        // The pulse heads nearest the ship, as lights for the shaders (their
        // pulseLight): two matrices of four, a light to a column: where (as
        // the materials' vWorld, from the origin), and in w which cable
        // (0-5) plus how strong (0..1; 0: none). Nearest first, fading out
        // by pulseReach from the camera.
        property real pulseReach: 7.0
        property matrix4x4 pulsesA: Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        property matrix4x4 pulsesB: Qt.matrix4x4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        // Each cable's pulses, offset along it (as pipes.frag's pulseOffset).
        function pulseOffset(c) { return (c * 0.381966 + 0.2) % 1; }
        // A point on a pipe's wall: s along, a round, h in off the wall (as
        // pipes.vert's surface()), absolute.
        function wallPoint(seg, s, a, h) {
            let C, T;
            if (s < seg.leadA) {
                C = mul(seg.d0, s);
                T = seg.d0;
            } else if (s > seg.len - seg.leadB) {
                C = sub(seg.endLocal, mul(seg.d1, seg.len - s));
                T = seg.d1;
            } else {
                const t = Math.max(0, Math.min(1, (s - seg.leadA) / seg.bezLen)), m = 1 - t, b = seg.b;
                C = bez(b, t);
                T = norm(add(add(mul(sub(b[1], b[0]), 3 * m * m), mul(sub(b[2], b[1]), 6 * m * t)),
                             mul(sub(b[3], b[2]), 3 * t * t)));
            }
            const N = perpTo(seg.up, T), B = cross(T, N);
            return add(add(seg.p0, C), mul(add(mul(N, Math.cos(a)), mul(B, Math.sin(a))), tubeRadius - h));
        }
        function pulseLights(eye) {
            const lit = [];
            const now = (flowSpeed * time) % wrapLength;
            const edge = (a, b, x) => { const k = Math.max(0, Math.min(1, (x - a) / (b - a))); return k * k * (3 - 2 * k); };
            for (const seg of tubes) {
                if (!seg.biome.energy || Math.hypot(...sub(eye, seg.p0)) > seg.len + pulseReach + 2) continue;
                for (let c = 0; c < 6; c++) {
                    // Heads (pipes.frag's pulse at its peak) every 8 along.
                    const first = now - seg.sOffset + 8 * (0.985 - pulseOffset(c));
                    for (let s = ((first % 8) + 8) % 8; s <= seg.len; s += 8) {
                        // Where the pipe opens into space the cables dive into the lining.
                        const dive = 0.5 * ((seg.fromSpace ? 1 - edge(1.4, 3.6, s) : 0)
                                          + (seg.endKind < 0 ? edge(seg.len - 3.6, seg.len - 1.4, s) : 0));
                        const p = wallPoint(seg, s, (c + 0.5) * Math.PI / 3, 0.36 - dive);
                        const d = Math.hypot(...sub(p, eye));
                        const k = (1 - edge(0.6 * pulseReach, pulseReach, d)) * Math.max(0, 1 - dive / 0.25);
                        if (k > 0.001) lit.push({ p: sub(p, origin), w: c + Math.min(k, 0.999), d: d });
                    }
                }
            }
            lit.sort((x, y) => x.d - y.d);
            const col = (i, j) => i < lit.length ? (j < 3 ? lit[i].p[j] : lit[i].w) : 0;
            const four = (o) => Qt.matrix4x4(col(o, 0), col(o + 1, 0), col(o + 2, 0), col(o + 3, 0),
                                             col(o, 1), col(o + 1, 1), col(o + 2, 1), col(o + 3, 1),
                                             col(o, 2), col(o + 1, 2), col(o + 2, 2), col(o + 3, 2),
                                             col(o, 3), col(o + 1, 3), col(o + 2, 3), col(o + 3, 3));
            pulsesA = four(0);
            pulsesB = four(4);
        }

        function roll() {
            root.seed = Math.random() * 1000;
            net = null;
            advance();
        }
        onTimeChanged: advance()
        Component.onCompleted: advance()

        // ------------------------------------------------------------ the void
        environment: SceneEnvironment {
            backgroundMode: SceneEnvironment.Color
            clearColor: "black"
            antialiasingMode: SceneEnvironment.MSAA
            antialiasingQuality: SceneEnvironment.High
            tonemapMode: SceneEnvironment.TonemapModeNone
        }

        camera: cam
        PerspectiveCamera {
            id: cam
            // viewAngle over the screen's height, so over the taller view.
            fieldOfView: 2 * Math.atan(Math.tan(root.viewAngle * Math.PI / 360)
                                       * scene.height / Math.max(1, root.height)) * 180 / Math.PI
            clipNear: 0.05
            clipFar: scene.planet ? 450 : 80
        }

        // --------------------------------------------------------- the meshes
        // A grid, `along` by `around` quads. UV0.x runs 0..1 along a pipe (or
        // pole to pole on a sphere), UV0.y 0..1 round it. The positions are only
        // a rough extent: wall.vert puts the vertices in place.
        readonly property int along: 192
        readonly property int around: 64

        ProceduralMesh {
            id: grid
            Component.onCompleted: {
                const pos = [], uv = [], idx = [];
                const na = scene.along, nr = scene.around;
                for (let i = 0; i <= na; i++) {
                    for (let j = 0; j <= nr; j++) {
                        const a = j / nr * 2 * Math.PI;
                        pos.push(Qt.vector3d(Math.cos(a), Math.sin(a), -i / na * 20));
                        uv.push(Qt.vector2d(i / na, j / nr));
                    }
                }
                for (let i = 0; i < na; i++) {
                    for (let j = 0; j < nr; j++) {
                        const a = i * (nr + 1) + j, b = a + nr + 1;
                        idx.push(a, b, a + 1, a + 1, b, b + 1);
                    }
                }
                positions = pos;
                uv0s = uv;
                indexes = idx;
            }
        }

        // The lining's block: everything on one stretch of a pipe's wall,
        // as tubes of `sides` round by `rings` long, with no shape yet:
        // pipes.vert works out where each goes. A vertex carries what it's
        // part of (NORMAL: layer 0-2, 3 a light cable, 4 a tower or antenna;
        // and which of its cell's pipes, or which spot), its cell (UV1:
        // along, round) and where on the tube it is (UV0: ring 0..1, round
        // 0..1). The big pipes (layer 0) run straight, one per cell. The
        // buildings (layer 4) are boxes instead: for every cell of a grid,
        // three (base, setback, mast; NORMAL.y), each five faces of four
        // corners (VERTEX: corner, face). See pipes.vert.
        readonly property var liningLayers: [
            { cellsAlong: 4, cellsRound: 6, sides: 10, fineSides: 24, fineRings: 9, pipes: 1 },
            { cellsAlong: 8, cellsRound: 12, sides: 8, fineSides: 12, fineRings: 21, pipes: 2 },
            { cellsAlong: 16, cellsRound: 24, sides: 6, fineSides: 6, fineRings: 9, pipes: 2 }
        ]
        readonly property int liningRings: 8
        readonly property int cityAlong: 8         // the city: lots per block, along
        readonly property int cityRound: 18        // and round (a multiple of the 6 cables)
        readonly property int blocksPerPipe: 10    // covers the longest pipe

        // In two parts: the big pipes and the light cables (layers 0 and 3),
        // and the middle and small pipes (1 and 2), which in a city lie
        // under its buildings and aren't drawn.
        component LiningMesh: ProceduralMesh {
            property bool fine: false
            property var layers: [0, 1, 2, 3]
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                const tubeAt = (layer, slot, cellAlong, cellRound, sides, rings) => {
                    const first = pos.length;
                    // The seam's column twice (round 0 and 1), so what's
                    // painted round the tube closes up without a jump.
                    for (let k = 0; k < rings; k++) {
                        for (let m = 0; m <= sides; m++) {
                            pos.push(Qt.vector3d(m, k, layer));
                            nrm.push(Qt.vector3d(layer, slot, fine ? 1 : 0));
                            uv.push(Qt.vector2d(k / (rings - 1), m / sides));
                            uv1.push(Qt.vector2d(cellAlong, cellRound));
                        }
                    }
                    const row = sides + 1;
                    for (let k = 0; k < rings - 1; k++) {
                        for (let m = 0; m < sides; m++) {
                            const a = first + k * row + m, b = a + 1;
                            idx.push(a, a + row, b, b, a + row, b + row);
                        }
                    }
                };
                scene.liningLayers.forEach((L, layer) => {
                    if (!layers.includes(layer)) return;
                    for (let j = 0; j < L.cellsAlong; j++)
                        for (let i = 0; i < L.cellsRound; i++)
                            for (let slot = 0; slot < L.pipes; slot++)
                                tubeAt(layer, slot, j, i, fine ? L.fineSides : L.sides, fine ? L.fineRings : scene.liningRings);
                });
                if (layers.includes(3))
                    for (let c = 0; c < 6; c++) {
                        tubeAt(3, 0, 0, c, fine ? 14 : 6, fine ? 33 : scene.liningRings);
                        // Its supports (pipes.vert's SUPPORTS): a clamp round it, and a post down to the wall.
                        for (let k = 0; k < 3; k++) {
                            tubeAt(16, 0, k, c, fine ? 6 : 4, fine ? 13 : 7);
                            tubeAt(16, 1, k, c, 4, 2);
                        }
                    }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }
        LiningMesh { id: liningBase; layers: [0, 3] }
        LiningMesh { id: liningSmall; layers: [1, 2] }
        LiningMesh { id: fineBase; fine: true; layers: [0, 3] }      // smoother, for the blocks by the ship
        LiningMesh { id: fineSmall; fine: true; layers: [1, 2] }

        // Small pipes riding on one block of the lining's bigger ones, as
        // tubes again (NORMAL: kind, which one, which of its cell's pipes
        // it's on): along the big pipes (13, three bundles of three a cell),
        // hoops round them (14), and along the middle ones (15, two bundles of three). See
        // pipes.vert.
        ProceduralMesh {
            id: ridersBlock
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                const tubeAt = (kind, n, on, j, i, sides, rings) => {
                    const first = pos.length, row = sides + 1;
                    for (let k = 0; k < rings; k++) {
                        for (let m = 0; m <= sides; m++) {
                            pos.push(Qt.vector3d(m, k, kind));
                            nrm.push(Qt.vector3d(kind, n, on));
                            uv.push(Qt.vector2d(k / (rings - 1), m / sides));
                            uv1.push(Qt.vector2d(j, i));
                        }
                    }
                    for (let k = 0; k < rings - 1; k++) {
                        for (let m = 0; m < sides; m++) {
                            const a = first + k * row + m, b = a + 1;
                            idx.push(a, a + row, b, b, a + row, b + row);
                        }
                    }
                };
                const big = scene.liningLayers[0], mid = scene.liningLayers[1];
                for (let j = 0; j < big.cellsAlong; j++) {
                    for (let i = 0; i < big.cellsRound; i++) {
                        for (let n = 0; n < 6; n++) tubeAt(13, n, 0, j, i, 4, 12);
                        for (let n = 0; n < 2; n++) tubeAt(14, n, 0, j, i, 4, 17);
                    }
                }
                for (let j = 0; j < mid.cellsAlong; j++)
                    for (let i = 0; i < mid.cellsRound; i++)
                        for (let on = 0; on < mid.pipes; on++)
                            for (let n = 0; n < 4; n++) tubeAt(15, n, on, j, i, 4, 17);
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }

        // The blocks by the ship, counted from fineFirst: those drawn
        // finely, and those with small pipes on them.
        InstanceList {
            id: fineBlocks
            instances: [
                InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) }
            ]
        }
        InstanceList {
            id: riderBlocks
            instances: [
                InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(2, 0, 0, 0) }
            ]
        }

        // A junction's collars, one per arm (NORMAL.y), each with its fittings:
        // the collar itself (layer 5, a lathe), small buildings on it (layer
        // 6: like the walls' buildings, VERTEX = corner, face, tier; UV1.x
        // which one) and pipes along it (layer 7: arcs round the ring, then
        // feeders down into the chamber's wall; UV1.x which one). See
        // pipes.vert.
        readonly property int collarBuildings: 28
        readonly property int collarArcs: 12
        readonly property int collarFeeders: 8

        ProceduralMesh {
            id: collarBlock
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                const tubeAt = (layer, arm, n, sides, rings) => {
                    const first = pos.length;
                    for (let k = 0; k < rings; k++) {
                        for (let m = 0; m < sides; m++) {
                            pos.push(Qt.vector3d(m, k, layer));
                            nrm.push(Qt.vector3d(layer, arm, 0));
                            uv.push(Qt.vector2d(k / (rings - 1), m / sides));
                            uv1.push(Qt.vector2d(n, 0));
                        }
                    }
                    for (let k = 0; k < rings - 1; k++) {
                        for (let m = 0; m < sides; m++) {
                            const a = first + k * sides + m, b = first + k * sides + (m + 1) % sides;
                            idx.push(a, a + sides, b, b, a + sides, b + sides);
                        }
                    }
                };
                for (let arm = 0; arm < 5; arm++) {
                    tubeAt(5, arm, 0, 64, 10);
                    for (let n = 0; n < scene.collarBuildings; n++) {
                        for (let tier = 0; tier < 3; tier++) {
                            for (let face = 0; face < 5; face++) {
                                const first = pos.length;
                                for (let c = 0; c < 4; c++) {
                                    pos.push(Qt.vector3d(c, face, tier));
                                    nrm.push(Qt.vector3d(6, arm, 0));
                                    uv.push(Qt.vector2d(0, 0));
                                    uv1.push(Qt.vector2d(n, 0));
                                }
                                idx.push(first, first + 1, first + 2, first + 2, first + 1, first + 3);
                            }
                        }
                    }
                    for (let n = 0; n < scene.collarArcs; n++) tubeAt(7, arm, n, 12, 40);
                    for (let n = 0; n < scene.collarFeeders; n++)
                        tubeAt(7, arm, scene.collarArcs + n, 12, 21);
                }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }

        InstanceList {
            id: oneBlock
            instances: [ InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) } ]
        }

        // The city on one block of wall: for each lot (UV1: along, round),
        // eight boxes (layer 4; VERTEX = corner, face; NORMAL.y which box)
        // and one lathe, a profile turned about the lot's upright axis
        // (layer 8; VERTEX = step round, ring; 12 round by 10 rings). What
        // they become is up to pipes.vert.
        ProceduralMesh {
            id: cityBlock
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                for (let j = 0; j < scene.cityAlong; j++) {
                    for (let i = 0; i < scene.cityRound; i++) {
                        for (let box = 0; box < 8; box++) {
                            for (let face = 0; face < 5; face++) {
                                const first = pos.length;
                                for (let c = 0; c < 4; c++) {
                                    pos.push(Qt.vector3d(c, face, 0));
                                    nrm.push(Qt.vector3d(4, box, 0));
                                    uv.push(Qt.vector2d(0, 0));
                                    uv1.push(Qt.vector2d(j, i));
                                }
                                idx.push(first, first + 1, first + 2, first + 2, first + 1, first + 3);
                            }
                        }
                        const first = pos.length, sides = 12, rings = 10;
                        for (let k = 0; k < rings; k++) {
                            for (let m = 0; m <= sides; m++) {     // the seam twice
                                pos.push(Qt.vector3d(m, k, 0));
                                nrm.push(Qt.vector3d(8, 0, 0));
                                uv.push(Qt.vector2d(k / (rings - 1), m / sides));
                                uv1.push(Qt.vector2d(j, i));
                            }
                        }
                        for (let k = 0; k < rings - 1; k++) {
                            for (let m = 0; m < sides; m++) {
                                const a = first + k * (sides + 1) + m, b = a + 1;
                                idx.push(a, a + sides + 1, b, b, a + sides + 1, b + sides + 1);
                            }
                        }
                    }
                }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }

        // A city pipe's traffic: for each car (NORMAL.y; trafficCars of
        // them), three boxes (layer 20; NORMAL.z which; VERTEX = corner,
        // face) that pipes.vert makes into a car or a truck and puts in its
        // lane (or on its pad).
        readonly property int trafficCars: 76
        ProceduralMesh {
            id: trafficBlock
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                for (let car = 0; car < scene.trafficCars; car++) {
                    for (let box = 0; box < 3; box++) {
                        for (let face = 0; face < 5; face++) {
                            const first = pos.length;
                            for (let c = 0; c < 4; c++) {
                                pos.push(Qt.vector3d(c, face, 0));
                                nrm.push(Qt.vector3d(20, car, box));
                                uv.push(Qt.vector2d(0, 0));
                                uv1.push(Qt.vector2d(0, 0));
                            }
                            idx.push(first, first + 1, first + 2, first + 2, first + 1, first + 3);
                        }
                    }
                }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }

        // The fittings of one row of lots round the wall (UV1.y: which lot):
        // for each, cityFittings boxes (layer 12; VERTEX = corner, face;
        // NORMAL.y which) that pipes.vert makes into what's on its building:
        // bays, plant, pipes, walkways and railings on the walls, boxes and
        // antennas with their lamps on the roof. Only drawn for the rows
        // ahead of the ship (INSTANCE_DATA.x, counted from nearFirst): those
        // on the walls (the first wallFittings) for nearWallFittings rows,
        // as further off they're too small to show; the rest, with the
        // lamps, for nearFittings.
        readonly property int cityFittings: 92
        readonly property int wallFittings: 52
        readonly property int nearFittings: 28
        readonly property int nearWallFittings: 14

        component FittingsMesh: ProceduralMesh {
            property int first: 0
            property int count: 0
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                for (let i = 0; i < scene.cityRound; i++) {
                    for (let n = first; n < first + count; n++) {
                        for (let face = 0; face < 5; face++) {
                            const first_ = pos.length;
                            for (let c = 0; c < 4; c++) {
                                pos.push(Qt.vector3d(c, face, 0));
                                nrm.push(Qt.vector3d(12, n, 0));
                                uv.push(Qt.vector2d(0, 0));
                                uv1.push(Qt.vector2d(0, i));
                            }
                            idx.push(first_, first_ + 1, first_ + 2, first_ + 2, first_ + 1, first_ + 3);
                        }
                    }
                }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }
        FittingsMesh { id: wallFittingsRow; first: 0; count: scene.wallFittings }
        FittingsMesh { id: roofFittingsRow; first: scene.wallFittings; count: scene.cityFittings - scene.wallFittings }

        InstanceList {
            id: fittingsRows
            instances: [
                InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(2, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(3, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(4, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(5, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(6, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(7, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(8, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(9, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(10, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(11, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(12, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(13, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(14, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(15, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(16, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(17, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(18, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(19, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(20, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(21, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(22, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(23, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(24, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(25, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(26, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(27, 0, 0, 0) }
            ]
        }
        InstanceList {
            id: wallFittingsRows
            instances: [
                InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(2, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(3, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(4, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(5, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(6, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(7, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(8, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(9, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(10, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(11, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(12, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(13, 0, 0, 0) }
            ]
        }

        // A transfer station, where the six light cables end at a junction:
        // per cable (NORMAL.z), eight boxes (layer 9: the terminal, its cap,
        // buttresses, antennas; VERTEX = corner, face) and two tesla coils
        // (layer 11, lathes), all shaped in pipes.vert. Drawn at both ends of
        // a pipe (stationEnds), where there's a junction.
        ProceduralMesh {
            id: stationBlock
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                // A grid of `sides` + 1 round (the seam twice) by `rings`.
                const grid = (layer, n, c, sides, rings) => {
                    const first = pos.length, row = sides + 1;
                    for (let k = 0; k < rings; k++) {
                        for (let m = 0; m <= sides; m++) {
                            pos.push(Qt.vector3d(m, k, sides));
                            nrm.push(Qt.vector3d(layer, n, c));
                            uv.push(Qt.vector2d(k / (rings - 1), m / sides));
                            uv1.push(Qt.vector2d(0, 0));
                        }
                    }
                    for (let k = 0; k < rings - 1; k++) {
                        for (let m = 0; m < sides; m++) {
                            const a = first + k * row + m, b = a + 1;
                            idx.push(a, a + row, b, b, a + row, b + row);
                        }
                    }
                };
                for (let c = 0; c < 6; c++) {
                    for (let box = 0; box < 8; box++) {
                        for (let face = 0; face < 5; face++) {
                            const first = pos.length;
                            for (let k = 0; k < 4; k++) {
                                pos.push(Qt.vector3d(k, face, 0));
                                nrm.push(Qt.vector3d(9, box, c));
                                uv.push(Qt.vector2d(0, 0));
                                uv1.push(Qt.vector2d(0, 0));
                            }
                            idx.push(first, first + 1, first + 2, first + 2, first + 1, first + 3);
                        }
                    }
                    for (let n = 0; n < 2; n++) grid(11, n, c, 10, 16);
                }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }

        // A pipe's two ends (INSTANCE_DATA.x: 0 its start, 1 its end).
        InstanceList {
            id: stationEnds
            instances: [
                InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) }
            ]
        }

        // A junction chamber's blocks (it's shorter than two).
        InstanceList {
            id: hubBlocks
            instances: [
                InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) }
            ]
        }


        // An empty slot's values.
        readonly property var noTube: ({ p0: [0, 0, 0], len: 1, leadA: 0, leadB: 0, bezLen: 1,
                                         sOffset: 0, start: 0, endKind: 1, biome: biomes[0], startArm: -1, u: tubeUniforms({
            b: [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 1]], d0: [0, 0, 1], d1: [0, 0, 1],
            up: [0, 1, 0], endLocal: [0, 0, 1], startHub: null, endHub: null }) })
        readonly property var noHub: ({ pos: [0, 0, 0], seed: 0, at: 0, biome: biomes[0], u: { arms: armUniforms([]) } })

        // ----------------------------------------------- the sky and the planet
        // For a moment as it starts the sky and the planet are drawn though
        // there's none (to nothing, see space.vert), so they're made ready
        // then and not on the way out of the first pipe to space.
        property bool warming: true
        Timer { interval: 1500; running: true; onTriggered: scene.warming = false }
        readonly property var noPlanet: ({ seed: 0, top: [0, 1, 0], east: [1, 0, 0],
                                           mouths: Array(12).fill(Qt.vector4d(0, 1, 0, -1)) })
        // A biome's light at its openings, linear.
        function mouthTint(i) {
            const c = Qt.color(i < biomes.length ? biomes[i].mouth : "black");
            return Qt.vector3d(Math.pow(c.r, 2.2), Math.pow(c.g, 2.2), Math.pow(c.b, 2.2));
        }

        // The planet's parts (UV1.x; see space.vert): its ground (0), the
        // blocks on it (1), and at each opening blocks (2), a rim (3) and
        // pipes (4).
        ProceduralMesh {
            id: planetMesh
            Component.onCompleted: {
                const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
                const put = (x, y, z, nx, ny, nz, u, v, part, more = 0) => {
                    pos.push(Qt.vector3d(x, y, z));
                    nrm.push(Qt.vector3d(nx, ny, nz));
                    uv.push(Qt.vector2d(u, v));
                    uv1.push(Qt.vector2d(part, more));
                };
                const quads = (first, rows, cols) => {      // a grid of (rows + 1) x (cols + 1)
                    for (let i = 0; i < rows; i++)
                        for (let j = 0; j < cols; j++) {
                            const a = first + i * (cols + 1) + j, b = a + cols + 1;
                            idx.push(a, b, a + 1, a + 1, b, b + 1);
                        }
                };
                for (let i = 0; i <= 64; i++)
                    for (let j = 0; j <= 128; j++)
                        put(0, 0, 0, 0, 1, 0, Math.pow(i / 64, 1.3), j / 128, 0);
                quads(0, 64, 128);
                const box = (u, v, part) => {
                    for (const [n, a, b] of [[[1, 0, 0], [0, 1, 0], [0, 0, 1]], [[-1, 0, 0], [0, 1, 0], [0, 0, 1]],
                                             [[0, 0, 1], [1, 0, 0], [0, 1, 0]], [[0, 0, -1], [1, 0, 0], [0, 1, 0]],
                                             [[0, 1, 0], [1, 0, 0], [0, 0, 1]]]) {
                        const first = pos.length;
                        for (const s of [-1, 1])
                            for (const t of [-1, 1]) {
                                const c = [0, 1, 2].map(k => n[k] + a[k] * s + b[k] * t);
                                put(c[0], c[1] > 0 ? 1 : 0, c[2], n[0], n[1], n[2], u, v, part);
                            }
                        quads(first, 1, 1);
                    }
                };
                for (let i = -20; i < 20; i++)
                    for (let j = -20; j < 20; j++) box(i, j, 1);
                for (let m = 0; m < 12; m++) {
                    for (let n = 0; n < 36; n++) box(m, n, 2);
                    // Pipes coming in over the ground, over the rim and down
                    // inside: smoother at the two openings the ship uses.
                    const sides = m < 2 ? 12 : 5, rings = m < 2 ? 72 : 30, count = m < 2 ? 58 : 34;
                    for (let n = 0; n < count; n++) {
                        const first = pos.length;
                        for (let k = 0; k <= rings; k++)
                            for (let j = 0; j <= sides; j++)
                                put(k / rings, 0, j / sides * 2 * Math.PI, 0, 1, 0, m, n, 4, count);
                        quads(first, rings, sides);
                    }
                    // The rim, from inside the pipe out to the ground, and
                    // over it a collar round the lip the pipes go in under,
                    // with a bead along its top: each facet [radius, height]
                    // to the next (outward, the solid on the right).
                    for (const rim of [[[0.70, -0.5], [0.70, 0.10], [0.95, 0.26], [1.35, 0.26], [1.75, -0.1]],
                                       [[1.12, 0.2], [0.50, -0.12], [0.50, 0.40], [0.57, 0.52], [1.03, 0.52],
                                        [1.12, 0.43], [1.12, 0.2]],
                                       [[0.74, 0.51], [0.74, 0.58], [0.78, 0.61], [0.84, 0.61], [0.88, 0.58], [0.88, 0.51]]])
                        for (let k = 0; k < rim.length - 1; k++) {
                            const [r0, h0] = rim[k], [r1, h1] = rim[k + 1], l = Math.hypot(r1 - r0, h1 - h0);
                            const first = pos.length;
                            for (const [r, h] of [rim[k], rim[k + 1]])
                                for (let j = 0; j <= 64; j++)
                                    put(r, h, j / 64 * 2 * Math.PI, -(h1 - h0) / l, (r1 - r0) / l, 0, m, 0, 3);
                            quads(first, 1, 64);
                        }
                    // Round it, where no pipes come in, what its biome builds
                    // there (space.vert): twelve boxes to a sector, and four
                    // lathes.
                    for (let n = 0; n < 72; n++) box(m, n, 5);
                    for (let n = 0; n < 24; n++) {
                        const first = pos.length;
                        for (let r = 0; r <= 12; r++)
                            for (let j = 0; j <= 16; j++) put(r / 12, 0, j / 16 * 2 * Math.PI, 0, 1, 0, m, n, 6);
                        quads(first, 12, 16);
                    }
                    // An energy opening's power line (space.vert): three
                    // cables, ten rings to a span, and four boxes to a
                    // tower, and its terminal.
                    for (let n = 0; n < 3; n++) {
                        const first = pos.length;
                        for (let r = 0; r <= 90; r++)
                            for (let j = 0; j <= 4; j++) put(r / 90, 0, j / 4 * 2 * Math.PI, 0, 1, 0, m, n, 7);
                        quads(first, 90, 4);
                    }
                    for (let n = 0; n < 33; n++) box(m, n, 8);
                    {
                        const first = pos.length;      // and the ring they come into, on its rim
                        for (let r = 0; r <= 64; r++)
                            for (let j = 0; j <= 8; j++) put(r / 64, 0, j / 8 * 2 * Math.PI, 0, 1, 0, m, 0, 9);
                        quads(first, 64, 8);
                    }
                    // A city opening's traffic to the others (space.vert): three
                    // boxes to a car, eight cars to each of four routes.
                    for (let n = 0; n < 96; n++) box(m, n, 10);
                }
                positions = pos;
                normals = nrm;
                uv0s = uv;
                uv1s = uv1;
                indexes = idx;
            }
        }

        Model {
            visible: !!scene.planet || scene.warming
            position: Qt.vector3d(scene.planetBall.x, scene.planetBall.y, scene.planetBall.z)
            geometry: planetMesh
            materials: CustomMaterial {
                shadingMode: CustomMaterial.Unshaded
                cullMode: Material.NoCulling
                vertexShader: Qt.resolvedUrl("space.vert") + "?rev=" + scene.revision
                fragmentShader: Qt.resolvedUrl("space.frag") + "?rev=" + scene.revision

                readonly property var at: scene.planet || scene.noPlanet
                property real isSky: 0
                property real planetRadius: scene.planetRadius
                property real planetSeed: at.seed
                property vector3d top: scene.vec3(at.top)
                property vector3d east: scene.vec3(scene.perpTo(at.east, at.top))
                property vector4d mouth0: at.mouths[0]
                property vector4d mouth1: at.mouths[1]
                property vector4d mouth2: at.mouths[2]
                property vector4d mouth3: at.mouths[3]
                property vector4d mouth4: at.mouths[4]
                property vector4d mouth5: at.mouths[5]
                property vector4d mouth6: at.mouths[6]
                property vector4d mouth7: at.mouths[7]
                property vector4d mouth8: at.mouths[8]
                property vector4d mouth9: at.mouths[9]
                property vector4d mouth10: at.mouths[10]
                property vector4d mouth11: at.mouths[11]
                property vector2d openReal: scene.openReal
                property vector3d tint0: scene.mouthTint(0)
                property vector3d tint1: scene.mouthTint(1)
                property vector3d tint2: scene.mouthTint(2)
                property vector3d tint3: scene.mouthTint(3)
                property real mouthLight: scene.mouthLight
                property real starLight: scene.starLight
                property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                property real fogStart: scene.fogStart
                property real fogRange: scene.fogRange
                property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                property real fogWisps: scene.fogWisps
                property real fogNear: scene.fogNear
                property real fogGlowNear: scene.fogGlowNear
                property real fogGlowFar: scene.fogGlowFar
                property real fogTime: scene.time
                property vector4d planet: scene.planetBall
                property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                property real intro: scene.intro
            }
        }
        Model {
            visible: !!scene.planet || scene.warming
            position: cam.position
            geometry: grid
            materials: CustomMaterial {
                shadingMode: CustomMaterial.Unshaded
                cullMode: Material.NoCulling
                vertexShader: Qt.resolvedUrl("space.vert") + "?rev=" + scene.revision
                fragmentShader: Qt.resolvedUrl("space.frag") + "?rev=" + scene.revision

                readonly property var at: scene.planet || scene.noPlanet
                property real isSky: 1
                property real planetRadius: scene.planetRadius
                property real planetSeed: at.seed
                property vector3d top: scene.vec3(at.top)
                property vector3d east: scene.vec3(scene.perpTo(at.east, at.top))
                property vector4d mouth0: at.mouths[0]
                property vector4d mouth1: at.mouths[1]
                property vector4d mouth2: at.mouths[2]
                property vector4d mouth3: at.mouths[3]
                property vector4d mouth4: at.mouths[4]
                property vector4d mouth5: at.mouths[5]
                property vector4d mouth6: at.mouths[6]
                property vector4d mouth7: at.mouths[7]
                property vector4d mouth8: at.mouths[8]
                property vector4d mouth9: at.mouths[9]
                property vector4d mouth10: at.mouths[10]
                property vector4d mouth11: at.mouths[11]
                property vector2d openReal: scene.openReal
                property vector3d tint0: scene.mouthTint(0)
                property vector3d tint1: scene.mouthTint(1)
                property vector3d tint2: scene.mouthTint(2)
                property vector3d tint3: scene.mouthTint(3)
                property real mouthLight: scene.mouthLight
                property real starLight: scene.starLight
                property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                property real fogStart: scene.fogStart
                property real fogRange: scene.fogRange
                property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                property real fogWisps: scene.fogWisps
                property real fogNear: scene.fogNear
                property real fogGlowNear: scene.fogGlowNear
                property real fogGlowFar: scene.fogGlowFar
                property real fogTime: scene.time
                property vector4d planet: scene.planetBall
                property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                property real intro: scene.intro
            }
        }

        // ------------------------------------------------------- the keepers
        // Qt lets go of a mesh's buffers once nothing has drawn it for a
        // frame, and uploads it again the next time it's drawn: the planet
        // (some 18 MB) on every flight, the city's and stations' at every
        // biome. These draw each mesh every frame to nothing (keep.vert),
        // so they're all uploaded once, as it starts, and kept.
        Repeater3D {
            model: [planetMesh, cityBlock, stationBlock, collarBlock, liningBase, liningSmall,
                    fineBase, fineSmall, ridersBlock, wallFittingsRow, roofFittingsRow]
            Model {
                required property var modelData
                geometry: modelData
                instancing: InstanceList { instances: [] }
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    vertexShader: Qt.resolvedUrl("keep.vert")
                    fragmentShader: Qt.resolvedUrl("keep.frag")
                }
            }
        }

        // ---------------------------------------------------------- the pipes
        Repeater3D {
            model: scene.tubeSlots

            Model {
                id: tube
                required property int index
                readonly property bool used: index < scene.tubes.length
                readonly property var t: used ? scene.tubes[index] : scene.noTube
                // Its first row of lots with fittings: just behind the ship
                // (counted from its first block's start, see pipes.vert).
                readonly property real blockShift: t.sOffset - Math.floor(t.sOffset / (8 * scene.lotLength)) * 8 * scene.lotLength
                readonly property real shipIn: used ? scene.shipAt - t.start : -1000
                readonly property real nearFirst: Math.max(0, Math.floor((shipIn - 0.6 + blockShift) / scene.lotLength))
                readonly property bool near: inView && shipIn > -14
                // The first of its blocks drawn finely (-100: none).
                readonly property real fineFirst: inView && shipIn > -7.5 ? Math.floor(nearFirst / 8) : -100
                // What's on its wall can be seen: not past what pipes.vert
                // draws (30 units), nor behind the ship (a pipe not taken
                // is, once its junction is).
                readonly property bool inView: shipIn > -32 && shipIn < (t.endKind === 0 ? 4 : t.len + 1)
                // Its blocks drawn (lining and city): only those on the pipe
                // from a little behind the ship to past what pipes.vert draws
                // (with a block to spare each way, for rounding).
                readonly property int firstBlock: Math.floor(t.sOffset / scene.blockLength)
                readonly property int blockFirst: Math.max(0, Math.floor((Math.max(0, shipIn - 5) + t.sOffset) / scene.blockLength) - firstBlock)
                readonly property int blockLast: Math.min(scene.blocksPerPipe - 1,
                                                          Math.floor((Math.min(t.len, shipIn + 37) + t.sOffset) / scene.blockLength) - firstBlock)
                readonly property int blockCount: Math.max(0, blockLast - blockFirst + 1)
                InstanceList {
                    id: tubeBlocks
                    instanceCountOverride: tube.blockCount
                    instances: [
                    InstanceListEntry { customData: Qt.vector4d(0, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(1, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(2, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(3, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(4, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(5, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(6, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(7, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(8, 0, 0, 0) },
                    InstanceListEntry { customData: Qt.vector4d(9, 0, 0, 0) }
                    ]
                }
                // (A pipe not taken could reach out of a planet.)
                visible: used && (t.endKind !== 0 || shipIn < 8)
                position: { scene.origin; return scene.local(t.p0); }
                geometry: grid
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    cullMode: Material.NoCulling
                    vertexShader: Qt.resolvedUrl("wall.vert") + "?rev=" + scene.revision
                    fragmentShader: Qt.resolvedUrl("wall.frag") + "?rev=" + scene.revision

                    property real isHub: 0
                    property real tubeRadius: scene.tubeRadius
                    property real hubRadius: scene.hubRadius
                    property real leadLen: scene.lead
                    property real tubeLen: tube.t.len
                    property real leadA: tube.t.leadA
                    property real leadB: tube.t.leadB
                    property real bezLen: tube.t.bezLen
                    property vector3d b0: tube.t.u.b0
                    property vector3d b1: tube.t.u.b1
                    property vector3d b2: tube.t.u.b2
                    property vector3d b3: tube.t.u.b3
                    property vector3d d0: tube.t.u.d0
                    property vector3d d1: tube.t.u.d1
                    property vector3d refUp: tube.t.u.refUp
                    property vector3d endPos: tube.t.u.endPos
                    property real sOffset: tube.t.sOffset

                    // The junction at each end (w = 0: none) and its arms.
                    property vector4d hubA: tube.t.u.hubA
                    property vector4d armA0: tube.t.u.armsA[0]
                    property vector4d armA1: tube.t.u.armsA[1]
                    property vector4d armA2: tube.t.u.armsA[2]
                    property vector4d armA3: tube.t.u.armsA[3]
                    property vector4d armA4: tube.t.u.armsA[4]
                    property real ownArmA: tube.t.startArm
                    property vector4d hubB: tube.t.u.hubB
                    property vector4d armB0: tube.t.u.armsB[0]
                    property vector4d armB1: tube.t.u.armsB[1]
                    property vector4d armB2: tube.t.u.armsB[2]
                    property vector4d armB3: tube.t.u.armsB[3]
                    property vector4d armB4: tube.t.u.armsB[4]
                    property real ownArmB: 0

                    property real flow: scene.flow
                    property real fogDensity: scene.fogDensity
                    property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                    property real fogStart: scene.fogStart
                    property real fogRange: scene.fogRange
                    property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                    property real fogWisps: scene.fogWisps
                    property real fogNear: scene.fogNear
                    property real fogGlowNear: scene.fogGlowNear
                    property real fogGlowFar: scene.fogGlowFar
                    property real darkNear: scene.darkNear
                    property real darkFar: scene.darkFar
                    property real nearSurfaces: scene.nearSurfaces
                    property real nearLights: scene.nearLights
                    property real brightLights: scene.brightLights
                    property matrix4x4 pulsesA: scene.pulsesA
                    property matrix4x4 pulsesB: scene.pulsesB
                    property real crush: scene.crush
                    property real fogTime: scene.time
                    property vector4d planet: scene.planetBall
                    property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                    property real intro: scene.intro
                }

                // Its lining of small pipes, at the same place: the big ones
                // and the light cables, and but for a city the rest.
                Model {
                    visible: tube.inView && tube.blockCount > 0
                    geometry: liningBase
                    instancing: tubeBlocks
                    materials: CustomMaterial {
                        id: tubeLining
                        shadingMode: CustomMaterial.Unshaded
                        cullMode: Material.NoCulling
                        vertexShader: Qt.resolvedUrl("pipes.vert") + "?rev=" + scene.revision
                        fragmentShader: Qt.resolvedUrl("pipes.frag") + "?rev=" + scene.revision

                        property real isHub: 0
                        property real hubSeed: 0
                        property real tubeRadius: scene.tubeRadius
                        property real hubRadius: scene.hubRadius
                        property real leadLen: scene.lead
                        property real tubeLen: tube.t.len
                        property real leadA: tube.t.leadA
                        property real leadB: tube.t.leadB
                        property real bezLen: tube.t.bezLen
                        property vector3d b0: tube.t.u.b0
                        property vector3d b1: tube.t.u.b1
                        property vector3d b2: tube.t.u.b2
                        property vector3d b3: tube.t.u.b3
                        property vector3d d0: tube.t.u.d0
                        property vector3d d1: tube.t.u.d1
                        property vector3d refUp: tube.t.u.refUp
                        property vector3d endPos: tube.t.u.endPos
                        property real sOffset: tube.t.sOffset

                        // The junction at each end (w = 0: none) and its arms.
                        property vector4d hubA: tube.t.u.hubA
                        property vector4d armA0: tube.t.u.armsA[0]
                        property vector4d armA1: tube.t.u.armsA[1]
                        property vector4d armA2: tube.t.u.armsA[2]
                        property vector4d armA3: tube.t.u.armsA[3]
                        property vector4d armA4: tube.t.u.armsA[4]
                        property real ownArmA: tube.t.startArm
                        property vector4d hubB: tube.t.u.hubB
                        property vector4d armB0: tube.t.u.armsB[0]
                        property vector4d armB1: tube.t.u.armsB[1]
                        property vector4d armB2: tube.t.u.armsB[2]
                        property vector4d armB3: tube.t.u.armsB[3]
                        property vector4d armB4: tube.t.u.armsB[4]
                        property real ownArmB: 0

                        property real flow: scene.flow
                        property real fogDensity: scene.fogDensity
                        property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                        property real fogStart: scene.fogStart
                        property real fogRange: scene.fogRange
                        property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                        property real fogWisps: scene.fogWisps
                        property real fogNear: scene.fogNear
                        property real fogGlowNear: scene.fogGlowNear
                        property real fogGlowFar: scene.fogGlowFar
                        property real darkNear: scene.darkNear
                        property real darkFar: scene.darkFar
                        property real nearSurfaces: scene.nearSurfaces
                        property real nearLights: scene.nearLights
                        property real brightLights: scene.brightLights
                        property matrix4x4 pulsesA: scene.pulsesA
                        property matrix4x4 pulsesB: scene.pulsesB
                        property real crush: scene.crush
                        property real nearFirst: tube.nearFirst
                        property real fineFirst: tube.fineFirst
                        property real blockFirst: tube.blockFirst
                        property real hasEnergy: tube.t.biome.energy ? 1 : 0
                        property real hasCity: tube.t.biome.city ? 1 : 0
                        property vector2d opens: tube.t.u.opens
                        property vector4d traffic: scene.tubeTraffic[tube.index] ?? Qt.vector4d(1, 1, 0, 0)
                        property vector3d trafficUp: scene.tubeTrafficUp[tube.index] ?? Qt.vector3d(0, 1, 0)
                        property real trafficFlow: scene.trafficFlow
                        property real pipeLight: tube.t.biome.pipeLight
                        property real grimeBump: scene.grimeBump
                        property real grimeAmount: scene.grimeAmount
                        property real cityLight: scene.cityLight
                        property real fogTime: scene.time
                        property vector4d planet: scene.planetBall
                        property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                        property real intro: scene.intro
                    }
                }

                Model {
                    visible: tube.inView && tube.blockCount > 0 && !tube.t.biome.city
                    geometry: liningSmall
                    instancing: tubeBlocks
                    materials: tubeLining
                }

                // The same, finer, by the ship; and without a city, small
                // pipes on its bigger ones.
                Model {
                    visible: tube.fineFirst >= 0
                    geometry: fineBase
                    instancing: fineBlocks
                    materials: tubeLining
                }
                Model {
                    visible: tube.fineFirst >= 0 && !tube.t.biome.city
                    geometry: fineSmall
                    instancing: fineBlocks
                    materials: tubeLining
                }
                Model {
                    visible: tube.fineFirst >= 0 && !tube.t.biome.city
                    geometry: ridersBlock
                    instancing: riderBlocks
                    materials: tubeLining
                }

                // Its traffic: from well ahead of the ship to past its end
                // (where cars cross a junction or go out into space).
                Model {
                    visible: tube.t.biome.city && tube.shipIn > -32 && tube.shipIn < (tube.t.endKind === 0 ? 4 : tube.t.len + 5)
                    geometry: trafficBlock
                    instancing: oneBlock
                    materials: tubeCity
                }

                // Its city, on the same blocks.
                Model {
                    visible: tube.inView && tube.blockCount > 0 && tube.t.biome.city
                    geometry: cityBlock
                    instancing: tubeBlocks
                    materials: CustomMaterial {
                        id: tubeCity
                        shadingMode: CustomMaterial.Unshaded
                        cullMode: Material.NoCulling
                        vertexShader: Qt.resolvedUrl("pipes.vert") + "?rev=" + scene.revision
                        fragmentShader: Qt.resolvedUrl("pipes.frag") + "?rev=" + scene.revision

                        property real isHub: 0
                        property real hubSeed: 0
                        property real tubeRadius: scene.tubeRadius
                        property real hubRadius: scene.hubRadius
                        property real leadLen: scene.lead
                        property real tubeLen: tube.t.len
                        property real leadA: tube.t.leadA
                        property real leadB: tube.t.leadB
                        property real bezLen: tube.t.bezLen
                        property vector3d b0: tube.t.u.b0
                        property vector3d b1: tube.t.u.b1
                        property vector3d b2: tube.t.u.b2
                        property vector3d b3: tube.t.u.b3
                        property vector3d d0: tube.t.u.d0
                        property vector3d d1: tube.t.u.d1
                        property vector3d refUp: tube.t.u.refUp
                        property vector3d endPos: tube.t.u.endPos
                        property real sOffset: tube.t.sOffset

                        // The junction at each end (w = 0: none) and its arms.
                        property vector4d hubA: tube.t.u.hubA
                        property vector4d armA0: tube.t.u.armsA[0]
                        property vector4d armA1: tube.t.u.armsA[1]
                        property vector4d armA2: tube.t.u.armsA[2]
                        property vector4d armA3: tube.t.u.armsA[3]
                        property vector4d armA4: tube.t.u.armsA[4]
                        property real ownArmA: tube.t.startArm
                        property vector4d hubB: tube.t.u.hubB
                        property vector4d armB0: tube.t.u.armsB[0]
                        property vector4d armB1: tube.t.u.armsB[1]
                        property vector4d armB2: tube.t.u.armsB[2]
                        property vector4d armB3: tube.t.u.armsB[3]
                        property vector4d armB4: tube.t.u.armsB[4]
                        property real ownArmB: 0

                        property real flow: scene.flow
                        property real fogDensity: scene.fogDensity
                        property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                        property real fogStart: scene.fogStart
                        property real fogRange: scene.fogRange
                        property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                        property real fogWisps: scene.fogWisps
                        property real fogNear: scene.fogNear
                        property real fogGlowNear: scene.fogGlowNear
                        property real fogGlowFar: scene.fogGlowFar
                        property real darkNear: scene.darkNear
                        property real darkFar: scene.darkFar
                        property real nearSurfaces: scene.nearSurfaces
                        property real nearLights: scene.nearLights
                        property real brightLights: scene.brightLights
                        property matrix4x4 pulsesA: scene.pulsesA
                        property matrix4x4 pulsesB: scene.pulsesB
                        property real crush: scene.crush
                        property real nearFirst: tube.nearFirst
                        property real fineFirst: tube.fineFirst
                        property real blockFirst: tube.blockFirst
                        property real hasEnergy: tube.t.biome.energy ? 1 : 0
                        property real hasCity: tube.t.biome.city ? 1 : 0
                        property vector2d opens: tube.t.u.opens
                        property vector4d traffic: scene.tubeTraffic[tube.index] ?? Qt.vector4d(1, 1, 0, 0)
                        property vector3d trafficUp: scene.tubeTrafficUp[tube.index] ?? Qt.vector3d(0, 1, 0)
                        property real trafficFlow: scene.trafficFlow
                        property real pipeLight: tube.t.biome.pipeLight
                        property real grimeBump: scene.grimeBump
                        property real grimeAmount: scene.grimeAmount
                        property real cityLight: scene.cityLight
                        property real fogTime: scene.time
                        property vector4d planet: scene.planetBall
                        property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                        property real intro: scene.intro
                    }
                }

                // And its fittings, near the ship (those on the walls nearer).
                Model {
                    visible: tube.near && tube.t.biome.city
                    geometry: wallFittingsRow
                    instancing: wallFittingsRows
                    materials: tubeCity
                }
                Model {
                    visible: tube.near && tube.t.biome.city
                    geometry: roofFittingsRow
                    instancing: fittingsRows
                    materials: tubeCity
                }

                // Transfer stations where its light cables end at a junction.
                Model {
                    visible: tube.inView && tube.t.biome.energy
                    geometry: stationBlock
                    instancing: stationEnds
                    materials: CustomMaterial {
                        shadingMode: CustomMaterial.Unshaded
                        cullMode: Material.NoCulling
                        vertexShader: Qt.resolvedUrl("pipes.vert") + "?rev=" + scene.revision
                        fragmentShader: Qt.resolvedUrl("pipes.frag") + "?rev=" + scene.revision

                        property real isHub: 0
                        property real hubSeed: 0
                        property real tubeRadius: scene.tubeRadius
                        property real hubRadius: scene.hubRadius
                        property real leadLen: scene.lead
                        property real tubeLen: tube.t.len
                        property real leadA: tube.t.leadA
                        property real leadB: tube.t.leadB
                        property real bezLen: tube.t.bezLen
                        property vector3d b0: tube.t.u.b0
                        property vector3d b1: tube.t.u.b1
                        property vector3d b2: tube.t.u.b2
                        property vector3d b3: tube.t.u.b3
                        property vector3d d0: tube.t.u.d0
                        property vector3d d1: tube.t.u.d1
                        property vector3d refUp: tube.t.u.refUp
                        property vector3d endPos: tube.t.u.endPos
                        property real sOffset: tube.t.sOffset

                        // The junction at each end (w = 0: none) and its arms.
                        property vector4d hubA: tube.t.u.hubA
                        property vector4d armA0: tube.t.u.armsA[0]
                        property vector4d armA1: tube.t.u.armsA[1]
                        property vector4d armA2: tube.t.u.armsA[2]
                        property vector4d armA3: tube.t.u.armsA[3]
                        property vector4d armA4: tube.t.u.armsA[4]
                        property real ownArmA: tube.t.startArm
                        property vector4d hubB: tube.t.u.hubB
                        property vector4d armB0: tube.t.u.armsB[0]
                        property vector4d armB1: tube.t.u.armsB[1]
                        property vector4d armB2: tube.t.u.armsB[2]
                        property vector4d armB3: tube.t.u.armsB[3]
                        property vector4d armB4: tube.t.u.armsB[4]
                        property real ownArmB: 0

                        property real flow: scene.flow
                        property real fogDensity: scene.fogDensity
                        property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                        property real fogStart: scene.fogStart
                        property real fogRange: scene.fogRange
                        property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                        property real fogWisps: scene.fogWisps
                        property real fogNear: scene.fogNear
                        property real fogGlowNear: scene.fogGlowNear
                        property real fogGlowFar: scene.fogGlowFar
                        property real darkNear: scene.darkNear
                        property real darkFar: scene.darkFar
                        property real nearSurfaces: scene.nearSurfaces
                        property real nearLights: scene.nearLights
                        property real brightLights: scene.brightLights
                        property matrix4x4 pulsesA: scene.pulsesA
                        property matrix4x4 pulsesB: scene.pulsesB
                        property real crush: scene.crush
                        property real nearFirst: tube.nearFirst
                        property real fineFirst: tube.fineFirst
                        property real blockFirst: tube.blockFirst
                        property real hasEnergy: tube.t.biome.energy ? 1 : 0
                        property real hasCity: tube.t.biome.city ? 1 : 0
                        property vector2d opens: tube.t.u.opens
                        property vector4d traffic: scene.tubeTraffic[tube.index] ?? Qt.vector4d(1, 1, 0, 0)
                        property vector3d trafficUp: scene.tubeTrafficUp[tube.index] ?? Qt.vector3d(0, 1, 0)
                        property real trafficFlow: scene.trafficFlow
                        property real pipeLight: tube.t.biome.pipeLight
                        property real grimeBump: scene.grimeBump
                        property real grimeAmount: scene.grimeAmount
                        property real cityLight: scene.cityLight
                        property real fogTime: scene.time
                        property vector4d planet: scene.planetBall
                        property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                        property real intro: scene.intro
                    }
                }
            }
        }

        // ------------------------------------------------------- the junctions
        Repeater3D {
            model: scene.hubSlots

            Model {
                id: hub
                required property int index
                readonly property bool used: index < scene.hubs.length
                readonly property var h: used ? scene.hubs[index] : scene.noHub
                readonly property real nearFirst: 0
                readonly property bool near: used && scene.shipAt > h.at - 15 && scene.shipAt < h.at + 4
                readonly property bool inView: used && scene.shipAt > h.at - 34 && scene.shipAt < h.at + 4
                readonly property real fineFirst: inView && scene.shipAt > h.at - 8.5 ? 0 : -100
                visible: used
                position: { scene.origin; return scene.local(h.pos); }
                geometry: grid
                materials: CustomMaterial {
                    shadingMode: CustomMaterial.Unshaded
                    cullMode: Material.NoCulling
                    vertexShader: Qt.resolvedUrl("wall.vert") + "?rev=" + scene.revision
                    fragmentShader: Qt.resolvedUrl("wall.frag") + "?rev=" + scene.revision

                    property real isHub: 1
                    property real tubeRadius: scene.tubeRadius
                    property real hubRadius: scene.hubRadius
                    property real leadLen: scene.lead
                    property real tubeLen: 1
                    property real leadA: 0
                    property real leadB: 0
                    property real bezLen: 1
                    property vector3d b0: Qt.vector3d(0, 0, 0)
                    property vector3d b1: Qt.vector3d(0, 0, 0)
                    property vector3d b2: Qt.vector3d(0, 0, 0)
                    property vector3d b3: Qt.vector3d(0, 0, 1)
                    property vector3d d0: Qt.vector3d(0, 0, 1)
                    property vector3d d1: Qt.vector3d(0, 0, 1)
                    property vector3d refUp: Qt.vector3d(0, 1, 0)
                    property vector3d endPos: Qt.vector3d(0, 0, 1)
                    property real sOffset: 0

                    property vector4d hubA: Qt.vector4d(0, 0, 0, 1)
                    property vector4d armA0: hub.h.u.arms[0]
                    property vector4d armA1: hub.h.u.arms[1]
                    property vector4d armA2: hub.h.u.arms[2]
                    property vector4d armA3: hub.h.u.arms[3]
                    property vector4d armA4: hub.h.u.arms[4]
                    property real ownArmA: -1
                    property vector4d hubB: Qt.vector4d(0, 0, 0, 0)
                    property vector4d armB0: Qt.vector4d(0, 0, 1, 0)
                    property vector4d armB1: Qt.vector4d(0, 0, 1, 0)
                    property vector4d armB2: Qt.vector4d(0, 0, 1, 0)
                    property vector4d armB3: Qt.vector4d(0, 0, 1, 0)
                    property vector4d armB4: Qt.vector4d(0, 0, 1, 0)
                    property real ownArmB: -1

                    property real flow: scene.flow
                    property real fogDensity: scene.fogDensity
                    property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                    property real fogStart: scene.fogStart
                    property real fogRange: scene.fogRange
                    property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                    property real fogWisps: scene.fogWisps
                    property real fogNear: scene.fogNear
                    property real fogGlowNear: scene.fogGlowNear
                    property real fogGlowFar: scene.fogGlowFar
                    property real darkNear: scene.darkNear
                    property real darkFar: scene.darkFar
                    property real nearSurfaces: scene.nearSurfaces
                    property real nearLights: scene.nearLights
                    property real brightLights: scene.brightLights
                    property matrix4x4 pulsesA: scene.pulsesA
                    property matrix4x4 pulsesB: scene.pulsesB
                    property real crush: scene.crush
                    property real fogTime: scene.time
                    property vector4d planet: scene.planetBall
                    property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                    property real intro: scene.intro
                }

                // Its lining of small pipes (as a pipe's).
                Model {
                    visible: hub.inView
                    geometry: liningBase
                    instancing: hubBlocks
                    materials: CustomMaterial {
                        id: hubLining
                        shadingMode: CustomMaterial.Unshaded
                        cullMode: Material.NoCulling
                        vertexShader: Qt.resolvedUrl("pipes.vert") + "?rev=" + scene.revision
                        fragmentShader: Qt.resolvedUrl("pipes.frag") + "?rev=" + scene.revision

                        property real isHub: 1
                        property real tubeRadius: scene.tubeRadius
                        property real hubRadius: scene.hubRadius
                        property real leadLen: scene.lead
                        property real tubeLen: Math.PI * scene.hubRadius
                        property real hubSeed: hub.h.seed
                        property real leadA: 0
                        property real leadB: 0
                        property real bezLen: 1
                        property vector3d b0: Qt.vector3d(0, 0, 0)
                        property vector3d b1: Qt.vector3d(0, 0, 0)
                        property vector3d b2: Qt.vector3d(0, 0, 0)
                        property vector3d b3: Qt.vector3d(0, 0, 1)
                        property vector3d d0: Qt.vector3d(0, 0, 1)
                        property vector3d d1: Qt.vector3d(0, 0, 1)
                        property vector3d refUp: Qt.vector3d(0, 1, 0)
                        property vector3d endPos: Qt.vector3d(0, 0, 1)
                        property real sOffset: 0

                        property vector4d hubA: Qt.vector4d(0, 0, 0, 1)
                        property vector4d armA0: hub.h.u.arms[0]
                        property vector4d armA1: hub.h.u.arms[1]
                        property vector4d armA2: hub.h.u.arms[2]
                        property vector4d armA3: hub.h.u.arms[3]
                        property vector4d armA4: hub.h.u.arms[4]
                        property real ownArmA: -1
                        property vector4d hubB: Qt.vector4d(0, 0, 0, 0)
                        property vector4d armB0: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB1: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB2: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB3: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB4: Qt.vector4d(0, 0, 1, 0)
                        property real ownArmB: -1

                        property real flow: scene.flow
                        property real fogDensity: scene.fogDensity
                        property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                        property real fogStart: scene.fogStart
                        property real fogRange: scene.fogRange
                        property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                        property real fogWisps: scene.fogWisps
                        property real fogNear: scene.fogNear
                        property real fogGlowNear: scene.fogGlowNear
                        property real fogGlowFar: scene.fogGlowFar
                        property real darkNear: scene.darkNear
                        property real darkFar: scene.darkFar
                        property real nearSurfaces: scene.nearSurfaces
                        property real nearLights: scene.nearLights
                        property real brightLights: scene.brightLights
                        property matrix4x4 pulsesA: scene.pulsesA
                        property matrix4x4 pulsesB: scene.pulsesB
                        property real crush: scene.crush
                        property real nearFirst: hub.nearFirst
                        property real fineFirst: hub.fineFirst
                        property real blockFirst: 0
                        property real hasEnergy: hub.h.biome.energy ? 1 : 0
                        property real hasCity: hub.h.biome.city ? 1 : 0
                        property vector2d opens: Qt.vector2d(0, 0)
                        property vector4d traffic: Qt.vector4d(1, 1, 0, 0)
                        property vector3d trafficUp: Qt.vector3d(0, 1, 0)
                        property real trafficFlow: scene.trafficFlow
                        property real pipeLight: hub.h.biome.pipeLight
                        property real grimeBump: scene.grimeBump
                        property real grimeAmount: scene.grimeAmount
                        property real cityLight: scene.cityLight
                        property real fogTime: scene.time
                        property vector4d planet: scene.planetBall
                        property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                        property real intro: scene.intro
                    }
                }

                // The same, finer, by the ship; and without a city, small
                // pipes on its bigger ones.
                Model {
                    visible: hub.inView && !hub.h.biome.city
                    geometry: liningSmall
                    instancing: hubBlocks
                    materials: hubLining
                }

                Model {
                    visible: hub.fineFirst >= 0
                    geometry: fineBase
                    instancing: fineBlocks
                    materials: hubLining
                }
                Model {
                    visible: hub.fineFirst >= 0 && !hub.h.biome.city
                    geometry: fineSmall
                    instancing: fineBlocks
                    materials: hubLining
                }
                Model {
                    visible: hub.fineFirst >= 0 && !hub.h.biome.city
                    geometry: ridersBlock
                    instancing: riderBlocks
                    materials: hubLining
                }

                // Its city, on the same blocks.
                Model {
                    visible: hub.inView && hub.h.biome.city
                    geometry: cityBlock
                    instancing: hubBlocks
                    materials: CustomMaterial {
                        id: hubCity
                        shadingMode: CustomMaterial.Unshaded
                        cullMode: Material.NoCulling
                        vertexShader: Qt.resolvedUrl("pipes.vert") + "?rev=" + scene.revision
                        fragmentShader: Qt.resolvedUrl("pipes.frag") + "?rev=" + scene.revision

                        property real isHub: 1
                        property real tubeRadius: scene.tubeRadius
                        property real hubRadius: scene.hubRadius
                        property real leadLen: scene.lead
                        property real tubeLen: Math.PI * scene.hubRadius
                        property real hubSeed: hub.h.seed
                        property real leadA: 0
                        property real leadB: 0
                        property real bezLen: 1
                        property vector3d b0: Qt.vector3d(0, 0, 0)
                        property vector3d b1: Qt.vector3d(0, 0, 0)
                        property vector3d b2: Qt.vector3d(0, 0, 0)
                        property vector3d b3: Qt.vector3d(0, 0, 1)
                        property vector3d d0: Qt.vector3d(0, 0, 1)
                        property vector3d d1: Qt.vector3d(0, 0, 1)
                        property vector3d refUp: Qt.vector3d(0, 1, 0)
                        property vector3d endPos: Qt.vector3d(0, 0, 1)
                        property real sOffset: 0

                        property vector4d hubA: Qt.vector4d(0, 0, 0, 1)
                        property vector4d armA0: hub.h.u.arms[0]
                        property vector4d armA1: hub.h.u.arms[1]
                        property vector4d armA2: hub.h.u.arms[2]
                        property vector4d armA3: hub.h.u.arms[3]
                        property vector4d armA4: hub.h.u.arms[4]
                        property real ownArmA: -1
                        property vector4d hubB: Qt.vector4d(0, 0, 0, 0)
                        property vector4d armB0: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB1: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB2: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB3: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB4: Qt.vector4d(0, 0, 1, 0)
                        property real ownArmB: -1

                        property real flow: scene.flow
                        property real fogDensity: scene.fogDensity
                        property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                        property real fogStart: scene.fogStart
                        property real fogRange: scene.fogRange
                        property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                        property real fogWisps: scene.fogWisps
                        property real fogNear: scene.fogNear
                        property real fogGlowNear: scene.fogGlowNear
                        property real fogGlowFar: scene.fogGlowFar
                        property real darkNear: scene.darkNear
                        property real darkFar: scene.darkFar
                        property real nearSurfaces: scene.nearSurfaces
                        property real nearLights: scene.nearLights
                        property real brightLights: scene.brightLights
                        property matrix4x4 pulsesA: scene.pulsesA
                        property matrix4x4 pulsesB: scene.pulsesB
                        property real crush: scene.crush
                        property real nearFirst: hub.nearFirst
                        property real fineFirst: hub.fineFirst
                        property real blockFirst: 0
                        property real hasEnergy: hub.h.biome.energy ? 1 : 0
                        property real hasCity: hub.h.biome.city ? 1 : 0
                        property vector2d opens: Qt.vector2d(0, 0)
                        property vector4d traffic: Qt.vector4d(1, 1, 0, 0)
                        property vector3d trafficUp: Qt.vector3d(0, 1, 0)
                        property real trafficFlow: scene.trafficFlow
                        property real pipeLight: hub.h.biome.pipeLight
                        property real grimeBump: scene.grimeBump
                        property real grimeAmount: scene.grimeAmount
                        property real cityLight: scene.cityLight
                        property real fogTime: scene.time
                        property vector4d planet: scene.planetBall
                        property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                        property real intro: scene.intro
                    }
                }

                // And its fittings, near the ship (those on the walls nearer).
                Model {
                    visible: hub.near && hub.h.biome.city
                    geometry: wallFittingsRow
                    instancing: wallFittingsRows
                    materials: hubCity
                }
                Model {
                    visible: hub.near && hub.h.biome.city
                    geometry: roofFittingsRow
                    instancing: fittingsRows
                    materials: hubCity
                }

                // The collars over the seams where the arms meet it, with
                // their fittings.
                Model {
                    visible: hub.inView
                    geometry: collarBlock
                    instancing: oneBlock
                    materials: CustomMaterial {
                        shadingMode: CustomMaterial.Unshaded
                        cullMode: Material.NoCulling
                        vertexShader: Qt.resolvedUrl("pipes.vert") + "?rev=" + scene.revision
                        fragmentShader: Qt.resolvedUrl("pipes.frag") + "?rev=" + scene.revision

                        property real isHub: 1
                        property real tubeRadius: scene.tubeRadius
                        property real hubRadius: scene.hubRadius
                        property real leadLen: scene.lead
                        property real tubeLen: Math.PI * scene.hubRadius
                        property real hubSeed: hub.h.seed
                        property real leadA: 0
                        property real leadB: 0
                        property real bezLen: 1
                        property vector3d b0: Qt.vector3d(0, 0, 0)
                        property vector3d b1: Qt.vector3d(0, 0, 0)
                        property vector3d b2: Qt.vector3d(0, 0, 0)
                        property vector3d b3: Qt.vector3d(0, 0, 1)
                        property vector3d d0: Qt.vector3d(0, 0, 1)
                        property vector3d d1: Qt.vector3d(0, 0, 1)
                        property vector3d refUp: Qt.vector3d(0, 1, 0)
                        property vector3d endPos: Qt.vector3d(0, 0, 1)
                        property real sOffset: 0

                        property vector4d hubA: Qt.vector4d(0, 0, 0, 1)
                        property vector4d armA0: hub.h.u.arms[0]
                        property vector4d armA1: hub.h.u.arms[1]
                        property vector4d armA2: hub.h.u.arms[2]
                        property vector4d armA3: hub.h.u.arms[3]
                        property vector4d armA4: hub.h.u.arms[4]
                        property real ownArmA: -1
                        property vector4d hubB: Qt.vector4d(0, 0, 0, 0)
                        property vector4d armB0: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB1: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB2: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB3: Qt.vector4d(0, 0, 1, 0)
                        property vector4d armB4: Qt.vector4d(0, 0, 1, 0)
                        property real ownArmB: -1

                        property real flow: scene.flow
                        property real fogDensity: scene.fogDensity
                        property vector3d fogColor: Qt.vector3d(scene.fogColor.r, scene.fogColor.g, scene.fogColor.b)
                        property real fogStart: scene.fogStart
                        property real fogRange: scene.fogRange
                        property vector3d fogLight: Qt.vector3d(scene.fogLight.r, scene.fogLight.g, scene.fogLight.b)
                        property real fogWisps: scene.fogWisps
                        property real fogNear: scene.fogNear
                        property real fogGlowNear: scene.fogGlowNear
                        property real fogGlowFar: scene.fogGlowFar
                        property real darkNear: scene.darkNear
                        property real darkFar: scene.darkFar
                        property real nearSurfaces: scene.nearSurfaces
                        property real nearLights: scene.nearLights
                        property real brightLights: scene.brightLights
                        property matrix4x4 pulsesA: scene.pulsesA
                        property matrix4x4 pulsesB: scene.pulsesB
                        property real crush: scene.crush
                        property real nearFirst: hub.nearFirst
                        property real fineFirst: hub.fineFirst
                        property real blockFirst: 0
                        property real hasEnergy: hub.h.biome.energy ? 1 : 0
                        property real hasCity: hub.h.biome.city ? 1 : 0
                        property vector2d opens: Qt.vector2d(0, 0)
                        property vector4d traffic: Qt.vector4d(1, 1, 0, 0)
                        property vector3d trafficUp: Qt.vector3d(0, 1, 0)
                        property real trafficFlow: scene.trafficFlow
                        property real pipeLight: hub.h.biome.pipeLight
                        property real grimeBump: scene.grimeBump
                        property real grimeAmount: scene.grimeAmount
                        property real cityLight: scene.cityLight
                        property real fogTime: scene.time
                        property vector4d planet: scene.planetBall
                        property vector3d fogOrigin: { const o = scene.origin; return Qt.vector3d(o[0], o[1], o[2]); }
                        property real intro: scene.intro
                    }
                }
            }
        }
    }

    // Over the view: the cockpit, looking out through its windows. It
    // tilts about the windscreen's middle.
    Image {
        id: cockpit
        source: Qt.resolvedUrl("cockpit.png")
        width: implicitWidth * root.imageScale
        height: implicitHeight * root.imageScale
        x: (parent.width - width) / 2 + scene.cockpitX * parent.height
        y: root.cockpitTop + scene.cockpitY * parent.height
        transform: Rotation {
            origin.x: cockpit.width / 2
            origin.y: root.windowY - root.cockpitTop
            angle: scene.cockpitRot
        }
        smooth: true
        mipmap: true
        opacity: root.intro
    }
}
