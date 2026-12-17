// cables: shading the lining's small pipes (see pipes.vert). Dark metal
// lit by the light at the camera, each pipe its own shade, darker where it
// faces away. The light cables glow, with pulses flowing down them. Trimmed
// at the pipe's ends and where it opens into a junction (the same tests as
// wall.frag), and faded into the dark with distance.

VARYING vec3 vLocal;
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING float vS;
VARYING float vFlowS;
VARYING float vTone;
VARYING float vLayer;
VARYING float vHeight;
VARYING vec3 vFace;
VARYING vec3 vBox;
VARYING float vOwn;
VARYING vec4 vPanel;
VARYING vec2 vKind;

const vec3 BLUE  = vec3(0.149, 0.733, 0.851);   // #26BBD9
const vec3 GREEN = vec3(0.161, 0.827, 0.596);   // #29D398

// The grade: every surface's own colour is a deep blue, kept dark (BODY,
// times its shade), and catches the light in a pale blue sheen (SHEEN).
const vec3 BODY  = vec3(0.16, 0.36, 1.0) * 0.6;
const vec3 SHEEN = vec3(0.42, 0.78, 1.0);
// The pipes (the lining and the collars) are deep red rust instead: each
// between oxblood and rust, under dark grime (see grime), with a dark red
// sheen.
const vec3 OXBLOOD   = vec3(0.30, 0.050, 0.030);
const vec3 DEEP_RUST = vec3(0.46, 0.090, 0.035);
const vec3 SOOT  = vec3(0.085, 0.055, 0.040);
const vec3 PIPE_SHEEN = vec3(0.46, 0.26, 0.20);
// Among a city (hasCity) the buildings are a blue so deep it's nearly
// black, with a darker rim.
const vec3 CITY_BODY  = vec3(0.03, 0.07, 0.42) * 0.6;
const vec3 CITY_SHEEN = vec3(0.10, 0.26, 0.70);
vec3 body() { return hasCity > 0.5 ? CITY_BODY : BODY; }

// The light: far ahead down the pipe, shining back at the ship, so what
// faces away from it is lit and edges catch a pale blue rim (fresnel),
// brighter where they face the light. A little fill keeps the rest from
// going quite black: mostly it's black and highlights. base: the surface's colour; ao: how shut in it is.
// What shade() last lit, for the pulses' light (pulseLight), added after
// the dark near the ship.
vec3 litBase = vec3(0.0);
vec3 litN = vec3(0.0, 0.0, 1.0);
vec3 shadeIn(vec3 base, vec3 sheen, vec3 N, vec3 V, float dist, float ao, float rimK)
{
    litBase = base * ao;
    litN = N;
    vec3 L = normalize(CAMERA_DIRECTION);
    float nl = dot(N, L);
    float key = max(nl, 0.0);
    float fres = pow(1.0 - max(dot(N, V), 0.0), 6.0);
    float near = 1.0 / (1.0 + 0.05 * dist * dist);
    return base * (0.001 + 0.25 * key * near) * ao
         + sheen * fres * 0.7 * key * rimK * (0.25 + 0.75 * near) * ao;
}
vec3 shade(vec3 base, vec3 N, vec3 V, float dist, float ao, float rimK)
{
    return shadeIn(base, hasCity > 0.5 ? CITY_SHEEN : SHEEN, N, V, dist, ao, rimK);
}
const float PULSE_SPACING = 8.0;                 // divides Scene.qml's wrapLength
// How bright a pulse gets at its head, over white: the layer keeps light
// past white (half floats), and effect.frag burns it out and spreads it.
const float PULSE_PEAK = 12.0;

bool inArm(vec3 q, vec4 arm)
{
    if (arm.w < 0.5) return false;
    float t = dot(q, arm.xyz);
    if (t <= 0.0 || t > leadLen) return false;
    return length(q - arm.xyz * t) < tubeRadius * 0.998;
}

// Is p inside junction `hub` anywhere but arm `own`? (As in wall.frag.)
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

