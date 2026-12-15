// cables: the lining of small pipes on a pipe's wall, as real tubes.
//
// The mesh (Scene.qml's liningBlock) is one block of the wall's length
// BLOCK: for every cell of three layers of cells, two tubes (8 rings long,
// `sides` round), plus six light cables along it, all with no shape: each
// vertex only knows its layer and which of its cell's pipes (NORMAL), its
// cell (UV1: along within the block, round) and where on its tube it is
// (UV0: ring 0..1, round 0..1). Each pipe draws the block blocksPerPipe
// times along itself (INSTANCE_DATA.x: which).
//
// The pattern: each layer is a grid of cells on the wall, along the path
// and round it, a whole number round and a whole number in WRAP along (so
// it closes up where the path's distance wraps; the blocks are laid on
// that same grid, so it carries on from block to block and pipe to pipe).
// The big pipes (layer 0) run straight along, one down each row of cells,
// each its own thickness. In the other two layers each cell joins its four
// sides with two pipes: two 90 degree elbows (tight bends), or a crossing,
// one pipe humping over the other. Each side of a cell gives the pipe
// through it a thickness; a pipe changes thickness with a reducer at its
// elbow (or half way across a crossing). Layers lie on top of each other:
// the big pipes on the wall, the middle ones on those, the small ones on
// top, and the light cables over everything.
//
// Buildings (layer 4) stand up out of it, nearly everywhere: a grid of
// cells, each with a box of a building (and sometimes a narrower tier set
// back on top, and a mast with a blinking light), lit windows on its sides
// (pipes.frag). Every third row round is a street of low buildings, so the
// light cables run down canyons. They stop well short of the middle, where
// the ship flies, and are kept clear of the junctions.
//
// A tube's centre line is worked out in wall coordinates (distance along
// the path, distance round, height off the wall), then bent onto the pipe
// like wall.vert does the wall. Pipes too far off to see are collapsed to
// a point (small ones sooner), and so are blocks off the ends of the pipe;
// pipes.frag trims what hangs over the ends.

VARYING vec3 vLocal;    // model space, for the junction tests
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING float vS;       // distance along this pipe, to trim the ends
VARYING float vFlowS;   // distance along the path (wrapped), for the pulses
VARYING float vTone;    // the pipe's shade, 0..1
VARYING float vLayer;
VARYING float vHeight;  // off the wall (low down is shut in)
VARYING vec3 vFace;     // a building's side: across it, height (world units); and 1 on its roof
VARYING vec3 vBox;      // its top height, which building (0..1), and its mast's blink phase + 1 (0: no mast)

const float WRAP = 96.0;           // Scene.qml's wrapLength
const float BLOCK = WRAP / 23.0;   // the block's length
const float BEND = 0.2;            // elbows' bend radius, in cells

