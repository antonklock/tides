// cables for the web (web/tides.js): Scene.qml in WebGL 2. Keep the two in
// step.
//
// The network, the camera's path, its roll and the cockpit's sway (from
// rng() to roll() below) are Scene.qml's own code, as it was there, with
// Qt's vector types as plain arrays. The meshes are its ProceduralMesh
// builders. The shaders are the same files Qt Quick 3D compiles (wall.vert,
// wall.frag, pipes.vert, pipes.frag), given a prelude here that stands in for
// Quick3D's: its built-in names (VERTEX, UV0, INSTANCE_DATA, MODEL_MATRIX,
// CAMERA_POSITION, FRAGCOLOR, ...), the materials' properties as uniforms,
// and VARYING. Then, as in Qt, the view is drawn with 4x MSAA into a layer
// with the cockpit on top, and effect.frag lays the glow and grain over it,
// reading the layer's mipmaps.
//
// Qt draws the layer top row first; so does this (the 3D projection is
// turned upside down), so effect.frag reads it the same way.

export const custom = true;     // no scene.frag: render() draws it all

// ------------------------------------------------------------ the tweaks
// As in Scene.qml (root's, then the View3D's).
const glow = 0.6, grain = 0.12, grainSize = 1.6, grainColour = 0.25;
const cockpitZoom = 1.22, cockpitDrop = 0.06, cockpitShift = 0.06, cockpitTilt = 3.0,
      cockpitSpring = 3.0, windowCentre = 0.30, viewAngle = 55;
const drop = Math.min(cockpitDrop, (cockpitZoom - 1) / 2 - 0.05);

const speed = 1.2, tubeRadius = 1.0, hubRadius = 1.75, continueChance = 0.35, flowSpeed = 7.0;
const rollSpeed = 0.15, rollVariation = 0.5, turnHold = 0.35, reverseChance = 0.2,
      minBend = 8, maxRollRate = 0.5, maxFlairRate = 0.9;
const flairChance = 0.3, flairEnd = [-1.75, 2.75];
const smoothing = 0.5, cornerCut = 5.5;
const fogDensity = 0.14, fogColor = [0, 0, 0], fogStart = 3.0, fogRange = 9.0,
      fogLight = [0x12 / 255, 0x3c / 255, 0x78 / 255], fogWisps = 0.8, fogNear = 0.022;
const lead = 8.0, wrapLength = 96.0;
const tubeSlots = 24, hubSlots = 8;

// The meshes' sizes.
const along = 192, around = 64;
const liningLayers = [
    { cellsAlong: 4, cellsRound: 6, sides: 10, pipes: 1 },
    { cellsAlong: 8, cellsRound: 12, sides: 7, pipes: 2 },
    { cellsAlong: 16, cellsRound: 24, sides: 5, pipes: 2 },
];
const liningRings = 8, cityAlong = 8, cityRound = 18, blocksPerPipe = 10;
const collarBuildings = 28, collarArcs = 12, collarFeeders = 8;

const SHADERS = ["wall.vert", "wall.frag", "pipes.vert", "pipes.frag"];

// The materials' properties (Scene.qml's CustomMaterials), as uniforms.
const MATERIAL = {
    float: ["isHub", "hubSeed", "tubeRadius", "hubRadius", "leadLen", "tubeLen", "leadA", "leadB",
            "bezLen", "sOffset", "ownArmA", "ownArmB", "flow", "fogDensity", "fogStart", "fogRange",
            "fogWisps", "fogNear", "fogTime", "intro"],
    vec3: ["b0", "b1", "b2", "b3", "d0", "d1", "refUp", "endPos", "fogColor", "fogLight", "fogOrigin"],
    vec4: ["hubA", "armA0", "armA1", "armA2", "armA3", "armA4",
           "hubB", "armB0", "armB1", "armB2", "armB3", "armB4"],
};
const UNIFORMS = Object.entries(MATERIAL).flatMap(([t, names]) => names.map((n) => [n, t]));
const declarations = UNIFORMS.map(([n, t]) => `uniform ${t} ${n};`).join("\n");

