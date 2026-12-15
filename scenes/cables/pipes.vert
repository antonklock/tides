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
// A junction's chamber (isHub = 1) gets the same, on its sphere: there
// "along" runs from the pole where the way in arrives (arm 0) round to the
// far side, and "round" is the angle about that, so the cells close up
// round it. Nothing is put where an arm opens (or by either pole, where the
// cells crowd). Each arm's seam with the sphere is covered by a heavy
// clamped collar (layer 5, one per arm), fitted out (Scene.qml's
// collarBlock): small buildings with masts on its inner band and on its
// slope into the chamber (layer 6), pipes in broken arcs round it, dipping
// into it at their ends, and feeders down its slope into the wall (layer 7).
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
VARYING float vOwn;
VARYING vec4 vPanel;    // a building's face: across, up (or across, across on a roof); its half width (or widths), and its top     // a collar's (or its fittings') arm, cut away in the others; -1 otherwise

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

vec4 armAt(float i)
{
    return i < 0.5 ? armA0 : i < 1.5 ? armA1 : i < 2.5 ? armA2 : i < 3.5 ? armA3 : armA4;
}

// The chamber's frame: its pole (back up the way in) and two directions
// square to it.
void hubFrame(out vec3 P, out vec3 E1, out vec3 E2)
{
    P = armA0.xyz;
    E1 = normalize(cross(P, abs(P.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    E2 = cross(P, E1);
}

// The wall's radius round, and how much a circle round shrinks at s
// (sin of the angle from the pole in a chamber; 1 in a pipe).
float wallRadius() { return isHub > 0.5 ? hubRadius : tubeRadius; }
float roundScale(float s) { return isHub > 0.5 ? max(sin(s / hubRadius), 0.05) : 1.0; }

// The point at s along and angle a round, h off the wall, and the wall's
// frame there: along (T), round (R, angle increasing) and out (O).
vec3 surface(float s, float a, float h, out vec3 T, out vec3 R, out vec3 O)
{
    if (isHub > 0.5) {
        vec3 P, E1, E2;
        hubFrame(P, E1, E2);
        float th = s / hubRadius;
        vec3 ring = cos(a) * E1 + sin(a) * E2;
        O = cos(th) * P + sin(th) * ring;
        T = -sin(th) * P + cos(th) * ring;
        R = -sin(a) * E1 + cos(a) * E2;
        return (hubRadius - h) * O;
    }
    vec3 C;
    centre(s, C, T);
    vec3 N = normalize(refUp - dot(refUp, T) * T);
    vec3 B = cross(T, N);
    O = cos(a) * N + sin(a) * B;
    R = -sin(a) * N + cos(a) * B;
    return C + (tubeRadius - h) * O;
}

// Is direction w (from a chamber's centre) within `deg` degrees of an arm?
bool nearArm(vec3 w, float cosLimit)
{
    return (armA0.w > 0.5 && dot(w, armA0.xyz) > cosLimit)
        || (armA1.w > 0.5 && dot(w, armA1.xyz) > cosLimit)
        || (armA2.w > 0.5 && dot(w, armA2.xyz) > cosLimit)
        || (armA3.w > 0.5 && dot(w, armA3.xyz) > cosLimit)
        || (armA4.w > 0.5 && dot(w, armA4.xyz) > cosLimit);
}

// The collar's profile at ring k of 10: along the arm from the seam (out
// is +), and out from the arm's axis. It starts on the sphere's wall, steps
// in over the seam as a thick band, and ends inside the pipe's wall.
vec2 collarProfile(float k)
{
    if (k < 0.5) return vec2(-0.26, 1.30);
    if (k < 1.5) return vec2(-0.20, 1.10);
    if (k < 2.5) return vec2(-0.16, 0.92);
    if (k < 3.5) return vec2(-0.12, 0.82);
    if (k < 4.5) return vec2(-0.05, 0.79);
    if (k < 5.5) return vec2(0.08, 0.79);
    if (k < 6.5) return vec2(0.15, 0.82);
    if (k < 7.5) return vec2(0.20, 0.90);
    if (k < 8.5) return vec2(0.25, 0.97);
    return vec2(0.40, 1.04);
}

// Arm i's frame: along it, and two directions square to it.
void armFrame(vec3 A, out vec3 E1, out vec3 E2)
{
    E1 = normalize(cross(A, abs(A.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    E2 = cross(A, E1);
}

// Corner c of face f of a box (0, 1: its ends along a; 2, 3: its sides
// along b; 4: its top): where (a, b: -1..1, up: 0..1), and the face's
// normal (a, b, up).
void boxCorner(float c, float f, out vec3 q, out vec3 nq)
{
    float t = mod(c, 2.0) * 2.0 - 1.0;
    float up = c > 1.5 ? 1.0 : 0.0;
    if (f < 0.5)      { q = vec3(-1.0, t, up); nq = vec3(-1.0, 0.0, 0.0); }
    else if (f < 1.5) { q = vec3(1.0, t, up);  nq = vec3(1.0, 0.0, 0.0); }
    else if (f < 2.5) { q = vec3(t, -1.0, up); nq = vec3(0.0, -1.0, 0.0); }
    else if (f < 3.5) { q = vec3(t, 1.0, up);  nq = vec3(0.0, 1.0, 0.0); }
    else              { q = vec3(t, up * 2.0 - 1.0, 1.0); nq = vec3(0.0, 0.0, 1.0); }
}

// A collar pipe's centre line at u (0..1), in the arm's (along, out from
// the axis) and angle round it. Arcs (n < 12) run round the ring on top of
// the clamps, plunging into the band at their ends; feeders run from the
// band down the slope into the chamber's wall.
vec3 collarPipe(float n, float u, float rp, float arm, out float ang)
{
    if (n < 11.5) {
        float x = n < 3.5 ? -0.085 : (n < 7.5 ? -0.02 : 0.045);
        float start = hash3(vec3(n, arm, 61.0)) * 6.2831853;
        float len = mix(0.7, 2.4, hash3(vec3(n, arm, 62.0)));
        float v = clamp((u - 0.1) / 0.8, 0.0, 1.0);
        ang = start + len * v;
        float dip = 0.09 * (smoothstep(0.1, 0.0, u) + smoothstep(0.9, 1.0, u));
        return vec3(x, 0.71 - rp + dip, 0.0);
    }
    ang = hash3(vec3(n, arm, 63.0)) * 6.2831853;
    // Down the slope, standing off it by the pipe's radius (the slope's
    // normal into the chamber is about (-0.98, -0.2)).
    vec2 p;
    if (u < 0.15)      p = mix(vec2(-0.03, 0.80), vec2(-0.03, 0.70 - rp), u / 0.15);
    else if (u < 0.35) p = mix(vec2(-0.03, 0.70 - rp), vec2(-0.13 - rp, 0.80), (u - 0.15) / 0.2);
    else if (u < 0.75) p = mix(vec2(-0.13 - rp, 0.80), vec2(-0.21 - rp, 1.12), (u - 0.35) / 0.4);
    else               p = mix(vec2(-0.21 - rp, 1.12), vec2(-0.33, 1.42), (u - 0.75) / 0.25);
    return vec3(p, 0.0);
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
    float wallR = wallRadius();
    float circ = 6.2831853 * wallR;
    bool hub = isHub > 0.5;
    float wallLen = hub ? 3.14159265 * hubRadius : tubeLen;

    // Where this block starts on the pipe, on the path's grid; in a
    // chamber from its pole, with its own pattern (hubSeed).
    float b = INSTANCE_DATA.x;
    float firstBlock = floor(sOffset / BLOCK);
    float s0 = hub ? b * BLOCK : (firstBlock + b) * BLOCK - sOffset;
    float blockIndex = hub ? hubSeed + b : firstBlock + b;

    if (layer > 5.5) {
        // A collar's fittings, in its arm's frame.
        vec4 arm = armAt(slot);
        vec3 A = arm.xyz, E1, E2;
        armFrame(A, E1, E2);
        float seam = sqrt(hubRadius * hubRadius - tubeRadius * tubeRadius);
        float n = UV1.x;
        vec3 pos, nrm;

        vFace = vec3(0.0);
        vBox = vec3(0.0);
        vPanel = vec4(0.0);
        if (layer < 6.5) {
            // A building: on the inner band (up is in, towards the axis)
            // or on the slope (up is into the chamber).
            float tier = VERTEX.z;
            vec3 key = vec3(n, slot + hubSeed, 71.0);
            float ang = (n + 0.8 * hash3(key + 1.0)) * 6.2831853 / 28.0;
            vec3 out_ = cos(ang) * E1 + sin(ang) * E2;
            vec3 tang = -sin(ang) * E1 + cos(ang) * E2;
            bool onSlope = hash3(key + 2.0) < 0.4;
            vec3 base, up, side;
            float hBase;
            if (onSlope) {
                float v = hash3(key + 3.0);
                vec2 p = mix(vec2(-0.20, 1.10), vec2(-0.16, 0.92), 0.3 + 0.4 * v);
                base = A * (seam + p.x) + out_ * (p.y + 0.02);
                vec2 t = normalize(vec2(0.04, -0.18));
                side = t.x * A + t.y * out_;
                up = -t.y * A + t.x * out_;
                up = -up * sign(dot(up, A));                  // towards the chamber's middle
                hBase = mix(0.05, 0.16, hash3(key + 4.0));
            } else {
                float x = mix(-0.08, 0.04, hash3(key + 3.0));
                base = A * (seam + x) + out_ * 0.74;
                side = A;
                up = -out_;
                hBase = mix(0.03, 0.12, hash3(key + 4.0));
            }
            vec2 foot = vec2(mix(0.025, 0.05, hash3(key + 5.0)), mix(0.02, 0.04, hash3(key + 6.0)));
            bool hasSetback = hash3(key + 7.0) < 0.5;
            float hSet = hBase + mix(0.02, 0.05, hash3(key + 8.0));
            float hTop = hasSetback ? hSet : hBase;
            bool hasMast = hash3(key + 9.0) < 0.5;
            float hMast = hTop + mix(0.05, 0.1, hash3(key + 10.0));
            float h0 = 0.0, h1 = hBase;
            vec2 hw = foot;
            bool exists = true;
            if (tier > 1.5) {
                h0 = hTop; h1 = hMast; hw = vec2(0.006);
                exists = hasMast;
            } else if (tier > 0.5) {
                h0 = hBase; h1 = hSet; hw = foot * mix(0.45, 0.75, hash3(key + 11.0));
                exists = hasSetback;
            }
            vec3 q, nq;
            boxCorner(VERTEX.x, VERTEX.y, q, nq);
            float h = mix(h0, h1, q.z);
            pos = base + q.x * hw.x * tang + q.y * hw.y * side + h * up;
            nrm = nq.x * tang + nq.y * side + nq.z * up;
            vFace = vec3(VERTEX.y < 1.5 ? q.y * hw.y : q.x * hw.x, h, VERTEX.y > 3.5 ? 1.0 : 0.0);
            vPanel = VERTEX.y > 3.5 ? vec4(q.x * hw.x, q.y * hw.y, hw)
                                    : vec4(vFace.x, h - h0, VERTEX.y < 1.5 ? hw.y : hw.x, h1 - h0);
            vBox = vec3(h1, hash3(key + 12.0), tier > 1.5 ? 1.0 + hash3(key + 13.0) : 0.0);
            vTone = hash3(key + 14.0);
            vLayer = 4.0;
            vHeight = 0.3 + h;
            if (!exists) pos = vec3(0.0);
        } else {
            // A pipe: a ring of `sides` round its centre line.
            float rp = mix(0.012, 0.028, hash3(vec3(n, slot + hubSeed, 64.0)));
            float e = 0.02, angC, angP, angN;
            vec3 c = collarPipe(n, ring, rp, slot + hubSeed, angC);
            vec3 cP = collarPipe(n, max(ring - e, 0.0), rp, slot + hubSeed, angP);
            vec3 cN = collarPipe(n, min(ring + e, 1.0), rp, slot + hubSeed, angN);
            vec3 C = A * (seam + c.x) + (cos(angC) * E1 + sin(angC) * E2) * c.y;
            vec3 CP = A * (seam + cP.x) + (cos(angP) * E1 + sin(angP) * E2) * cP.y;
            vec3 CN = A * (seam + cN.x) + (cos(angN) * E1 + sin(angN) * E2) * cN.y;
            vec3 T = normalize(CN - CP);
            vec3 N1 = normalize(cross(T, abs(dot(T, A)) < 0.9 ? A : E1));
            vec3 N2 = cross(T, N1);
            nrm = cos(phi) * N1 + sin(phi) * N2;
            pos = C + rp * nrm;
            vTone = hash3(vec3(n, slot + hubSeed, 65.0));
            vLayer = 1.0;
            vHeight = 0.4;
            vS = ring * (n < 11.5 ? 1.6 : 0.8);
        }

        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = nrm;
        if (layer < 6.5) vS = 0.0;
        vFlowS = 0.0;
        vOwn = slot;
        bool gone = !hub || arm.w < 0.5 || dot(pos, pos) < 1e-6;
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 4.5) {
        // A chamber's collar round arm `slot`'s seam: a lathe of the
        // profile about the arm, clamped (every other few steps round
        // stands a little prouder).
        vec4 arm = armAt(slot);
        float kk = floor(ring * 9.0 + 0.5);
        vec2 pr = collarProfile(kk);
        vec2 dp = collarProfile(min(kk + 1.0, 9.0)) - collarProfile(max(kk - 1.0, 0.0));
        float clamp_ = step(0.5, fract(UV0.y * 16.0));
        if (kk > 0.5 && kk < 8.5) pr.y -= 0.07 * clamp_;   // clamps stand proud of the band
        vec3 A = arm.xyz;
        vec3 E1 = normalize(cross(A, abs(A.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
        vec3 E2 = cross(A, E1);
        vec3 out_ = cos(phi) * E1 + sin(phi) * E2;
        float seam = sqrt(hubRadius * hubRadius - tubeRadius * tubeRadius);
        vec3 pos = A * (seam + pr.x) + out_ * pr.y;

        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = normalize(dp.y * A - dp.x * out_);
        vS = 0.0;
        vFlowS = 0.0;
        vTone = 0.3 + 0.4 * clamp_;
        vLayer = 5.0;
        vHeight = 1.0;
        vFace = vec3(phi * pr.y, pr.x, clamp_);
        vBox = vec3(0.0);
        vOwn = slot;
        vPanel = vec4(0.0);
        bool gone = !hub || b > 0.5 || arm.w < 0.5;
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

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
        // curve would make them: nearer boxes. (In a chamber the cells are
        // narrower towards the poles; the boxes keep their size.)
        float sAt = s0 + mid.x;
        float a = mid.y / wallR + q.y * hw.y / ((wallR - 0.4 * h) * roundScale(sAt));

        vec3 T, roundDir, radial;
        vec3 pos = surface(s, a, h, T, roundDir, radial);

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
        vOwn = -1.0;
        vPanel = f > 3.5 ? vec4(q.x * hw.x, q.y * hw.y, hw)
                         : vec4(vFace.x, h - h0, f < 1.5 ? hw.y : hw.x, h1 - h0);

        // Not here, off the pipe, by a junction (in a chamber: by an arm's
        // opening, or crowded by the far pole), or too far off to see.
        vec3 Tc, Rc, Oc;
        vec3 at = surface(clamp(sAt, 0.0, wallLen), mid.y / wallR, 0.0, Tc, Rc, Oc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(at, 1.0)).xyz - CAMERA_POSITION);
        float clear = hubRadius + 0.2;
        bool gone = !exists || camDist > 30.0;
        if (hub)
            gone = gone || sAt > wallLen || roundScale(sAt) < 0.35 || nearArm(Oc, 0.655);  // 49 degrees
        else
            gone = gone || sAt < 0.2 || sAt > tubeLen - 0.2
                 || (hubA.w > 0.5 && sAt < clear) || (hubB.w > 0.5 && sAt > tubeLen - clear);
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
    float vCentre;   // and round (the same for the whole pipe, so it goes whole)

    if (layer > 2.5) {
        // A light cable, straight along over everything.
        P = vec2(ring * BLOCK, (UV1.y + 0.5) * circ / 6.0);
        dir = vec2(1.0, 0.0);
        r = 0.016;
        hc = 0.36;
        tone = (UV1.y + 0.5) / 6.0;      // pipes.frag reads which cable from this
        far = 32.0;
        sCentre = s0 + 0.5 * BLOCK;
        vCentre = P.y;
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
        vCentre = (i + 0.5) * cellSize.y;
    }

    // The ring round the centre line: sideways on the wall, and up off it.
    vec2 side = vec2(-dir.y, dir.x);
    vec2 off = side * (r * cos(phi));
    float h = hc + r * sin(phi);
    float s = s0 + P.x + off.x;
    float a = P.y / wallR + off.y / ((wallR - h) * roundScale(sCentre));

    // Bent onto the pipe (or the chamber).
    vec3 T, roundDir, radial;
    vec3 pos = surface(s, a, h, T, roundDir, radial);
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
    vOwn = -1.0;
    vPanel = vec4(0.0);

    // Off the pipe's ends, or too far off to see: collapse to a point. A
    // chamber has no light cables, and nothing crowded by its far pole.
    vec3 Tc, Rc, Oc;
    vec3 at = surface(clamp(sCentre, 0.0, wallLen), vCentre / wallR, 0.0, Tc, Rc, Oc);
    float camDist = length((INSTANCE_MODEL_MATRIX * vec4(at, 1.0)).xyz - CAMERA_POSITION);
    bool gone = s0 > wallLen || s0 + BLOCK < 0.0 || camDist > far;
    if (hub) gone = gone || layer > 2.5 || roundScale(sCentre) < 0.5;
    POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                    : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
}
