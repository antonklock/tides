// cables: the lining of small pipes on a pipe's wall, as real tubes.
//
// The mesh (Scene.qml's liningBlock) is one block of the wall's length
// BLOCK: for every cell of three layers of cells, two tubes (so many rings
// long, `sides` round), plus six light cables along it, all with no shape: each
// vertex only knows its layer and which of its cell's pipes (NORMAL), its
// cell (UV1: along within the block, round) and where on its tube it is
// (UV0: ring 0..1, round 0..1). Each pipe draws the block blocksPerPipe
// times along itself (INSTANCE_DATA.x: which, from blockFirst; Scene.qml
// draws only those it needs). By the ship a finer mesh of
// the same takes its place, and without a city small pipes ride on the
// bigger ones (Scene.qml's ridersBlock).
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
// Near the ship the buildings are fitted out (layer 12, Scene.qml's
// fittingsRow): bays, plant, pipes, walkways and railings break up their
// walls, and their roofs carry plant and antennas, the tallest of them held
// up by cables or standing on a lattice tower.
//
// A city's pipes have traffic (layer 20, Scene.qml's trafficBlock): small
// flying cars and trucks in lanes round the middle, and some hopping from
// roof to roof (see traffic).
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
VARYING float vOwn;     // a collar's (or its fittings') arm, cut away in the others; -1 otherwise
VARYING vec4 vPanel;    // a box's face: across, up (or across, across on a roof); its half width (or widths), and its top
VARYING vec2 vKind;     // the city: what kind of thing (K_), and which part (box 0-4, 5 the lathe)

const float WRAP = 96.0;           // Scene.qml's wrapLength
const float BLOCK = WRAP / 23.0;   // the block's length
const float SUPPORTS = 3.0;        // a light cable's supports to a block (as Scene.qml's lining mesh)
const float BEND = 0.3;            // elbows' bend radius, in cells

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

// ---- The city.
const float CITY_ALONG = 8.0, CITY_ROUND = 18.0;
const float K_NONE = 0.0, K_TOWER = 1.0, K_RUNWAY = 2.0, K_CHIMNEY = 3.0, K_PYRAMID = 4.0,
            K_SHAFT = 5.0, K_STATION = 6.0, K_TANK = 7.0, K_BRIDGE = 8.0, K_LOW = 9.0;