// Quick3D's side of a custom material's shaders, for GLSL ES 3.00. `#line 1`
// keeps the error messages' line numbers those of the file.
const VERTEX_PRELUDE = `#version 300 es
precision highp float;
precision highp int;
layout(location = 0) in vec3 qt_vertex;
layout(location = 1) in vec3 qt_normal;
layout(location = 2) in vec2 qt_uv0;
layout(location = 3) in vec2 qt_uv1;
layout(location = 4) in vec4 qt_instanceData;
uniform mat4 qt_modelMatrix;
uniform mat4 qt_mvp;
uniform vec3 qt_cameraPosition;
uniform vec3 qt_cameraDirection;
${declarations}
#define VARYING out
#define VERTEX qt_vertex
#define NORMAL qt_normal
#define UV0 qt_uv0
#define UV1 qt_uv1
#define INSTANCE_DATA qt_instanceData
#define MODEL_MATRIX qt_modelMatrix
#define INSTANCE_MODEL_MATRIX qt_modelMatrix
#define MODELVIEWPROJECTION_MATRIX qt_mvp
#define INSTANCE_MODELVIEWPROJECTION_MATRIX qt_mvp
#define CAMERA_POSITION qt_cameraPosition
#define CAMERA_DIRECTION qt_cameraDirection
#define MAIN qt_main
vec4 POSITION;
#line 1
`;
const VERTEX_MAIN = `
void main()
{
    POSITION = qt_mvp * vec4(qt_vertex, 1.0);
    qt_main();
    gl_Position = POSITION;
}
`;
const FRAGMENT_PRELUDE = `#version 300 es
precision highp float;
precision highp int;
uniform vec3 qt_cameraPosition;
uniform vec3 qt_cameraDirection;
${declarations}
out vec4 qt_fragColor;
#define VARYING in
#define FRAGCOLOR qt_fragColor
#define CAMERA_POSITION qt_cameraPosition
#define CAMERA_DIRECTION qt_cameraDirection
#define MAIN main
#line 1
`;

// The cockpit: an image drawn as a quad with its four corners given in
// layer pixels (top row first), premultiplied.
const COCKPIT_VERTEX = `#version 300 es
uniform vec2 corners[4];
uniform vec2 size;
out vec2 uv;
void main() {
    uv = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    gl_Position = vec4(corners[gl_VertexID] / size * 2.0 - 1.0, 0.0, 1.0);
}`;
const COCKPIT_FRAGMENT = `#version 300 es
precision highp float;
uniform sampler2D image;
uniform float opacity;
in vec2 uv;
out vec4 color;
void main() { color = texture(image, uv) * opacity; }`;

// ------------------------------------------------------------- the meshes
// Scene.qml's ProceduralMesh builders, into flat arrays.
function meshBuilder() {
    const pos = [], nrm = [], uv = [], uv1 = [], idx = [];
    return {
        pos, nrm, uv, uv1, idx,
        vertex(p, n, t, t1) { pos.push(...p); nrm.push(...n); uv.push(...t); uv1.push(...t1); },
        get count() { return pos.length / 3; },
    };
}

// A grid, `along` by `around` quads: wall.vert puts the vertices in place.
function gridMesh() {
    const m = meshBuilder();
    for (let i = 0; i <= along; i++)
        for (let j = 0; j <= around; j++) {
            const a = j / around * 2 * Math.PI;
            m.vertex([Math.cos(a), Math.sin(a), -i / along * 20], [0, 0, 0], [i / along, j / around], [0, 0]);
        }
    for (let i = 0; i < along; i++)
        for (let j = 0; j < around; j++) {
            const a = i * (around + 1) + j, b = a + around + 1;
            m.idx.push(a, b, a + 1, a + 1, b, b + 1);
        }
    return m;
}

// The lining's block (see Scene.qml): tubes of `sides` round by `rings`
// long, placed by pipes.vert.
function liningMesh() {
    const m = meshBuilder();
    const tubeAt = (layer, slot, cellAlong, cellRound, sides, rings) => {
        const first = m.count;
        for (let k = 0; k < rings; k++)
            for (let s = 0; s <= sides; s++)
                m.vertex([s, k, layer], [layer, slot, 0], [k / (rings - 1), s / sides], [cellAlong, cellRound]);
        const row = sides + 1;
        for (let k = 0; k < rings - 1; k++)
            for (let s = 0; s < sides; s++) {
                const a = first + k * row + s, b = a + 1;
                m.idx.push(a, a + row, b, b, a + row, b + row);
            }
    };
    liningLayers.forEach((L, layer) => {
        for (let j = 0; j < L.cellsAlong; j++)
            for (let i = 0; i < L.cellsRound; i++)
                for (let slot = 0; slot < L.pipes; slot++)
                    tubeAt(layer, slot, j, i, L.sides, liningRings);
    });
    for (let c = 0; c < 6; c++) tubeAt(3, 0, 0, c, 6, liningRings);
    return m;
}

