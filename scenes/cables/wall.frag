// cables: the pipe and chamber walls, lined with a tangle of small pipes.
//
// Junctions: the inside of a junction is the union of its sphere and its
// arms (straight cylinders leadLen long out of the centre, one per pipe), so
// each surface there is thrown away where it lies inside one of the others:
// a pipe's wall inside the sphere or another arm, the sphere inside any arm.
// That leaves a round chamber with a hole into each pipe. A pipe tests the
// junctions at both its ends (hubA at its start, hubB at its end; w = 0 for
// none), skipping its own arm. A junction's sphere is drawn with hubA as
// itself and ownArmA = -1.
//
// The lining: no wall shows, only small pipes laid over it in three layers
// of different sizes. Each layer is a grid of square cells on the wall
// (along the path, and round it: a whole number of cells round, and along
// a whole number into Scene.qml's wrapLength, so it closes up). Every cell
// joins its four sides with two pipes: two 90 degree elbows (tight bends)
// or a crossing, one pipe over the other. So every pipe carries on into the
// next cell, and the whole layer is one tangled network. Each side of a
// cell gives the pipe through it a thickness, and a pipe changes thickness
// with a reducer at its elbow (or half way across a crossing).
//
// The pipes are drawn as raised cylinders: at each point the highest pipe
// surface of any layer shows (layers sit at different heights, so pipes
// pass over and under each other), shaded with its cylinder's normal. Where
// no pipe is, there's only a dark gap. It's all in the shader on the smooth
// wall: no real relief, so at grazing angles it flattens out. Far away,
// where a layer's cells shrink to a few pixels, its pipes fade to an even
// tone instead of shimmering.
//
// The light cables along a pipe are real (pipes.vert). Lit by a light at the camera; everything fades into the dark.

VARYING vec3 vLocal;
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING vec2 vWall;
VARYING vec3 vAlong;
VARYING vec3 vRound;

const vec3 BLUE  = vec3(0.149, 0.733, 0.851);   // #26BBD9
const vec3 GREEN = vec3(0.161, 0.827, 0.596);   // #29D398

// The grade: every surface's own colour is a deep blue, kept dark (BODY,
// times its shade), and catches the light in a pale blue sheen (SHEEN).
const vec3 BODY  = vec3(0.16, 0.36, 1.0) * 0.6;
const vec3 SHEEN = vec3(0.42, 0.78, 1.0);

// The light: far ahead down the pipe, shining back at the ship, so what
// faces away from it is lit and edges catch a pale blue rim (fresnel),
// brighter where they face the light. A little fill keeps the rest from
// going quite black: mostly it's black and highlights. base: the surface's colour; ao: how shut in it is.
// What shade() last lit, for the pulses' light (pulseLight), added after
// the dark near the ship.
vec3 litBase = vec3(0.0);
vec3 litN = vec3(0.0, 0.0, 1.0);
vec3 shade(vec3 base, vec3 N, vec3 V, float dist, float ao, float rimK)
{
    litBase = base * ao;
    litN = N;
    vec3 L = normalize(CAMERA_DIRECTION);
    float nl = dot(N, L);
    float key = max(nl, 0.0);
    float fres = pow(1.0 - max(dot(N, V), 0.0), 6.0);
    float near = 1.0 / (1.0 + 0.05 * dist * dist);
    return base * (0.001 + 0.25 * key * near) * ao
         + SHEEN * fres * 0.7 * key * rimK * (0.25 + 0.75 * near) * ao;
}

const float WRAP = 96.0;           // Scene.qml's wrapLength
const float CABLES = 6.0;          // light cables round the pipe
const float CABLE_RADIUS = 0.018;
const float PULSE_SPACING = 8.0;   // divides WRAP
const float BEND = 0.2;            // elbows' bend radius, in cells

