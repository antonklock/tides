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
// is a straight lead, a cubic Bezier and another straight lead (4 units long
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
// Precision: the network lives in absolute coordinates here (doubles), and
// everything handed to Quick3D is relative to `origin`, the start of the pipe
// the camera is in, so the numbers on the GPU stay small however far it goes.

import QtQuick
import QtQuick3D
import QtQuick3D.Helpers

View3D {
    id: scene

    // Shared properties: the runner (SceneView) drives time, intro and
    // revision. revision reloads the shaders after an edit.
    property real time: 0
    property real intro: 0
    property real seed: 0
    property real revision: 0
    // Watched by the preview: saving one reloads the shaders.
    readonly property var shaderFiles: ["wall.vert", "wall.frag"]

    // ------------------------------------------------------------- tweaks
    property real speed: 2.4               // camera, world units per second
    property real tubeRadius: 1.0          // the pipes
    property real hubRadius: 1.75          // the junction chambers
    property real continueChance: 0.35     // a node is a plain joint, not a junction
    property real flowSpeed: 7.0           // energy pulses, units per second
    property real fogDensity: 0.14         // how fast the pipe fades into the dark

    // Straight length of a pipe at a junction. The arms only overlap near
    // the centre (branches at least ~50 degrees apart part within 2.5 radii),
    // and wall.frag tests the arms as straight cylinders this long.
    readonly property real lead: 4.0
    // Wrap for distances along the path in the shaders: a multiple of the
    // wall pattern's spacings (wall.frag) so the wrap doesn't show.
    readonly property real wrapLength: 96.0

    // ---------------------------------------------------------- the network
    // What's drawn: the pipe segments and junctions near the camera. Slots
    // past the end of these lists are hidden.
    property var tubes: []
    property var hubs: []
    property var origin: [0, 0, 0]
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
    // with that many ways on.
    function makeSegment(r, p0, d0, up, startHub, startArm, sOffset, endKind) {
        const range = (a, b) => a + (b - a) * r();
        const leadA = startHub ? lead : 0.5;
        const leadB = endKind >= 2 ? lead : 0.5;
        const length = endKind === 0 ? range(20, 26) : range(12, 22);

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
            endKind: endKind, endHub: null, start: 0
        };
        // The frame's up vector where it ends (wall.vert's, at the end).
        seg.endUp = perpTo(up, d1);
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
        const hub = { pos: p, arms: arms, taken: 1 + Math.floor(r() * n), stubs: [] };
        hub.u = { arms: armUniforms(arms) };
        return hub;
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
            armsB: seg.endHub ? seg.endHub.u.arms : none
        };
    }

    // The next end for the path: a plain joint, or a junction with 2-4 ways
    // (2 most often).
    function pickEnd(r) {
        if (r() < continueChance) return 1;
        const x = r();
        return x < 0.45 ? 2 : x < 0.8 ? 3 : 4;
    }

    // Point on segment seg at distance s along it, absolute.
    function segPoint(seg, s) {
        let q;
        if (s <= seg.leadA) q = mul(seg.d0, s);
        else if (s >= seg.len - seg.leadB) q = sub(seg.endLocal, mul(seg.d1, seg.len - s));
        else q = bez(seg.b, (s - seg.leadA) / seg.bezLen);
        return add(seg.p0, q);
    }

    // Grow the path by one segment, off the end of the last.
    function extend() {
        const r = net.r;
        const last = net.chain[net.chain.length - 1];
        const off = (last.sOffset + last.len) % wrapLength;
        let next;
        if (last.endHub) {
            const hub = last.endHub;
            for (let i = 1; i < hub.arms.length; i++) {
                const d = hub.arms[i];
                const up = perpTo(last.endUp, d);
                if (i === hub.taken) next = makeSegment(r, hub.pos, d, up, hub, i, off, pickEnd(r));
                else hub.stubs.push(makeSegment(r, hub.pos, d, up, hub, i, off, 0));
            }
        } else {
            next = makeSegment(r, last.p1, last.d1, last.endUp, null, -1, off, pickEnd(r));
        }
        next.start = last.start + last.len;
        net.chain.push(next);
    }

    // Start the network afresh around distance D. It starts at the last
    // multiple of 500 before D and is grown from there, so the same seed and
    // time always give the same pipes (the lock screen taking over from the
    // screensaver picks up where it was).
    function rebuild(D) {
        const epoch = Math.floor(D / 500);
        const r = rng(seed + 1 + epoch * 0.618);
        const first = makeSegment(r, [0, 0, 0], [0, 0, -1], [0, 1, 0], null, -1, 0, pickEnd(r));
        first.start = epoch * 500;
        net = { r: r, chain: [first], current: null, up: [0, 1, 0] };
        grow(D);
    }

    // Build the path out to 50 units ahead of D, and drop what's 25 behind.
    function grow(D) {
        const chain = net.chain;
        let changed = false;
        while (chain[chain.length - 1].start + chain[chain.length - 1].len < D + 50) {
            extend();
            while (chain.length > 1 && chain[0].start + chain[0].len < D - 25) chain.shift();
            changed = true;
        }
        while (chain.length > 1 && chain[0].start + chain[0].len < D - 25) {
            chain.shift();
            changed = true;
        }
        if (changed || tubes.length === 0) publish();
    }

    // Hand the segments and junctions to the slots.
    function publish() {
        const t = [], h = [];
        for (const seg of net.chain) {
            t.push(seg);
            if (seg.endHub) {
                h.push(seg.endHub);
                for (const stub of seg.endHub.stubs) t.push(stub);
            }
        }
        if (t.length > tubeSlots) console.warn("cables: more pipes than slots:", t.length);
        if (h.length > hubSlots) console.warn("cables: more junctions than slots:", h.length);
        tubes = t;
        hubs = h;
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

        // The camera rides the centre line, averaged over a couple of units
        // so it rounds off the corner at a junction, and looks a few units
        // ahead. Its up vector is carried along, kept square to where it
        // looks, so it rolls with the turns but never spins on its own.
        let pos = [0, 0, 0];
        for (let i = -2; i <= 2; i++) pos = add(pos, pathAt(D + 0.75 * i));
        pos = mul(pos, 1 / 5);
        let ahead = [0, 0, 0];
        for (let i = 0; i < 3; i++) ahead = add(ahead, pathAt(D + 3.0 + 1.5 * i));
        ahead = mul(ahead, 1 / 3);
        const F = norm(sub(ahead, pos));
        let up = perpTo(net.up, F);
        net.up = up;

        cam.position = local(pos);
        cam.rotation = basisQuat(norm(cross(F, up)), up, mul(F, -1));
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

    function roll() {
        seed = Math.random() * 1000;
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
        fieldOfView: 70
        clipNear: 0.05
        clipFar: 80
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

    // An empty slot's values.
    readonly property var noTube: ({ p0: [0, 0, 0], len: 1, leadA: 0, leadB: 0, bezLen: 1,
                                     sOffset: 0, startArm: -1, u: tubeUniforms({
        b: [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 1]], d0: [0, 0, 1], d1: [0, 0, 1],
        up: [0, 1, 0], endLocal: [0, 0, 1], startHub: null, endHub: null }) })
    readonly property var noHub: ({ pos: [0, 0, 0], u: { arms: armUniforms([]) } })

    // ---------------------------------------------------------- the pipes
    Repeater3D {
        model: scene.tubeSlots

        Model {
            id: tube
            required property int index
            readonly property bool used: index < scene.tubes.length
            readonly property var t: used ? scene.tubes[index] : scene.noTube
            visible: used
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
                property real intro: scene.intro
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
                property real intro: scene.intro
            }
        }
    }
}