// Five faces of four corners (VERTEX: corner, face, z), for a box.
function boxFaces(m, z, n, t1) {
    for (let face = 0; face < 5; face++) {
        const first = m.count;
        for (let c = 0; c < 4; c++) m.vertex([c, face, z], n, [0, 0], t1);
        m.idx.push(first, first + 1, first + 2, first + 2, first + 1, first + 3);
    }
}

// A junction's collars, one per arm, with their fittings.
function collarMesh() {
    const m = meshBuilder();
    const tubeAt = (layer, arm, n, sides, rings) => {
        const first = m.count;
        for (let k = 0; k < rings; k++)
            for (let s = 0; s < sides; s++)
                m.vertex([s, k, layer], [layer, arm, 0], [k / (rings - 1), s / sides], [n, 0]);
        for (let k = 0; k < rings - 1; k++)
            for (let s = 0; s < sides; s++) {
                const a = first + k * sides + s, b = first + k * sides + (s + 1) % sides;
                m.idx.push(a, a + sides, b, b, a + sides, b + sides);
            }
    };
    for (let arm = 0; arm < 5; arm++) {
        tubeAt(5, arm, 0, 64, 10);
        for (let n = 0; n < collarBuildings; n++)
            for (let tier = 0; tier < 3; tier++) boxFaces(m, tier, [6, arm, 0], [n, 0]);
        for (let n = 0; n < collarArcs; n++) tubeAt(7, arm, n, 6, 28);
        for (let n = 0; n < collarFeeders; n++) tubeAt(7, arm, collarArcs + n, 6, 9);
    }
    return m;
}

// The city on one block of wall: eight boxes and a lathe per lot.
function cityMesh() {
    const m = meshBuilder();
    for (let j = 0; j < cityAlong; j++)
        for (let i = 0; i < cityRound; i++) {
            for (let box = 0; box < 8; box++) boxFaces(m, 0, [4, box, 0], [j, i]);
            const first = m.count, sides = 12, rings = 10;
            for (let k = 0; k < rings; k++)
                for (let s = 0; s <= sides; s++)
                    m.vertex([s, k, 0], [8, 0, 0], [k / (rings - 1), s / sides], [j, i]);
            for (let k = 0; k < rings - 1; k++)
                for (let s = 0; s < sides; s++) {
                    const a = first + k * (sides + 1) + s, b = a + 1;
                    m.idx.push(a, a + sides + 1, b, b, a + sides + 1, b + sides + 1);
                }
        }
    return m;
}

// A transfer station: per cable, eight boxes and two tesla coils.
function stationMesh() {
    const m = meshBuilder();
    const grid = (layer, n, c, sides, rings) => {
        const first = m.count, row = sides + 1;
        for (let k = 0; k < rings; k++)
            for (let s = 0; s <= sides; s++)
                m.vertex([s, k, sides], [layer, n, c], [k / (rings - 1), s / sides], [0, 0]);
        for (let k = 0; k < rings - 1; k++)
            for (let s = 0; s < sides; s++) {
                const a = first + k * row + s, b = a + 1;
                m.idx.push(a, a + row, b, b, a + row, b + row);
            }
    };
    for (let c = 0; c < 6; c++) {
        for (let box = 0; box < 8; box++) {
            for (let face = 0; face < 5; face++) {
                const first = m.count;
                for (let k = 0; k < 4; k++) m.vertex([k, face, 0], [9, box, c], [0, 0], [0, 0]);
                m.idx.push(first, first + 1, first + 2, first + 2, first + 1, first + 3);
            }
        }
        for (let n = 0; n < 2; n++) grid(11, n, c, 10, 16);
    }
    return m;
}

// --------------------------------------------------------------- matrices
// Column-major 4x4, as WebGL takes them.
function perspective(fovY, aspect, near, far) {
    const f = 1 / Math.tan(fovY / 2), nf = 1 / (near - far);
    return [f / aspect, 0, 0, 0, 0, f, 0, 0, 0, 0, (far + near) * nf, -1, 0, 0, 2 * far * near * nf, 0];
}

