// cables for the web (web/tides.js): Scene.qml in WebGL 2. Keep the two in
// step.
//
// The View3D's tweaks, biomes, space, the network, the camera's path, its
// roll and the cockpit's sway (from `let speed` to roll() below) are
// Scene.qml's own code, as it is there, with Qt's vector types as plain
// arrays and its properties as variables. web/sync-cables.py copies it in
// between the two marker lines below: run that, don't edit it here. The meshes are its ProceduralMesh
// builders. The shaders are the same files Qt Quick 3D compiles (wall.*,
// pipes.*, space.*), given a prelude here that stands in for
// Quick3D's: its built-in names (VERTEX, UV0, INSTANCE_DATA, MODEL_MATRIX,
// CAMERA_POSITION, FRAGCOLOR, ...), the materials' properties as uniforms,
// and VARYING. Then, as in Qt, the view is drawn with 4x MSAA into a layer
// with the cockpit on top, and effect.frag lays the glow and grain over it,
// reading the layer's mipmaps.
//
// Qt draws the layer top row first; so does this (the 3D projection is
// turned upside down), so effect.frag reads it the same way.

export const custom = true;     // no scene.frag: render() draws it all

// ?profile: time each part of the view (waiting for the GPU round each
// draw, so it runs slower than it would) and log a table every so often, also kept in
// window.cablesProfile. ?profile=vertex draws the view into a few pixels,
// leaving roughly what the vertex shaders cost.
const PROFILE = new URLSearchParams(location.search).get("profile");
// ?skip=wallFittingsRow,liningSmall: leave those meshes out (by their names in render()),
// to see what they add.
const SKIP = new Set((new URLSearchParams(location.search).get("skip") || "").split(",").filter(Boolean));
// ?quality=low (the default on phones): no fine lining or riders by the
// ship, the coarse lining all the way, and the canvas at no more than 1.5x.
// ?quality=full to see it all on a phone.
const QUALITY = new URLSearchParams(location.search).get("quality")
    || (matchMedia("(pointer: coarse)").matches && Math.min(screen.width, screen.height) < 600 ? "low" : "full");
const LOW = QUALITY === "low";

// ------------------------------------------------------------ the tweaks
// Root's, as in Scene.qml. The View3D's are in create(), with its code.
const glow = 0.6, grain = 0.12, grainSize = 1.6, grainColour = 0.25;
const cockpitZoom = 1.22, cockpitDrop = 0.06, cockpitShift = 0.14, cockpitTilt = 5.0,
      cockpitSpring = 2.4, cockpitDamping = 0.45, cockpitBob = 0.006, cockpitSmooth = 0.25,
      cockpitReach = 0.06, windowCentre = 0.30, viewAngle = 55;
const drop = Math.min(cockpitDrop, (cockpitZoom - 1) / 2 - 0.05);

// The meshes' sizes.
const along = 192, around = 64;
const liningLayers = [
    { cellsAlong: 4, cellsRound: 6, sides: 10, fineSides: 24, fineRings: 9, pipes: 1 },
    { cellsAlong: 8, cellsRound: 12, sides: 8, fineSides: 12, fineRings: 21, pipes: 2 },
    { cellsAlong: 16, cellsRound: 24, sides: 6, fineSides: 6, fineRings: 9, pipes: 2 },
];
const liningRings = 8, cityAlong = 8, cityRound = 18, blocksPerPipe = 10;
const trafficCars = 76;   // Scene.qml's trafficCars
const collarBuildings = 28, collarArcs = 12, collarFeeders = 8;
const cityFittings = 92, wallFittings = 52, nearFittings = 28, nearWallFittings = 14;

const SHADERS = ["wall.vert", "wall.frag", "pipes.vert", "pipes.frag", "space.vert", "space.frag"];

// The materials' properties (Scene.qml's CustomMaterials), as uniforms:
// those all three share, then each one's own.
const FOG = {
    float: ["fogStart", "fogRange", "fogWisps", "fogNear", "fogGlowNear", "fogGlowFar", "fogTime", "intro"],
    vec3: ["fogColor", "fogLight", "fogOrigin"],
    vec4: ["planet"],
};
const PIPE = {
    float: ["isHub", "tubeRadius", "hubRadius", "leadLen", "tubeLen", "leadA", "leadB", "bezLen", "sOffset",
            "ownArmA", "ownArmB", "flow", "fogDensity", "darkNear", "darkFar", "nearSurfaces", "nearLights",
            "brightLights", "crush"],
    vec3: ["b0", "b1", "b2", "b3", "d0", "d1", "refUp", "endPos"],
    vec4: ["hubA", "armA0", "armA1", "armA2", "armA3", "armA4",
           "hubB", "armB0", "armB1", "armB2", "armB3", "armB4"],
    mat4: ["pulsesA", "pulsesB"],
};
const MATERIALS = {
    wall: [FOG, PIPE],
    pipes: [FOG, PIPE, {
        float: ["hubSeed", "nearFirst", "fineFirst", "blockFirst", "hasEnergy", "hasCity", "pipeLight", "grimeBump",
                "grimeAmount", "cityLight", "trafficFlow"],
        vec2: ["opens"],
        vec3: ["trafficUp"],
        vec4: ["traffic"],
    }],
    space: [FOG, {
        float: ["isSky", "planetRadius", "planetSeed", "mouthLight", "starLight"],
        vec2: ["openReal"],
        vec3: ["top", "east", "tint0", "tint1", "tint2", "tint3"],
        vec4: [...Array(12).keys()].map((i) => `mouth${i}`),
    }],
};
const UNIFORMS = {};
for (const [kind, parts] of Object.entries(MATERIALS))
    UNIFORMS[kind] = parts.flatMap((m) => Object.entries(m).flatMap(([t, names]) => names.map((n) => [n, t])));