bool inArm(vec3 q, vec4 arm)
{
    if (arm.w < 0.5) return false;
    float t = dot(q, arm.xyz);
    if (t <= 0.0 || t > leadLen) return false;
    return length(q - arm.xyz * t) < tubeRadius * 0.998;
}

// Is p inside junction `hub` anywhere but arm `own`? With own < 0 (the
// sphere itself), only the arms count.
bool inJunction(vec3 p, vec4 hub, vec4 a0, vec4 a1, vec4 a2, vec4 a3, vec4 a4, float own)
{
    if (hub.w < 0.5) return false;
    vec3 q = p - hub.xyz;
    if (own > -0.5 && dot(q, q) < hubRadius * hubRadius * 0.996) return true;
    if (abs(own - 0.0) > 0.5 && inArm(q, a0)) return true;
    if (abs(own - 1.0) > 0.5 && inArm(q, a1)) return true;
    if (abs(own - 2.0) > 0.5 && inArm(q, a2)) return true;
    if (abs(own - 3.0) > 0.5 && inArm(q, a3)) return true;
    if (abs(own - 4.0) > 0.5 && inArm(q, a4)) return true;
    return false;
}

float hash11(float x)
{
    return fract(sin(x * 127.1 + 311.7) * 43758.5453);
}

// The pulses' own light on what's round them: the heads nearest the ship
// (Scene.qml's pulseLights), a column each of pulsesA and pulsesB: where,
// and in w which cable plus how strong (0: none). Lit from close by, it
// falls off fast, wrapping a little round what faces away.
const float PULSE_LIGHT = 40.0;     // how bright, on a surface's own colour
const float PULSE_POOL = 0.5;       // how far it reaches before falling away (units)
float pulseOffset(float c) { return fract(c * 0.381966 + 0.2); }
vec3 pulseLight(vec3 P, vec3 N)
{
    vec3 sum = vec3(0.0);
    if (pulsesA[0].w <= 0.0) return sum;       // nearest first: none at all
    for (int i = 0; i < 8; i++) {
        vec4 L = i < 4 ? pulsesA[i] : pulsesB[i - 4];
        float k = fract(L.w);
        if (k <= 0.0) break;
        vec3 d = L.xyz - P;
        float r2 = dot(d, d);
        float nl = 0.25 + 0.75 * max(dot(N, d) * inversesqrt(r2 + 1e-6), 0.0);
        float q = 1.0 / (1.0 + r2 / (PULSE_POOL * PULSE_POOL));
        float fall = q * q * (1.0 - smoothstep(2.5, 3.5, sqrt(r2)));
        sum += mix(BLUE, GREEN, hash11(floor(L.w) + 7.0)) * k * nl * fall;
    }
    return sum * PULSE_LIGHT;
}