float hash3(vec3 p)
{
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

// Bump mapping without a tangent frame: tilt N by the screen-space slope
// of a height h (world units) over the surface at p.
vec3 bump(vec3 N, vec3 p, float h)
{
    vec3 dpdx = dFdx(p), dpdy = dFdy(p);
    vec3 r1 = cross(dpdy, N), r2 = cross(N, dpdx);
    float det = dot(dpdx, r1);
    vec3 g = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
    return normalize(abs(det) * N - g);
}

// A raised band of half width w about each multiple of `step`, at x.
float bands(float x, float step, float w, float soft)
{
    float d = abs(fract(x / step + 0.5) - 0.5) * step;
    return 1.0 - smoothstep(w, w + soft, d);
}

// Small pipes laid over a surface, as a height (world units): p is the
// surface unrolled (world units), L how far apart the pipes lie. In square
// patches (9 pipes across) the pipes run one way or the other, or the
// patch is a bare plate; side by side, of different thicknesses, a few
// lanes empty, with clamps round them now and then. Where the next patch
// along runs another way (or is bare), they dip into the surface.
float smallPipes(vec2 p, float L, float seed)
{
    float C = 9.0 * L;
    vec2 cell = floor(p / C), f = p / C - cell;
    float r = hash3(vec3(cell, seed));
    if (r > 0.75) return 0.0;                        // a bare plate
    bool across = r < 0.3;
    vec2 ahead = across ? vec2(0.0, 1.0) : vec2(1.0, 0.0);
    float rPrev = hash3(vec3(cell - ahead, seed)), rNext = hash3(vec3(cell + ahead, seed));
    bool goesOnPrev = rPrev <= 0.75 && (rPrev < 0.3) == across;
    bool goesOnNext = rNext <= 0.75 && (rNext < 0.3) == across;
    float fa = across ? f.y : f.x;
    float end = min(goesOnPrev ? 1.0 : fa, goesOnNext ? 1.0 : 1.0 - fa);
    float dip = smoothstep(0.015, 0.09, end);

    float along = across ? p.y : p.x, w = across ? p.x : p.y;
    float lane = floor(w / L);
    float lh = hash3(vec3(lane, across ? 1.0 : 0.0, seed + 3.1));
    if (lh < 0.15) return 0.0;                       // an empty lane
    float rr = L * 0.5 * mix(0.45, 0.95, fract(lh * 7.7));
    float d = (fract(w / L) - 0.5) * L;
    float h = sqrt(max(rr * rr - d * d, 0.0));
    float pitch = L * (5.0 + 4.0 * floor(fract(lh * 3.1) * 3.0));
    h += 0.4 * rr * bands(along + lh * 9.0, pitch, 0.12 * L, 0.08 * L) * step(abs(d), 1.15 * rr);
    return h * dip;
}

// Tilts N by the small pipes over the surface at p (unrolled, world
// units), k of their full slope. Their slope is found per pixel, from the
// height itself either side along the surface's two directions (found from
// how p and the position change across the screen), so even pipes a few
// pixels wide shade smoothly.
vec3 pipesBump(vec3 N, vec2 p, float L, float seed, float k)
{
    if (k <= 0.0) return N;
    vec3 dwx = dFdx(vWorld), dwy = dFdy(vWorld);
    vec2 dpx = dFdx(p), dpy = dFdy(p);
    float det = dpx.x * dpy.y - dpx.y * dpy.x;
    if (abs(det) < 1e-12) return N;
    vec3 Tu = (dwx * dpy.y - dwy * dpx.y) / det;      // the position's change per unit of p.x
    vec3 Tv = (dwy * dpx.x - dwx * dpy.x) / det;      // and of p.y
    float e = 0.04 * L;
    float h0 = smallPipes(p, L, seed);
    float gu = (smallPipes(p + vec2(e, 0.0), L, seed) - h0) / e;
    float gv = (smallPipes(p + vec2(0.0, e), L, seed) - h0) / e;
    vec3 g = gu * Tu / max(dot(Tu, Tu), 1e-12) + gv * Tv / max(dot(Tv, Tv), 1e-12);
    return normalize(N - 0.45 * k * g);   // gentler than their true slope: relief, not lines of light
}

// A window's share of a wall: a bay wide, a floor high (world units). Small,
// so the buildings are big.
const vec2 WINDOW = vec2(0.006, 0.0075);

// Which windows are lit, at g (in windows) on a wall: 0, or how bright.
// r: the window's own random number.
float litWindow(vec2 g, float seed, float share, out float r)
{
    vec2 cell = floor(g), fr = fract(g);
    float pane = step(0.28, fr.x) * step(fr.x, 0.72) * step(0.3, fr.y) * step(fr.y, 0.72);
    r = hash3(vec3(cell, seed));
    return pane * step(r, share) * (0.35 + 0.65 * fract(r * 13.7));
}

// A building's face, as a height: on its sides, ledges between floors,
// pilasters between bays, the windows set in, and now and then a deeper
// seam between panels; on a roof, a parapet round the edge and a grid of
// plates with boxes of plant standing on some.
float buildingRelief(vec4 panel, bool roof, float id, float fine)
{
    if (roof) {
        vec2 p = panel.xy;
        float edge = min(panel.z - abs(p.x), panel.w - abs(p.y));
        float h = 0.006 * (1.0 - smoothstep(0.005, 0.008, edge));
        vec2 g = (p + 1.0) / 0.018;
        vec2 cell = floor(g), fr = fract(g);
        float r = hash3(vec3(cell, id * 97.0));
        float inside = smoothstep(0.08, 0.16, min(min(fr.x, 1.0 - fr.x), min(fr.y, 1.0 - fr.y)));
        h += (r < 0.3 ? mix(0.004, 0.012, fract(r * 7.3)) : 0.0) * inside;
        h -= 0.0012 * (1.0 - inside) * fine;    // the seams between plates (fine: they go first)
        return h;
    }
    float ledge = bands(panel.y, WINDOW.y, 0.0006, 0.0005);
    float pilaster = bands(panel.x, WINDOW.x, 0.0007, 0.0005);
    vec2 fr = fract(panel.xy / WINDOW);
    float pane = step(0.28, fr.x) * step(fr.x, 0.72) * step(0.3, fr.y) * step(fr.y, 0.72);
    float seam = bands(panel.y, WINDOW.y * 6.0, 0.0004, 0.0004);
    return 0.00045 * ledge + 0.00025 * pilaster - 0.0003 * pane - 0.0009 * seam;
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

// The same noise, with its slope: xyz the gradient, w the value.
vec4 noiseSlope(vec3 p)
{
    vec3 i = floor(p), f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f), du = 6.0 * f * (1.0 - f);
    float a = hash3(i), b = hash3(i + vec3(1, 0, 0));
    float c = hash3(i + vec3(0, 1, 0)), d = hash3(i + vec3(1, 1, 0));
    float e = hash3(i + vec3(0, 0, 1)), g = hash3(i + vec3(1, 0, 1));
    float h = hash3(i + vec3(0, 1, 1)), k = hash3(i + vec3(1, 1, 1));
    vec4 x = mix(vec4(a, c, e, h), vec4(b, d, g, k), u.x);     // at y,z = 00, 10, 01, 11
    vec2 y = mix(x.xz, x.yw, u.y);
    vec4 dx = vec4(b - a, d - c, g - e, k - h);
    vec2 dxy = mix(dx.xz, dx.yw, u.y);
    return vec4(du.x * mix(dxy.x, dxy.y, u.z),
                du.y * mix(x.y - x.x, x.w - x.z, u.z),
                du.z * (y.y - y.x),
                mix(y.x, y.y, u.z));
}

// A pipe's grime: tilts N by a pitted, caked surface (noise fixed in the
// world, so it has no seams from piece to piece) and gives the pipe's
// colour there. Each size of noise fades out as it closes to a pixel.
// lit: how much lighter or darker the relief is than the smooth pipe.
vec3 grime(inout vec3 N, float tone, float px, out float lit)
{
    vec3 p = vWorld + fogOrigin;
    vec4 big = noiseSlope(p * 7.0), mid = vec4(0.0, 0.0, 0.0, 0.5), fine = mid;
    float midK = 1.0 - smoothstep(0.008, 0.02, px), fineK = 1.0 - smoothstep(0.002, 0.006, px);
    if (pipeLight <= 0.0) midK = fineK = 0.0;      // among a city the pipes are too dark to show it
    if (midK > 0.0) mid = mix(mid, noiseSlope(p * 31.0 + 5.3), midK);
    if (fineK > 0.0) fine = mix(fine, noiseSlope(p * 110.0 + 9.1), fineK);
    float caked = smoothstep(0.42, 0.68, 0.55 * big.w + 0.3 * mid.w + 0.15 * fine.w);
    // Slopes, gentler where it's clean.
    vec3 g = (0.10 * big.xyz + 0.30 * mid.xyz + 0.28 * fine.xyz) * grimeBump * mix(0.6, 1.0, caked);
    g -= N * dot(N, g);
    vec3 smooth_ = N;
    N = normalize(N - g);
    lit = clamp(1.0 + 1.3 * dot(N - smooth_, normalize(CAMERA_DIRECTION)), 0.3, 1.8);
    float rust = clamp(0.75 * fract(tone * 7.3) + 0.9 * (mid.w - 0.5), 0.0, 1.0);
    vec3 paint = mix(OXBLOOD, DEEP_RUST, rust);
    return mix(paint, SOOT, grimeAmount * caked) * (0.8 + 0.4 * fine.w);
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

// The city's kinds (as pipes.vert's).
const float K_NONE = 0.0, K_TOWER = 1.0, K_RUNWAY = 2.0, K_CHIMNEY = 3.0, K_PYRAMID = 4.0,
            K_SHAFT = 5.0, K_STATION = 6.0, K_TANK = 7.0, K_BRIDGE = 8.0, K_LOW = 9.0;

// A box face's edges, bevelled: falling away over the last few
// thousandths of a unit to each edge (not the foot of a wall).
float bevel(vec4 panel, bool roof)
{
    float e = roof ? min(panel.z - abs(panel.x), panel.w - abs(panel.y))
                   : min(panel.z - abs(panel.x), panel.w - panel.y);
    return -0.004 * (1.0 - smoothstep(0.0, 0.007, e));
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

void MAIN()
{
    bool car = vLayer > 19.5;        // traffic: it may be over a pipe's ends, or in a junction
    if (car) {
    } else if (isHub > 0.5) {
        // In a chamber: the small pipes stop short of the arms' openings
        // (their collars cover the ends), and buildings were placed clear.
        // A collar (and its fittings) is cut away where it reaches into
        // another arm.
        if (vOwn > -0.5) {
            float own = vOwn;
            if ((abs(own - 0.0) > 0.5 && inArm(vLocal, armA0)) || (abs(own - 1.0) > 0.5 && inArm(vLocal, armA1))
             || (abs(own - 2.0) > 0.5 && inArm(vLocal, armA2)) || (abs(own - 3.0) > 0.5 && inArm(vLocal, armA3))
             || (abs(own - 4.0) > 0.5 && inArm(vLocal, armA4))) discard;
        } else if (vLayer < 2.5) {
            vec3 w = normalize(vLocal);
            const float c = 0.72;    // 44 degrees: just under the collar's edge
            if ((armA0.w > 0.5 && dot(w, armA0.xyz) > c) || (armA1.w > 0.5 && dot(w, armA1.xyz) > c)
             || (armA2.w > 0.5 && dot(w, armA2.xyz) > c) || (armA3.w > 0.5 && dot(w, armA3.xyz) > c)
             || (armA4.w > 0.5 && dot(w, armA4.xyz) > c)) discard;
        }
    } else {
        if (vS < 0.0 || vS > tubeLen) discard;
        if (inJunction(vLocal, hubA, armA0, armA1, armA2, armA3, armA4, ownArmA)) discard;
        if (inJunction(vLocal, hubB, armB0, armB1, armB2, armB3, armB4, ownArmB)) discard;
    }

    // A light cable ends inside its transfer station's terminal.
    if (vLayer > 2.5 && vLayer < 3.5 && isHub < 0.5) {
        float stop = sqrt(hubRadius * hubRadius - tubeRadius * tubeRadius) + 0.39;
        if ((hubA.w > 0.5 && vS < stop) || (hubB.w > 0.5 && vS > tubeLen - stop)) discard;
    }

    vec3 toCam = CAMERA_POSITION - vWorld;
    float dist = length(toCam);
    vec3 V = toCam / dist;
    vec3 N = normalize(vNormal);
    if (dot(N, V) < 0.0) N = -N;
    // Fine relief fades out as it gets smaller than a few pixels.
    float px = length(fwidth(vWorld));
    float detail = 1.0 - smoothstep(0.002, 0.007, px);
    // Small pipes fade out as they close to a pixel apart, and are gone at
    // two thirds of one.
    #define PIPES_FADE(L) (1.0 - smoothstep(0.5 * (L), 1.5 * (L), px))
    float ndv = max(dot(N, V), 0.0);
    float fall = 1.0 / (1.0 + 0.12 * dist * dist);

    vec3 col;
    vec3 glow = vec3(0.0);
    vec3 spill = vec3(0.0);      // the surface, as lit by the city's own lights (see below)
    vec3 bright = vec3(0.0);     // the few lights that stay bright near the ship
    if (car) {
        // Traffic (pipes.vert's traffic): dark paint with a sheen, white
        // headlights at the front, red tail lights behind, a lit stripe
        // down a car's sides and amber markers along a truck's load. Their
        // lights stay bright by the ship.
        float truck = vKind.x, box = vKind.y, face = vPanel.w;
        vec3 q = vPanel.xyz;
        vec3 paint = mix(0.01, 0.03, vTone) * (truck > 0.5 ? vec3(0.5, 0.42, 0.38) : CITY_BODY * 2.0);
        col = shadeIn(paint, CITY_SHEEN, N, V, dist, 1.0, 0.8);
        bool cab = box < 0.5;                         // the body, or the truck's cab
        bool back = truck > 0.5 ? box > 0.5 && box < 1.5 : cab;
        vec2 lamp = vec2(abs(q.y) - 0.62, (q.z - 0.55) * 1.6);
        float spot = 1.0 - smoothstep(0.16, 0.3, length(lamp));
        if (face > 0.5 && face < 1.5 && cab) bright += vec3(1.0, 0.93, 0.8) * spot * 9.0;
        if (face < 0.5 && back) bright += vec3(1.0, 0.07, 0.03) * (1.0 - smoothstep(0.2, 0.34, length(lamp))) * 5.0;
        bool side = face > 1.5 && face < 3.5;
        if (side && cab && truck < 0.5)
            bright += mix(BLUE, GREEN, step(0.5, vTone)) * (1.0 - smoothstep(0.05, 0.12, abs(q.z - 0.62))) * 1.2;
        if (side && back && truck > 0.5) {
            float dotAt = length(vec2((fract(q.x * 2.0 + 0.5) - 0.5) * 2.2, (q.z - 0.82) * 6.0));
            bright += vec3(1.0, 0.55, 0.12) * (1.0 - smoothstep(0.3, 0.55, dotAt)) * 2.5;
        }
    } else if (vLayer > 11.5) {
        // A building's fittings (pipes.vert's F_ kinds).
        float what = floor(vKind.x + 0.5), n = vKind.y;
        bool roof = vFace.z > 0.5;
        vec3 metal = mix(0.006, 0.024, vTone) * body();
        float ao = mix(0.2, 1.0, smoothstep(0.1, 0.45, vHeight));
        float dot_ = 0.0007 * dist;   // about a pixel, seen square on: small lights are at least this
        vec3 warm = vec3(1.0, 0.72, 0.42), cool = mix(BLUE, GREEN, 0.4);
        if (what > 3.5) {
            // A lamp on an antenna: see below.
        } else if (what > 2.5) {
            // A lattice tower: its corner posts, with struts across.
            float w = max(vPanel.z, 1e-5), x = vPanel.x / w;
            float y = fract(vPanel.y / 0.012) * 2.0 - 1.0;
            float bar = max(0.22, 0.9 * px / w);
            if (!(abs(x) > 1.0 - bar || abs(x - y) < bar || abs(x + y) < bar || abs(y) > 1.0 - 0.6 * bar)) discard;
        } else if (what > 1.5) {
            // A railing: two rails on posts, too fine to draw far off but
            // for the top one; some have lamps on them.
            if (roof) discard;
            float down = vPanel.w - vPanel.y;
            float rail = max(0.0007, 0.6 * px);
            bool post = px < 0.0016 && abs(fract(vPanel.x / 0.006) - 0.5) < max(0.07, 0.4 * px / 0.006);
            bool middle = px < 0.0012 && abs(down - 0.0038) < 0.0004;
            if (down > 2.0 * rail && !post && !middle) discard;
            if (vBox.y < 0.3) {
                float at = vPanel.x / 0.036;
                bright = (vBox.y < 0.15 ? warm : cool) * 0.5 * step(abs(fract(at) - 0.5), max(0.02, 0.7 * dot_ / 0.036))
                       * step(down, max(0.0014, 1.5 * dot_)) * step(hash3(vec3(floor(at), vBox.y * 91.0, 9.0)), 0.6);
            }
        } else if (what < 0.5) {
            float edgeFade = 1.0 - smoothstep(0.004, 0.02, px);
            N = bump(N, vWorld, 0.35 * bevel(vPanel, roof) * edgeFade);
            if (n > 9.5) N = pipesBump(N, vPanel.xy + n * 3.1, 0.005, 51.0 + n, 0.6 * PIPES_FADE(0.005));
            if (!roof && n < 9.5 && vPanel.z > 0.009) {
                // A wide bay has windows of its own.
                float r, b;
                vec2 g = vPanel.xy / WINDOW;
                vec2 fw = fwidth(g);
                float w = litWindow(g, vBox.y * 517.0, 0.2, r) * (1.0 - smoothstep(0.35, 0.9, max(fw.x, fw.y)));
                glow = mix(warm, cool, step(0.5, vBox.y)) * w;
                bright = glow * step(fract(r * 91.7), 0.06) * 3.0;
            } else if (!roof && n > 9.5 && n < 33.5 && vBox.y < 0.14) {
                // Now and then a lamp on a piece of plant.
                float size = max(0.0011, 0.7 * dot_);
                bright = (vBox.y < 0.08 ? warm : vBox.y < 0.11 ? cool : vec3(1.0, 0.2, 0.08)) * 0.9
                       * step(abs(vPanel.x), size) * step(abs(vPanel.y - 0.6 * vPanel.w), size);
            }
        }
        col = shade(metal, N, V, dist, ao, roof ? 0.2 : 0.6);
        // No brighter than the walls they're on, whatever their own shade.
        spill = 0.35 * mix(0.007, 0.015, vTone) * body() * ao * (0.1 + 0.9 * max(dot(N, V), 0.0));
        if (what < 0.5) {
            // Boxes show by their edges, not by being brighter.
            float e = roof ? min(vPanel.z - abs(vPanel.x), vPanel.w - abs(vPanel.y))
                           : min(vPanel.z - abs(vPanel.x), vPanel.w - vPanel.y);
            float line = max(0.0007, 0.8 * dot_);
            spill *= 1.0 + 1.5 * (1.0 - smoothstep(line, 2.0 * line, e));
        }
        if (vBox.z > 0.5) {
            // An antenna's lamp: on tips most blink red, the rest burn
            // white or cool; those down a tall mast burn red all the time.
            float id = vBox.z - 1.0, kind = fract(id * 37.0);
            float ph = fract(flow * 11.0 / 96.0 + id);
            float blink = smoothstep(0.0, 0.04, ph) * smoothstep(0.3, 0.12, ph);
            vec3 red = vec3(1.0, 0.16, 0.06);
            bright = n > 10.5 ? red * 1.2
                   : kind < 0.6 ? red * (0.45 + 8.0 * blink)
                   : (kind < 0.85 ? vec3(0.85, 0.94, 1.0) : mix(cool, vec3(1.0), 0.3)) * 3.0;
        }
    } else if (vLayer > 8.5) {
        // A transfer station (pipes.vert): its cable's colour and pulses.
        float sub = floor(vKind.x + 0.5), n = vKind.y, c = vBox.y;
        vec3 tint = mix(BLUE, GREEN, hash11(c + 7.0));
        float ph = fract((vFlowS - flow) / PULSE_SPACING + pulseOffset(c));
        float pulse = pow(ph, 6.0) * smoothstep(1.0, 0.97, ph);
        vec3 metal = mix(0.004, 0.015, vTone) * body();
        float ao = mix(0.25, 1.0, smoothstep(0.15, 0.45, vHeight));
        if (sub < 0.5) {
            // Boxes: bevelled, laid with small pipes.
            bool roof = vFace.z > 0.5 && vFace.z < 1.5;
            float edgeFade = 1.0 - smoothstep(0.01, 0.05, px);
            N = bump(N, vWorld, bevel(vPanel, roof) * edgeFade);
            N = pipesBump(N, vPanel.xy + c * 3.1 + n, 0.008, 41.0 + n, PIPES_FADE(0.008));
            col = shade(metal, N, V, dist, ao, 0.6);
            if (vBox.z > 0.5) {
                // A mast: a light blinking at its tip.
                float bp = fract(flow * 11.0 / 96.0 + vBox.z);
                float blink = smoothstep(0.0, 0.04, bp) * smoothstep(0.22, 0.1, bp);
                bright = vec3(1.0, 0.22, 0.1) * (0.1 + 6.0 * blink) * smoothstep(vBox.x - 0.0028, vBox.x - 0.002, vFace.y);
            } else if (n < 0.5 && vFace.z > 1.5) {
                // The terminal's ends: the cable's intake, a ring of light
                // round it, flaring as a pulse arrives.
                float r = length(vec2(vFace.x, vFace.y - 0.36));
                float ring = smoothstep(0.034, 0.03, r) * smoothstep(0.016, 0.02, r);
                float core = smoothstep(0.018, 0.012, r);
                glow = tint * (ring * 0.7 + core * 2.0);
                bright = tint * (ring + 0.5 * core) * 0.5 * PULSE_PEAK * pulse;
            } else if (n < 0.5 && vFace.z < 0.5) {
                // Its sides: a row of status lights.
                float cell = floor(vFace.x / 0.007);
                float lamp = step(abs(fract(vFace.x / 0.007) - 0.5), 0.2) * step(abs(vFace.y - 0.42), 0.0015);
                float on = step(hash3(vec3(cell, c, floor(fogTime * 1.3))), 0.6);
                glow = mix(vec3(1.0, 0.72, 0.42), tint, step(0.5, hash3(vec3(cell, c, 5.0)))) * 0.7 * lamp * on;
            }
        } else {
            // A tesla coil: a copper winding on a dark column.
            float k = vFace.x;
            bool wound = k > 3.5 && k < 11.5;
            vec3 m = wound ? vec3(0.05, 0.022, 0.008) : metal;
            if (wound) N = bump(N, vWorld, 0.002 * bands(vFace.y, 0.006, 0.0018, 0.0012) * detail);
            col = shade(m, N, V, dist, ao, 0.6);
        }
    } else if (vLayer > 4.5) {
        // A collar: heavy dark metal, its clamps a shade lighter, with a
        // few small lights along its band.
        // (The buildings on it, layer 6, are the city's blue.)
        N = pipesBump(N, vFace.xy, 0.012, 11.0 + vOwn, PIPES_FADE(0.012));
        bool building = vLayer > 5.5 && vLayer < 6.5;
        float lit = 1.0;
        vec3 metal = mix(0.003, 0.014, vTone) * (building ? body() : grime(N, vTone, px, lit));
        col = shadeIn(metal, building ? (hasCity > 0.5 ? CITY_SHEEN : SHEEN) : PIPE_SHEEN, N, V, dist, 1.0, 0.5);
        float n = floor(vFace.x / 0.03);
        float lamp = step(abs(fract(vFace.x / 0.03) - 0.5), 0.1)
                   * step(abs(vFace.y - 0.015), 0.003) * step(hash3(vec3(n, vOwn, 3.0)), 0.25)
                   * (1.0 - vFace.z);    // in the band between clamps
        glow = vec3(1.0, 0.72, 0.42) * 0.6 * lamp;
    } else if (vLayer > 2.5 && vLayer < 3.5) {
        // A light cable: which of the six it is, from where it is round.
        float id = floor(vTone * 6.0);
        float ph = fract((vFlowS - flow) / PULSE_SPACING + pulseOffset(id));
        float pulse = pow(ph, 6.0) * smoothstep(1.0, 0.97, ph);
        vec3 tint = mix(BLUE, GREEN, hash11(id + 7.0));
        col = vec3(0.0);
        // The cable glows as the other lights do; its pulses stay bright
        // however near (as bright does), to pop.
        glow = tint * (0.3 + 0.7 * ndv) * 0.5;
        bright = tint * (0.3 + 0.7 * ndv) * 0.5 * PULSE_PEAK * pulse;
    } else if (vLayer > 3.5) {
        // The city: dark metal, darker low down among the pipes. What
        // glows depends on what it is (pipes.vert's K_ kinds).
        float kind = floor(vKind.x + 0.5), part = vKind.y;
        bool lathe = part > 7.5;
        bool roof = vFace.z > 0.5 && !lathe;
        vec3 metal = mix(0.005, 0.017, vTone) * body();
        float ao = mix(0.2, 1.0, smoothstep(0.1, 0.45, vHeight));
        bool windows = kind == K_TOWER || kind == K_LOW;
        if (!lathe) {
            // Boxes: bevelled edges, and their faces' relief. Roofs keep
            // their relief much farther off, fading out slowly. Roofs and
            // faces without windows are laid with small pipes.
            float roofDetail = 1.0 - smoothstep(0.006, 0.03, px);
            float edgeFade = 1.0 - smoothstep(0.01, 0.05, px);
            float relief = bevel(vPanel, roof) * edgeFade;
            if (roof)
                relief += buildingRelief(vPanel, true, vBox.y, detail) * 0.35 * roofDetail;
            else if (windows)
                relief += buildingRelief(vPanel, false, vBox.y, detail) * (1.0 - smoothstep(0.0006, 0.002, px));
            N = bump(N, vWorld, relief);
            if (roof && (kind != K_RUNWAY || part > 0.5))
                N = pipesBump(N, vPanel.xy + vBox.y * 7.0, 0.01, 21.0 + vBox.y, 0.6 * PIPES_FADE(0.01));
            else if (!roof && !windows)
                N = pipesBump(N, vFace.xy + vBox.y * 5.0, 0.008, 23.0 + part, PIPES_FADE(0.008));
        } else {
            // Lathes (chimneys, pyramids, shafts, tanks, dishes): small
            // pipes, round and up.
            vec2 p = vec2(vPanel.x * 6.2831853 * vPanel.y, vFace.y);
            if (kind == K_STATION && vFace.x > 1.5 && vFace.x < 3.0) {
                // A harvester's column: wound with coil, copper.
                N = bump(N, vWorld, 0.0025 * bands(vFace.y, 0.009, 0.0025, 0.0018) * detail);
                metal = vec3(0.05, 0.022, 0.008);
            } else {
                N = pipesBump(N, p + vBox.y * 3.0, 0.008, 27.0, PIPES_FADE(0.008));
            }
        }
        col = shade(metal, N, V, dist, ao, roof ? 0.18 : 0.6);   // roofs glint less
        spill = 0.35 * metal * ao * max(dot(N, V), 0.0);

        vec3 warm = vec3(1.0, 0.72, 0.42), cool = mix(BLUE, GREEN, 0.4);
        if (vBox.z > 0.5) {
            // A mast: a light blinking at its tip.
            float ph = fract(flow * 11.0 / 96.0 + vBox.z);   // ~0.8 Hz, whole in the wrap
            float blink = smoothstep(0.0, 0.04, ph) * smoothstep(0.22, 0.1, ph);
            float tip = smoothstep(vBox.x - 0.0028, vBox.x - 0.002, vFace.y);
            bright = vec3(1.0, 0.22, 0.1) * (0.1 + 6.0 * blink) * tip;
        } else if (lathe) {
            float k = vFace.x;
            if (kind == K_CHIMNEY && vFace.z > 0.5) {
                // Embers down the stack.
                glow = vec3(1.0, 0.35, 0.08) * 0.25 * smoothstep(6.5, 9.0, k);
            } else if (kind == K_PYRAMID) {
                // A beacon at the very tip.
                bright = cool * 0.8 * smoothstep(vBox.x - 0.012, vBox.x - 0.004, vFace.y);
            } else if (kind == K_SHAFT && vFace.z > 0.5) {
                // Down the hole it's dark, with a faint glow far down.
                col *= smoothstep(0.0, 0.3, vFace.y);
                glow = BLUE * 0.06 * (1.0 - smoothstep(0.0, 0.06, vFace.y));
            } else if (kind == K_STATION && k > 4.5 && k < 7.5) {
                // The harvester's dish flares as a pulse passes along its cable.
                float id = vBox.y;
                float ph = fract((vFlowS - flow) / PULSE_SPACING + pulseOffset(id));
                float pulse = smoothstep(0.85, 1.0, ph) + smoothstep(0.08, 0.0, ph);
                vec3 tint = mix(BLUE, GREEN, hash11(id + 7.0));
                glow = tint * 0.15;
                bright = tint * 0.3 * PULSE_PEAK * pulse;
            } else if (kind == K_TANK && k > 3.5 && k < 4.5) {
                glow = warm * 0.5 * step(fract(vPanel.x * 6.0), 0.15);
            }
        } else if (kind == K_RUNWAY && part < 0.5 && roof) {
            // A runway: a dashed line down the middle, and lights along
            // its edges chasing towards the far end.
            vec2 p = vPanel.xy, hw = vPanel.zw;
            float dash = step(abs(p.y), 0.001) * step(fract(p.x / 0.02), 0.5);
            float edge = step(hw.y - abs(p.y), 0.003) * step(abs(fract(p.x / 0.012) - 0.5), 0.15);
            float chase = pow(fract(p.x / 0.5 - flow * 0.08), 8.0);
            glow = vec3(0.8, 0.9, 1.0) * 0.25 * dash + cool * edge * 0.15;
            bright = cool * edge * chase * 4.0;
        } else if (kind == K_STATION && !roof) {
            // Its housings: a lit stripe.
            glow = mix(BLUE, GREEN, hash11(vBox.y + 7.0)) * 1.5 * step(abs(vFace.y - 0.15), 0.002);
        } else if (kind == K_BRIDGE && part < 0.5 && !roof) {
            // A bridge: a row of small lights along its sides.
            glow = warm * 0.6 * step(abs(fract(vFace.x / 0.01) - 0.5), 0.15) * step(abs(vPanel.y - 0.011), 0.0015);
        } else if (!roof && (kind == K_TOWER || kind == K_LOW || (kind == K_RUNWAY && part > 1.5))) {
            // Windows: a grid of floors and bays, from just off the ground
            // to just under the roof. Where they'd be smaller than a pixel
            // or so, one stands for a block of 2x2, 4x4.. (blending from
            // one size to the next), so far walls still glitter, dimmer.
            vec2 g = vFace.xy / WINDOW;
            vec2 fw = fwidth(g);
            float level = max(log2(max(max(fw.x, fw.y), 1e-6) / 0.35), 0.0);
            float l0 = floor(level), seed = vBox.y * 731.0 + part;
            float share = kind == K_LOW ? 0.18 : 0.32;
            float r0, r1;
            float w0 = litWindow(g * exp2(-l0), seed + l0 * 17.0, share, r0) * pow(0.75, l0);
            float w1 = litWindow(g * exp2(-l0 - 1.0), seed + (l0 + 1.0) * 17.0, share, r1) * pow(0.75, l0 + 1.0);
            float b = fract(level);
            float there = step(0.06, vFace.y) * step(vFace.y, vBox.x - 0.016)
                        * (part > 0.5 && part < 1.5 ? 0.0 : 1.0);           // not on cornices
            vec3 tint0 = mix(warm, cool, step(0.5, fract(vBox.y * 7.0 + r0 * 3.0)));
            vec3 tint1 = mix(warm, cool, step(0.5, fract(vBox.y * 7.0 + r1 * 3.0)));
            glow = (tint0 * w0 * (1.0 - b) + tint1 * w1 * b) * there;
            // A few are left on full.
            bright = (tint0 * w0 * (1.0 - b) * step(fract(r0 * 91.7), 0.07)
                    + tint1 * w1 * b * step(fract(r1 * 91.7), 0.07)) * there * 3.0;
        }
    } else {
        // Bands round it now and then, flanges on the big ones.
        float relief = 0.004 * bands(vS + vTone * 3.0, 0.21, 0.006, 0.004)
                     + (vLayer < 0.5 ? 0.008 * bands(vS + vTone * 5.0, 0.9, 0.012, 0.006) : 0.0);
        // Small pipes along (and round) it, finer on the thinner pipes.
        float L = clamp(vPanel.z * 0.11, 0.004, 0.012);
        N = bump(N, vWorld, relief * detail);
        N = pipesBump(N, vPanel.xy, L, 31.0 + vLayer + vTone * 13.0, PIPES_FADE(L));
        float lit;
        vec3 metal = mix(0.004, 0.020, vTone) * grime(N, vTone, px, lit);
        // Low down, among the other pipes, is shut in and dark; the tops
        // of the pipes higher up catch the light.
        float ao = mix(0.12, 1.0, smoothstep(0.0, 0.42, vHeight));
        col = shadeIn(metal, PIPE_SHEEN, N, V, dist, ao, 0.7);
        spill = 0.35 * metal * ao * max(dot(N, V), 0.0) * lit * pipeLight;
    }

    // Near the ship it's as if the lights were off (darkNear..darkFar).
    float lights = smoothstep(darkNear, darkFar, dist);
    col *= exp(-dist * fogDensity) * mix(nearSurfaces, 1.0, lights);
    glow *= exp(-dist * fogDensity * 0.7) * mix(nearLights, 1.0, lights);
    // The pulses light what's round them, however near the ship.
    // (Warm surfaces, rust and copper, catch it greyed, so it reads as the
    // cable's cool light and not as olive or yellow; the blue ones on their
    // own colour. Among a city it's fainter, so the palette holds.)
    float grey = dot(litBase, vec3(0.3, 0.59, 0.11));
    vec3 under = (litBase.r > litBase.b ? vec3(grey) : litBase) * (car ? 0.12 : hasCity > 0.5 ? 0.6 : 1.0);
    col += under * pulseLight(vWorld, litN) * exp(-dist * fogDensity * 0.5);
    // Here and there the city's own lights spill over its buildings, in
    // pools, so their detail shows against the black between.
    if (cityLight > 0.0 && spill.b > 0.0) {
        float pool = smoothstep(0.42, 0.8, fogNoise((vWorld + fogOrigin) * 1.3));
        col += spill * cityLight * (0.08 + pool) * exp(-dist * fogDensity);
    }
    glow += bright * brightLights * exp(-dist * fogDensity * 0.5);
    // Fog: clear near the ship, then everything, lights too, sinks into
    // it (see volumetricFog).
    col = volumetricFog(col + glow, -V, dist);
    // Press the darkest tones to black.
    float tone = max(col.r, max(col.g, col.b));
    col *= tone / (tone + crush + 1e-6) * intro;
    // Lights may go past white: the layer keeps it (half floats), for the glow.
    FRAGCOLOR = vec4(pow(clamp(col, 0.0, 64.0), vec3(1.0 / 2.2)), 1.0);
}