const declare = (kind) => UNIFORMS[kind].map(([n, t]) => `uniform ${t} ${n};`).join("\n");

// Quick3D's side of a custom material's shaders, for GLSL ES 3.00. `#line 1`
// keeps the error messages' line numbers those of the file.
const vertexPrelude = (kind) => `#version 300 es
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
${declare(kind)}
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
const fragmentPrelude = (kind) => `#version 300 es
precision highp float;
precision highp int;
uniform vec3 qt_cameraPosition;
uniform vec3 qt_cameraDirection;
${declare(kind)}
out vec4 qt_fragColor;
#define VARYING in
#define FRAGCOLOR qt_fragColor
#define FRAGCOORD gl_FragCoord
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

// A tube of `sides` + 1 round (the seam twice) by `rings` long, with no
// shape: what each vertex is part of (n) and where (t1), for pipes.vert.
function tubeAt(m, z, n, t1, sides, rings) {
    const first = m.count, row = sides + 1;
    for (let k = 0; k < rings; k++)
        for (let s = 0; s <= sides; s++)
            m.vertex([s, k, z], n, [k / (rings - 1), s / sides], t1);
    for (let k = 0; k < rings - 1; k++)
        for (let s = 0; s < sides; s++) {
            const a = first + k * row + s, b = a + 1;
            m.idx.push(a, a + row, b, b, a + row, b + row);
        }
}

// The lining's block (see Scene.qml): tubes of `sides` round by `rings`
// long, placed by pipes.vert; finer by the ship. Only the given layers (0-2
// the pipes, 3 the light cables).
function liningMesh(fine, layers) {
    const m = meshBuilder();
    liningLayers.forEach((L, layer) => {
        if (!layers.includes(layer)) return;
        for (let j = 0; j < L.cellsAlong; j++)
            for (let i = 0; i < L.cellsRound; i++)
                for (let slot = 0; slot < L.pipes; slot++)
                    tubeAt(m, layer, [layer, slot, fine ? 1 : 0], [j, i], fine ? L.fineSides : L.sides,
                           fine ? L.fineRings : liningRings);
    });
    if (layers.includes(3))
        for (let c = 0; c < 6; c++) {
            tubeAt(m, 3, [3, 0, fine ? 1 : 0], [0, c], fine ? 14 : 6, fine ? 33 : liningRings);
            // Its supports (pipes.vert's SUPPORTS): a clamp round it, and a post down to the wall.
            for (let k = 0; k < 3; k++) {
                tubeAt(m, 16, [16, 0, fine ? 1 : 0], [k, c], fine ? 6 : 4, fine ? 13 : 7);
                tubeAt(m, 16, [16, 1, fine ? 1 : 0], [k, c], 4, 2);
            }
        }
    return m;
}