function multiply(a, b) {
    const o = new Array(16);
    for (let c = 0; c < 4; c++)
        for (let r = 0; r < 4; r++) {
            let s = 0;
            for (let k = 0; k < 4; k++) s += a[k * 4 + r] * b[c * 4 + k];
            o[c * 4 + r] = s;
        }
    return o;
}

const translation = (p) => [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, p[0], p[1], p[2], 1];

// The view matrix for a camera at p with axes right, up and looking along
// forward (its z axis points back).
function viewMatrix(p, right, up, forward) {
    const z = [-forward[0], -forward[1], -forward[2]];
    const d = (a) => -(a[0] * p[0] + a[1] * p[1] + a[2] * p[2]);
    return [right[0], up[0], z[0], 0, right[1], up[1], z[1], 0, right[2], up[2], z[2], 0,
            d(right), d(up), d(z), 1];
}

const qv3 = (x, y, z) => [x, y, z];
const qv4 = (x, y, z, w) => [x, y, z, w];

export default function create(ctx) {
    const { gl } = ctx;

    // The scene's state, as the View3D's properties.
    let time = 0, intro = 0, seed = 0;
    let tubes = [], hubs = [], origin = [0, 0, 0];
    let net = null;
    let camPos = [0, 0, 0], camBasis = { right: [1, 0, 0], up: [0, 1, 0], forward: [0, 0, -1] };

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
    function vec3(a) { return qv3(a[0], a[1], a[2]); }
    function vec4(a, w) { return qv4(a[0], a[1], a[2], w); }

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
            out.push(i < arms.length ? vec4(arms[i], 1) : qv4(0, 0, 1, 0));
        return out;
    }

    // The material values for a segment, made once.
    function tubeUniforms(seg) {
        const none = armUniforms([]);
        return {
            b0: vec3(seg.b[0]), b1: vec3(seg.b[1]), b2: vec3(seg.b[2]), b3: vec3(seg.b[3]),
            d0: vec3(seg.d0), d1: vec3(seg.d1), refUp: vec3(seg.up),
            endPos: vec3(seg.endLocal),
            hubA: seg.startHub ? qv4(0, 0, 0, 1) : qv4(0, 0, 0, 0),
            armsA: seg.startHub ? seg.startHub.u.arms : none,
            hubB: seg.endHub ? vec4(seg.endLocal, 1) : qv4(0, 0, 0, 0),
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
        net = { r: r, chain: [first], current: null, up: [0, 1, 0], keys: [] };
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

    function local(p) { return qv3(p[0] - origin[0], p[1] - origin[1], p[2] - origin[2]); }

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

        camPos = local(pos);
        camBasis = { right: right, up: up, forward: F };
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
    // 2 * cornerCut of path it stands for, so the camera eases off by up to
    // 4% round it. It stays within 0.25 of the pipes' axes.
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
            const J = seg.start + seg.len;
            if (Math.abs(D - J) >= cornerCut) continue;
            const hub = seg.endHub;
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
            const c = hub.curve;
            return { dIn: c.dIn, side: c.side, theta: c.theta, start: c.start,
                     length: c.length, u: (D - J + cornerCut) / (2 * cornerCut) };
        }
        return null;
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
    // Each turn's key is the roll that puts its inside straight above or
    // below the ship (any multiple of pi apart), and of those the one on
    // ahead in the spin direction that's nearest what spinning at rollPace
    // since the last key would give: so it always spins the same way, at
    // about its own pace, and hits every turn lined up. A flair adds a
    // half turn more. A bend it would have to roll faster than maxRollRate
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
            if (!next || next.at - last.at > 24) {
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
            const kdir = next.turn.reverse ? -dir : dir;
            // Ahead of the last key, the way it spins, by 0 .. pi.
            const step0 = posMod(kdir * (target - last.roll), Math.PI);
            const want = paceStep(next.at);
            let k = Math.max(0, Math.round((want - step0) / Math.PI));
            if (next.turn.extraRoll) k += 1;
            const step = step0 + k * Math.PI;
            const rate = step / ((next.at - last.at) / speed);
            if (rate > (next.turn.extraRoll ? maxFlairRate : maxRollRate)) {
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
    // view lagged the ship a little, and settles back on a spring. Its
    // offsets go to the Image over the view, in screen heights and degrees.
    let cockpitX = 0, cockpitY = 0, cockpitRot = 0;
    function swayCockpit(F, up, right) {
        const c = net.cockpit || (net.cockpit = { x: [0, 0, 0], v: [0, 0, 0] });
        const dt = c.time === undefined ? 0 : Math.max(0, Math.min(0.1, time - c.time));
        let target = [0, 0, 0];
        if (dt > 0 && c.F) {
            const dF = sub(F, c.F), dU = sub(up, c.up);
            target = [cockpitShift * dot(dF, right) / dt,     // yaw: right
                      -cockpitShift * dot(dF, up) / dt,       // pitch: up (screen y is down)
                      cockpitTilt * dot(dU, right) / dt];     // roll
        }
        c.time = time; c.F = F; c.up = up;
        // Critically damped spring towards the target.
        const k = cockpitSpring;
        for (let i = 0; i < 3; i++) {
            c.v[i] += dt * (k * k * (target[i] - c.x[i]) - 2 * k * c.v[i]);
            c.x[i] += dt * c.v[i];
        }
        cockpitX = c.x[0];
        cockpitY = c.x[1];
        cockpitRot = c.x[2];
    }

    function roll() {
        seed = Math.random() * 1000;
        net = null;
        advance();
    }

    // --------------------------------------------------------- GL objects
    const vaos = [];
    function upload(mesh, instances) {
        const vao = gl.createVertexArray();
        gl.bindVertexArray(vao);
        const attrib = (loc, data, size) => {
            const buf = gl.createBuffer();
            gl.bindBuffer(gl.ARRAY_BUFFER, buf);
            gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(data), gl.STATIC_DRAW);
            gl.enableVertexAttribArray(loc);
            gl.vertexAttribPointer(loc, size, gl.FLOAT, false, 0, 0);
            return buf;
        };
        const bufs = [attrib(0, mesh.pos, 3), attrib(1, mesh.nrm, 3), attrib(2, mesh.uv, 2), attrib(3, mesh.uv1, 2)];
        // INSTANCE_DATA: one vec4 per instance (InstanceListEntry.customData).
        if (instances) {
            bufs.push(attrib(4, instances.flatMap((x) => [x, 0, 0, 0]), 4));
            gl.vertexAttribDivisor(4, 1);
        }
        const ibuf = gl.createBuffer();
        gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ibuf);
        gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, new Uint32Array(mesh.idx), gl.STATIC_DRAW);
        gl.bindVertexArray(null);
        bufs.push(ibuf);
        const out = { vao, bufs, count: mesh.idx.length, instances: instances ? instances.length : 0 };
        vaos.push(out);
        return out;
    }

    const blocks = [...Array(blocksPerPipe).keys()];
    const grid = upload(gridMesh());
    const lining = upload(liningMesh(), blocks);
    const city = upload(cityMesh(), blocks);
    const station = upload(stationMesh(), [0, 1]);
    const collar = upload(collarMesh(), [0]);

    // The two materials (wall, pipes) and the effect, rebuilt when a file
    // changes; a bad one keeps the last good one and shows its error.
    const sources = {};
    const programs = { wall: null, pipes: null, effect: null, cockpit: null };

    function material(kind) {
        const v = `${kind}.vert`, f = `${kind}.frag`;
        try {
            const vs = ctx.compile(gl.VERTEX_SHADER, VERTEX_PRELUDE + sources[v] + VERTEX_MAIN, `cables/${v}`);
            let fs;
            try {
                fs = ctx.compile(gl.FRAGMENT_SHADER, FRAGMENT_PRELUDE + sources[f], `cables/${f}`);
            } catch (e) { gl.deleteShader(vs); throw e; }
            const names = [...UNIFORMS.map(([n]) => n), "qt_modelMatrix", "qt_mvp", "qt_cameraPosition", "qt_cameraDirection"];
            const p = ctx.link(vs, fs, names, `cables/${v} + ${f}`);
            gl.deleteShader(vs);
            gl.deleteShader(fs);
            if (programs[kind]) gl.deleteProgram(programs[kind].prog);
            programs[kind] = p;
            ctx.setError(kind);
        } catch (e) {
            ctx.setError(kind, e.message);
        }
    }

    function effect() {
        try {
            const p = ctx.program2D(sources["effect.frag"], "cables/effect.frag");
            if (programs.effect) gl.deleteProgram(programs.effect.prog);
            programs.effect = p;
            ctx.setError("effect");
        } catch (e) {
            ctx.setError("effect", e.message);
        }
    }

    {
        const vs = ctx.compile(gl.VERTEX_SHADER, COCKPIT_VERTEX, "cockpit");
        const fs = ctx.compile(gl.FRAGMENT_SHADER, COCKPIT_FRAGMENT, "cockpit");
        programs.cockpit = ctx.link(vs, fs, ["corners", "size", "image", "opacity"], "cockpit");
        gl.deleteShader(vs);
        gl.deleteShader(fs);
    }

    // The cockpit image, premultiplied, with mipmaps (Image's mipmap: true).
    const cockpit = { tex: null, w: 1672, h: 941 };
    const cockpitLoaded = new Promise((resolve) => {
        const img = new Image();
        img.onload = () => {
            cockpit.tex = gl.createTexture();
            gl.bindTexture(gl.TEXTURE_2D, cockpit.tex);
            gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
            gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);
            gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
            gl.generateMipmap(gl.TEXTURE_2D);
            gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
            gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
            gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
            gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
            cockpit.w = img.naturalWidth;
            cockpit.h = img.naturalHeight;
            resolve();
        };
        img.onerror = () => { ctx.setError("cockpit", "cables/cockpit.png didn't load"); resolve(); };
        img.src = ctx.url("cockpit.png");
    });

    const ready = Promise.all([
        ...SHADERS.map(async (f) => {
            sources[f] = await ctx.watch(f, (text) => {
                sources[f] = text;
                material(f.split(".")[0]);
            });
        }),
        ctx.watch("effect.frag", (text) => { sources["effect.frag"] = text; effect(); })
            .then((text) => { sources["effect.frag"] = text; }),
        cockpitLoaded,
    ]).then(() => { material("wall"); material("pipes"); effect(); });

    // The layer: the view drawn with MSAA, resolved into a texture with
    // mipmaps (layer.mipmap, for the glow), the cockpit drawn on top.
    const samples = Math.min(4, gl.getParameter(gl.MAX_SAMPLES));
    const layer = { w: 0, h: 0, msaa: null, color: null, depth: null, resolve: null, tex: null };
    function sizeLayer(w, h) {
        if (layer.w === w && layer.h === h) return;
        if (layer.msaa) {
            gl.deleteFramebuffer(layer.msaa);
            gl.deleteFramebuffer(layer.resolve);
            gl.deleteRenderbuffer(layer.color);
            gl.deleteRenderbuffer(layer.depth);
            gl.deleteTexture(layer.tex);
        }
        layer.w = w;
        layer.h = h;
        layer.color = gl.createRenderbuffer();
        gl.bindRenderbuffer(gl.RENDERBUFFER, layer.color);
        gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, gl.RGBA8, w, h);
        layer.depth = gl.createRenderbuffer();
        gl.bindRenderbuffer(gl.RENDERBUFFER, layer.depth);
        gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, gl.DEPTH_COMPONENT24, w, h);
        layer.msaa = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.msaa);
        gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, layer.color);
        gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, layer.depth);
        layer.tex = gl.createTexture();
        gl.bindTexture(gl.TEXTURE_2D, layer.tex);
        const levels = Math.floor(Math.log2(Math.max(w, h))) + 1;
        gl.texStorage2D(gl.TEXTURE_2D, levels, gl.RGBA8, w, h);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        layer.resolve = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.resolve);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, layer.tex, 0);
    }

    // ------------------------------------------------------------ drawing
    function setMaterial(p, u) {
        for (const [n, t] of UNIFORMS) ctx.setUniform(t, p.loc[n], u[n]);
    }

    function drawMesh(m) {
        gl.bindVertexArray(m.vao);
        if (m.instances) gl.drawElementsInstanced(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0, m.instances);
        else gl.drawElements(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0);
    }

    // Shared by every material: Scene.qml's bindings to the View3D.
    function common() {
        return {
            tubeRadius, hubRadius, leadLen: lead,
            flow: (flowSpeed * time) % wrapLength,
            fogDensity, fogColor, fogStart, fogRange, fogLight, fogWisps, fogNear,
            fogTime: time, fogOrigin: origin, intro,
        };
    }

    function tubeValues(t) {
        return {
            isHub: 0, hubSeed: 0, tubeLen: t.len, leadA: t.leadA, leadB: t.leadB, bezLen: t.bezLen,
            b0: t.u.b0, b1: t.u.b1, b2: t.u.b2, b3: t.u.b3, d0: t.u.d0, d1: t.u.d1,
            refUp: t.u.refUp, endPos: t.u.endPos, sOffset: t.sOffset,
            hubA: t.u.hubA, armA0: t.u.armsA[0], armA1: t.u.armsA[1], armA2: t.u.armsA[2],
            armA3: t.u.armsA[3], armA4: t.u.armsA[4], ownArmA: t.startArm,
            hubB: t.u.hubB, armB0: t.u.armsB[0], armB1: t.u.armsB[1], armB2: t.u.armsB[2],
            armB3: t.u.armsB[3], armB4: t.u.armsB[4], ownArmB: 0,
        };
    }

    const NO_ARM = [0, 0, 1, 0];
    function hubValues(h, wall) {
        return {
            isHub: 1, hubSeed: wall ? 0 : h.seed, tubeLen: wall ? 1 : Math.PI * hubRadius,
            leadA: 0, leadB: 0, bezLen: 1,
            b0: [0, 0, 0], b1: [0, 0, 0], b2: [0, 0, 0], b3: [0, 0, 1], d0: [0, 0, 1], d1: [0, 0, 1],
            refUp: [0, 1, 0], endPos: [0, 0, 1], sOffset: 0,
            hubA: [0, 0, 0, 1], armA0: h.u.arms[0], armA1: h.u.arms[1], armA2: h.u.arms[2],
            armA3: h.u.arms[3], armA4: h.u.arms[4], ownArmA: -1,
            hubB: [0, 0, 0, 0], armB0: NO_ARM, armB1: NO_ARM, armB2: NO_ARM, armB3: NO_ARM,
            armB4: NO_ARM, ownArmB: -1,
        };
    }

    // The cockpit's place (Scene.qml's root bindings), in CSS pixels.
    function cockpitLayout(W, H) {
        const imageScale = Math.max(W * cockpitZoom / cockpit.w, H * cockpitZoom / cockpit.h);
        const top = ((1 - cockpitZoom) / 2 + drop) * H;
        const windowY = top + windowCentre * cockpit.h * imageScale;
        return { imageScale, top, windowY };
    }

    function render() {
        const W = ctx.width(), H = ctx.height(), dpr = ctx.dpr();
        const fw = gl.drawingBufferWidth, fh = gl.drawingBufferHeight;
        const { wall, pipes } = programs;
        if (!wall || !pipes || !programs.effect) return;
        sizeLayer(fw, fh);

        // The view: taller than the screen, centred on the windscreen.
        const cl = cockpitLayout(W, H);
        const viewH = 2 * Math.max(H - cl.windowY, cl.windowY);
        const viewY = cl.windowY - viewH / 2;
        const fov = 2 * Math.atan(Math.tan(viewAngle * Math.PI / 360) * viewH / Math.max(1, H));
        // Upside down, so the layer's top row comes first (as Qt's).
        const proj = perspective(fov, W / viewH, 0.05, 80);
        for (const i of [1, 5, 9, 13]) proj[i] = -proj[i];
        const vp = multiply(proj, viewMatrix(camPos, camBasis.right, camBasis.up, camBasis.forward));

        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.msaa);
        gl.viewport(0, 0, fw, fh);
        gl.clearColor(0, 0, 0, 1);
        gl.clearDepth(1);
        gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
        gl.viewport(0, Math.round(viewY * dpr), fw, Math.round(viewH * dpr));
        gl.enable(gl.DEPTH_TEST);
        gl.depthFunc(gl.LESS);
        gl.disable(gl.CULL_FACE);
        gl.disable(gl.BLEND);

        const shared = common();
        const draw = (p, u, mesh, at) => {
            gl.useProgram(p.prog);
            setMaterial(p, shared);
            setMaterial(p, u);
            const model = translation(at);
            gl.uniformMatrix4fv(p.loc.qt_modelMatrix, false, model);
            gl.uniformMatrix4fv(p.loc.qt_mvp, false, multiply(vp, model));
            gl.uniform3fv(p.loc.qt_cameraPosition, camPos);
            gl.uniform3fv(p.loc.qt_cameraDirection, camBasis.forward);
            drawMesh(mesh);
        };

        for (const t of tubes.slice(0, tubeSlots)) {
            const at = local(t.p0), u = tubeValues(t);
            draw(wall, u, grid, at);
            draw(pipes, u, lining, at);
            draw(pipes, u, city, at);
            draw(pipes, u, station, at);
        }
        for (const h of hubs.slice(0, hubSlots)) {
            const at = local(h.pos), uw = hubValues(h, true), up = hubValues(h, false);
            draw(wall, uw, grid, at);
            draw(pipes, up, lining, at);
            draw(pipes, up, city, at);
            draw(pipes, up, collar, at);
        }
        gl.bindVertexArray(null);
        gl.disable(gl.DEPTH_TEST);

        // Resolve the samples into the layer's texture.
        gl.bindFramebuffer(gl.READ_FRAMEBUFFER, layer.msaa);
        gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, layer.resolve);
        gl.blitFramebuffer(0, 0, fw, fh, 0, 0, fw, fh, gl.COLOR_BUFFER_BIT, gl.NEAREST);

        // The cockpit over it, swaying, tilted about the windscreen's middle.
        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.resolve);
        gl.viewport(0, 0, fw, fh);
        if (cockpit.tex && intro > 0) {
            const w = cockpit.w * cl.imageScale, h = cockpit.h * cl.imageScale;
            const x = (W - w) / 2 + cockpitX * H, y = cl.top + cockpitY * H;
            const cx = x + w / 2, cy = y + (cl.windowY - cl.top);
            const a = cockpitRot * Math.PI / 180, c = Math.cos(a), s = Math.sin(a);
            const corner = (px, py) => {
                const dx = px - cx, dy = py - cy;
                return [(cx + dx * c - dy * s) * dpr, (cy + dx * s + dy * c) * dpr];
            };
            const corners = [...corner(x, y), ...corner(x + w, y), ...corner(x, y + h), ...corner(x + w, y + h)];
            const p = programs.cockpit;
            gl.useProgram(p.prog);
            gl.uniform2fv(p.loc.corners, corners);
            gl.uniform2f(p.loc.size, fw, fh);
            gl.uniform1f(p.loc.opacity, intro);
            gl.activeTexture(gl.TEXTURE0);
            gl.bindTexture(gl.TEXTURE_2D, cockpit.tex);
            gl.uniform1i(p.loc.image, 0);
            gl.enable(gl.BLEND);
            gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
            gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
            gl.disable(gl.BLEND);
        }
        gl.bindTexture(gl.TEXTURE_2D, layer.tex);
        gl.generateMipmap(gl.TEXTURE_2D);

        // The glow and grain, from the layer onto the screen.
        gl.bindFramebuffer(gl.FRAMEBUFFER, null);
        gl.viewport(0, 0, fw, fh);
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, layer.tex);
        gl.useProgram(programs.effect.prog);
        gl.uniform1i(programs.effect.loc.source, 0);
        ctx.draw2D(programs.effect, {
            qt_Matrix: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], qt_Opacity: 1,
            glow, time, grain, grainSize, grainColour, resolution: [W, H],
        });
    }

    // seed lives in values, as the other scenes' (the runner may set it).
    const values = { seed: 0 };
    return {
        values,
        ready,
        roll() {
            roll();
            values.seed = seed;
        },
        // Every frame: the runner's time and intro, then the camera moves on
        // (a new seed starts a new network).
        frame(v) {
            time = v.time;
            intro = v.intro;
            if (v.seed !== seed) {
                seed = v.seed;
                net = null;
            }
            advance();
        },
        render,
        dispose() {
            for (const m of vaos) {
                gl.deleteVertexArray(m.vao);
                for (const b of m.bufs) gl.deleteBuffer(b);
            }
            for (const p of Object.values(programs)) if (p) gl.deleteProgram(p.prog);
            if (cockpit.tex) gl.deleteTexture(cockpit.tex);
            if (layer.msaa) {
                gl.deleteFramebuffer(layer.msaa);
                gl.deleteFramebuffer(layer.resolve);
                gl.deleteRenderbuffer(layer.color);
                gl.deleteRenderbuffer(layer.depth);
                gl.deleteTexture(layer.tex);
            }
        },
    };
}