// Hash of whole-numbered coordinates, 0-1 ("hash without sine": stays
// random for large indices).
float hash3(vec3 p)
{
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

// The elbow from a cell's west side to its north side, in cell units
// (p from the cell's middle, x along, y round): straight in from the west,
// a bend of radius BEND about the middle, straight out to the north.
// Returns the offset from the nearest point on its centre line to p, and
// in t how far along it that point is (0 west, 1 north).
vec2 elbow(vec2 p, out float t)
{
    vec2 best = vec2(0.0, p.y);
    float bd = 1e9;
    t = 0.0;
    if (p.x <= -BEND) {
        bd = abs(p.y);
        best = vec2(0.0, p.y);
        t = 0.45 * (p.x + 0.5) / (0.5 - BEND);
    }
    if (p.y >= BEND && abs(p.x) < bd) {
        bd = abs(p.x);
        best = vec2(p.x, 0.0);
        t = 1.0 - 0.45 * (0.5 - p.y) / (0.5 - BEND);
    }
    if (p.x > -BEND && p.y < BEND) {
        vec2 q = p - vec2(-BEND, BEND);
        float l = length(q);
        vec2 dir = l > 1e-5 ? q / l : vec2(0.0, -1.0);
        vec2 o = q - dir * BEND;
        if (length(o) < bd) {
            best = o;
            t = 0.45 + 0.1 * clamp(atan(dir.x, -dir.y) / 1.5707963, 0.0, 1.0);
        }
    }
    return best;
}

// The pixel's best (highest) pipe surface so far.
float bestH;
vec3 bestN;
float bestTone;
float bestDetail;
float bestK;       // how far out from the pipe's middle, 0..1

vec3 wallN;     // into the pipe
vec3 along;     // the wall's directions, world space
vec3 round_;

// One pipe piece through the cell: o its offset (cell units) from the
// pipe's centre line, t how far along, rA/rB its thickness (radius, world
// units) at the two ends, lift its height above the layer.
void piece(vec2 o, float t, float rA, float rB, float lift, vec2 cellSize,
           float base, float tone, float detail)
{
    float r = mix(rA, rB, smoothstep(0.42, 0.58, t));
    vec2 ow = o * cellSize;
    float d = length(ow);
    if (d >= r) return;
    float k = d / r;
    float h = base + lift + r * sqrt(1.0 - k * k);
    if (h <= bestH) return;
    bestH = h;
    vec3 side = d > 1e-6 ? normalize(ow.x * along + ow.y * round_) : wallN;
    bestN = normalize(side * k + wallN * sqrt(1.0 - k * k));
    bestTone = tone;
    bestDetail = detail;
    bestK = k;
}

// One layer: `around` cells round (circ the distance round), cells
// cellLen long, `count` of them along before the pattern repeats; pipe
// radii rMin..rMax (world units) on top of height `base`; px the world
// size of a pixel here.
void layer(float s, float u, float circ, float around, float cellLen, float count,
           float base, float rMin, float rMax, float px, float id)
{
    vec2 cellSize = vec2(cellLen, circ / around);
    float detail = smoothstep(2.5, 6.0, min(cellSize.x, cellSize.y) / px);
    vec2 g = vec2(s / cellSize.x, u * around);
    vec2 cell = floor(g);
    vec2 p = fract(g) - 0.5;
    float j = mod(cell.x, count);
    float i = mod(cell.y, around);
    float j1 = mod(cell.x + 1.0, count);
    float i1 = mod(cell.y + 1.0, around);

    // Thickness through each side (shared with the next cell).
    float rW = mix(rMin, rMax, hash3(vec3(j, i, id + 0.1)));
    float rE = mix(rMin, rMax, hash3(vec3(j1, i, id + 0.1)));
    float rS = mix(rMin, rMax, hash3(vec3(j, i, id + 0.6)));
    float rN = mix(rMin, rMax, hash3(vec3(j, i1, id + 0.6)));

    float kind = hash3(vec3(j, i, id + 0.35));
    float tone = hash3(vec3(j, i, id + 0.8));
    float t;
    if (kind < 0.3) {
        // A crossing: one straight over the other.
        float over = hash3(vec3(j, i, id + 0.95)) < 0.5 ? 0.04 : 0.0;
        piece(vec2(0.0, p.y), p.x + 0.5, rW, rE, over, cellSize, base, tone, detail);
        piece(vec2(p.x, 0.0), p.y + 0.5, rS, rN, 0.04 - over, cellSize, base,
              fract(tone + 0.37), detail);
    } else if (kind < 0.65) {
        // West to north, east to south.
        vec2 o = elbow(p, t);
        piece(o, t, rW, rN, 0.0, cellSize, base, tone, detail);
        o = elbow(-p, t);
        piece(-o, t, rE, rS, 0.0, cellSize, base, fract(tone + 0.37), detail);
    } else {
        // West to south, east to north.
        vec2 o = elbow(vec2(p.x, -p.y), t);
        piece(vec2(o.x, -o.y), t, rW, rS, 0.0, cellSize, base, tone, detail);
        o = elbow(vec2(-p.x, p.y), t);
        piece(vec2(-o.x, o.y), t, rE, rN, 0.0, cellSize, base, fract(tone + 0.37), detail);
    }
}

// Volumetric fog: march the ray from the ship to here in 8 steps through
// fog of uneven density (3D noise, fixed in the world and drifting
// slowly, so the ship flies through its wisps): thin (fogNear) right up
// to the ship, thickening from fogStart. Steps are closer near the ship. Each
// step dims what's behind it and adds a little of the fog's own light:
// fogLight, scattered from the light ahead, so strongest looking down the
// pipe. On average it thickens as the plain fog did (63% at fogStart +
// fogRange).
float fogNoise(vec3 p)
{
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash3(i), n100 = hash3(i + vec3(1, 0, 0));
    float n010 = hash3(i + vec3(0, 1, 0)), n110 = hash3(i + vec3(1, 1, 0));
    float n001 = hash3(i + vec3(0, 0, 1)), n101 = hash3(i + vec3(1, 0, 1));
    float n011 = hash3(i + vec3(0, 1, 1)), n111 = hash3(i + vec3(1, 1, 1));
    return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
               mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

vec3 volumetricFog(vec3 col, vec3 dir, float dist)
{
    // By a planet there's only fog inside it: from where the ray goes in
    // (or the ship, if that's inside) to where it comes out.
    float from = 0.0;
    if (planet.w > 0.5) {
        vec3 q = CAMERA_POSITION - planet.xyz;
        float b = dot(q, dir), disc = b * b - dot(q, q) + planet.w * planet.w;
        if (disc <= 0.0) return col;
        from = max(-b - sqrt(disc), 0.0);
        dist = min(dist, -b + sqrt(disc)) - from;
        if (dist <= 0.0) return col;
    }
    float len = min(dist, 34.0);
    float jitter = hash3(floor(vWorld * 97.0));     // breaks up banding between steps
    float ahead = max(dot(dir, normalize(CAMERA_DIRECTION)), 0.0);
    vec3 light = fogColor * fogColor + fogLight * fogLight * (0.12 + 1.6 * pow(ahead, 6.0));
    vec3 drift = vec3(0.13, 0.05, -0.09) * fogTime;
    float T = 1.0;
    vec3 S = vec3(0.0);
    float tPrev = 0.0;
    for (int i = 0; i < 8; i++) {
        float u = (float(i) + jitter) / 8.0;
        float tEnd = len * (float(i) + 1.0) / 8.0 * (float(i) + 1.0) / 8.0;
        float t = len * u * u;
        float dt = tEnd - tPrev;
        tPrev = tEnd;
        vec3 p = CAMERA_POSITION + fogOrigin + dir * (from + t);
        float wisp = fogNoise(p * 0.45 + drift) * 0.65 + fogNoise(p * 1.3 - drift * 1.7) * 0.35;
        float density = (1.0 + fogWisps * (2.0 * wisp - 1.0))
                      * (fogNear + 2.0 * max(t - fogStart, 0.0) / (fogRange * fogRange));
        float a = exp(-max(density, 0.0) * dt);
        // Near the ship the fog mostly veils; its glow only builds with distance.
        S += T * (1.0 - a) * light * smoothstep(fogGlowNear, fogGlowFar, t);
        T *= a;
    }
    // Past the march, the plain fog takes the rest.
    float far0 = max(len - fogStart, 0.0) / fogRange, far1 = max(dist - fogStart, 0.0) / fogRange;
    float rest = exp(-(far1 * far1 - far0 * far0) - fogNear * (dist - len));
    return (col * T + S) * rest + light * (1.0 - rest);
}

void MAIN()
{
    if (inJunction(vLocal, hubA, armA0, armA1, armA2, armA3, armA4, ownArmA)) discard;
    if (inJunction(vLocal, hubB, armB0, armB1, armB2, armB3, armB4, ownArmB)) discard;

    vec3 toCam = CAMERA_POSITION - vWorld;
    float dist = length(toCam);
    vec3 V = toCam / dist;
    wallN = normalize(vNormal);
    if (dot(wallN, V) < 0.0) wallN = -wallN;
    along = normalize(vAlong);
    round_ = normalize(vRound);

    float s = vWall.x;
    float u = vWall.y;
    float R = isHub > 0.5 ? hubRadius : tubeRadius;
    float circ = 6.2831853 * R;
    float px = max(max(fwidth(s), fwidth(u) * circ), 1e-5);

    // Cells along: a whole number in WRAP on a pipe (so the pattern closes
    // up where its distance wraps); on a chamber there's no wrap.
    bestH = -1.0;
    bestN = wallN;
    bestTone = 0.0;
    bestDetail = 1.0;
    bestK = 0.0;
    bool hub = isHub > 0.5;
    float big = circ / 6.0, mid = circ / 12.0, small = circ / 24.0;
    float cBig = hub ? big : WRAP / floor(WRAP / big + 0.5);
    float cMid = hub ? mid : WRAP / floor(WRAP / mid + 0.5);
    float cSmall = hub ? small : WRAP / floor(WRAP / small + 0.5);
    // On a pipe the lining is real (pipes.vert): the wall is only the dark
    // behind it. A chamber still has it painted on.
    if (hub) {
        layer(s, u, circ, 6.0, cBig, 100000.0, 0.0, 0.11, 0.2, px, 1.0);
        layer(s, u, circ, 12.0, cMid, 100000.0, 0.06, 0.05, 0.1, px, 2.0);
        layer(s, u, circ, 24.0, cSmall, 100000.0, 0.12, 0.022, 0.048, px, 3.0);
    }

    vec3 glow = vec3(0.0);
    bool cableHit = false;

    // The pipes, lit by the light at the camera.
    float fall = 1.0 / (1.0 + 0.12 * dist * dist);
    vec3 col = vec3(0.0);
    if (!cableHit && bestH > -0.5) {
        float ndv = max(dot(bestN, V), 0.0);
        vec3 metal = mix(0.006, 0.030, bestTone) * BODY;
        // Lower down the stack is more shut in, and each pipe darkens
        // towards its sides, where it meets what's under it.
        float ao = mix(0.15, 1.0, smoothstep(0.02, 0.2, bestH))
                 * mix(0.2, 1.0, sqrt(1.0 - bestK * bestK));
        vec3 lit = shade(metal, bestN, V, dist, ao, 0.5);
        // Far off, an even tone instead of detail too fine to draw.
        vec3 flatTone = 0.013 * BODY * (0.02 + 0.12 * fall);
        col = mix(flatTone, lit, bestDetail);
    } else if (!cableHit) {
        col = 0.004 * BODY * (0.03 + 0.15 * fall);
    }

    // Into the dark: the glow carries a little farther than the walls.
    // Near the ship it's as if the lights were off (darkNear..darkFar).
    float lights = smoothstep(darkNear, darkFar, dist);
    col *= exp(-dist * fogDensity) * mix(nearSurfaces, 1.0, lights);
    glow *= exp(-dist * fogDensity * 0.7) * mix(nearLights, 1.0, lights);
    // The pulses light what's round them, however near the ship.
    // (Warm surfaces catch it greyed, the blue ones on their own colour:
    // as pipes.frag.)
    float grey = dot(litBase, vec3(0.3, 0.59, 0.11));
    vec3 under = litBase.r > litBase.b ? vec3(grey) : litBase;
    col += under * pulseLight(vWorld, litN) * exp(-dist * fogDensity * 0.5);
    // Fog: clear near the ship, then everything, lights too, sinks into
    // it (see volumetricFog).
    col = volumetricFog(col + glow, -V, dist);
    // Press the darkest tones to black.
    float tone = max(col.r, max(col.g, col.b));
    col *= tone / (tone + crush + 1e-6) * intro;

    // Tonemapping is off in Scene.qml: encode for the screen here.
    FRAGCOLOR = vec4(pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}