// Smooth noise over the lots, closing up round (and along the wrap).
float cityNoise(vec2 p, vec2 period)
{
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash3(vec3(mod(i, period), 81.0));
    float b = hash3(vec3(mod(i + vec2(1.0, 0.0), period), 81.0));
    float c = hash3(vec3(mod(i + vec2(0.0, 1.0), period), 81.0));
    float d = hash3(vec3(mod(i + vec2(1.0, 1.0), period), 81.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// How built up the city is about a lot (0..1): clusters, big and small.
float cluster(vec2 cell)
{
    return cityNoise(vec2(cell.x / 4.0, cell.y / 3.0), vec2(46.0, 6.0)) * 0.7
         + cityNoise(vec2(cell.x / 1.6, cell.y / 1.5), vec2(115.0, 12.0)) * 0.3;
}

// Does a big building start on this lot (taking the next one along too)?
bool bigAt(vec2 cell)
{
    bool street = abs(mod(cell.y, 3.0) - 1.0) < 0.5;
    return !street && mod(cell.x, 2.0) < 0.5 && cluster(cell) > 0.56 && hash3(vec3(cell, 54.0)) < 0.45;
}

// What stands on a lot: its kind (K_), a tower's height, the cluster value
// there, and whether it's a big building (two lots along). Every third row
// round is a street under a light cable: stations, bridges, low buildings.
// Elsewhere the denser the cluster, the taller and more crowded; the
// sparse parts get runways, shafts, pyramids and the odd tank.
float plan(vec2 cell, out float height, out float cl, out bool big)
{
    height = 0.0;
    big = false;
    cl = cluster(cell);
    float r = hash3(vec3(cell, 52.0));
    bool street = abs(mod(cell.y, 3.0) - 1.0) < 0.5;
    if (street) {
        if (isHub < 0.5 && r < 0.2) return K_STATION;
        if (r < 0.42) return K_BRIDGE;
        if (r < 0.85) { height = mix(0.12, 0.24, hash3(vec3(cell, 53.0))); return K_LOW; }
        return K_NONE;
    }
    if (mod(cell.x, 2.0) > 0.5 && bigAt(cell - vec2(1.0, 0.0))) return K_NONE;   // the big one's other half
    big = bigAt(cell);
    float kind;
    if (big || cl > 0.55)
        kind = r < 0.76 || big ? K_TOWER : r < 0.84 ? K_CHIMNEY : r < 0.9 ? K_TANK : r < 0.95 ? K_PYRAMID : K_SHAFT;
    else if (cl > 0.32)
        kind = r < 0.45 ? K_TOWER : r < 0.57 ? K_RUNWAY : r < 0.67 ? K_CHIMNEY : r < 0.77 ? K_PYRAMID
             : r < 0.87 ? K_SHAFT : r < 0.95 ? K_TANK : K_NONE;
    else
        kind = r < 0.25 ? K_TOWER : r < 0.5 ? K_RUNWAY : r < 0.7 ? K_SHAFT : r < 0.82 ? K_PYRAMID
             : r < 0.9 ? K_TANK : K_NONE;
    if (kind == K_TOWER) {
        float v = hash3(vec3(cell, 55.0));
        height = cl > 0.55 ? mix(0.38, 0.52, v) : cl > 0.32 ? mix(0.3, 0.44, v) : mix(0.22, 0.34, v);
        if (big) height = min(height + 0.04, 0.54);
    }
    return kind;
}

// A tower's (or low building's) shape on its lot, from its key: its middle
// and half sizes, and those and the top of the tier set back on it.
void towerShape(vec3 key, float kind, bool big, float height, vec2 cellSize,
                out vec2 at, out vec2 foot, out bool setback, out vec2 footSet, out float hSet)
{
    vec2 room = cellSize * vec2(big ? 2.0 : 1.0, 1.0);
    foot = 0.5 * room * vec2(mix(0.62, 0.9, hash3(key + 3.0)), mix(0.6, 0.88, hash3(key + 4.0)));
    if (kind == K_LOW) foot *= 0.75;
    at = (vec2(hash3(key + 5.0), hash3(key + 6.0)) - 0.5) * (room - 2.0 * foot)
       + vec2(big ? 0.5 * cellSize.x : 0.0, 0.0);
    setback = kind == K_TOWER && hash3(key + 7.0) < 0.6;
    hSet = height + mix(0.03, 0.08, hash3(key + 8.0));
    footSet = foot * mix(0.45, 0.75, hash3(key + 9.0));
}

// A point d out from face f of a building (0, 1: its ends along; 2, 3: its
// sides), u across.
vec2 onFace(float f, float u, float d, vec2 foot)
{
    return f < 0.5 ? vec2(-foot.x - d, u) : f < 1.5 ? vec2(foot.x + d, u)
         : f < 2.5 ? vec2(u, -foot.y - d) : vec2(u, foot.y + d);
}

// The fittings (layer 12): what they are to pipes.frag.
const float F_NONE = -1.0, F_BOX = 0.0, F_BAR = 1.0, F_RAIL = 2.0, F_LATTICE = 3.0, F_LAMP = 4.0;

// A lathe's profile at ring k of 10: (h, r). P: R, H, base, variant.
vec2 latheProfile(float shape, float k, vec4 P)
{
    float R = P.x, H = P.y, b = P.z;
    if (shape == K_CHIMNEY) {       // a stack with a collar at its foot and a hollow top
        if (k < 0.5) return vec2(0.0, 1.5 * R);
        if (k < 1.5) return vec2(0.07, 1.5 * R);
        if (k < 2.5) return vec2(0.08, 1.05 * R);
        if (k < 3.5) return vec2(H - 0.03, R);
        if (k < 4.5) return vec2(H - 0.03, 1.25 * R);
        if (k < 5.5) return vec2(H, 1.25 * R);
        if (k < 6.5) return vec2(H, 0.8 * R);
        if (k < 7.5) return vec2(H - 0.04, 0.8 * R);
        if (k < 8.5) return vec2(H - 0.06, 0.4 * R);
        return vec2(H - 0.06, 0.0);
    }
    if (shape == K_PYRAMID) {       // smooth, or stepped (P.w)
        if (P.w > 0.5) {
            float d = (H - b) / 4.4;
            if (k < 0.5) return vec2(b, R);
            if (k < 1.5) return vec2(b + d, R);
            if (k < 2.5) return vec2(b + d, 0.78 * R);
            if (k < 3.5) return vec2(b + 2.0 * d, 0.78 * R);
            if (k < 4.5) return vec2(b + 2.0 * d, 0.56 * R);
            if (k < 5.5) return vec2(b + 3.0 * d, 0.56 * R);
            if (k < 6.5) return vec2(b + 3.0 * d, 0.34 * R);
            if (k < 7.5) return vec2(b + 4.0 * d, 0.34 * R);
            if (k < 8.5) return vec2(b + 4.0 * d, 0.14 * R);
            return vec2(H, 0.0);
        }
        if (k < 0.5) return vec2(b, R);
        if (k < 1.5) return vec2(b + 0.012, R);
        if (k < 2.5) return vec2(b + 0.012, 0.96 * R);
        if (k < 8.5) { float t = (k - 2.0) / 6.5; return vec2(mix(b + 0.012, H, t), mix(0.96 * R, 0.05 * R, t)); }
        return vec2(H + 0.006, 0.0);
    }
    if (shape == K_SHAFT) {         // a rim round a hole down to the wall
        if (k < 0.5) return vec2(0.0, R + 0.025);
        if (k < 1.5) return vec2(H, R + 0.025);
        if (k < 2.5) return vec2(H + 0.006, R + 0.012);
        if (k < 3.5) return vec2(H, R);
        if (k < 4.5) return vec2(H * 0.75, R);
        if (k < 5.5) return vec2(H * 0.5, R);
        if (k < 6.5) return vec2(H * 0.25, R);
        if (k < 7.5) return vec2(0.0, R);
        if (k < 8.5) return vec2(0.0, 0.5 * R);
        return vec2(0.0, 0.0);
    }
    if (shape == K_TANK) {          // a drum with a band, under a dome
        if (k < 0.5) return vec2(b, 1.05 * R);
        if (k < 1.5) return vec2(b + 0.01, 1.05 * R);
        if (k < 2.5) return vec2(b + 0.01, R);
        if (k < 3.5) return vec2(b + H * 0.5, R);
        if (k < 4.5) return vec2(b + H * 0.5 + 0.005, 1.04 * R);
        if (k < 5.5) return vec2(b + H * 0.5 + 0.011, R);
        if (k < 6.5) return vec2(b + H, R);
        if (k < 7.5) return vec2(b + H + 0.25 * R, 0.8 * R);
        if (k < 8.5) return vec2(b + H + 0.42 * R, 0.45 * R);
        return vec2(b + H + 0.5 * R, 0.0);
    }
    // K_STATION: a column up to a dish under the cable.
    if (k < 0.5) return vec2(0.0, 0.075);
    if (k < 1.5) return vec2(0.05, 0.075);
    if (k < 2.5) return vec2(0.05, 0.03);
    if (k < 3.5) return vec2(0.28, 0.025);
    if (k < 4.5) return vec2(0.30, 0.05);
    if (k < 5.5) return vec2(0.315, 0.1);
    if (k < 6.5) return vec2(0.33, 0.11);
    if (k < 7.5) return vec2(0.33, 0.09);
    if (k < 8.5) return vec2(0.318, 0.05);
    return vec2(0.31, 0.0);
}

// A tesla coil's profile at ring k of 16: (height, radius). A plinth, a
// column wound with coil (rings 4 to 11), a neck and a torus on top.
vec2 teslaProfile(float k)
{
    if (k < 0.5) return vec2(0.15, 0.042);
    if (k < 1.5) return vec2(0.24, 0.042);
    if (k < 2.5) return vec2(0.25, 0.03);
    if (k < 3.5) return vec2(0.26, 0.012);
    if (k < 11.5) return vec2(0.27 + (k - 4.0) * 0.016, mod(k, 2.0) < 0.5 ? 0.018 : 0.013);
    if (k < 12.5) return vec2(0.40, 0.01);
    if (k < 13.5) return vec2(0.41, 0.036);
    if (k < 14.5) return vec2(0.432, 0.042);
    return vec2(0.455, 0.0);
}

// ---- The lining's pipes.

// One pipe of the lining (or a light cable), as it runs through its cell.
struct Piece {
    float shape;      // 0 straight along, 1 straight round, 2 an elbow
    vec2 mirror;      // which way an elbow is turned
    vec2 cell;        // the cell's size
    vec2 middle;      // and its middle: along from the block's start, round
    float rA, rB;     // thickness at either end
    float base;       // how high it lies
    float hump;       // how high it humps over another
    float tone;
};

// Pipe `slot` in cell `at` (along in the block, round) of a layer.
Piece pieceOf(float layer, float slot, vec2 at, float blockIndex, float circ)
{
    Piece p;
    p.mirror = vec2(1.0);
    p.hump = 0.0;
    if (layer > 2.5) {
        // A light cable, straight along over everything.
        p.shape = 0.0;
        p.cell = vec2(BLOCK, circ / 6.0);
        p.middle = vec2(0.5 * BLOCK, (at.y + 0.5) * circ / 6.0);
        p.rA = p.rB = 0.016;
        p.base = 0.344;
        p.tone = (at.y + 0.5) / 6.0;      // pipes.frag reads which cable from this
        return p;
    }
    float around = layer < 0.5 ? 6.0 : (layer < 1.5 ? 12.0 : 24.0);
    float perBlock = layer < 0.5 ? 4.0 : (layer < 1.5 ? 8.0 : 16.0);
    float rMin = layer < 0.5 ? 0.10 : (layer < 1.5 ? 0.045 : 0.02);
    float rMax = layer < 0.5 ? 0.18 : (layer < 1.5 ? 0.09 : 0.042);
    p.base = layer < 0.5 ? 0.0 : (layer < 1.5 ? 0.13 : 0.22);
    float id = layer + 1.0;
    p.cell = vec2(BLOCK / perBlock, circ / around);
    p.middle = (at + 0.5) * p.cell;

    float count = 23.0 * perBlock;
    float j = mod(blockIndex * perBlock + at.x, count);
    float i = at.y;
    float j1 = mod(j + 1.0, count);
    float i1 = mod(i + 1.0, around);
    p.tone = hash3(vec3(j, i, id + 0.8 + slot * 0.13));
    if (layer < 0.5) {
        // A big pipe: straight along its row, one thickness all the way.
        p.shape = 0.0;
        p.rA = p.rB = mix(rMin, rMax, hash3(vec3(i, 0.0, id + 0.1)));
        return p;
    }

    // Thickness through each side (shared with the next cell).
    float rW = mix(rMin, rMax, hash3(vec3(j, i, id + 0.1)));
    float rE = mix(rMin, rMax, hash3(vec3(j1, i, id + 0.1)));
    float rS = mix(rMin, rMax, hash3(vec3(j, i, id + 0.6)));
    float rN = mix(rMin, rMax, hash3(vec3(j, i1, id + 0.6)));
    float kind = hash3(vec3(j, i, id + 0.35));
    if (kind < 0.3) {
        // A crossing: straight across, one humping over the other.
        bool weOver = hash3(vec3(j, i, id + 0.95)) < 0.5;
        p.shape = slot;
        if (slot < 0.5) { p.rA = rW; p.rB = rE; if (weOver) p.hump = 1.05 * (rS + rN); }
        else            { p.rA = rS; p.rB = rN; if (!weOver) p.hump = 1.05 * (rW + rE); }
    } else {
        // Two elbows: west-north and east-south, or west-south and
        // east-north. Each is the west-north one mirrored.
        p.shape = 2.0;
        if (kind < 0.65) {
            if (slot < 0.5) { p.mirror = vec2(1.0, 1.0); p.rA = rW; p.rB = rN; }
            else            { p.mirror = vec2(-1.0, -1.0); p.rA = rE; p.rB = rS; }
        } else {
            if (slot < 0.5) { p.mirror = vec2(1.0, -1.0); p.rA = rW; p.rB = rS; }
            else            { p.mirror = vec2(-1.0, 1.0); p.rA = rE; p.rB = rN; }
        }
    }
    return p;
}

// Its centre line at u (0..1, and straight on past either end): along from
// the block's start, round, off the wall; and its radius there.
vec4 onPiece(Piece p, float u)
{
    vec2 q;
    if (p.shape < 0.5) q = vec2(u - 0.5, 0.0);
    else if (p.shape < 1.5) q = vec2(0.0, u - 0.5);
    else if (u < 0.2) q = vec2(mix(-0.5, -BEND, u / 0.2), 0.0);
    else if (u < 0.8) {
        float th = (u - 0.2) / 0.6 * 1.5707963;
        q = vec2(-BEND + BEND * sin(th), BEND - BEND * cos(th));
    } else q = vec2(0.0, mix(BEND, 0.5, (u - 0.8) / 0.2));
    float r = mix(p.rA, p.rB, smoothstep(0.4, 0.6, u));
    float h = p.base + r + p.hump * smoothstep(0.02, 0.4, u) * smoothstep(0.98, 0.6, u);
    return vec4(p.middle + q * p.mirror * p.cell, h, r);
}

// Where along it a ring goes: an elbow's are mostly in its bend, as its
// straight ends need none.
float ringAt(Piece p, float ring)
{
    if (p.shape < 1.5) return ring;
    return ring < 0.1 ? ring * 2.0 : (ring > 0.9 ? 1.0 - (1.0 - ring) * 2.0 : 0.2 + (ring - 0.1) * 0.75);
}

float cableDive(float s)
{
    return 0.5 * ((opens.x > 0.0 ? (1.0 - smoothstep(1.4, 3.6, s)) : 0.0)
                + (opens.y > 0.0 ? smoothstep(tubeLen - 3.6, tubeLen - 1.4, s) : 0.0));
}

// The same in space, with the frame its ring is set in: T the way it
// really runs (along, round and up), side and up square to that, so it's
// round however it bends, climbs or leans. Returns its radius.
float pieceFrame(Piece p, float s0, float u, out vec3 C, out vec3 T, out vec3 side, out vec3 up, out float s, out float h)
{
    float wallR = wallRadius();
    vec4 c = onPiece(p, u), d = onPiece(p, u + 0.01) - onPiece(p, u - 0.01);
    if (abs(p.base - 0.344) < 0.001 && opens.x + opens.y > 0.0) {
        // Where the pipe opens into space the light cables dive into its
        // lining.
        c.z -= cableDive(s0 + c.x);
        d.z -= cableDive(s0 + c.x + 0.5 * d.x) - cableDive(s0 + c.x - 0.5 * d.x);
    }
    vec3 along, round_, out_;
    s = s0 + c.x;
    h = c.z;
    C = surface(s, c.y / wallR, h, along, round_, out_);
    float shrink = (wallR - h) / wallR;      // the higher off the wall, the shorter the way round
    T = normalize(d.x * (isHub > 0.5 ? shrink : 1.0) * along + d.y * shrink * roundScale(s) * round_ - d.z * out_);
    side = normalize(cross(T, out_));
    up = cross(T, side);
    if (dot(up, out_) > 0.0) up = -up;
    return c.w;
}

// ---- The small pipes riding on the lining's bigger ones.

// Pipes to a bundle, and hoops to a big pipe's cell (as in the riders mesh).
const float BUNDLE = 2.0;
const float HOOPS = 2.0;

// A bundle's place round its big pipe where it enters cell j, and whether
// it's there at all in cell j.
float bundleAngle(float j, float key, float bundle)
{
    return 0.62 + 0.95 * bundle + 0.6 * (hash3(vec3(j, key, 301.0)) - 0.5);
}
bool bundleIn(float j, float key) { return hash3(vec3(j, key, 302.0)) < 0.74; }

// A rider's centre at u along its carrier, and the way out from the carrier.
// Kind 13: in a bundle (three bundles of BUNDLE) along a big pipe, going on
// from cell to cell, with jogs; 15: two bundles of BUNDLE along a middle
// pipe, diving into it at both ends.
vec3 riderAt(float kind, float n, Piece p, float s0, float u, float j, float i, float rho, out vec3 outw, out float s, out float h)
{
    vec3 C, T, side, up;
    float r = pieceFrame(p, s0, u, C, T, side, up, s, h);
    float ang, deep;
    if (kind < 14.0) {
        float bundle = floor(n / BUNDLE), member = mod(n, BUNDLE) - 0.5 * (BUNDLE - 1.0), key = i * 7.0 + bundle;
        const float COUNT = 92.0;            // big pipes' cells in WRAP
        float at = mix(0.3, 0.7, hash3(vec3(j, key, 304.0)));
        ang = mix(bundleAngle(j, key, bundle), bundleAngle(mod(j + 1.0, COUNT), key, bundle), smoothstep(at - 0.12, at + 0.12, u))
            + member * 2.2 * rho / r;
        deep = (bundleIn(mod(j + COUNT - 1.0, COUNT), key) ? 0.0 : 1.0 - smoothstep(0.0, 0.07, u))
             + (bundleIn(mod(j + 1.0, COUNT), key) ? 0.0 : smoothstep(0.93, 1.0, u));
    } else {
        float bundle = floor(n / BUNDLE);
        float a0 = hash3(vec3(j, i, 311.0 + p.tone + bundle)), a1 = hash3(vec3(j, i, 314.0 + p.tone + bundle));
        ang = 0.45 + 1.35 * bundle + 0.85 * mix(a0, a1, smoothstep(0.3, 0.7, u)) + (mod(n, BUNDLE) - 0.5 * (BUNDLE - 1.0)) * 2.3 * rho / r;
        deep = 1.0 - smoothstep(0.03, 0.12, u) + smoothstep(0.88, 0.97, u);
    }
    outw = cos(ang) * side + sin(ang) * up;
    h += r * sin(ang);
    return C + (r + rho * (0.85 - 2.2 * deep)) * outw;
}

// ---- Traffic (layer 20, Scene.qml's trafficBlock): small flying cars and
// trucks in a city's pipes. Most keep to six lanes round the middle, where
// the ship flies, three each way, a pair of lanes (one each way) to a
// speed: trucks slow, cars faster. Each lane is one stream along the whole
// path (a car every LANE_GAP of the path's distance, flowing), so a car
// carries on from pipe to pipe; a pipe draws LANE_SLOTS of each lane,
// from LANE_FIRST before its start. How a pipe's ends treat them is
// traffic's (Scene.qml's tubeTraffic): x at its start, y at its end:
//   0  a U-turn: a car swings round into its pair's other lane, in an arch
//      (the two streams meet every half LANE_GAP, so each car ahead takes
//      the place of one coming back). At a dead end; and in a junction
//      where the way on (or in) isn't a city.
//   1  a plain joint: the next pipe takes it over.
//   2  a junction to a city on the other side: across the chamber, in a
//      curve from lane to lane (z: the way on's arm; trafficUp: the way in's
//      frame where it arrives, for an arm's pipe).
//   3  an opening into space: out of it, shrinking away (and back in).
//   4  as 0, in a junction (the U-turn about its middle).
// The rest hop from roof to roof: parked on a runway (or an empty lot) for
// a while, up to just under the lanes, across and down onto another.
const float LANES = 6.0;
const float LANE_SLOTS = 12.0;
const float LANE_GAP = WRAP / 24.0;
const float LANE_FIRST = -6.0;
const float LANE_R = 0.3;          // off the middle
const float HOP_R = 0.36;          // where the hoppers cross (pipes.vert's ceiling keeps antennas below)
const float ARCH = 1.0;            // half a U-turn, in the distance its car would have gone
const float CROSS = 1.6;           // a junction's crossing, either side of its middle
const float OUT_FAR = 4.0;         // how far out of an opening a car is followed
const float LANDERS = 4.0;
const float HOP = 12.0;            // a hopper's round: parked, up, across, down (192 / HOP of them)
const float CAR_SCALE = 1.25;

float laneAngle(float k) { return (k + 0.5) * 1.0471976 + 0.25; }
float lanePhase(float k) { return fract(k * 0.618034 + 0.13) * LANE_GAP; }
// Pair p's flow (trafficFlow is half a unit a second): 1.5, 2 and 2.5 units a second.
float pairFlow(float p) { return mod(trafficFlow * (3.0 + p), WRAP); }

vec4 armBAt(float i)
{
    return i < 0.5 ? armB0 : i < 1.5 ? armB1 : i < 2.5 ? armB2 : i < 3.5 ? armB3 : armB4;
}

// Out from a pipe's middle at angle th, in the frame along T from up.
vec3 laneOut(vec3 T, vec3 up, float th)
{
    vec3 N = normalize(up - dot(up, T) * T);
    return cos(th) * N + sin(th) * cross(T, N);
}

vec3 lanePoint(float s, float th, out vec3 O)
{
    vec3 C, T;
    centre(s, C, T);
    O = laneOut(T, refUp, th);
    return C + LANE_R * O;
}

vec3 hermite(vec3 p0, vec3 m0, vec3 p1, vec3 m1, float u)
{
    float u2 = u * u, u3 = u2 * u;
    return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * m0
         + (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * m1;
}

// Where pair p's streams meet, the last time before `want` (or the first after).
float meetBefore(float p, float want)
{
    float c = 0.5 * (lanePhase(2.0 * p) + lanePhase(2.0 * p + 1.0)), h = 0.5 * LANE_GAP;
    return c + h * floor((want + sOffset - c) / h) - sOffset;
}
float meetAfter(float p, float want)
{
    float c = 0.5 * (lanePhase(2.0 * p) + lanePhase(2.0 * p + 1.0)), h = 0.5 * LANE_GAP;
    return c + h * ceil((want + sOffset - c) / h) - sOffset;
}
bool turnsB() { return traffic.y < 0.5 || traffic.y > 3.5; }
float turnB(float p) { return meetBefore(p, traffic.y < 0.5 ? tubeLen - 1.5 : tubeLen - 0.3); }
float turnA(float p) { return meetAfter(p, 0.8); }

// A stream car at s (going forward or back) in pair p: where, and out
// from the middle (its roof faces in).
vec3 streamPath(float s, float p, bool fwd, out vec3 O)
{
    float thF = laneAngle(2.0 * p), thB = laneAngle(2.0 * p + 1.0);
    float th = fwd ? thF : thB;
    if (fwd && abs(traffic.y - 2.0) < 0.5 && s > tubeLen - CROSS) {
        // Across the junction, into the way on.
        float u = clamp((s - (tubeLen - CROSS)) / (2.0 * CROSS), 0.0, 1.0);
        vec3 O0;
        vec3 P0 = lanePoint(tubeLen - CROSS, th, O0);
        vec3 dk = armBAt(traffic.z).xyz;
        vec3 O1 = laneOut(dk, normalize(refUp - dot(refUp, d1) * d1), th);
        vec3 P1 = endPos + dk * CROSS + LANE_R * O1;
        O = normalize(mix(O0, O1, smoothstep(0.0, 1.0, u)));
        return hermite(P0, d1 * 2.0 * CROSS, P1, dk * 2.0 * CROSS, u);
    }
    if (!fwd && abs(traffic.x - 2.0) < 0.5 && s < CROSS) {
        // Back across the junction, into the way in.
        float u = clamp((CROSS - s) / (2.0 * CROSS), 0.0, 1.0);
        vec3 O0;
        vec3 P0 = lanePoint(CROSS, th, O0);
        vec3 dIn = -armA0.xyz;
        vec3 O1 = laneOut(dIn, trafficUp, th);
        vec3 P1 = -dIn * CROSS + LANE_R * O1;
        O = normalize(mix(O0, O1, smoothstep(0.0, 1.0, u)));
        return hermite(P0, -d0 * 2.0 * CROSS, P1, -dIn * 2.0 * CROSS, u);
    }
    float u = -1.0, along = s;
    if (fwd && turnsB()) {
        float m = turnB(p);
        if (s > m - ARCH) {
            u = clamp((s - (m - ARCH)) / (2.0 * ARCH), 0.0, 1.0);
            along = m - ARCH + 2.0 * ARCH * u * (1.0 - u);
        }
    } else if (!fwd && traffic.x < 0.5) {
        float m = turnA(p);
        if (s < m + ARCH) {
            u = clamp((m + ARCH - s) / (2.0 * ARCH), 0.0, 1.0);
            along = m + ARCH - 2.0 * ARCH * u * (1.0 - u);
        }
    }
    if (u < 0.0) return lanePoint(s, th, O);
    // The U-turn: round into the other lane, swinging wide.
    vec3 C, T;
    centre(along, C, T);
    vec3 Ofrom = laneOut(T, refUp, fwd ? thF : thB), Oto = laneOut(T, refUp, fwd ? thB : thF);
    O = normalize(mix(Ofrom, Oto, smoothstep(0.0, 1.0, u)));
    return C + LANE_R * (1.0 + 0.45 * sin(3.14159265 * u)) * O;
}

// Is a stream car at s this pipe's to draw?
bool streamShown(float s, float p, bool fwd)
{
    float a = traffic.x, b = traffic.y;
    float lo, hi;
    if (fwd) {
        lo = a < 0.5 ? turnA(p) + ARCH : a < 1.5 ? 0.0 : a < 2.5 ? CROSS : -OUT_FAR;
        hi = turnsB() ? turnB(p) + ARCH : b < 1.5 ? tubeLen : b < 2.5 ? tubeLen + CROSS : tubeLen + OUT_FAR;
    } else {
        lo = a < 0.5 ? turnA(p) - ARCH : a < 1.5 ? 0.0 : a < 2.5 ? -CROSS : -OUT_FAR;
        hi = turnsB() ? turnB(p) - ARCH : b < 1.5 ? tubeLen : b < 2.5 ? tubeLen - CROSS : tubeLen + OUT_FAR;
    }
    return s >= lo && s < hi;
}

// A hopper's pad on its round c: where along and round, and its height
// (the car's middle; -1: none found, it waits in the air). The first
// runway of a few lots along from where it aims, else an empty lot.
vec3 landerPad(float n, float c)
{
    float key = fract(sOffset * 0.0137) * 97.0 + n * 31.0 + c * 1.618;
    float sT = mix(4.5, max(4.5, tubeLen - 6.5), hash3(vec3(key, n, 411.0)));
    float row = floor(hash3(vec3(key, n, 412.0)) * 6.0) * 3.0 + (hash3(vec3(key, n, 413.0)) < 0.5 ? 0.0 : 2.0);
    float lot = BLOCK / CITY_ALONG;
    float n0 = floor((sT + sOffset) / lot);
    float h = -1.0, at = n0;
    for (int i = 0; i < 5; i++) {
        float nn = n0 + float(i);
        vec2 cell = vec2(mod(nn, 23.0 * CITY_ALONG), row);
        float height, cl;
        bool big;
        float kind = plan(cell, height, cl, big);
        if (kind == K_RUNWAY) {
            h = mix(0.4, 0.44, hash3(vec3(cell, 90.0) + 3.0));
            at = nn;
            break;
        }
        if (kind == K_NONE && h < 0.0 && !(mod(cell.x, 2.0) > 0.5 && bigAt(cell - vec2(1.0, 0.0)))) {
            h = 0.31;
            at = nn;
        }
    }
    return vec3((at + 0.5) * lot - sOffset, (row + 0.5) / CITY_ROUND * 6.2831853, h < 0.0 ? -1.0 : h + 0.026 * CAR_SCALE);
}

// Hopper n now: where, out from the middle, and which way it faces.
vec3 landerAt(float n, out vec3 O, out vec3 head)
{
    float tau = mod(trafficFlow * 2.0 + n * 3.0 + floor(hash3(vec3(sOffset, n, 414.0)) * 8.0) * 1.5, 192.0);
    float c = floor(tau / HOP), f = fract(tau / HOP);
    vec3 Z = landerPad(n, mod(c + 15.0, 16.0)), A = landerPad(n, c), B = landerPad(n, mod(c + 1.0, 16.0));
    float up = 1.0 - HOP_R;
    float hA = A.z < 0.0 ? up : A.z, hB = B.z < 0.0 ? up : B.z;
    float w = smoothstep(0.5, 0.9, f);
    float da = mod(B.y - A.y + 3.14159265, 6.2831853) - 3.14159265;
    float s = mix(A.x, B.x, w), a = A.y + da * w;
    float h = f < 0.7 ? mix(hA, up, smoothstep(0.38, 0.6, f)) : mix(up, hB, smoothstep(0.8, 1.0, f));
    vec3 T, R;
    vec3 P = surface(s, a, h, T, R, O);
    // Facing along its hop; on the pad it turns from the last to the next.
    vec3 Tz, Rz, Oz, U = -O;
    vec3 last = surface(A.x, A.y, up, Tz, Rz, Oz) - surface(Z.x, Z.y, up, Tz, Rz, Oz);
    vec3 next = surface(B.x, B.y, up, Tz, Rz, Oz) - surface(A.x, A.y, up, Tz, Rz, Oz);
    last -= dot(last, U) * U;
    next -= dot(next, U) * U;
    last = dot(last, last) > 1e-6 ? normalize(last) : T;
    next = dot(next, next) > 1e-6 ? normalize(next) : last;
    float k = smoothstep(0.08, 0.32, f);
    head = dot(last, next) > -0.9 ? normalize(mix(last, next, k))
         : cos(3.14159265 * k) * last + sin(3.14159265 * k) * cross(U, last);
    return P;
}

// Box b of a car (kind 0) or truck (1): its middle along, bottom; and its
// half length, half width, height (along its heading, across, up).
void carBox(float kind, float b, out vec2 c, out vec3 hw)
{
    if (kind < 0.5) {
        if (b < 0.5)      { c = vec2(0.0, -0.012);    hw = vec3(0.055, 0.026, 0.022); }   // the body
        else if (b < 1.5) { c = vec2(-0.006, 0.010);  hw = vec3(0.027, 0.019, 0.012); }   // the cabin
        else              { c = vec2(-0.036, -0.008); hw = vec3(0.015, 0.037, 0.011); }   // the thrusters
    } else {
        if (b < 0.5)      { c = vec2(0.058, -0.014);  hw = vec3(0.022, 0.026, 0.032); }   // the cab
        else if (b < 1.5) { c = vec2(-0.022, -0.016); hw = vec3(0.054, 0.031, 0.046); }   // the load
        else              { c = vec2(0.0, -0.026);    hw = vec3(0.072, 0.019, 0.010); }   // under it
    }
}

void MAIN()
{
    float layer = NORMAL.x;
    float slot = NORMAL.y;
    float ring = UV0.x;
    float phi = UV0.y * 6.2831853;
    float wallR = wallRadius();
    float circ = 6.2831853 * wallR;
    bool hub = isHub > 0.5;
    float wallLen = hub ? 3.14159265 * hubRadius : tubeLen;

    // Where this block starts on the pipe, on the path's grid; in a
    // chamber from its pole, with its own pattern (hubSeed).
    float b = INSTANCE_DATA.x;
    // The fine lining (NORMAL.z 1) is only drawn for two blocks by the
    // ship, from fineFirst on, and what rides on it for three; the rest
    // of the lining, and the city, for those a pipe needs, from blockFirst.
    bool fine = (layer > 12.5 && layer < 15.5) || ((layer < 3.5 || layer > 15.5) && NORMAL.z > 0.5);
    b += fine ? fineFirst : blockFirst;
    float firstBlock = floor(sOffset / BLOCK);
    float s0 = hub ? b * BLOCK : (firstBlock + b) * BLOCK - sOffset;
    float blockIndex = hub ? hubSeed + b : firstBlock + b;

    if (layer > 19.5) {
        // Traffic (see traffic): NORMAL.y which car, NORMAL.z which of its
        // boxes; VERTEX its corner and face.
        vLocal = vec3(0.0); vWorld = vec3(0.0); vNormal = vec3(0.0, 0.0, 1.0);
        vS = 0.0; vFlowS = 0.0; vTone = 0.0; vLayer = 20.0; vHeight = 1.0;
        vFace = vec3(0.0); vBox = vec3(0.0); vOwn = -1.0; vPanel = vec4(0.0); vKind = vec2(0.0);
        POSITION = vec4(0.0, 0.0, 0.0, 1.0);
        if (hub || hasCity < 0.5) return;
        float car = slot;
        vec3 P, O, H;
        float size = 1.0, kind;
        if (car < LANES * LANE_SLOTS) {
            float k = floor(car / LANE_SLOTS), i = car - k * LANE_SLOTS;
            float p = floor(k / 2.0);
            bool fwd = mod(k, 2.0) < 0.5;
            float F = pairFlow(p);
            float s = mod(lanePhase(k) + (fwd ? F : -F) - sOffset - LANE_FIRST, LANE_GAP) + LANE_FIRST + i * LANE_GAP;
            if (!streamShown(s, p, fwd)) return;
            P = streamPath(s, p, fwd, O);
            float e = fwd ? 0.03 : -0.03;
            vec3 Oe;
            H = streamPath(s + e, p, fwd, Oe) - streamPath(s - e, p, fwd, Oe);
            if (traffic.x > 2.5 && traffic.x < 3.5) size *= smoothstep(-OUT_FAR, 1.5 - OUT_FAR, s);
            if (traffic.y > 2.5 && traffic.y < 3.5) size *= 1.0 - smoothstep(tubeLen + OUT_FAR - 1.5, tubeLen + OUT_FAR, s);
            kind = p < 0.5 ? 1.0 : 0.0;
            vS = s;
        } else {
            float n = car - LANES * LANE_SLOTS;
            if (tubeLen < 12.0) return;
            P = landerAt(n, O, H);
            kind = mod(n, 2.0);
            vS = 0.0;
        }
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(P, 1.0)).xyz - CAMERA_POSITION);
        if (camDist > 30.0 || size <= 0.0) return;
        vec3 U = -O;
        vec3 Fw = H - dot(H, U) * U;
        Fw = dot(Fw, Fw) > 1e-12 ? normalize(Fw) : normalize(cross(U, vec3(0.3, 0.9, 0.1)));
        vec3 Sd = cross(U, Fw);
        vec2 c;
        vec3 hw, q, nq;
        carBox(kind, NORMAL.z, c, hw);
        boxCorner(VERTEX.x, VERTEX.y, q, nq);
        vec3 lp = vec3(c.x + hw.x * q.x, hw.y * q.y, c.y + hw.z * q.z) * CAR_SCALE * size;
        vec3 pos = P + Fw * lp.x + Sd * lp.y + U * lp.z;
        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = normalize(Fw * nq.x + Sd * nq.y + U * nq.z);
        vFlowS = vS + sOffset;
        vTone = hash3(vec3(car, kind, 421.0));
        vPanel = vec4(q, VERTEX.y);
        vKind = vec2(kind, NORMAL.z);
        POSITION = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 15.5) {
        // A light cable's support (SUPPORTS to a block): a clamp round the
        // cable (slot 0) and a post from it down to the wall (slot 1).
        vLocal = vec3(0.0); vWorld = vec3(0.0); vNormal = vec3(0.0, 0.0, 1.0);
        vS = 0.0; vFlowS = 0.0; vTone = 0.0; vLayer = 2.0; vHeight = 0.0;
        vFace = vec3(0.0); vBox = vec3(0.0); vOwn = -1.0; vPanel = vec4(0.0); vKind = vec2(0.0);
        POSITION = vec4(0.0, 0.0, 0.0, 1.0);
        if (hub || hasEnergy < 0.5) return;
        Piece p = pieceOf(3.0, 0.0, vec2(0.0, UV1.y), blockIndex, circ);
        float u = (UV1.x + 0.5 + 0.5 * (hash3(vec3(blockIndex * 7.0 + UV1.x, UV1.y, 361.0)) - 0.5)) / SUPPORTS;
        float sAt = s0 + u * BLOCK;
        if (sAt < 0.3 || sAt > wallLen - 0.3 || cableDive(sAt) > 0.01) return;
        vec3 Tc, Rc, Oc;
        vec3 at = surface(sAt, p.middle.y / wallR, 0.0, Tc, Rc, Oc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(at, 1.0)).xyz - CAMERA_POSITION);
        if (camDist > 18.0) return;
        vec3 C, T, side, up;
        float s, h;
        float r = pieceFrame(p, s0, u, C, T, side, up, s, h);
        vec3 pos, n;
        if (slot < 0.5) {
            // The clamp: a band round the cable, a little wider than it's thick.
            float ang = ring * 6.2831853;
            vec3 outw = cos(ang) * side + sin(ang) * up;
            vec3 c0 = C + (r + 0.005) * outw;
            n = cos(phi) * outw + sin(phi) * T;
            pos = c0 + 0.005 * cos(phi) * outw + 0.011 * sin(phi) * T;
            vHeight = h + r * sin(ang);
        } else {
            // The post: a flat strap from under the clamp down into the
            // lining, flaring to a foot.
            float w = mix(2.2, 1.0, ring);
            vec3 c0 = C - up * mix(h + 0.02, r + 0.004, ring);
            n = cos(phi) * side + sin(phi) * T;
            pos = c0 + 0.0045 * w * cos(phi) * side + 0.010 * w * sin(phi) * T;
            vHeight = ring * h;
        }
        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = n;
        vS = s;
        vFlowS = s + sOffset;
        vTone = 0.35 + 0.3 * hash3(vec3(blockIndex * 7.0 + UV1.x, UV1.y, 362.0));
        vPanel = vec4(ring * 0.1, phi * 0.01, 0.01, 0.0);
        POSITION = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 12.5) {
        // Small pipes on the lining's bigger ones: along a big pipe (13),
        // hoops clamped round it (14), along a middle one (15).
        bool onMid = layer > 14.5;
        Piece p = pieceOf(onMid ? 1.0 : 0.0, onMid ? NORMAL.z : 0.0, UV1, blockIndex, circ);
        float perBlock = onMid ? 8.0 : 4.0;
        float j = mod(blockIndex * perBlock + UV1.x, 23.0 * perBlock), i = UV1.y;
        float sMid = s0 + p.middle.x;

        vLocal = vec3(0.0); vWorld = vec3(0.0); vNormal = vec3(0.0, 0.0, 1.0);
        vS = 0.0; vFlowS = 0.0; vTone = 0.0; vLayer = 2.0; vHeight = 0.0;
        vFace = vec3(0.0); vBox = vec3(0.0); vOwn = -1.0; vPanel = vec4(0.0); vKind = vec2(0.0);
        POSITION = vec4(0.0, 0.0, 0.0, 1.0);

        bool there = layer < 13.5 ? bundleIn(j, i * 7.0 + floor(slot / BUNDLE))
                   : layer < 14.5 ? hash3(vec3(j, i, 320.0 + slot)) < 0.7
                   : hash3(vec3(j, i, 330.0 + p.tone + floor(slot / BUNDLE))) < 0.75;
        if (!there || sMid < -1.0 || sMid > wallLen + 1.0 || (hub && roundScale(sMid) < 0.5)) return;
        vec3 Tc, Rc, Oc;
        vec3 at = surface(clamp(sMid, 0.0, wallLen), p.middle.y / wallR, 0.0, Tc, Rc, Oc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(at, 1.0)).xyz - CAMERA_POSITION);
        if (camDist > 7.0) return;
        float grow = 1.0 - smoothstep(5.0, 7.0, camDist);   // they sink in as they get far off

        vec3 C, outw, way;
        float s, h, rho;
        if (layer > 13.5 && layer < 14.5) {
            float u = (slot + mix(0.2, 0.8, hash3(vec3(j, i, 323.0 + slot)))) / HOOPS;
            vec3 T, side, up;
            float r = pieceFrame(p, s0, u, C, T, side, up, s, h);
            float ang = ring * 6.2831853;
            rho = 0.007 * grow;
            outw = cos(ang) * side + sin(ang) * up;
            way = -sin(ang) * side + cos(ang) * up;
            C += (r + 0.014 * grow) * outw;
            h += r * sin(ang);
        } else {
            rho = grow * (onMid ? mix(0.0045, 0.0085, hash3(vec3(j, i, 340.0 + p.tone + floor(slot / BUNDLE))))
                                : mix(0.006, 0.0135, hash3(vec3(i, floor(slot / BUNDLE), 341.0))));
            float u = ringAt(p, ring);
            vec3 o2;
            float s2, h2;
            C = riderAt(layer, slot, p, s0, u, j, i, rho, outw, s, h);
            way = normalize(riderAt(layer, slot, p, s0, u + 0.01, j, i, rho, o2, s2, h2) - C);
        }
        vec3 side2 = normalize(cross(way, outw)), up2 = cross(side2, way);
        vec3 n = cos(phi) * side2 + sin(phi) * up2;
        vec3 pos = C + rho * n;
        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = n;
        vS = s;
        vTone = mix(0.5, 1.0, hash3(vec3(j, i, 350.0 + layer + floor(slot / BUNDLE))));
        vHeight = h;
        vPanel = vec4(ring * p.cell.x, phi * rho, rho, 0.0);
        POSITION = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 11.5) {
        // A building's fittings: box `slot` of cityFittings, on lot (row,
        // UV1.y), rows counted from nearFirst. What's on each building is
        // picked from its lot's key, so it's the same however it's reached.
        const float FAR = 13.0;                       // none beyond this
        float row = nearFirst + INSTANCE_DATA.x;
        float blockAt = floor(row / CITY_ALONG), j = row - blockAt * CITY_ALONG;
        vec2 cellSize = vec2(BLOCK / CITY_ALONG, circ / CITY_ROUND);
        vec2 mid = (vec2(j, UV1.y) + 0.5) * cellSize;
        float sAt = (hub ? blockAt * BLOCK : (firstBlock + blockAt) * BLOCK - sOffset) + mid.x;
        float n = slot;

        vLocal = vec3(0.0); vWorld = vec3(0.0); vNormal = vec3(0.0, 0.0, 1.0);
        vS = 0.0; vFlowS = 0.0; vTone = 0.0; vLayer = 12.0; vHeight = 0.0;
        vFace = vec3(0.0); vBox = vec3(0.0); vOwn = -1.0; vPanel = vec4(0.0); vKind = vec2(0.0);
        POSITION = vec4(0.0, 0.0, 0.0, 1.0);

        // Nothing where the building itself isn't (as for the city below).
        vec3 Tc, Rc, Oc;
        vec3 atLot = surface(clamp(sAt, 0.0, wallLen), mid.y / wallR, 0.0, Tc, Rc, Oc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(atLot, 1.0)).xyz - CAMERA_POSITION);
        if (camDist > FAR) return;
        float clear = sqrt(hubRadius * hubRadius - tubeRadius * tubeRadius) + 0.95;
        if (hub ? (sAt > wallLen || roundScale(sAt) < 0.35 || nearArm(Oc, 0.655))
                : (sAt < 0.2 || sAt > tubeLen - 0.2
                   || (hubA.w > 0.5 && sAt < clear) || (hubB.w > 0.5 && sAt > tubeLen - clear)
                   || sAt < opens.x || sAt > tubeLen - opens.y)) return;

        float blockId = hub ? hubSeed + blockAt : firstBlock + blockAt;
        vec2 cell = vec2(mod(blockId * CITY_ALONG + j, 23.0 * CITY_ALONG), UV1.y);
        float H, cl;
        bool big;
        float kind = plan(cell, H, cl, big);
        vec3 key = vec3(cell, 90.0);

        // The building: its middle, half sizes and height, and its roof's.
        vec2 at = vec2(0.0), foot, footTop;
        float top;
        bool tiered = false;
        if (kind == K_TOWER || kind == K_LOW) {
            float hSet;
            towerShape(key, kind, big, H, cellSize, at, foot, tiered, footTop, hSet);
            top = tiered ? hSet : H;
            if (!tiered) footTop = foot;
        } else if (kind == K_RUNWAY) {
            foot = footTop = 0.5 * cellSize * vec2(0.97, 0.72);
            H = top = mix(0.4, 0.44, hash3(key + 3.0));
        } else if (kind == K_CHIMNEY) {
            foot = footTop = 0.5 * cellSize * vec2(0.85, 0.55);
            H = top = mix(0.22, 0.3, hash3(key + 3.0));
        } else if (kind == K_PYRAMID) {
            foot = footTop = vec2(0.45 * min(cellSize.x, cellSize.y));
            H = top = 0.22;
        } else return;
        bool roofed = kind == K_TOWER || kind == K_LOW || kind == K_CHIMNEY;

        // They grow in as they come within range, and thin ones never get
        // much thinner than a pixel, so they don't flicker.
        float grow = 1.0 - smoothstep(0.75 * FAR, FAR, camDist);
        float thin = 0.0003 * camDist;

        // The lamps (78-91) sit on the antennas: 78-87 on the tips of the
        // small ones, 88-91 up the tall mast, from its tip down. Each is
        // worked out as its antenna, then put on it.
        float lamp = n - 78.0;
        bool isLamp = lamp > -0.5;
        if (isLamp) n = lamp < 9.5 ? lamp + 60.0 : 70.0;
        vec3 lampAt = vec3(0.0);
        // How high antennas may reach: under the traffic's lanes round the
        // middle (and its hoppers, HOP_R), lower by a junction, where the
        // ship cuts the corner.
        bool byHub = (hubA.w > 0.5 && sAt < 6.5) || (hubB.w > 0.5 && sAt > tubeLen - 6.5);
        float ceiling = hub ? 0.9 : byHub ? 0.56 : 0.6;

        vec3 k2 = vec3(cell, 200.0 + n);              // this fitting's own random numbers
        float r1 = hash3(k2 + 0.1), r2 = hash3(k2 + 10.3), r3 = hash3(k2 + 20.7), r4 = hash3(k2 + 31.9);
        float what = F_NONE, blink = 0.0;
        vec2 c = vec2(0.0), hw = vec2(0.0);           // a box's middle, half sizes, bottom, top
        float h0 = 0.0, h1 = 0.0;
        vec3 P0 = vec3(0.0), P1 = vec3(0.0);          // a bar's ends, and half its thickness at each
        float t0 = 0.0, t1 = 0.0;

        if (n < 33.5) {
            // On the walls. In groups that share a wall and a place on it:
            // bays (0-9), each its own; plant (10-33) stacked in twos.
            float m = n < 9.5 ? n : 10.0 + floor((n - 10.0) / 2.0);
            float part = n < 9.5 ? 0.0 : mod(n - 10.0, 2.0);
            vec3 kg = vec3(cell, 300.0 + m);
            float g1 = hash3(kg + 0.1), g2 = hash3(kg + 10.3), g3 = hash3(kg + 20.7), g4 = hash3(kg + 31.9), g5 = hash3(kg + 41.3);
            // Down a pipe the far ends of buildings are never seen.
            float f = hub ? floor(g1 * 4.0) : g1 < 0.4 ? 0.0 : g1 < 0.7 ? 2.0 : 3.0;
            float span = f < 1.5 ? foot.y : foot.x;
            float w, deep;
            if (n < 9.5) {
                // A bay: a strip of the wall standing proud, most of the way up.
                w = mix(0.007, 0.032, g3 * g3);
                deep = mix(0.006, 0.024, g4);
                h0 = g5 < 0.35 ? H * mix(0.2, 0.5, g3) : 0.0;
                h1 = H * (g5 > 0.7 ? 1.03 : mix(0.55, 0.95, g5));
                if (g2 < 0.9 || big) what = F_BOX;
            } else {
                // Plant: boxes one above the other, on the windows' grid.
                w = mix(0.004, 0.018, g3 * g3);
                deep = mix(0.004, 0.015, g4);
                float tall = 0.0075 * (1.0 + floor(5.0 * g5 * g5));
                h0 = 0.0075 * floor(mix(0.08, max(H - 2.0 * (tall + 0.0075), 0.08), hash3(kg + 51.7)) / 0.0075) + part * (tall + 0.0075);
                h1 = h0 + tall - 0.0015;
                w *= mix(0.7, 1.0, r1);
                if (h1 < H - 0.004 && (kind != K_LOW || g2 < 0.5)) what = F_BOX;
            }
            w = min(w, span * 0.6);
            deep *= grow;
            c = onFace(f, (g2 * 2.0 - 1.0) * (span - w), 0.5 * deep, foot);
            hw = f < 1.5 ? vec2(0.5 * deep, w) : vec2(w, 0.5 * deep);
        } else if (n < 43.5) {
            // Pipes: six up the walls, in threes side by side, then four
            // along them.
            float m = n - 34.0;
            if (m < 5.5) {
                vec3 kg = vec3(cell, 400.0 + floor(m / 3.0));
                float g1 = hash3(kg + 0.1), g2 = hash3(kg + 10.3);
                float f = hub ? floor(g1 * 4.0) : g1 < 0.34 ? 0.0 : g1 < 0.67 ? 2.0 : 3.0;
                float span = f < 1.5 ? foot.y : foot.x;
                t0 = t1 = mix(0.0015, 0.0038, r1);
                vec2 p = onFace(f, (g2 * 2.0 - 1.0) * (span - 0.02) + (mod(m, 3.0) - 1.0) * 0.0095, t0 + 0.002, foot);
                P0 = vec3(p, 0.0);
                P1 = vec3(p, H * mix(0.5, 1.02, r2));
            } else {
                float f = hub ? floor(r1 * 4.0) : r1 < 0.3 ? 0.0 : r1 < 0.65 ? 2.0 : 3.0;
                float span = f < 1.5 ? foot.y : foot.x;
                t0 = t1 = mix(0.0015, 0.0045, r3);
                float z = mix(0.12, H - 0.01, r2);
                P0 = vec3(onFace(f, -span, t0 + 0.006, foot), z);
                P1 = vec3(onFace(f, span * mix(0.2, 1.0, r4), t0 + 0.006, foot), z);
            }
            if (grow > 0.3) what = F_BAR;
        } else if (n < 49.5) {
            // Walkways right round it: a slab (44-46) with a railing (47-49).
            float m = mod(n - 44.0, 3.0);
            bool rail = n > 46.5;
            vec3 kg = vec3(cell, 500.0 + m);
            h0 = 0.0075 * floor(H * (0.35 + 0.22 * m + 0.14 * hash3(kg)) / 0.0075);
            float deep = mix(0.008, 0.016, hash3(kg + 10.3)) * grow;
            hw = foot + (rail ? deep - 0.0008 : deep);
            h1 = h0 + 0.0018;
            if (rail) { h0 = h1; h1 += 0.0075; }
            if (hash3(kg + 20.7) < (big ? 0.95 : 0.65) && h1 < H - 0.01) what = rail ? F_RAIL : F_BOX;
        } else if (n < 51.5) {
            // Railings round the roof's edge (and its upper tier's).
            bool upper = n > 50.5;
            hw = (upper ? footTop : foot) - 0.002;
            h0 = upper ? top : H;
            h1 = h0 + 0.0085 * grow;
            if (kind != K_RUNWAY && kind != K_PYRAMID && (!upper || tiered)) what = F_RAIL;
        } else if (n < 59.5) {
            // Plant on the roof.
            hw = min(mix(vec2(0.004), vec2(0.028), vec2(r1 * r1, r2 * r2)), footTop * 0.4);
            c = (vec2(r3, r4) * 2.0 - 1.0) * (footTop - hw - 0.006);
            h0 = top;
            h1 = top + mix(0.004, 0.026, hash3(k2 + 41.3)) * grow;
            if (roofed) what = F_BOX;
        } else if (n < 69.5) {
            // Antennas: many small, fewer taller.
            c = (vec2(r1, r2) * 2.0 - 1.0) * (footTop - 0.005);
            P0 = vec3(c, top);
            P1 = P0 + vec3(0.0, 0.0, min(mix(0.03, 0.22, r3 * r3), ceiling - top) * grow);
            t0 = mix(0.0006, 0.0012, r4);
            t1 = 0.6 * t0;
            if (roofed && hash3(k2 + 41.3) < (kind == K_LOW ? 0.35 : 0.75)) what = F_BAR;
            lampAt = P1;
            if (isLamp) what = what == F_BAR && hash3(k2 + 51.7) < 0.75 ? F_LAMP : F_NONE;
            blink = isLamp ? 1.0 + 0.98 * r4 : 0.0;
        } else {
            // A really tall mast, held up: by four cables to the roof's
            // corners, or standing on a lattice tower. It keeps clear of
            // the middle, where the ship flies (see ceiling).
            vec3 kg = vec3(cell, 600.0);
            float g1 = hash3(kg), g2 = hash3(kg + 10.3), g3 = hash3(kg + 20.7), g4 = hash3(kg + 31.9);
            bool has = roofed && g1 < (big ? 0.85 : kind == K_TOWER ? 0.5 : 0.22);
            bool lattice = g2 < 0.45;
            vec2 foot2 = footTop * 0.8;
            vec2 p = (vec2(g3, g4) - 0.5) * footTop * 0.5;
            float tall = min(mix(0.22, 0.46, hash3(kg + 41.3)), ceiling - top) * grow;
            float m = n - 70.0;
            if (has && tall > 0.05) {
                if (isLamp) {
                    what = F_LAMP;
                    float up = 1.0 - 0.25 * (lamp - 10.0);
                    // On the side towards the ship, clear of the lattice.
                    float wide = lattice && up < 0.62 ? mix(0.0075, 0.0026, up / 0.62) + 0.001 : 0.0;
                    lampAt = vec3(p - vec2(wide, 0.0), top + tall * up);
                    blink = 1.0 + 0.98 * g3;
                } else if (lattice) {
                    float waist = top + 0.62 * tall;
                    if (m < 0.5) {                            // the lattice tower
                        what = F_LATTICE;
                        P0 = vec3(p, top); P1 = vec3(p, waist);
                        t0 = 0.0075; t1 = 0.0026;
                    } else if (m < 1.5) {                     // the mast on it
                        what = F_BAR;
                        P0 = vec3(p, waist); P1 = vec3(p, top + tall);
                        t0 = 0.0012; t1 = 0.0006;
                    } else if (m < 4.5) {                     // crossarms up it
                        what = F_BAR;
                        float z = mix(top, waist, 0.55 + 0.2 * (m - 2.0));
                        float a = m * 1.1 + g3 * 6.0, l = 0.017 - 0.003 * (m - 2.0);
                        vec3 arm = vec3(cos(a), sin(a), 0.0) * l;
                        P0 = vec3(p, z) - arm; P1 = vec3(p, z) + arm;
                        t0 = t1 = 0.0007;
                    } else if (m < 6.5) {                     // dishes' boxes on it
                        what = F_BOX;
                        c = p + (m < 5.5 ? vec2(0.006, 0.0) : vec2(0.0, -0.006));
                        hw = vec2(0.0035);
                        h0 = mix(top, waist, m < 5.5 ? 0.5 : 0.82); h1 = h0 + 0.009 * grow;
                    }
                } else {
                    if (m < 0.5) {                            // the mast
                        what = F_BAR;
                        P0 = vec3(p, top); P1 = vec3(p, top + tall);
                        t0 = 0.0015; t1 = 0.0007;
                    } else if (m < 4.5) {                     // its cables
                        what = F_BAR;
                        vec2 corner = vec2(m < 2.5 ? -1.0 : 1.0, mod(m, 2.0) < 0.5 ? -1.0 : 1.0);
                        P0 = vec3(clamp(p + corner * 0.35 * tall, -foot2, foot2), top);
                        P1 = vec3(p, top + 0.78 * tall);
                        t0 = t1 = 0.0003;
                    } else if (m < 6.5) {                     // crossbars
                        what = F_BAR;
                        float z = top + tall * (m < 5.5 ? 0.86 : 0.93);
                        vec3 arm = (m < 5.5 ? vec3(0.011, 0.0, 0.0) : vec3(0.0, 0.007, 0.0));
                        P0 = vec3(p, z) - arm; P1 = vec3(p, z) + arm;
                        t0 = t1 = 0.0006;
                    } else {                                  // its footing
                        what = F_BOX;
                        c = p; hw = vec2(0.006); h0 = top; h1 = top + 0.008 * grow;
                    }
                }
            }
        }
        if (what < -0.5) return;
        if (what == F_LAMP) {
            // A few pixels across however far off it is (tips are bigger), so
            // one right by the ship doesn't loom. A building leans in a
            // little less than the wall's curve: near enough for this.
            vec3 Tl, Rl, Ol;
            vec3 there = surface(sAt + at.x + lampAt.x, mid.y / wallR + (at.y + lampAt.y) / ((wallR - 0.4 * lampAt.z) * roundScale(sAt)),
                                 lampAt.z, Tl, Rl, Ol);
            float lampDist = length((INSTANCE_MODEL_MATRIX * vec4(there, 1.0)).xyz - CAMERA_POSITION);
            float size = min((lamp < 10.5 ? 0.00105 : 0.0008) * lampDist, 0.012) * grow;
            c = lampAt.xy;
            hw = vec2(size);
            h0 = lampAt.z - size;
            h1 = lampAt.z + size;
        }

        vec3 q, nq;
        boxCorner(VERTEX.x, VERTEX.y, q, nq);
        bool roof = VERTEX.y > 3.5;
        vec3 lp, ln;
        if (what == F_BAR || what == F_LATTICE) {
            vec3 d = normalize(P1 - P0);
            vec3 s1 = abs(d.z) > 0.9 ? vec3(1.0, 0.0, 0.0) : normalize(cross(d, vec3(0.0, 0.0, 1.0)));
            vec3 s2 = cross(d, s1);
            s1 = cross(s2, d);
            float t = max(mix(t0, t1, q.z), thin);
            vec3 side = s1 * q.x + s2 * q.y;
            lp = mix(P0, P1, q.z) + side * t;
            float len = length(P1 - P0);
            // A bar's normals turn across its faces, as if it were round.
            ln = what == F_LATTICE ? nq.x * s1 + nq.y * s2 + nq.z * d : normalize(roof ? d : side);
            float across = VERTEX.y < 1.5 ? q.y : q.x;
            vPanel = vec4(across * t, q.z * len, t, len);
            vFace = vec3(across * t, lp.z, roof ? 1.0 : 0.0);
            vBox.x = max(P0.z, P1.z);
        } else {
            lp = vec3(c + q.xy * hw, mix(h0, h1, q.z));
            ln = nq;
            vFace = vec3(VERTEX.y < 1.5 ? q.y * hw.y : q.x * hw.x, lp.z, roof ? 1.0 : 0.0);
            vPanel = roof ? vec4(q.x * hw.x, q.y * hw.y, hw)
                          : vec4(vFace.x, lp.z - h0, VERTEX.y < 1.5 ? hw.y : hw.x, h1 - h0);
            vBox.x = h1;
        }
        lp.xy += at;
        vBox.y = hash3(k2 + 61.1);
        vBox.z = blink;

        float s = sAt + lp.x;
        float a = mid.y / wallR + lp.y / ((wallR - 0.4 * lp.z) * roundScale(sAt));
        vec3 T, roundDir, radial;
        vec3 pos = surface(s, a, lp.z, T, roundDir, radial);
        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = ln.x * T + ln.y * roundDir - ln.z * radial;
        vS = s;
        vTone = hash3(k2 + 71.9);
        vHeight = lp.z;
        vKind = vec2(what, isLamp ? lamp : n);
        POSITION = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 8.5) {
        // A transfer station, where light cable c ends at a junction (end
        // INSTANCE_DATA.x: 0 the pipe's start, 1 its end). In the cable's
        // frame: x along the pipe from just past the collar's seam, away
        // from the junction; y round from the cable; z up off the wall.
        float end = INSTANCE_DATA.x;
        float c = NORMAL.z;
        float n = slot;
        float seam = sqrt(hubRadius * hubRadius - tubeRadius * tubeRadius);
        float xs = end < 0.5 ? 1.0 : -1.0;
        float aC = (c + 0.5) / 6.0 * 6.2831853;
        vec3 key = vec3(c, end, 140.0 + hubSeed);
        const float CZ = 0.36;             // the cable's height (and radius 0.016)

        vec3 lp = vec3(0.0), ln = vec3(0.0, 0.0, 1.0);   // the point (x, y, z) and its normal
        bool exists = true;
        vFace = vec3(0.0);
        vPanel = vec4(0.0);
        vBox = vec3(0.0, c, 0.0);
        float sub;

        if (layer < 9.5) {
            // Boxes: the terminal the cable runs into (0) and its cap (1),
            // buttresses either side (2, 3), two masts on its roof (4, 5),
            // and a crossbar on each (6, 7).
            sub = 0.0;
            vec3 lo, hi;
            if (n < 0.5)      { lo = vec3(0.30, -0.07, 0.16); hi = vec3(0.48, 0.07, 0.47); }
            else if (n < 1.5) { lo = vec3(0.29, -0.08, 0.47); hi = vec3(0.49, 0.08, 0.49); }
            else if (n < 2.5) { lo = vec3(0.33, -0.115, 0.16); hi = vec3(0.45, -0.07, 0.34); }
            else if (n < 3.5) { lo = vec3(0.33, 0.07, 0.16); hi = vec3(0.45, 0.115, 0.34); }
            else if (n < 4.5) { lo = vec3(0.3285, -0.0465, 0.49); hi = vec3(0.3315, -0.0435, 0.55); }
            else if (n < 5.5) { lo = vec3(0.4485, 0.0435, 0.49); hi = vec3(0.4515, 0.0465, 0.53); }
            else if (n < 6.5) { lo = vec3(0.329, -0.06, 0.534); hi = vec3(0.331, -0.03, 0.536); }
            else              { lo = vec3(0.449, 0.033, 0.518); hi = vec3(0.451, 0.057, 0.52); }
            vec3 q, nq;
            boxCorner(VERTEX.x, VERTEX.y, q, nq);
            vec3 mid = 0.5 * (lo + hi), hw = 0.5 * (hi - lo);
            lp = vec3(mid.xy + q.xy * hw.xy, mix(lo.z, hi.z, q.z));
            ln = nq;
            bool roof = VERTEX.y > 3.5, ends = VERTEX.y < 1.5;
            vFace = vec3(ends ? lp.y : lp.x - mid.x, lp.z, roof ? 1.0 : (ends ? 2.0 : 0.0));
            vPanel = roof ? vec4(lp.x - mid.x, lp.y - mid.y, hw.xy)
                          : vec4(vFace.x, lp.z - lo.z, ends ? hw.y : hw.x, hi.z - lo.z);
            vBox.x = hi.z;
            if (n > 3.5 && n < 5.5) vBox.z = 1.0 + hash3(key + n);    // the masts blink
        } else {
            // A tesla coil beside the cable: a plinth, a wound column and a
            // torus on top.
            sub = 2.0;
            float x = 0.73, y = (n < 0.5 ? -1.0 : 1.0) * 0.17;
            float k = VERTEX.y;
            vec2 pr = teslaProfile(k);
            vec2 d = teslaProfile(min(k + 1.0, 15.0)) - teslaProfile(max(k - 1.0, 0.0));
            float ph = VERTEX.x / VERTEX.z * 6.2831853;
            vec2 dir = vec2(cos(ph), sin(ph));
            lp = vec3(x + pr.y * dir.x, y + pr.y * dir.y, pr.x);
            ln = normalize(vec3(dir * d.x, -d.y) + vec3(0.0, 0.0, 1e-4));
            vFace = vec3(k, pr.x, 0.0);
            vBox.z = n;
        }

        // Onto the wall, at this end.
        float s = end < 0.5 ? seam + lp.x : tubeLen - seam - lp.x;
        float a = aC + lp.y / (wallR - 0.4 * lp.z);
        vec3 T, roundDir, radial;
        vec3 pos = surface(s, a, lp.z, T, roundDir, radial);
        vec3 wN = ln.x * xs * T + ln.y * roundDir - ln.z * radial;

        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = wN;
        vS = s;
        vFlowS = s + sOffset;
        vTone = hash3(key + 5.0);
        vLayer = 9.0;
        vHeight = lp.z;
        vOwn = -1.0;
        vKind = vec2(sub, n);

        // Too far off: judged from one point per station, so it goes
        // whole (a triangle half gone would streak across the screen).
        vec3 Tc, Rc, Oc;
        vec3 at = surface(end < 0.5 ? seam + 0.5 : tubeLen - seam - 0.5, aC, 0.0, Tc, Rc, Oc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(at, 1.0)).xyz - CAMERA_POSITION);
        bool hasHub = end < 0.5 ? hubA.w > 0.5 : hubB.w > 0.5;
        bool gone = !exists || !hasHub || camDist > 30.0 || hub;
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 5.5 && layer < 7.5) {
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
        vKind = vec2(0.0);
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
            float hMast = hTop + mix(0.02, 0.04, hash3(key + 10.0));
            float h0 = 0.0, h1 = hBase;
            vec2 hw = foot;
            bool exists = true;
            if (tier > 1.5) {
                h0 = hTop; h1 = hMast; hw = vec2(0.0015);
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
            vKind = vec2(K_TOWER, 0.0);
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
        bool gone = !hub || arm.w < 0.5 || dot(pos, pos) < 1e-6
                 || (layer < 6.5 && hasCity < 0.5);             // its buildings only in a city
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 4.5 && layer < 5.5) {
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
        vKind = vec2(0.0);
        bool gone = !hub || b > 0.5 || arm.w < 0.5;
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    if (layer > 3.5 && (layer < 4.5 || (layer > 7.5 && layer < 8.5))) {
        // The city: what stands on lot (j, i), as boxes (layer 4, five
        // of them: which is NORMAL.y) and one lathe (layer 8). See plan()
        // for what goes where, and the kinds' shapes below.
        bool isLathe = layer > 7.5;
        vec2 cellSize = vec2(BLOCK / CITY_ALONG, circ / CITY_ROUND);
        vec2 mid = (UV1 + 0.5) * cellSize;

        // First, cheaply: is the lot off the pipe, by a junction (in a
        // chamber: by an arm's opening, or crowded by a pole), or too far
        // off to see? Then nothing on it is drawn.
        float sAt = s0 + mid.x;
        vec3 Tc, Rc, Oc;
        vec3 atLot = surface(clamp(sAt, 0.0, wallLen), mid.y / wallR, 0.0, Tc, Rc, Oc);
        float camDist = length((INSTANCE_MODEL_MATRIX * vec4(atLot, 1.0)).xyz - CAMERA_POSITION);
        // (By a junction, room for its transfer stations.)
        float clear = sqrt(hubRadius * hubRadius - tubeRadius * tubeRadius) + 0.95;
        bool away = camDist > 30.0;
        if (hub)
            away = away || sAt > wallLen || roundScale(sAt) < 0.35 || nearArm(Oc, 0.655);
        else
            away = away || sAt < 0.2 || sAt > tubeLen - 0.2
                 || (hubA.w > 0.5 && sAt < clear) || (hubB.w > 0.5 && sAt > tubeLen - clear)
                 || sAt < opens.x || sAt > tubeLen - opens.y;    // (or where it opens into space)
        if (away) {
            POSITION = vec4(0.0, 0.0, 0.0, 1.0);
            vLocal = vec3(0.0); vWorld = vec3(0.0); vNormal = vec3(0.0, 0.0, 1.0);
            vS = 0.0; vFlowS = 0.0; vTone = 0.0; vLayer = 4.0; vHeight = 0.0;
            vFace = vec3(0.0); vBox = vec3(0.0); vOwn = -1.0; vPanel = vec4(0.0); vKind = vec2(0.0);
            return;
        }

        vec2 cell = vec2(mod(blockIndex * CITY_ALONG + UV1.x, 23.0 * CITY_ALONG), UV1.y);
        float height, cl;
        bool big;
        float kind = plan(cell, height, cl, big);
        vec3 key = vec3(cell, 90.0);
        float hTop = height;

        // A bridge needs a tall building either side, and clears the cable.
        float hd = 0.0;
        if (kind == K_BRIDGE) {
            float hL, hR, c2;
            bool b2;
            float kL = plan(vec2(cell.x, mod(cell.y + CITY_ROUND - 1.0, CITY_ROUND)), hL, c2, b2);
            float kR = plan(vec2(cell.x, mod(cell.y + 1.0, CITY_ROUND)), hR, c2, b2);
            hd = min(hL, hR) - mix(0.03, 0.07, hash3(key + 1.0));
            if (kL != K_TOWER || kR != K_TOWER || hd < 0.41) kind = K_NONE;
        }

        vec3 lp = vec3(0.0), ln = vec3(0.0, 0.0, 1.0);
        bool exists = false;
        float part = isLathe ? 8.0 : slot;
        vFace = vec3(0.0);
        vPanel = vec4(0.0);
        vKind = vec2(0.0);
        vBox = vec3(0.0, hash3(key + 2.0), 0.0);
        vFlowS = 0.0;

        if (!isLathe) {
            // Box `part`: its middle, half sizes, bottom and top.
            vec2 c = vec2(0.0), hw = vec2(0.0);
            float h0 = 0.0, h1 = 0.0;
            if (kind == K_TOWER || kind == K_LOW) {
                vec2 room = cellSize * vec2(big ? 2.0 : 1.0, 1.0);
                vec2 at, foot, footSet;
                bool setback;
                float hSet;
                towerShape(key, kind, big, height, cellSize, at, foot, setback, footSet, hSet);
                float top = setback ? hSet : height;
                bool annex = kind == K_TOWER && cl > 0.4 && hash3(key + 10.0) < 0.65;
                bool mast = kind == K_TOWER && hash3(key + 11.0) < 0.35;
                hTop = top;
                if (part < 0.5) {                         // the body
                    c = at; hw = foot; h0 = 0.0; h1 = height; exists = true;
                } else if (part < 1.5) {                  // its cornice
                    c = at; hw = foot + 0.006; h0 = height - 0.014; h1 = height; exists = true;
                } else if (part < 2.5) {                  // a tier set back on top
                    c = at; hw = footSet; h0 = height; h1 = hSet; exists = setback;
                } else if (part < 3.5) {                  // a lower annex leaning on it
                    vec2 sg = sign(vec2(hash3(key + 12.0), hash3(key + 13.0)) - 0.5);
                    hw = foot * vec2(0.55, 0.5);
                    c = at + sg * foot * vec2(0.75, 0.6);
                    vec2 centre = vec2(big ? 0.5 * cellSize.x : 0.0, 0.0);
                    c = clamp(c, centre - 0.5 * room + hw, centre + 0.5 * room - hw);
                    h0 = 0.0; h1 = height * mix(0.45, 0.8, hash3(key + 14.0)); exists = annex;
                } else {                                  // a mast
                    c = at + (vec2(hash3(key + 15.0), hash3(key + 16.0)) - 0.5) * (setback ? footSet : foot);
                    hw = vec2(0.0015); h0 = top; h1 = top + mix(0.04, 0.09, hash3(key + 17.0)); exists = mast;
                    vBox.z = 1.0 + hash3(key + 18.0);
                }
            } else if (kind == K_RUNWAY) {
                vec2 foot = 0.5 * cellSize * vec2(0.97, 0.72);
                float hr = mix(0.4, 0.44, hash3(key + 3.0));
                vec2 tw = vec2((hash3(key + 4.0) < 0.5 ? -1.0 : 1.0) * foot.x * 0.75, foot.y * 0.8);
                hTop = hr;
                if (part < 0.5)      { c = vec2(0.0); hw = foot; h0 = 0.0; h1 = hr; exists = true; }
                else if (part < 1.5) { c = tw; hw = vec2(0.012); h0 = hr; h1 = hr + 0.08; exists = true; }
                else if (part < 2.5) { c = tw; hw = vec2(0.022); h0 = hr + 0.08; h1 = hr + 0.105; exists = true; }
            } else if (kind == K_CHIMNEY) {
                vec2 foot = 0.5 * cellSize * vec2(0.85, 0.55);
                float hh = mix(0.22, 0.3, hash3(key + 3.0));
                if (part < 0.5)      { c = vec2(0.0); hw = foot; h0 = 0.0; h1 = hh; exists = true; }
                else if (part < 1.5) { c = vec2(-foot.x * 0.4, foot.y * 0.9); hw = foot * vec2(0.5, 0.4); h0 = 0.0; h1 = hh * 0.8; exists = true; }
                else if (part < 2.5) { c = vec2(0.0); hw = vec2(foot.x * 0.9, 0.006); h0 = hh; h1 = hh + 0.012; exists = true; }  // a roof ridge
            } else if (kind == K_PYRAMID) {
                float R = 0.5 * min(cellSize.x, cellSize.y) * 0.9;
                if (part < 0.5) { c = vec2(0.0); hw = vec2(R); h0 = 0.0; h1 = 0.22; exists = true; }
            } else if (kind == K_SHAFT) {
                float R = 0.5 * min(cellSize.x, cellSize.y) * 0.7 - 0.016;
                if (part < 3.5) {
                    float ang = part * 1.5707963 + 0.4;
                    c = R * vec2(cos(ang), sin(ang));
                    hw = vec2(0.007); h0 = 0.0; h1 = 0.38; exists = true;
                }
            } else if (kind == K_TANK) {
                vec2 foot = 0.5 * cellSize * vec2(0.3, 0.25);
                if (part < 0.5) { c = vec2(cellSize.x * 0.3, -cellSize.y * 0.25); hw = foot; h0 = 0.0; h1 = 0.24; exists = true; }
            } else if (kind == K_STATION) {
                if (part < 1.5) {                         // housings either side along
                    c = vec2((part < 0.5 ? -1.0 : 1.0) * 0.16, 0.0); hw = vec2(0.05, 0.035); h0 = 0.0; h1 = 0.24; exists = true;
                } else if (part < 2.5) {                  // the conduit between them
                    c = vec2(0.0); hw = vec2(0.16, 0.008); h0 = 0.19; h1 = 0.21; exists = true;
                } else if (part < 4.5) {                  // clamps on the cable (at 0.36), either side of the dish
                    c = vec2((part < 3.5 ? -1.0 : 1.0) * 0.065, 0.0); hw = vec2(0.016, 0.024); h0 = 0.333; h1 = 0.387; exists = true;
                } else if (part < 6.5) {                  // antennas up from the dish's rim, about to the cable
                    c = vec2(0.0, (part < 5.5 ? -1.0 : 1.0) * 0.1); hw = vec2(0.0012); h0 = 0.31;
                    h1 = part < 5.5 ? 0.39 : 0.365; exists = true;
                    vBox.z = 1.0 + hash3(key + 18.0 + part);
                } else {                                  // the pickup, from the dish up to the cable
                    c = vec2(0.0); hw = vec2(0.01); h0 = 0.32; h1 = 0.36; exists = true;
                }
            } else if (kind == K_BRIDGE) {
                float wide = mix(0.025, 0.045, hash3(key + 3.0));
                if (part < 0.5)      { c = vec2(0.0); hw = vec2(wide, cellSize.y); h0 = hd; h1 = hd + 0.022; exists = true; }
                else if (part < 1.5) { c = vec2(0.0); hw = vec2(wide * 0.5, cellSize.y * 0.95); h0 = hd - 0.02; h1 = hd; exists = true; }
            }
            if (exists) {
                vec3 q, nq;
                boxCorner(VERTEX.x, VERTEX.y, q, nq);
                lp = vec3(c + q.xy * hw, mix(h0, h1, q.z));
                ln = nq;
                bool roof = VERTEX.y > 3.5;
                vFace = vec3(VERTEX.y < 1.5 ? q.y * hw.y : q.x * hw.x, lp.z, roof ? 1.0 : 0.0);
                vPanel = roof ? vec4(q.x * hw.x, q.y * hw.y, hw)
                              : vec4(vFace.x, lp.z - h0, VERTEX.y < 1.5 ? hw.y : hw.x, h1 - h0);
                vBox.x = h1;
            }
        } else {
            // The lathe: profile ring k (h, r) about centre c, round or
            // square (r is then the half side).
            float k = VERTEX.y, m = VERTEX.x;
            vec2 c = vec2(0.0);
            vec4 P = vec4(0.0);     // the profile's sizes: R, H, base, variant
            float shape = 0.0;      // 0: none, else the lathe kind
            bool square = false;
            if (kind == K_CHIMNEY) {
                vec2 foot = 0.5 * cellSize * vec2(0.85, 0.55);
                c = vec2(foot.x * 0.55, -foot.y * 0.1);
                P = vec4(mix(0.018, 0.03, hash3(key + 20.0)), mix(0.38, 0.5, hash3(key + 21.0)), 0.0, 0.0);
                shape = K_CHIMNEY;
            } else if (kind == K_PYRAMID) {
                float R = 0.5 * min(cellSize.x, cellSize.y) * 0.85;
                P = vec4(R, mix(0.44, 0.6, hash3(key + 20.0)), 0.22, step(0.5, hash3(key + 21.0)));
                shape = K_PYRAMID; square = true;
            } else if (kind == K_SHAFT) {
                P = vec4(0.5 * min(cellSize.x, cellSize.y) * 0.7, mix(0.36, 0.4, hash3(key + 20.0)), 0.0, 0.0);
                shape = K_SHAFT;
            } else if (kind == K_TANK) {
                P = vec4(0.5 * min(cellSize.x, cellSize.y) * mix(0.55, 0.75, hash3(key + 20.0)), mix(0.2, 0.3, hash3(key + 21.0)), 0.0, 0.0);
                c = vec2(-cellSize.x * 0.08, cellSize.y * 0.05);
                shape = K_TANK;
            } else if (kind == K_STATION) {
                shape = K_STATION;
            } else if (kind == K_TOWER && hash3(key + 19.0) < 0.4) {
                // A small tank on the roof.
                vec2 at, foot, footSet;
                bool setback;
                float hSet;
                towerShape(key, kind, big, height, cellSize, at, foot, setback, footSet, hSet);
                c = at + foot * vec2(0.45, -0.4) * (setback ? 0.4 : 1.0);
                P = vec4(mix(0.016, 0.026, hash3(key + 20.0)), 0.025, setback ? hSet : height, 0.0);
                shape = K_TANK;
            }
            exists = shape > 0.5;
            if (exists) {
                float k0 = max(k - 1.0, 0.0), k1 = min(k + 1.0, 9.0);
                vec2 pr = latheProfile(shape, k, P);
                vec2 dpr = latheProfile(shape, k1, P) - latheProfile(shape, k0, P);
                float phi = m / 12.0 * 6.2831853;
                vec2 dir = vec2(cos(phi), sin(phi));
                float sq = square ? 1.0 / max(abs(dir.x), abs(dir.y)) : 1.0;
                lp = vec3(c + pr.y * sq * dir, pr.x);
                // The normal: square to the ring's tangent and the profile's.
                vec2 tang = square ? (abs(dir.x) > abs(dir.y) ? vec2(0.0, 1.0) : vec2(1.0, 0.0)) : vec2(-dir.y, dir.x);
                vec2 outw = square ? (abs(dir.x) > abs(dir.y) ? vec2(sign(dir.x), 0.0) : vec2(0.0, sign(dir.y))) : dir;
                ln = normalize(vec3(outw * dpr.x, -dpr.y * (square ? 1.0 : 1.0)) + vec3(0.0, 0.0, 1e-4));
                bool inner = (shape == K_CHIMNEY && k > 5.5) || (shape == K_SHAFT && k > 2.5);
                vFace = vec3(k, pr.x, inner ? 1.0 : 0.0);
                vPanel = vec4(m / 12.0, pr.y, 0.0, 0.0);   // round (0..1) and radius
                vBox.x = P.z + P.y;
            }
        }
        if (kind == K_STATION) {
            vBox.y = floor(cell.y / 3.0);                // which cable it's under
            vFlowS = s0 + mid.x + sOffset;
        }

        // Onto the wall: along, round (leaning in a little less than the
        // wall's curve), up.
        float s = sAt + lp.x;
        float a = mid.y / wallR + lp.y / ((wallR - 0.4 * lp.z) * roundScale(sAt));
        vec3 T, roundDir, radial;
        vec3 pos = surface(s, a, lp.z, T, roundDir, radial);

        vLocal = pos;
        vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
        vNormal = ln.x * T + ln.y * roundDir - ln.z * radial;
        vS = s;
        vTone = hash3(key + 30.0);
        vLayer = 4.0;
        vHeight = lp.z;
        vOwn = -1.0;
        vKind = vec2(kind, part);

        bool gone = !exists || kind == K_NONE;
        POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0)
                        : INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
        return;
    }

    // The lining and the light cables.
    Piece p = pieceOf(layer, slot, UV1, blockIndex, circ);
    float sCentre = s0 + p.middle.x;

    // Off the pipe's ends, drawn finer by the fine mesh, or too far off to
    // see: collapse to a point. A chamber has no light cables, and nothing
    // crowded by its far pole.
    float far = layer > 2.5 || layer < 0.5 ? 32.0 : (layer < 1.5 ? 20.0 : 13.0);
    vec3 Tc, Rc, Oc;
    vec3 at = surface(clamp(sCentre, 0.0, wallLen), p.middle.y / wallR, 0.0, Tc, Rc, Oc);
    float camDist = length((INSTANCE_MODEL_MATRIX * vec4(at, 1.0)).xyz - CAMERA_POSITION);
    bool gone = s0 > wallLen || s0 + BLOCK < 0.0 || camDist > far
             || (!fine && fineFirst > -0.5 && b > fineFirst - 0.5 && b < fineFirst + 1.5)
             || (layer > 2.5 && hasEnergy < 0.5);    // no light cables in this biome
    if (hub) gone = gone || layer > 2.5 || roundScale(sCentre) < 0.5;

    if (gone) {
        vLocal = vec3(0.0); vWorld = vec3(0.0); vNormal = vec3(0.0, 0.0, 1.0);
        vS = 0.0; vFlowS = 0.0; vTone = 0.0; vLayer = layer; vHeight = 0.0;
        vFace = vec3(0.0); vBox = vec3(0.0); vOwn = -1.0; vPanel = vec4(0.0); vKind = vec2(0.0);
        POSITION = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }

    vec3 C, T, side, up;
    float s, h;
    float u = ringAt(p, ring);
    float r = pieceFrame(p, s0, u, C, T, side, up, s, h);
    vec3 n = cos(phi) * side + sin(phi) * up;
    vec3 pos = C + r * n;

    vLocal = pos;
    vWorld = (INSTANCE_MODEL_MATRIX * vec4(pos, 1.0)).xyz;
    vNormal = n;
    vS = s + r * dot(n, Tc);
    vFlowS = s + sOffset;
    vTone = p.tone;
    vLayer = layer;
    vHeight = h + r * sin(phi);
    vFace = vec3(0.0);
    vBox = vec3(0.0);
    vOwn = -1.0;
    // Its surface, unrolled: along it (a big pipe's from the path, so it
    // carries on from cell to cell; a piece's from its start) and round
    // it, in world units, and its radius.
    vPanel = vec4(layer < 0.5 ? s : (u + hash3(vec3(UV1, layer + slot))) * p.cell.x, phi * r, r, 0.0);
    vKind = vec2(0.0);
    POSITION = INSTANCE_MODELVIEWPROJECTION_MATRIX * vec4(pos, 1.0);
}