// Small pipes riding on one block of the lining's bigger ones.
function ridersMesh() {
    const m = meshBuilder();
    const big = liningLayers[0], mid = liningLayers[1];
    for (let j = 0; j < big.cellsAlong; j++)
        for (let i = 0; i < big.cellsRound; i++) {
            for (let n = 0; n < 6; n++) tubeAt(m, 13, [13, n, 0], [j, i], 4, 12);
            for (let n = 0; n < 2; n++) tubeAt(m, 14, [14, n, 0], [j, i], 4, 17);
        }
    for (let j = 0; j < mid.cellsAlong; j++)
        for (let i = 0; i < mid.cellsRound; i++)
            for (let on = 0; on < mid.pipes; on++)
                for (let n = 0; n < 4; n++) tubeAt(m, 15, [15, n, on], [j, i], 4, 17);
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
        for (let n = 0; n < collarArcs; n++) tubeAt(7, arm, n, 12, 40);
        for (let n = 0; n < collarFeeders; n++) tubeAt(7, arm, collarArcs + n, 12, 21);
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

// A city pipe's traffic: three boxes for each car (see Scene.qml).
function trafficMesh() {
    const m = meshBuilder();
    for (let car = 0; car < trafficCars; car++)
        for (let box = 0; box < 3; box++) boxFaces(m, 0, [20, car, box], [0, 0]);
    return m;
}

// Fittings first .. first + count - 1 of one row of lots round the wall.
function fittingsMesh(first, count) {
    const m = meshBuilder();
    for (let i = 0; i < cityRound; i++)
        for (let n = first; n < first + count; n++) boxFaces(m, 0, [12, n, 0], [0, i]);
    return m;
}

// The planet's parts (UV1.x; see space.vert): its ground (0), the blocks on
// it (1), and at each opening blocks (2), a rim (3) and pipes (4).
function planetMesh() {
    const m = meshBuilder();
    const put = (x, y, z, nx, ny, nz, u, v, part, more = 0) => m.vertex([x, y, z], [nx, ny, nz], [u, v], [part, more]);
    const quads = (first, rows, cols) => {
        for (let i = 0; i < rows; i++)
            for (let j = 0; j < cols; j++) {
                const a = first + i * (cols + 1) + j, b = a + cols + 1;
                m.idx.push(a, b, a + 1, a + 1, b, b + 1);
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
            const first = m.count;
            for (const s of [-1, 1])
                for (const t of [-1, 1]) {
                    const c = [0, 1, 2].map((k) => n[k] + a[k] * s + b[k] * t);
                    put(c[0], c[1] > 0 ? 1 : 0, c[2], n[0], n[1], n[2], u, v, part);
                }
            quads(first, 1, 1);
        }
    };
    for (let i = -20; i < 20; i++)
        for (let j = -20; j < 20; j++) box(i, j, 1);
    for (let k = 0; k < 12; k++) {
        for (let n = 0; n < 36; n++) box(k, n, 2);
        const sides = k < 2 ? 12 : 5, rings = k < 2 ? 72 : 30, count = k < 2 ? 58 : 34;
        for (let n = 0; n < count; n++) {
            const first = m.count;
            for (let r = 0; r <= rings; r++)
                for (let j = 0; j <= sides; j++)
                    put(r / rings, 0, j / sides * 2 * Math.PI, 0, 1, 0, k, n, 4, count);
            quads(first, rings, sides);
        }
        // The rim, the collar over its lip and the bead on that (as Scene.qml's).
        for (const rim of [[[0.70, -0.5], [0.70, 0.10], [0.95, 0.26], [1.35, 0.26], [1.75, -0.1]],
                           [[1.12, 0.2], [0.50, -0.12], [0.50, 0.40], [0.57, 0.52], [1.03, 0.52],
                            [1.12, 0.43], [1.12, 0.2]],
                           [[0.74, 0.51], [0.74, 0.58], [0.78, 0.61], [0.84, 0.61], [0.88, 0.58], [0.88, 0.51]]])
            for (let r = 0; r < rim.length - 1; r++) {
                const [r0, h0] = rim[r], [r1, h1] = rim[r + 1], l = Math.hypot(r1 - r0, h1 - h0);
                const first = m.count;
                for (const [rr, h] of [rim[r], rim[r + 1]])
                    for (let j = 0; j <= 64; j++)
                        put(rr, h, j / 64 * 2 * Math.PI, -(h1 - h0) / l, (r1 - r0) / l, 0, k, 0, 3);
                quads(first, 1, 64);
            }
        // Round it, where no pipes come in, what its biome builds there
        // (space.vert): twelve boxes to a sector, and four lathes.
        for (let n = 0; n < 72; n++) box(k, n, 5);
        for (let n = 0; n < 24; n++) {
            const first = m.count;
            for (let r = 0; r <= 12; r++)
                for (let j = 0; j <= 16; j++) put(r / 12, 0, j / 16 * 2 * Math.PI, 0, 1, 0, k, n, 6);
            quads(first, 12, 16);
        }
        // An energy opening's power line (space.vert): three cables, ten
        // rings to a span, and four boxes to a tower, and its terminal.
        for (let n = 0; n < 3; n++) {
            const first = m.count;
            for (let r = 0; r <= 90; r++)
                for (let j = 0; j <= 4; j++) put(r / 90, 0, j / 4 * 2 * Math.PI, 0, 1, 0, k, n, 7);
            quads(first, 90, 4);
        }
        for (let n = 0; n < 33; n++) box(k, n, 8);
        {
            const first = m.count;      // and the ring they come into, on its rim
            for (let r = 0; r <= 64; r++)
                for (let j = 0; j <= 8; j++) put(r / 64, 0, j / 8 * 2 * Math.PI, 0, 1, 0, k, 0, 9);
            quads(first, 64, 8);
        }
        // A city opening's traffic to the others (space.vert): three
        // boxes to a car, eight cars to each of four routes.
        for (let n = 0; n < 96; n++) box(k, n, 10);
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

const qv2 = (x, y) => [x, y];
const qv3 = (x, y, z) => [x, y, z];
const qv4 = (x, y, z, w) => [x, y, z, w];
// Qt.matrix4x4: its values row by row; GL wants them column by column.
const qm4 = (...m) => [0, 1, 2, 3].flatMap((c) => [m[c], m[4 + c], m[8 + c], m[12 + c]]);

export default function create(ctx) {
    const { gl } = ctx;

    // The runner's time, intro and seed, and the camera. The rest of the
    // View3D's state is declared with its code, below.
    let time = 0, intro = 0, seed = 0;
    let camPos = [0, 0, 0], camBasis = { right: [1, 0, 0], up: [0, 1, 0], forward: [0, 0, -1] };

    // ---- From Scene.qml, by web/sync-cables.py: edit it there, not here.
    let speed = 1.8;               // camera, world units per second
    let tubeRadius = 1.0;          // the pipes
    let hubRadius = 1.75;          // the junction chambers
    let continueChance = 0.35;     // a node is a plain joint, not a junction
    let flowSpeed = 7.0;           // energy pulses, units per second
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
    let rollSpeed = 0.15;          // radians per second
    let rollVariation = 0.5;
    let turnHold = 0.35;           // spin through a turn's middle, against its pace (0 stops)
    let reverseChance = 0.2;
    let maxPitchRate = 0.9;        // it rolls up to this fast (rad/s) to pitch up round a turn
    let pitchDownChance = 0.1;     // a turn it pitches down round even so
    let minBend = 8;               // degrees: gentler bends aren't lined up for
    let maxRollRate = 0.5;         // nor bends it would have to roll faster than this
                                           // (on average, rad/s) to line up for in time
    let maxFlairRate = 0.9;        // a flair can roll this fast (on average, rad/s)
    // Flair: now and then the ship throws in an extra half roll on the way
    // into a junction, ending somewhere between entering the chamber and
    // just after leaving it (flairEnd, units from the centre). It rolls the
    // way it always spins, and comes out pitching the other way.
    let flairChance = 0.3;
    let flairEnd = [-1.75, 2.75];   // chamber entrance .. just past its exit
    let smoothing = 0.5;           // heading blur along a pipe, units (sigma)
    let cornerCut = 5.5;           // camera's curve through a junction, units each side (< lead)
    let fogDensity = 0.14;         // how fast the pipe fades into the dark
    let fogColor = [0, 0, 0];       // the fog everything sinks into with distance
    let fogStart = 1.5;            // clear up to here (units)
    let fogRange = 7.0;            // then thickening: 63% at start + range, 98% at start + 2 range
    let fogLight = [0x12 / 255, 0x3c / 255, 0x78 / 255];     // the fog lit by the light ahead (scattered towards the ship)
    let fogWisps = 0.8;            // how uneven the fog is (0: even)
    let fogNear = 0.022;           // a thin fog right up to the ship, per unit (fogStart only holds back the thick part)
    let fogGlowNear = 2.0;         // the fog is dark up to here (units),
    let fogGlowFar = 12.0;         // and glows in full from here
    // The dark near the ship, as if the lights there were off: surfaces
    // and lights are down to these fractions up to darkNear, and come
    // back in full by darkFar.
    let darkNear = 2.0;            // units
    let darkFar = 11.0;
    let nearSurfaces = 0.015;      // 1: no darker near the ship
    let nearLights = 0.06;
    // Contrast: a few lights (some windows, masts' tips, lamps) stay
    // bright however near, and the darkest tones are pressed to black.
    let brightLights = 2.0;        // their strength
    let cityLight = 2.0;           // pools of light on the buildings, from their own lights
    let grimeBump = 2.2;           // how rough the pipes' grime is
    let grimeAmount = 0.9;         // and how dark (0: clean brown pipes)
    let crush = 0.0022;            // how deep the blacks are pressed (linear light; 0: not)

    // ----------------------------------------------------------- space
    // Now and then a pipe comes out on a huge black planet, under the
    // stars. The flight from there to another opening is a piece of
    // the path like a pipe is, only with nothing round it: straight
    // out, an arch over (its turn eased in and out), straight in. The
    // pipes are all inside the planet, and so is the fog, so out here
    // it's clear and the openings glow. Space.vert and space.frag draw
    // the sky and the planet.
    let spaceChance = 0.14;        // a pipe leads out there
    let spaceApart = 4;             // with at least this many pipes in between
    let planetRadius = 260;
    let flightSpan = [22, 31];      // how far apart the two openings are
    let flightLead = 5.0;          // straight out (and in) this far
    let flightFlair = 0.5;         // chance of a half roll over the top
    let mouthLight = 1.0;          // the light round the openings
    let starLight = 1.0;
    // The planet by the ship (its flight), or null.
    let planet = null;
    let openReal = qv2(1, 0);   // the way out's and way in's pipes are drawn (0..1)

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
    const biomes = [
        { name: "pipes",  weight: 1, energy: false, city: false, pipeLight: 4.5, mouth: "#ff8a3c" },
        { name: "energy", weight: 1, energy: true,  city: false, pipeLight: 4.0, mouth: "#2fd0e0" },
        { name: "city",   weight: 1, energy: true,  city: true,  pipeLight: 0.0, mouth: "#ffd09a" }
    ]
    let biomeStay = 0.25;
    let onlyBiome = "";          // a biome's name: every pipe is that (to work on one)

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
    const lead = 8.0;
    // Wrap for distances along the path in the shaders: a multiple of the
    // wall pattern's spacings (wall.frag) so the wrap doesn't show.
    const wrapLength = 96.0;

    // ---------------------------------------------------------- the network
    // What's drawn: the pipe segments and junctions near the camera. Slots
    // past the end of these lists are hidden.
    let tubes = [];
    let hubs = [];
    // For each of tubes, how its traffic meets its ends (pipes.vert's
    // traffic), and for a junction's arm the way in's frame there.
    let tubeTraffic = [];
    let tubeTrafficUp = [];
    let origin = [0, 0, 0];
    let shipAt = 0;                // how far along the path the ship is, in whole lots
    const lotLength = wrapLength / 23 / cityAlong;
    const blockLength = wrapLength / 23;   // the lining's and city's (pipes.vert's BLOCK)
    const tubeSlots = 24;
    const hubSlots = 8;

    // Everything else: the path being followed (chain), the random stream
    // that grows it, the camera's up vector. Not properties of their own, so
    // changing them doesn't set off bindings.
    let net = null;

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
            armsB: seg.endHub ? seg.endHub.u.arms : none,
            // Where it opens into space: nothing of the city this near
            // its start and end (0: it doesn't).
            opens: qv2(seg.fromSpace ? 3.5 : 0, seg.endKind < 0 ? 3.5 : 0)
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
            flight.mouths.push(i < all.length ? vec4(all[i].dir, biomes.indexOf(all[i].biome)) : qv4(0, 1, 0, -1));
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
        tubeTrafficUp = t.map((seg) => seg.startHub ? vec3(seg.startHub.inUp) : qv3(0, 1, 0));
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
        return qv4(a, b, arm, 0);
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
            openReal = qv2(D < flight.start + 3 ? 1 : 0, Math.max(0, Math.min(1, (30 - left) / 8)));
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
        camBasis = { right, up, forward: F };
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
    let cockpitX = 0;
    let cockpitY = 0;
    let cockpitRot = 0;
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
        // Smoothed (a frame's rate is noisy), then a spring towards it.
        if (!c.tg) c.tg = [0, 0, 0];
        const a = 1 - Math.exp(-dt / cockpitSmooth);
        if (dt > 0) for (let i = 0; i < 3; i++) c.tg[i] += (target[i] - c.tg[i]) * a;
        // (A little under-damped.)
        const k = cockpitSpring, z = cockpitDamping;
        for (let i = 0; i < 3; i++) {
            c.v[i] += dt * (k * k * (c.tg[i] - c.x[i]) - 2 * z * k * c.v[i]);
            c.x[i] += dt * c.v[i];
        }
        // The bob: slow and uneven.
        const t = time + seed * 3.7;
        const wave = (a, b, c3) => Math.sin(a * t) * 0.5 + Math.sin(b * t + 1.3) * 0.3 + Math.sin(c3 * t + 4.1) * 0.2;
        const bob = cockpitBob;
        const bx = bob * 0.7 * wave(0.41, 0.97, 1.63);
        const by = bob * wave(0.53, 1.21, 2.07);
        const br = bob * 40.0 * wave(0.37, 0.83, 1.49);
        // Softly up to its reach.
        const soft = (v, m) => m * Math.tanh(v / m);
        cockpitRot = soft(c.x[2] + br, 3.0);
        cockpitX = soft(c.x[0] + bx, cockpitReach);
        // (Tilted, a top corner comes down about half a screen width times
        // the angle: up to 2.4 wide, that's at most 1.2 screen heights.)
        const room = Math.max(0.005, 0.048 - 1.2 * Math.abs(cockpitRot) * Math.PI / 180);
        const y = c.x[1] + by;
        cockpitY = y < 0 ? soft(y, Math.min(room, cockpitReach)) : soft(y, cockpitReach);
    }

    // ------------------------------------------------- the pulses' light
    // The pulse heads nearest the ship, as lights for the shaders (their
    // pulseLight): two matrices of four, a light to a column: where (as
    // the materials' vWorld, from the origin), and in w which cable
    // (0-5) plus how strong (0..1; 0: none). Nearest first, fading out
    // by pulseReach from the camera.
    let pulseReach = 7.0;
    let pulsesA = qm4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    let pulsesB = qm4(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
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
        const four = (o) => qm4(col(o, 0), col(o + 1, 0), col(o + 2, 0), col(o + 3, 0),
                                         col(o, 1), col(o + 1, 1), col(o + 2, 1), col(o + 3, 1),
                                         col(o, 2), col(o + 1, 2), col(o + 2, 2), col(o + 3, 2),
                                         col(o, 3), col(o + 1, 3), col(o + 2, 3), col(o + 3, 3));
        pulsesA = four(0);
        pulsesB = four(4);
    }

    function roll() {
        seed = Math.random() * 1000;
        net = null;
        advance();
    }
    // ---- End of Scene.qml's code.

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

    // Scene.qml's InstanceLists: the blocks along a pipe, those by the ship
    // drawn finely and those with small pipes on them, the rows of fittings,
    // a pipe's two ends, and one.
    const count = (n) => [...Array(n).keys()];
    const grid = upload(gridMesh());
    const liningBase = upload(liningMesh(false, [0, 3]), count(blocksPerPipe));
    const liningSmall = upload(liningMesh(false, [1, 2]), count(blocksPerPipe));
    const fineBase = upload(liningMesh(true, [0, 3]), count(2));
    const fineSmall = upload(liningMesh(true, [1, 2]), count(2));
    const riders = upload(ridersMesh(), count(3));
    const cityGeometry = upload(cityMesh(), count(blocksPerPipe));
    const traffic = upload(trafficMesh(), count(1));
    const wallFittingsRow = upload(fittingsMesh(0, wallFittings), count(nearWallFittings));
    const roofFittingsRow = upload(fittingsMesh(wallFittings, cityFittings - wallFittings), count(nearFittings));
    const station = upload(stationMesh(), count(2));
    const collar = upload(collarMesh(), count(1));
    const planetGeometry = upload(planetMesh());
    Object.entries({ grid, liningBase, liningSmall, fineBase, fineSmall, riders, cityGeometry, traffic, wallFittingsRow,
                     roofFittingsRow, station, collar, planetGeometry })
        .forEach(([name, m]) => { m.name = name; });
    const profile = { frames: 0, ms: {} };
    // Waiting for the GPU: reading back a pixel (from a framebuffer of its
    // own, as the layer's has samples) waits for all that came before.
    let syncFbo = null;
    const pixel = new Uint8Array(4);
    function sync() {
        if (!syncFbo) {
            syncFbo = gl.createFramebuffer();
            const t = gl.createTexture();
            gl.bindTexture(gl.TEXTURE_2D, t);
            gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, 1, 1);
            gl.bindFramebuffer(gl.FRAMEBUFFER, syncFbo);
            gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
        }
        const was = gl.getParameter(gl.FRAMEBUFFER_BINDING);
        gl.bindFramebuffer(gl.FRAMEBUFFER, syncFbo);
        gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
        gl.bindFramebuffer(gl.FRAMEBUFFER, was);
    }
    const timed = (key, f) => {
        if (PROFILE === null) return f();
        sync();
        const t0 = performance.now();
        f();
        sync();
        profile.ms[key] = (profile.ms[key] || 0) + performance.now() - t0;
    };
    function reportProfile() {
        if (PROFILE === null) return;
        profile.frames++;
        if (profile.frames % 10) return;
        const rows = {};
        let total = 0;
        for (const [k, v] of Object.entries(profile.ms)) total += v;
        for (const [k, v] of Object.entries(profile.ms).sort((x, y) => y[1] - x[1]))
            rows[k] = { "ms/frame": +(v / profile.frames).toFixed(2), share: `${(100 * v / total).toFixed(1)}%` };
        window.cablesProfile = { frames: profile.frames, biome: net && net.current.biome ? net.current.biome.name : "space", rows };
        console.table(rows);
    }

    // The three materials (wall, pipes, space) and the effect, rebuilt when a
    // file changes; a bad one keeps the last good one and shows its error.
    const sources = {};
    const programs = { wall: null, pipes: null, space: null, effect: null, cockpit: null };

    function material(kind) {
        const v = `${kind}.vert`, f = `${kind}.frag`;
        try {
            const vs = ctx.compile(gl.VERTEX_SHADER, vertexPrelude(kind) + sources[v] + VERTEX_MAIN, `cables/${v}`);
            let fs;
            try {
                fs = ctx.compile(gl.FRAGMENT_SHADER, fragmentPrelude(kind) + sources[f], `cables/${f}`);
            } catch (e) { gl.deleteShader(vs); throw e; }
            const names = [...UNIFORMS[kind].map(([n]) => n), "qt_modelMatrix", "qt_mvp", "qt_cameraPosition", "qt_cameraDirection"];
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
    ]).then(() => { material("wall"); material("pipes"); material("space"); effect(); });

    // The layer: the view drawn with MSAA, resolved into a texture with
    // mipmaps (layer.mipmap, for the glow), the cockpit drawn on top.
    // In half floats where the browser can draw into them (as Qt's, see
    // Scene.qml): the lights go past white, for the glow. Else in bytes.
    const halfFloat = !!(gl.getExtension("EXT_color_buffer_float") || gl.getExtension("EXT_color_buffer_half_float"));
    const format = halfFloat ? gl.RGBA16F : gl.RGBA8;
    const samples = Math.min(4, halfFloat ? Math.max(0, ...gl.getInternalformatParameter(gl.RENDERBUFFER, gl.RGBA16F, gl.SAMPLES))
                                      : gl.getParameter(gl.MAX_SAMPLES));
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
        gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, format, w, h);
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
        gl.texStorage2D(gl.TEXTURE_2D, levels, format, w, h);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        layer.resolve = gl.createFramebuffer();
        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.resolve);
        gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, layer.tex, 0);
    }

    // ------------------------------------------------------------ drawing
    function setMaterial(p, kind, u) {
        for (const [n, t] of UNIFORMS[kind]) ctx.setUniform(t, p.loc[n], u[n]);
    }

    // n: how many of its instances (instanceCountOverride), if not all.
    function drawMesh(m, n) {
        gl.bindVertexArray(m.vao);
        if (m.instances) gl.drawElementsInstanced(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0, n === undefined ? m.instances : n);
        else gl.drawElements(gl.TRIANGLES, m.count, gl.UNSIGNED_INT, 0);
    }

    // The planet by the ship (Scene.qml's planetBall): where its middle is,
    // and its radius; all 0 if there's none.
    function planetBall() {
        if (!planet) return [0, 0, 0, 0];
        return [...local(planet.centre), planetRadius];
    }

    // A biome's light at its openings, linear.
    function mouthTint(i) {
        const hex = i < biomes.length ? biomes[i].mouth : "#000000";
        return [1, 3, 5].map((k) => Math.pow(parseInt(hex.slice(k, k + 2), 16) / 255, 2.2));
    }

    // Shared by every material: Scene.qml's bindings to the View3D.
    function common() {
        return {
            tubeRadius, hubRadius, leadLen: lead,
            flow: (flowSpeed * time) % wrapLength,
            trafficFlow: (0.5 * time) % wrapLength,
            fogDensity, fogColor, fogStart, fogRange, fogLight, fogWisps, fogNear, fogGlowNear, fogGlowFar,
            darkNear, darkFar, nearSurfaces, nearLights, brightLights, crush, pulsesA, pulsesB,
            grimeBump, grimeAmount, cityLight,
            fogTime: time, planet: planetBall(), fogOrigin: origin, intro,
        };
    }

    // A pipe's own values; with what's by the ship, for the pipes.
    function tubeValues(t, near) {
        return {
            isHub: 0, hubSeed: 0, tubeLen: t.len, leadA: t.leadA, leadB: t.leadB, bezLen: t.bezLen,
            b0: t.u.b0, b1: t.u.b1, b2: t.u.b2, b3: t.u.b3, d0: t.u.d0, d1: t.u.d1,
            refUp: t.u.refUp, endPos: t.u.endPos, sOffset: t.sOffset,
            hubA: t.u.hubA, armA0: t.u.armsA[0], armA1: t.u.armsA[1], armA2: t.u.armsA[2],
            armA3: t.u.armsA[3], armA4: t.u.armsA[4], ownArmA: t.startArm,
            hubB: t.u.hubB, armB0: t.u.armsB[0], armB1: t.u.armsB[1], armB2: t.u.armsB[2],
            armB3: t.u.armsB[3], armB4: t.u.armsB[4], ownArmB: 0,
            nearFirst: near.nearFirst, fineFirst: near.fineFirst, blockFirst: near.blockFirst,
            hasEnergy: t.biome.energy ? 1 : 0, hasCity: t.biome.city ? 1 : 0,
            opens: t.u.opens, pipeLight: t.biome.pipeLight,
            traffic: tubeTraffic[tubes.indexOf(t)] || [1, 1, 0, 0],
            trafficUp: tubeTrafficUp[tubes.indexOf(t)] || [0, 1, 0],
        };
    }

    const NO_ARM = [0, 0, 1, 0];
    function hubValues(h, wall, near) {
        return {
            isHub: 1, hubSeed: wall ? 0 : h.seed, tubeLen: wall ? 1 : Math.PI * hubRadius,
            leadA: 0, leadB: 0, bezLen: 1,
            b0: [0, 0, 0], b1: [0, 0, 0], b2: [0, 0, 0], b3: [0, 0, 1], d0: [0, 0, 1], d1: [0, 0, 1],
            refUp: [0, 1, 0], endPos: [0, 0, 1], sOffset: 0,
            hubA: [0, 0, 0, 1], armA0: h.u.arms[0], armA1: h.u.arms[1], armA2: h.u.arms[2],
            armA3: h.u.arms[3], armA4: h.u.arms[4], ownArmA: -1,
            hubB: [0, 0, 0, 0], armB0: NO_ARM, armB1: NO_ARM, armB2: NO_ARM, armB3: NO_ARM,
            armB4: NO_ARM, ownArmB: -1,
            nearFirst: near.nearFirst, fineFirst: near.fineFirst, blockFirst: near.blockFirst,
            hasEnergy: h.biome.energy ? 1 : 0, hasCity: h.biome.city ? 1 : 0,
            opens: [0, 0], pipeLight: h.biome.pipeLight,
            traffic: [1, 1, 0, 0], trafficUp: [0, 1, 0],
        };
    }

    // The sky's and the planet's.
    function spaceValues(isSky) {
        const at = planet || { seed: 0, top: [0, 1, 0], east: [1, 0, 0], mouths: Array(12).fill([0, 1, 0, -1]) };
        const u = {
            isSky, planetRadius, planetSeed: at.seed, top: at.top, east: perpTo(at.east, at.top),
            openReal, mouthLight, starLight,
        };
        for (let i = 0; i < 12; i++) u[`mouth${i}`] = at.mouths[i];
        for (let i = 0; i < 4; i++) u[`tint${i}`] = mouthTint(i);
        return u;
    }

    // The cockpit's place (Scene.qml's root bindings), in CSS pixels.
    function cockpitLayout(W, H) {
        const imageScale = Math.max(W * cockpitZoom / cockpit.w, H * cockpitZoom / cockpit.h);
        const top = ((1 - cockpitZoom) / 2 + drop) * H;
        const windowY = top + windowCentre * cockpit.h * imageScale;
        return { imageScale, top, windowY };
    }

    let warming = 3;
    function render() {
        const W = ctx.width(), H = ctx.height(), dpr = ctx.dpr();
        const fw = gl.drawingBufferWidth, fh = gl.drawingBufferHeight;
        const { wall, pipes, space } = programs;
        if (!wall || !pipes || !space || !programs.effect) return;
        sizeLayer(fw, fh);

        // The view: taller than the screen, centred on the windscreen.
        const cl = cockpitLayout(W, H);
        const viewH = 2 * Math.max(H - cl.windowY, cl.windowY);
        const viewY = cl.windowY - viewH / 2;
        const fov = 2 * Math.atan(Math.tan(viewAngle * Math.PI / 360) * viewH / Math.max(1, H));
        // Upside down, so the layer's top row comes first (as Qt's).
        const proj = perspective(fov, W / viewH, 0.05, planet ? 450 : 80);
        for (const i of [1, 5, 9, 13]) proj[i] = -proj[i];
        const vp = multiply(proj, viewMatrix(camPos, camBasis.right, camBasis.up, camBasis.forward));

        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.msaa);
        gl.viewport(0, 0, fw, fh);
        gl.clearColor(0, 0, 0, 1);
        gl.clearDepth(1);
        gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
        if (PROFILE === "vertex") gl.viewport(0, 0, 2, 2);
        else gl.viewport(0, Math.round(viewY * dpr), fw, Math.round(viewH * dpr));
        gl.enable(gl.DEPTH_TEST);
        gl.depthFunc(gl.LESS);
        gl.disable(gl.CULL_FACE);
        gl.disable(gl.BLEND);

        const shared = common();
        // n: how many of the mesh's instances (as instanceCountOverride).
        const draw = (kind, u, mesh, at, n) => {
            if (SKIP.has(mesh.name)) return;
            const p = programs[kind];
            gl.useProgram(p.prog);
            setMaterial(p, kind, shared);
            setMaterial(p, kind, u);
            const model = translation(at);
            gl.uniformMatrix4fv(p.loc.qt_modelMatrix, false, model);
            gl.uniformMatrix4fv(p.loc.qt_mvp, false, multiply(vp, model));
            gl.uniform3fv(p.loc.qt_cameraPosition, camPos);
            gl.uniform3fv(p.loc.qt_cameraDirection, camBasis.forward);
            timed(`${kind} ${mesh.name}`, () => drawMesh(mesh, n));
        };

        // Out in space: the planet, and the sky round the ship (and for the
        // first few frames, though there's none, to nothing: Scene.qml's
        // warming).
        if (planet || warming > 0) {
            if (!planet) warming--;
            const ball = planetBall();
            draw("space", spaceValues(0), planetGeometry, ball.slice(0, 3));
            draw("space", spaceValues(1), grid, camPos);
        }

        // The pipes (Scene.qml's tube Model and what's in it).
        for (const t of tubes.slice(0, tubeSlots)) {
            const blockShift = t.sOffset - Math.floor(t.sOffset / (8 * lotLength)) * 8 * lotLength;
            const shipIn = shipAt - t.start;
            const nearFirst = Math.max(0, Math.floor((shipIn - 0.6 + blockShift) / lotLength));
            const inView = shipIn > -32 && shipIn < (t.endKind === 0 ? 4 : t.len + 1);
            const near = inView && shipIn > -14;
            const fineFirst = inView && !LOW && shipIn > -7.5 ? Math.floor(nearFirst / 8) : -100;
            // Its blocks drawn: those from a little behind the ship to
            // past what pipes.vert draws.
            const firstBlock = Math.floor(t.sOffset / blockLength);
            const blockFirst = Math.max(0, Math.floor((Math.max(0, shipIn - 5) + t.sOffset) / blockLength) - firstBlock);
            const blockLast = Math.min(blocksPerPipe - 1, Math.floor((Math.min(t.len, shipIn + 37) + t.sOffset) / blockLength) - firstBlock);
            const blocks = Math.max(0, blockLast - blockFirst + 1);
            if (!(t.endKind !== 0 || shipIn < 8)) continue;
            const city = t.biome.city;
            const at = local(t.p0), u = tubeValues(t, { nearFirst, fineFirst, blockFirst });
            draw("wall", u, grid, at);
            if (inView && blocks > 0) draw("pipes", u, liningBase, at, blocks);
            if (inView && blocks > 0 && !city) draw("pipes", u, liningSmall, at, blocks);
            if (fineFirst >= 0) draw("pipes", u, fineBase, at);
            if (fineFirst >= 0 && !city) draw("pipes", u, fineSmall, at);
            if (fineFirst >= 0 && !city) draw("pipes", u, riders, at);
            if (city && shipIn > -32 && shipIn < (t.endKind === 0 ? 4 : t.len + 5)) draw("pipes", u, traffic, at);
            if (inView && blocks > 0 && city) draw("pipes", u, cityGeometry, at, blocks);
            if (near && city) draw("pipes", u, wallFittingsRow, at);
            if (near && city) draw("pipes", u, roofFittingsRow, at);
            if (inView && t.biome.energy) draw("pipes", u, station, at);
        }

        // The junctions (their chambers are two blocks long).
        for (const h of hubs.slice(0, hubSlots)) {
            const near = shipAt > h.at - 15 && shipAt < h.at + 4;
            const inView = shipAt > h.at - 34 && shipAt < h.at + 4;
            const where = { nearFirst: 0, fineFirst: inView && !LOW && shipAt > h.at - 8.5 ? 0 : -100, blockFirst: 0 };
            const city = h.biome.city;
            const at = local(h.pos), uw = hubValues(h, true, where), up = hubValues(h, false, where);
            draw("wall", uw, grid, at);
            if (inView) draw("pipes", up, liningBase, at, 2);
            if (inView && !city) draw("pipes", up, liningSmall, at, 2);
            if (where.fineFirst >= 0) draw("pipes", up, fineBase, at);
            if (where.fineFirst >= 0 && !city) draw("pipes", up, fineSmall, at);
            if (where.fineFirst >= 0 && !city) draw("pipes", up, riders, at);
            if (inView && city) draw("pipes", up, cityGeometry, at, 2);
            if (near && city) draw("pipes", up, wallFittingsRow, at);
            if (near && city) draw("pipes", up, roofFittingsRow, at);
            if (inView) draw("pipes", up, collar, at);
        }
        gl.bindVertexArray(null);
        gl.disable(gl.DEPTH_TEST);
        reportProfile();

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
        maxDpr: LOW ? 1.5 : 2,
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
