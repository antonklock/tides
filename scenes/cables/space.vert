// cables: outside, in space (see Scene.qml's "space"). With isSky = 1 the
// grid mesh as a sphere round the ship, for the stars; otherwise the planet
// (its mesh has no shape of its own, only what each vertex is part of,
// UV1.x): its ground, the black blocks standing all over it, and at each
// of its pipes' openings a rim and a few blocks. In the model's own space,
// whose middle is the planet's.

VARYING vec3 vPos;      // model space
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING vec3 vPart;     // x: which part (as UV1.x); blocks: y its shade; pipes: y its shade, z how far along (and vShape: x round, y radius, z tone); rims: y round (radians), z the radius
VARYING vec4 vShape;    // what's built by an opening (parts 5, 6): boxes: across a side and up it (or x, z on its roof), 1 on its roof;
                        // lathes: round (radians), up, how far up its profile (0..1); w: its kind + 100 * which opening

float hash3(vec3 p)
{
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

vec4 mouth(float i)
{
    return i < 0.5 ? mouth0 : i < 1.5 ? mouth1 : i < 2.5 ? mouth2 : i < 3.5 ? mouth3
         : i < 4.5 ? mouth4 : i < 5.5 ? mouth5 : i < 6.5 ? mouth6 : i < 7.5 ? mouth7
         : i < 8.5 ? mouth8 : i < 9.5 ? mouth9 : i < 10.5 ? mouth10 : mouth11;
}

// The ground round an opening is in SECTORS: pipes come in over some of
// them (two at least), and the rest are built on, by the opening's biome.
const float SECTORS = 6.0;
bool pipesIn(float k, float s)
{
    if (s < 0.5) return true;
    if (abs(s - 3.0) < 0.5) return false;
    return hash3(vec3(k, s, planetSeed + 21.3)) < 0.45;
}
// The angle round for a pipe at f (0..1) across all of an opening's pipe sectors.
float pipeAngle(float k, float f)
{
    float P = 0.0;
    for (int s = 0; s < 6; s++) if (pipesIn(k, float(s))) P += 1.0;
    float at = f * P, idx = min(floor(at), P - 1.0), seen = 0.0;
    for (int s = 0; s < 6; s++) {
        if (!pipesIn(k, float(s))) continue;
        if (seen == idx) return (float(s) + 0.1 + 0.8 * (at - idx)) / SECTORS * 6.2831853;
        seen += 1.0;
    }
    return 0.0;
}

// A lathe's profile at u (0..1, from its foot up and round to the middle
// of its top): radius and height. shape 0: a drum under a dome (k how
// high the dome is, of R); 1: a column; 2: a cooling tower, open on top.
vec2 profileAt(float shape, float u, float R, float H, float k)
{
    if (shape < 0.5) {
        if (u < 0.3) return vec2(R, mix(-0.05, H, u / 0.3));
        float a = (u - 0.3) / 0.7 * 1.5707963;
        return vec2(R * cos(a), H + k * R * sin(a));
    } else if (shape < 1.5) {
        if (u < 0.85) return vec2(R, mix(-0.05, H, u / 0.85));
        return vec2(R * (1.0 - (u - 0.85) / 0.15), H);
    }
    if (u < 0.92) {
        float h = u / 0.92;
        float r = h < 0.75 ? mix(R, 0.66 * R, 1.0 - pow(1.0 - h / 0.75, 2.0))
                           : mix(0.66 * R, 0.78 * R, pow((h - 0.75) / 0.25, 2.0));
        return vec2(r, mix(-0.05, H, h));
    }
    return vec2(0.78 * R * (1.0 - 1.9 * (u - 0.92)), H);
}

// What an opening's biome builds in a sector (b: 0 pipes, 1 energy, 2
// city), item j: where (out from the opening's middle, across), its kind,
// and for a box its half sizes (x out, z across) and height, how high it's
// lifted and tilted; for a lathe (R, H, shape, dome) in size and lift.
// Kinds: 0 shed, 1 pipe rack, 2 plant, 3 tank, 4 column, 5 flare stack;
// 10 solar panels, 11 substation, 12 cooling tower, 13 reactor, 14 pylon;
// 20 a landing bay, 21 a building, 22 an observatory, 23 a mast, 24 a dome.
void builtBox(float b, float j, vec4 h, out vec2 at, out float kind, out vec3 size, out float lift, out float tilt)
{
    lift = 0.0;
    tilt = 0.0;
    if (b > 1.5) {
        if (j < 0.5) {
            kind = 20.0; at = vec2(4.0, 0.2 * (h.x - 0.5)); size = vec3(0.5, 0.05, 0.42);
        } else {
            // A block of buildings: four across, three deep, taller nearer the opening.
            float c = mod(j - 1.0, 4.0), row = floor((j - 1.0) / 4.0);
            float out_ = 2.05 + 0.55 * row + 0.1 * (h.x - 0.5);
            kind = 21.0;
            at = vec2(out_, (c - 1.5) * 0.47 * out_ / 2.4 + 0.08 * (h.y - 0.5));
            size = vec3(mix(0.1, 0.2, h.z), mix(0.35, 1.7, h.w * h.w) * (1.0 - 0.25 * row), mix(0.1, 0.2, h.x));
        }
    } else if (b > 0.5) {
        if (j < 9.5) {
            // Solar panels, two rows of five.
            float row = floor(j / 5.0), c = mod(j, 5.0);
            kind = 10.0; at = vec2(2.1 + 0.55 * row, (c - 2.0) * 0.5); size = vec3(0.19, 0.012, 0.22);
            lift = 0.08; tilt = 0.5;
        } else {
            kind = 11.0; at = vec2(3.25, (j - 10.5) * 1.0); size = vec3(0.15, mix(0.1, 0.17, h.x), 0.2);
        }
    } else {
        if (j < 1.5) {
            kind = 0.0; at = vec2(2.2 + 0.1 * j, (j - 0.5) * 1.3); size = vec3(0.17, 0.15, 0.4);
        } else if (j < 4.5) {
            kind = 1.0; at = vec2(2.8 + 0.18 * (j - 2.0), 0.0); size = vec3(0.03, 0.025, 0.95); lift = 0.16 + 0.06 * (j - 2.0);
        } else {
            float c = j - 5.0;
            kind = 2.0; at = vec2(3.4 + 0.35 * mod(c, 3.0) + 0.15 * h.x, (c - 3.0) * 0.36 + 0.1 * (h.y - 0.5));
            size = vec3(mix(0.06, 0.15, h.y), mix(0.06, 0.24, h.z), mix(0.06, 0.15, h.w));
        }
    }
}
void builtLathe(float b, float j, vec4 h, out vec2 at, out float kind, out vec4 shape)
{
    if (b > 1.5) {
        if (j < 0.5)      { kind = 22.0; at = vec2(5.0, -0.5);  shape = vec4(0.42, 0.2, 0.0, 1.0); }
        else if (j < 1.5) { kind = 23.0; at = vec2(3.6, 1.35);  shape = vec4(0.045, mix(1.8, 2.6, h.y), 1.0, 0.0); }
        else if (j < 2.5) { kind = 24.0; at = vec2(4.7, 1.0);   shape = vec4(0.24, 0.08, 0.0, 0.9); }
        else              { kind = 22.0; at = vec2(3.9, -1.35); shape = vec4(0.26, 0.14, 0.0, 1.0); }
    } else if (b > 0.5) {
        if (j < 0.5)      { kind = 12.0; at = vec2(4.7, -0.8); shape = vec4(0.42, 1.15, 2.0, 0.0); }
        else if (j < 1.5) { kind = 13.0; at = vec2(3.9, 1.1);  shape = vec4(0.34, 0.24, 0.0, 1.0); }
        else if (j < 2.5) { kind = 14.0; at = vec2(3.3, 0.0);  shape = vec4(0.025, 1.3, 1.0, 0.0); }
        else              { kind = 12.0; at = vec2(4.4, 0.55); shape = vec4(0.32, 0.9, 2.0, 0.0); }
    } else {
        if (j < 0.5)      { kind = 3.0; at = vec2(4.6, -0.7);  shape = vec4(0.3, 0.28, 0.0, 0.35); }
        else if (j < 1.5) { kind = 4.0; at = vec2(3.6, 0.95);  shape = vec4(0.06, mix(1.2, 1.7, h.y), 1.0, 0.0); }
        else if (j < 2.5) { kind = 5.0; at = vec2(4.9, 0.6);   shape = vec4(0.03, 2.0, 1.0, 0.0); }
        else              { kind = 3.0; at = vec2(4.0, -1.35); shape = vec4(0.2, 0.22, 0.0, 0.35); }
    }
}

// The way out at (x, y) units over the ground from the planet's top.
// ---- The power line out of an energy (or city) opening (parts 7, 8): its
// three cables come up out of the hole and away over the ground on
// LINE_TOWERS towers, down at the end into a terminal. It runs out
// between sectors 1 and 2.
const float LINE_TOWERS = 8.0;
const float LINE_GAP = 0.26;         // between its cables, on the towers
const float RING_R = 1.12, RING_H = 0.315;   // the ring on the rim they come into (part 9)
bool hasLine(float biome) { return biome > 0.5 && biome < 2.5; }
float towerD(float i) { return 2.3 + 3.0 * i + 0.4 * i * i; }     // how far out tower i is
float towerH(float i) { return 1.05 + 0.08 * i; }                   // and its arm's height
float lineEnd() { return towerD(LINE_TOWERS - 1.0) + 1.6; }       // the terminal
void lineFrame(vec3 o, vec3 e, vec3 f, out vec3 X, out vec3 Z)
{
    float th = 2.0 / SECTORS * 6.2831853;
    X = cos(th) * e + sin(th) * f;
    Z = cross(X, o);
}
// Cable c (0..2) at t (0..1) along: (how far out, how high, across).
vec3 linePoint(float t, float c)
{
    float spans = LINE_TOWERS + 1.0;
    float at = t * spans, i = min(floor(at), spans - 1.0), u = at - i;
    float zc = (c - 1.0) * LINE_GAP;
    if (i < 0.5 || i > spans - 1.5) {
        // Up out of the hole, steeply over its lip; or down from the last
        // tower into the terminal.
        bool first = i < 0.5;
        float dl = towerD(LINE_TOWERS - 1.0), hl = towerH(LINE_TOWERS - 1.0) - 0.06;
        vec2 P0 = first ? vec2(RING_R, RING_H + 0.05) : vec2(dl, hl);
        vec2 C = first ? vec2(RING_R + 0.35, 1.05) : vec2(dl + 1.3, hl);
        vec2 P1 = first ? vec2(towerD(0.0), towerH(0.0) - 0.04) : vec2(lineEnd(), 0.25);
        vec2 B = (1.0 - u) * (1.0 - u) * P0 + 2.0 * u * (1.0 - u) * C + u * u * P1;
        return vec3(B, (c - 1.0) * (first ? mix(0.1, LINE_GAP, u) : mix(LINE_GAP, 0.12, u)));
    }
    float da = towerD(i - 1.0), db = towerD(i);
    float sag = 0.04 * (db - da);
    return vec3(mix(da, db, u), mix(towerH(i - 1.0), towerH(i), u) - 0.04 - sag * 4.0 * u * (1.0 - u), zc);
}
vec3 onLine(vec3 q, vec3 o, vec3 X, vec3 Z)
{
    float a = q.x / planetRadius;
    return (cos(a) * o + sin(a) * X) * (planetRadius + q.y) + Z * q.z;
}

vec3 outAt(vec2 p)
{
    float d = max(length(p), 1e-4), a = d / planetRadius;
    return cos(a) * top + sin(a) * (p.x * east + p.y * cross(top, east)) / d;
}

// A pipe at an opening, at t (0..1) along it: x how far out from the
// opening's middle, y how high over the ground. It comes out of the ground
// `start` out, runs in, up over the rim and down inside to `deep`, and
// there into the wall. r: its radius.
vec2 pipeCorner(float i, float start, float deep, float r)
{
    return i < 0.5 ? vec2(start, -r) : i < 1.5 ? vec2(start - 0.5, 0.8 * r) : i < 2.5 ? vec2(2.0, 0.8 * r)
         : i < 3.5 ? vec2(1.55, 0.26 + 0.8 * r) : i < 4.5 ? vec2(0.94, 0.28 + 0.9 * r)
         : i < 5.5 ? vec2(0.685 - 0.9 * r, 0.12 + 0.9 * r) : i < 6.5 ? vec2(0.685 - 0.9 * r, -deep) : vec2(1.05, -deep - 0.7);
}
vec2 pipeLine(float d, float start, float deep, float r)      // d units along
{
    vec2 a = pipeCorner(0.0, start, deep, r);
    for (int i = 1; i < 8; i++) {
        vec2 b = pipeCorner(float(i), start, deep, r);
        float l = length(b - a);
        if (d <= l || i == 7) return a + (b - a) * (d / l);
        d -= l;
        a = b;
    }
    return a;
}
// Its middle in space: out along the ground at o with jogs to the side.
vec3 pipeAt(float t, vec4 rnd, float angle, float start, float deep, float r, vec3 o, vec3 e, vec3 f)
{
    // Rings lie closer together from the rim on.
    float whole = start + deep + 1.6, outer = start - 2.3;
    float d = t < 0.35 ? t / 0.35 * outer : mix(outer, whole, (t - 0.35) / 0.65);
    vec2 p = vec2(0.0);
    for (int i = -2; i <= 2; i++) p += 0.2 * pipeLine(d + 0.07 * float(i), start, deep, r);
    float j1 = mix(0.35, 0.6, rnd.z) * start, j2 = mix(0.65, 0.9, rnd.w) * start;
    float side = (rnd.x - 0.5) * 2.2 * smoothstep(j1 - 0.35, j1 + 0.35, p.x)
               + (rnd.y - 0.5) * 3.0 * smoothstep(j2 - 0.35, j2 + 0.35, p.x);
    vec3 X = cos(angle) * e + sin(angle) * f, Y = cross(o, X);
    vec3 g = o * planetRadius + X * p.x + Y * side;
    return g * (1.0 + (planetRadius + p.y - dot(g, o)) / planetRadius
                    - (p.y > -1.0 ? dot(g - o * dot(g, o), g - o * dot(g, o)) / (2.0 * planetRadius * planetRadius) * step(1.5, p.x) : 0.0));
}

// ---- Traffic between the openings (part 10): out of a city's opening,
// cars and trucks rise up, cross over the ground on a great circle and
// drop into another opening; and back, half the routes the other way.
// UV0.y: which box, three to a car, ROUTE_CARS cars to each of ROUTES routes.
const float ROUTES = 4.0, ROUTE_CARS = 8.0;
const float ROUTE_SCALE = 0.55;     // the cars, a little larger than in the pipes, to show from up here

// Box b of a car (kind 0) or truck (1), as pipes.vert's carBox.
void carBox(float kind, float b, out vec2 c, out vec3 hw)
{
    if (kind < 0.5) {
        if (b < 0.5)      { c = vec2(0.0, -0.012);    hw = vec3(0.055, 0.026, 0.022); }
        else if (b < 1.5) { c = vec2(-0.006, 0.010);  hw = vec3(0.027, 0.019, 0.012); }
        else              { c = vec2(-0.036, -0.008); hw = vec3(0.015, 0.037, 0.011); }
    } else {
        if (b < 0.5)      { c = vec2(0.058, -0.014);  hw = vec3(0.022, 0.026, 0.032); }
        else if (b < 1.5) { c = vec2(-0.022, -0.016); hw = vec3(0.054, 0.031, 0.046); }
        else              { c = vec2(0.0, -0.026);    hw = vec3(0.072, 0.019, 0.010); }
    }
}

// On a route from o to o2 (ang apart, cruising H up, `side` off its
// middle), at u (0..1): where, and up there.
vec3 routePoint(vec3 o, vec3 o2, float ang, float H, float side, float u, out vec3 up)
{
    float w = smoothstep(0.1, 0.9, u);
    up = ang > 1e-3 ? normalize(sin((1.0 - w) * ang) * o + sin(w * ang) * o2) : o;
    float alt = u < 0.5 ? mix(-1.5, H, smoothstep(0.0, 0.14, u)) : mix(-1.5, H, smoothstep(1.0, 0.86, u));
    vec3 across = normalize(cross(o, o2) + 1e-4 * east);
    // (Fanned out in the openings, as they come up out of the lanes.)
    return up * (planetRadius + alt) + across * side;
}

void MAIN()
{
    // No planet (Scene.qml draws it so as it starts, to have it ready):
    // nothing.
    if (planet.w <= 0.0) { POSITION = vec4(2.0, 2.0, 2.0, 1.0); return; }
    vec3 p, n;
    vPart = vec3(UV1.x, 0.0, 0.0);
    vShape = vec4(0.0);
    bool gone = false;
    if (isSky > 0.5) {
        float th = UV0.x * 3.14159265, a = UV0.y * 6.2831853;
        n = vec3(sin(th) * cos(a), cos(th), sin(th) * sin(a));
        p = n * 350.0;
    } else if (UV1.x < 0.5) {
        // The ground: UV0 how far out from the top (0..1), and which way.
        float a = UV0.y * 6.2831853;
        n = outAt(UV0.x * 190.0 * vec2(cos(a), sin(a)));
        p = n * planetRadius;
    } else if (UV1.x < 1.5) {
        // A block: VERTEX its corner (x, z -1..1, y 0..1), UV0 its cell.
        float r0 = hash3(vec3(UV0, planetSeed)), r1 = hash3(vec3(UV0, planetSeed + 1.3));
        float r2 = hash3(vec3(UV0, planetSeed + 2.7)), r3 = hash3(vec3(UV0, planetSeed + 4.1));
        vec2 at = (UV0 + 0.8 * vec2(r0, r1) - 0.4) * 6.5;
        vec2 size = mix(vec2(0.5), vec2(3.2), vec2(r2 * r2, fract(r2 * 17.3)));
        float tall = r3 < 0.55 ? mix(0.2, 1.2, r3 / 0.55) : r3 < 0.85 ? mix(1.2, 3.5, (r3 - 0.55) / 0.3)
                   : mix(4.0, 11.0, (r3 - 0.85) / 0.15);
        if (r3 > 0.85) size *= 0.35;
        vec3 o = outAt(at);
        // Clear of the openings, and lower the closer to one.
        float clear = 1e6;
        for (int i = 0; i < 12; i++) {
            vec4 m = mouth(float(i));
            if (m.w > -0.5) clear = min(clear, length(o - m.xyz) * planetRadius);
        }
        clear -= max(size.x, size.y) * 1.42 + 6.0;         // what's built round them reaches ~5.5
        // And clear of the power lines.
        for (int i = 0; i < 12; i++) {
            vec4 m = mouth(float(i));
            if (!hasLine(m.w)) continue;
            vec3 e = normalize(cross(m.xyz, cross(east, m.xyz))), X, Z;
            lineFrame(m.xyz, e, cross(m.xyz, e), X, Z);
            float along = atan(dot(o, X), dot(o, m.xyz)) * planetRadius;
            if (along > -2.0 && along < lineEnd() + 3.0)
                clear = min(clear, abs(dot(o, Z)) * planetRadius - max(size.x, size.y) * 1.42 - 1.2);
        }
        gone = clear < 0.0;
        tall = min(tall, 0.25 + 0.45 * clear);
        float t = r1 * 6.2831853;
        vec3 e = normalize(cross(o, cross(east, o))), f = cross(o, e);
        vec3 X = cos(t) * e + sin(t) * f, Z = cross(X, o);
        p = o * (planetRadius - 0.3 + (tall + 0.3) * VERTEX.y) + X * size.x * VERTEX.x + Z * size.y * VERTEX.z;
        n = X * NORMAL.x + o * NORMAL.y + Z * NORMAL.z;
        vPart.y = 1.0;
    } else {
        vec4 m = mouth(UV0.x);
        gone = m.w < -0.5;
        vec3 o = m.xyz;
        vec3 e = normalize(cross(o, cross(east, o))), f = cross(o, e);
        if (UV1.x > 9.5) {
            // Traffic: car `car` of route `route` out of this opening, if
            // it's a city's, to another (see routePoint).
            float car = floor(UV0.y / 3.0), b = mod(UV0.y, 3.0);
            float route = floor(car / ROUTE_CARS), slot = mod(car, ROUTE_CARS);
            gone = gone || m.w < 1.5 || m.w > 2.5;
            float others = 0.0;
            for (int i = 0; i < 12; i++) if (mouth(float(i)).w > -0.5 && abs(float(i) - UV0.x) > 0.5) others += 1.0;
            float pick = floor(hash3(vec3(UV0.x, route, planetSeed + 31.7)) * others), seen = 0.0;
            vec3 o2 = o;
            for (int i = 0; i < 12; i++) {
                vec4 m2 = mouth(float(i));
                if (m2.w < -0.5 || abs(float(i) - UV0.x) < 0.5) continue;
                if (abs(seen - pick) < 0.5) o2 = m2.xyz;
                seen += 1.0;
            }
            gone = gone || others < 0.5;
            float ang = acos(clamp(dot(o, o2), -1.0, 1.0));
            float H = mix(2.6, 5.5, hash3(vec3(UV0.x, route, planetSeed + 32.9)));
            float len = ang * (planetRadius + H) + 2.0 * (H + 1.5);
            bool back = mod(route, 2.0) > 0.5;
            float kind = hash3(vec3(UV0.x, car, planetSeed + 33.1)) < 0.3 ? 1.0 : 0.0;
            float u = fract(slot / ROUTE_CARS + hash3(vec3(UV0.x, route, planetSeed + 34.3))
                            + fogTime * mix(2.0, 3.0, hash3(vec3(UV0.x, route, 35.0))) / len);
            if (back) u = 1.0 - u;
            float side = (back ? 0.32 : -0.32) + 0.12 * (route - 1.5);
            vec3 U, Ue;
            vec3 P = routePoint(o, o2, ang, H, side, u, U);
            vec3 Hd = routePoint(o, o2, ang, H, side, u + 0.002, Ue) - routePoint(o, o2, ang, H, side, u - 0.002, Ue);
            if (back) Hd = -Hd;
            // Pitched as it goes: nose up climbing out of the opening, over
            // level, nose down into the other. Its side is square to the
            // route throughout, so it turns smoothly through straight up.
            vec3 Sd = normalize(cross(o, o2) + 1e-4 * east) * (back ? -1.0 : 1.0);
            vec3 toward = cross(Sd, U);
            vec3 Fw = dot(Hd, Hd) > 1e-8 ? normalize(Hd - dot(Hd, Sd) * Sd) : toward;
            U = cross(Fw, Sd);
            vec2 c;
            vec3 hw;
            carBox(kind, b, c, hw);
            vec3 q = vec3(c.x + hw.x * VERTEX.x, hw.y * VERTEX.z, c.y + hw.z * VERTEX.y) * ROUTE_SCALE;
            p = P + Fw * q.x + Sd * q.y + U * q.z;
            n = Fw * NORMAL.x + U * NORMAL.y + Sd * NORMAL.z;
            float face = NORMAL.x > 0.5 ? 1.0 : NORMAL.x < -0.5 ? 0.0 : abs(NORMAL.z) > 0.5 ? 2.0 : 4.0;
            vShape = vec4(VERTEX.x, VERTEX.z, VERTEX.y, face);
            vPart = vec3(10.0, hash3(vec3(UV0.x, car, 36.0)), kind + 2.0 * b);
        } else if (UV1.x > 6.5) {
            // The power line: its cables (7, VERTEX how far along and
            // round) and towers (8, boxes: VERTEX a corner).
            gone = gone || !hasLine(m.w);
            vec3 X, Z;
            lineFrame(o, e, f, X, Z);
            if (UV1.x > 8.5) {
                // The ring: VERTEX how far round (0..1), and round its tube.
                float a = VERTEX.x * 6.2831853;
                vec3 Xa = cos(a) * e + sin(a) * f;
                n = cos(VERTEX.z) * Xa + sin(VERTEX.z) * o;
                p = o * (planetRadius + RING_H) + Xa * RING_R + n * 0.055;
                vShape = vec4(a, VERTEX.z, 0.0, 31.0 + 100.0 * UV0.x);
                vPart.y = 0.8;
            } else if (UV1.x < 7.5) {
                float c = UV0.y;
                vec3 q = linePoint(VERTEX.x, c);
                vec3 C = onLine(q, o, X, Z);
                vec3 T = normalize(onLine(linePoint(min(VERTEX.x + 0.002, 1.0), c), o, X, Z)
                                 - onLine(linePoint(max(VERTEX.x - 0.002, 0.0), c), o, X, Z));
                vec3 A = normalize(cross(T, Z + 0.01 * o)), B = cross(T, A);
                n = cos(VERTEX.z) * A + sin(VERTEX.z) * B;
                p = C + n * 0.018;
                float span = floor(VERTEX.x * (LINE_TOWERS + 1.0));
                vPart.yz = vec2(0.3, span < 0.5 ? VERTEX.x * (LINE_TOWERS + 1.0) * 1.6 : q.x - 0.7);
                vShape = vec4(c, 0.0, 0.0, 30.0 + 100.0 * UV0.x);
            } else {
                float i = floor(UV0.y / 4.0), piece = mod(UV0.y, 4.0);
                bool terminal = i > LINE_TOWERS - 0.5;
                float d = terminal ? lineEnd() + 0.35 : towerD(i), H = towerH(i);
                float a = d / planetRadius;
                vec3 ot = cos(a) * o + sin(a) * X, Xt = cos(a) * X - sin(a) * o;
                vec3 size, q, at = vec3(0.0);
                float kind;
                if (terminal) {
                    kind = 11.0; size = vec3(0.3, 0.32, 0.34);
                    gone = gone || piece > 0.5;
                } else if (piece < 1.5) {
                    // A leg, leaning in.
                    kind = 15.0; size = vec3(0.03, H + 0.03, 0.03);
                    at.z = (piece < 0.5 ? -1.0 : 1.0) * mix(0.3, 0.09, VERTEX.y);
                } else if (piece < 2.5) {
                    // Its arm, the cables slung under it.
                    kind = 16.0; size = vec3(0.028, 0.05, 0.38); at.y = H - 0.02;
                } else {
                    // A spike over the arm, a light at its tip.
                    kind = 17.0; size = vec3(0.018, 0.3, 0.018); at.y = H;
                }
                q = at + vec3(size.x * VERTEX.x, -0.05 + (size.y + 0.05) * VERTEX.y, size.z * VERTEX.z);
                p = ot * (planetRadius + q.y) + Xt * q.x + Z * q.z;
                n = Xt * NORMAL.x + ot * NORMAL.y + Z * NORMAL.z;
                bool roof = NORMAL.y > 0.5;
                vShape = vec4(roof ? vec2(q.x, q.z) : vec2(abs(NORMAL.x) > 0.5 ? q.z : q.x, q.y - at.y),
                              VERTEX.y, kind + 100.0 * UV0.x);
                vPart.y = 0.7;
            }
        } else if (UV1.x > 4.5) {
            // What's built where no pipes come in: in sector s, item j.
            float per = UV1.x > 5.5 ? 4.0 : 12.0;
            float s = floor(UV0.y / per), j = mod(UV0.y, per);
            gone = gone || pipesIn(UV0.x, s);
            vec4 h = vec4(hash3(vec3(UV0, planetSeed + 31.1)), hash3(vec3(UV0, planetSeed + 32.3)),
                          hash3(vec3(UV0, planetSeed + 33.7)), hash3(vec3(UV0, planetSeed + 34.9)));
            float th = (s + 0.5 + 0.12 * (h.w - 0.5)) / SECTORS * 6.2831853;
            vec3 X = cos(th) * e + sin(th) * f, Z = cross(X, o);
            vec2 at;
            float kind;
            if (UV1.x < 5.5) {
                // A box: VERTEX its corner (x, z -1..1, y 0..1).
                vec3 size;
                float lift, tilt;
                builtBox(m.w, j, h, at, kind, size, lift, tilt);
                vec3 q = vec3(size.x * VERTEX.x, -0.05 + (size.y + 0.05) * VERTEX.y, size.z * VERTEX.z);
                vec3 nq = NORMAL;
                // Panels lean back from the opening, to the light over it.
                float c = cos(tilt), sn = sin(tilt);
                q.xy = vec2(c * q.x + sn * q.y, -sn * q.x + c * q.y);
                nq.xy = vec2(c * nq.x + sn * nq.y, -sn * nq.x + c * nq.y);
                q.y += lift;
                p = o * (planetRadius + q.y) + X * (at.x + q.x) + Z * (at.y + q.z);
                n = X * nq.x + o * nq.y + Z * nq.z;
                bool roof = NORMAL.y > 0.5;
                vShape = vec4(roof ? vec2(size.x * VERTEX.x, size.z * VERTEX.z)
                                   : vec2(abs(NORMAL.x) > 0.5 ? size.z * VERTEX.z : size.x * VERTEX.x, size.y * VERTEX.y),
                              roof ? 1.0 : 0.0, kind + 100.0 * UV0.x);
            } else {
                // A lathe: VERTEX how far up its profile (0..1), and round.
                vec4 sh;
                builtLathe(m.w, j, h, at, kind, sh);
                vec2 pr = profileAt(sh.z, VERTEX.x, sh.x, sh.y, sh.w);
                vec2 d = profileAt(sh.z, min(VERTEX.x + 0.01, 1.0), sh.x, sh.y, sh.w)
                       - profileAt(sh.z, max(VERTEX.x - 0.01, 0.0), sh.x, sh.y, sh.w);
                vec2 nr = normalize(vec2(d.y, -d.x) + vec2(0.0, 1e-4));
                vec3 w = cos(VERTEX.z) * X + sin(VERTEX.z) * Z;
                p = o * (planetRadius + pr.y) + X * at.x + Z * at.y + w * pr.x;
                n = w * nr.x + o * nr.y;
                vShape = vec4(VERTEX.z, pr.y, VERTEX.x, kind + 100.0 * UV0.x);
            }
            vPart.y = mix(0.35, 1.0, h.z);
        } else if (UV1.x > 3.5) {
            // A pipe: VERTEX how far along (0..1), and round it.
            float n_ = UV0.y;
            vec4 rnd = vec4(hash3(vec3(UV0, planetSeed + 12.1)), hash3(vec3(UV0, planetSeed + 13.7)),
                            hash3(vec3(UV0, planetSeed + 15.1)), hash3(vec3(UV0, planetSeed + 16.9)));
            float r = mix(0.016, 0.058, rnd.x * rnd.x);
            if (mod(n_, 6.0) < 0.5) r = mix(0.065, 0.1, rnd.y);
            float start = mix(5.5, 13.0, rnd.w), deep = mix(1.6, 3.8, rnd.z);
            float angle = pipeAngle(UV0.x, (n_ + 0.5 * rnd.y) / UV1.y);   // bunched in their sectors
            vec3 C = pipeAt(VERTEX.x, rnd, angle, start, deep, r, o, e, f);
            vec3 T = normalize(pipeAt(VERTEX.x + 0.004, rnd, angle, start, deep, r, o, e, f)
                             - pipeAt(VERTEX.x - 0.004, rnd, angle, start, deep, r, o, e, f));
            vec3 A = normalize(cross(T, cos(angle + 1.5707963) * e + sin(angle + 1.5707963) * f + 0.001 * o)), B = cross(T, A);
            n = cos(VERTEX.z) * A + sin(VERTEX.z) * B;
            p = C + n * r;
            vPart.y = mix(0.2, 0.95, rnd.z);
            vShape = vec4(VERTEX.z, r, rnd.y, 0.0);
            vPart.z = (VERTEX.x < 0.35 ? VERTEX.x / 0.35 * (start - 2.3)
                                       : mix(start - 2.3, start + deep + 1.6, (VERTEX.x - 0.35) / 0.65)) + rnd.x * 9.0;
        } else if (UV1.x < 2.5) {
            // A block by an opening, set square to it.
            float r0 = hash3(vec3(UV0, planetSeed + 6.1)), r1 = hash3(vec3(UV0, planetSeed + 7.9));
            float r2 = hash3(vec3(UV0, planetSeed + 9.3));
            // (36 of them: a duct every sixth, the rest smaller blocks, two
            // to a place.)
            float t = (UV0.y + 0.6 * r0) / 36.0 * 6.2831853;
            gone = gone || !pipesIn(UV0.x, mod(floor(t / 6.2831853 * SECTORS), SECTORS));
            vec3 X = cos(t) * e + sin(t) * f, Z = cross(X, o);
            bool rib = mod(UV0.y, 6.0) < 0.5;     // a duct running out from the rim
            float far = rib ? 2.6 : mix(1.85, 4.4, r1);
            vec3 size = rib ? vec3(1.2, 0.16 + 0.1 * r2, 0.09)
                            : vec3(mix(0.06, 0.24, r2), mix(0.06, 0.42, r0 * r0), mix(0.05, 0.2, r1));
            p = o * (planetRadius - 0.1 + (size.y + 0.1) * VERTEX.y) + X * (far + size.x * VERTEX.x) + Z * size.z * VERTEX.z;
            n = X * NORMAL.x + o * NORMAL.y + Z * NORMAL.z;
            vPart.y = mix(0.25, 1.5, r2);
            // Across its face and up it (from the ground), or across its roof;
            // w: 1 on the roof, 2 for a duct; and its size.
            bool roof = NORMAL.y > 0.5;
            float up_ = (size.y + 0.1) * VERTEX.y - 0.1;
            vShape = vec4(roof ? size.x * VERTEX.x : abs(NORMAL.x) > 0.5 ? size.z * VERTEX.z : size.x * VERTEX.x,
                          roof ? size.z * VERTEX.z : up_,
                          size.y, (roof ? 1.0 : 0.0) + (rib ? 2.0 : 0.0));
            vPart.z = r0 * 7.0 + r1 * 3.0;
        } else {
            // Its rim: VERTEX its radius, height and how far round.
            vec3 X = cos(VERTEX.z) * e + sin(VERTEX.z) * f;
            p = o * (planetRadius + VERTEX.y) + X * VERTEX.x;
            n = X * NORMAL.x + o * NORMAL.y;
            vPart.yz = vec2(VERTEX.z, VERTEX.x);
        }
    }
    vPos = p;
    vWorld = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
    vNormal = n;
    POSITION = gone ? vec4(0.0, 0.0, 0.0, 1.0) : MODELVIEWPROJECTION_MATRIX * vec4(p, 1.0);
}