float hash3(vec3 p)
{
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

vec3 bez(float t)
{
    float m = 1.0 - t;
    return m * m * m * b0 + 3.0 * m * m * t * b1 + 3.0 * m * t * t * b2 + t * t * t * b3;
}

vec3 bezD(float t)
{
    float m = 1.0 - t;
    return 3.0 * m * m * (b1 - b0) + 6.0 * m * t * (b2 - b1) + 3.0 * t * t * (b3 - b2);
}

// The pipe's centre line at distance s (carried on straight past its ends).
void centre(float s, out vec3 C, out vec3 T)
{
    if (s < leadA) {
        C = d0 * s;
        T = d0;
    } else if (s > tubeLen - leadB) {
        C = endPos - d1 * (tubeLen - s);
        T = d1;
    } else {
        float t = clamp((s - leadA) / bezLen, 0.0, 1.0);
        C = bez(t);
        T = normalize(bezD(t));
    }
}

// The elbow from a cell's west side to its north side, in cell units from
// the cell's middle: the point for ring k of 8, its direction, and how far
// along it is (0..1, for the reducer).
void elbow(float k, out vec2 p, out vec2 dir, out float u)
{
    if (k < 0.5) {
        p = vec2(-0.5, 0.0); dir = vec2(1.0, 0.0); u = 0.0;
    } else if (k < 5.5) {
        float th = (k - 1.0) * 0.3926991;           // 0 .. pi/2 over rings 1..5
        p = vec2(-BEND + BEND * sin(th), BEND - BEND * cos(th));
        dir = vec2(cos(th), sin(th));
        u = 0.3 + 0.4 * (k - 1.0) / 4.0;
    } else if (k < 6.5) {
        p = vec2(0.0, (BEND + 0.5) * 0.5); dir = vec2(0.0, 1.0); u = 0.85;
    } else {
        p = vec2(0.0, 0.5); dir = vec2(0.0, 1.0); u = 1.0;
    }
}

void MAIN()
{
    float layer = NORMAL.x;
    float slot = NORMAL.y;
    float ring = UV0.x;
    float phi = UV0.y * 6.2831853;
    float k = floor(ring * 7.0 + 0.5);
    float circ = 6.2831853 * tubeRadius;

    // Where this block starts on the pipe, on the path's grid.
    float b = INSTANCE_DATA.x;
    float firstBlock = floor(sOffset / BLOCK);
    float s0 = (firstBlock + b) * BLOCK - sOffset;
    float blockIndex = firstBlock + b;

    if (layer > 3.5) {
        // A building's box: tier 0 the building, 1 a narrower tier set back
        // on top of it, 2 a mast on that. Corner c of face f (0, 1: its
        // ends along; 2, 3: its sides round; 4: its roof).
        float tier = slot;
        float c = VERTEX.x, f = VERTEX.y;
        float cityAlong = 8.0, cityRound = 18.0;
        vec2 cellSize = vec2(BLOCK / cityAlong, circ / cityRound);
        float i = UV1.y;
        vec3 key = vec3(mod(blockIndex * cityAlong + UV1.x, 23.0 * cityAlong), i, 51.0);
        bool street = abs(mod(i, 3.0) - 1.0) < 0.5;    // under a light cable (at 18/6 = 3 cells' middles)

        float hBase = street ? mix(0.12, 0.26, hash3(key + 1.0))
                             : mix(0.32, 0.5, pow(hash3(key + 1.0), 1.4));
        vec2 foot = 0.5 * cellSize * vec2(mix(0.6, 0.9, hash3(key + 2.0)), mix(0.6, 0.9, hash3(key + 3.0)));
        vec2 mid = (vec2(UV1.x, i) + 0.5) * cellSize
                 + (vec2(hash3(key + 4.0), hash3(key + 5.0)) - 0.5) * (cellSize - 2.0 * foot);
        bool hasSetback = !street && hash3(key + 6.0) < 0.55;
        float hSet = hBase + mix(0.03, 0.08, hash3(key + 7.0));
        vec2 footSet = foot * mix(0.45, 0.75, hash3(key + 8.0));
        float hTop = hasSetback ? hSet : hBase;
        bool hasMast = !street && hash3(key + 9.0) < 0.3;
        float hMast = hTop + mix(0.04, 0.09, hash3(key + 10.0));

        float h0 = 0.0, h1 = hBase;
        vec2 hw = foot;
        bool exists = hash3(key) > 0.06;
        if (tier > 1.5) {
            h0 = hTop; h1 = hMast; hw = vec2(0.009);
            exists = exists && hasMast;
        } else if (tier > 0.5) {
            h0 = hBase; h1 = hSet; hw = footSet;
            exists = exists && hasSetback;
        }

        float t = mod(c, 2.0) * 2.0 - 1.0;
        float up = c > 1.5 ? 1.0 : 0.0;
        vec3 q;     // along -1..1, round -1..1, up 0..1
        vec3 nq;    // the face's normal: along, round, up
        if (f < 0.5)      { q = vec3(-1.0, t, up); nq = vec3(-1.0, 0.0, 0.0); }
        else if (f < 1.5) { q = vec3(1.0, t, up);  nq = vec3(1.0, 0.0, 0.0); }
        else if (f < 2.5) { q = vec3(t, -1.0, up); nq = vec3(0.0, -1.0, 0.0); }
        else if (f < 3.5) { q = vec3(t, 1.0, up);  nq = vec3(0.0, 1.0, 0.0); }
        else              { q = vec3(t, up * 2.0 - 1.0, 1.0); nq = vec3(0.0, 0.0, 1.0); }

        float h = mix(h0, h1, q.z);
        float s = s0 + mid.x + q.x * hw.x;
        // Round, the walls lean in a little less than the pipe's own
        // curve would make them: nearer boxes.
        float a = mid.y / tubeRadius + q.y * hw.y / (tubeRadius - 0.4 * h);

        vec3 C, T;
        centre(s, C, T);
        vec3 N = normalize(refUp - dot(refUp, T) * T);
        vec3 B = cross(T, N);
        vec3 radial = cos(a) * N + sin(a) * B;
        vec3 roundDir = -sin(a) * N + cos(a) * B;
        vec3 pos = C + (tubeRadius - h) * radial;

        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = nq.x * T + nq.y * roundDir - nq.z * radial;
        vS = s;
        vFlowS = s + sOffset;
        vTone = hash3(key + 11.0);
        vLayer = 4.0;
        vHeight = h;
        vFace = vec3(f < 1.5 ? q.y * hw.y : q.x * hw.x, h, f > 3.5 ? 1.0 : 0.0);
        vBox = vec3(h1, hash3(key + 12.0), tier > 1.5 ? 1.0 + hash3(key + 13.0) : 0.0);

        // Not here, off the pipe, by a junction, or too far off to see.
        float sAt = s0 + mid.x;
        vec3 Cc, Tc;
        centre(clamp(sAt, 0.0, tubeLen), Cc, Tc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(Cc, 1.0)).xyz - CAMERA_POSITION);
        float clear = hubRadius + 0.2;
        bool gone = !exists || sAt < 0.2 || sAt > tubeLen - 0.2
                 || (hubA.w > 0.5 && sAt < clear) || (hubB.w > 0.5 && sAt > tubeLen - clear)
                 || camDist > 30.0;
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    vec2 P;          // centre line point: along from the block start, round (world units)
    vec2 dir;        // its direction, in the same units
    float r;         // tube radius
    float hc;        // centre height off the wall
    float tone = 0.5;
    float far;       // collapse beyond this distance
    float sCentre;   // the pipe's middle, along, for that

    if (layer > 2.5) {
        // A light cable, straight along over everything.
        P = vec2(ring * BLOCK, (UV1.y + 0.5) * circ / 6.0);
        dir = vec2(1.0, 0.0);
        r = 0.016;
        hc = 0.36;
        tone = (UV1.y + 0.5) / 6.0;      // pipes.frag reads which cable from this
        far = 32.0;
        sCentre = s0 + 0.5 * BLOCK;
    } else {
        float around = layer < 0.5 ? 6.0 : (layer < 1.5 ? 12.0 : 24.0);
        float perBlock = layer < 0.5 ? 4.0 : (layer < 1.5 ? 8.0 : 16.0);
        float rMin = layer < 0.5 ? 0.10 : (layer < 1.5 ? 0.045 : 0.02);
        float rMax = layer < 0.5 ? 0.18 : (layer < 1.5 ? 0.09 : 0.042);
        float base = layer < 0.5 ? 0.0 : (layer < 1.5 ? 0.13 : 0.22);
        far = layer < 0.5 ? 32.0 : (layer < 1.5 ? 20.0 : 13.0);
        float id = layer + 1.0;

        vec2 cellSize = vec2(BLOCK / perBlock, circ / around);
        float count = 23.0 * perBlock;
        float j = mod(blockIndex * perBlock + UV1.x, count);
        float i = UV1.y;
        float j1 = mod(j + 1.0, count);
        float i1 = mod(i + 1.0, around);

        // Thickness through each side (shared with the next cell).
        float rW = mix(rMin, rMax, hash3(vec3(j, i, id + 0.1)));
        float rE = mix(rMin, rMax, hash3(vec3(j1, i, id + 0.1)));
        float rS = mix(rMin, rMax, hash3(vec3(j, i, id + 0.6)));
        float rN = mix(rMin, rMax, hash3(vec3(j, i1, id + 0.6)));
        float kind = hash3(vec3(j, i, id + 0.35));
        tone = hash3(vec3(j, i, id + 0.8 + slot * 0.13));

        vec2 p;
        float u, rA, rB, lift = 0.0;
        if (layer < 0.5) {
            // A big pipe: straight along its row, one thickness all the way.
            u = ring;
            p = vec2(u - 0.5, 0.0);
            dir = vec2(1.0, 0.0);
            rA = rB = mix(rMin, rMax, hash3(vec3(i, 0.0, id + 0.1)));
        } else if (kind < 0.3) {
            // A crossing: straight across, one humping over the other.
            bool weOver = hash3(vec3(j, i, id + 0.95)) < 0.5;
            u = ring;
            float hump = smoothstep(0.08, 0.38, u) * smoothstep(0.92, 0.62, u);
            if (slot < 0.5) {
                p = vec2(u - 0.5, 0.0); dir = vec2(1.0, 0.0); rA = rW; rB = rE;
                if (weOver) lift = 2.1 * mix(rS, rN, 0.5) * hump;
            } else {
                p = vec2(0.0, u - 0.5); dir = vec2(0.0, 1.0); rA = rS; rB = rN;
                if (!weOver) lift = 2.1 * mix(rW, rE, 0.5) * hump;
            }
        } else {
            // Two elbows: west-north and east-south, or west-south and
            // east-north. Each is the west-north one mirrored.
            elbow(k, p, dir, u);
            vec2 m;
            if (kind < 0.65) {
                if (slot < 0.5) { m = vec2(1.0, 1.0); rA = rW; rB = rN; }
                else { m = vec2(-1.0, -1.0); rA = rE; rB = rS; }
            } else {
                if (slot < 0.5) { m = vec2(1.0, -1.0); rA = rW; rB = rS; }
                else { m = vec2(-1.0, 1.0); rA = rE; rB = rN; }
            }
            p *= m;
            dir *= m;
        }
        r = mix(rA, rB, smoothstep(0.4, 0.6, u));
        hc = base + r + lift;
        P = vec2((UV1.x + 0.5 + p.x) * cellSize.x, (i + 0.5 + p.y) * cellSize.y);
        dir = normalize(dir * cellSize);
        sCentre = s0 + (UV1.x + 0.5) * cellSize.x;
    }

    // The ring round the centre line: sideways on the wall, and up off it.
    vec2 side = vec2(-dir.y, dir.x);
    vec2 off = side * (r * cos(phi));
    float h = hc + r * sin(phi);
    float s = s0 + P.x + off.x;
    float a = (P.y + off.y) / tubeRadius;

    // Bent onto the pipe.
    vec3 C, T;
    centre(s, C, T);
    vec3 N = normalize(refUp - dot(refUp, T) * T);
    vec3 B = cross(T, N);
    vec3 radial = cos(a) * N + sin(a) * B;
    vec3 roundDir = -sin(a) * N + cos(a) * B;
    vec3 pos = C + (tubeRadius - h) * radial;
    vec3 n = cos(phi) * (side.x * T + side.y * roundDir) - sin(phi) * radial;

    vLocal = pos;
    vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
    vNormal = n;
    vS = s;
    vFlowS = s + sOffset;
    vTone = tone;
    vLayer = layer;
    vHeight = h;
    vFace = vec3(0.0);
    vBox = vec3(0.0);

    // Off the pipe's ends, or too far off to see: collapse to a point.
    vec3 Cc, Tc;
    centre(clamp(sCentre, 0.0, tubeLen), Cc, Tc);
    float camDist = length((INSTANCE_MODEL_MATRIX * vec4(Cc, 1.0)).xyz - CAMERA_POSITION);
    bool gone = s0 > tubeLen || s0 + BLOCK < 0.0 || camDist > far;
    POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                    : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
}
