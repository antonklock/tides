#version 440
// planet-ring: a ringed planet over a liquid horizon, drawn as outlines in the
// blue -> green accent gradient. Everything is procedural. Above the horizon,
// tiny satellites orbit the planet and the stars twinkle and drift slowly
// sideways; below it, the scene is mirrored and run through a wave distortion.
// Random per launch: star layout and satellite orbits (seed), ring tilt and
// ring flatness (rolled in Scene.qml).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;       // seconds since start
    float intro;      // 0 -> 1 reveal
    float seed;       // random per launch: star layout
    float ringTilt;   // random per launch: ring rotation on screen, radians
    float ringFlat;   // random per launch: ring height / width
    vec2 resolution;  // pixels
};

const vec3 BLUE  = vec3(0x26, 0xBB, 0xD9) / 255.0;
const vec3 GREEN = vec3(0x29, 0xD3, 0x98) / 255.0;

const float HORIZON = -0.14;  // y of the horizon (screen height = 1, centre = 0)
const float PLANET_R  = 0.5390625;  // planet radius; the ring and its lift are in planet radii
// How far the planet's centre sits above the horizon, in planet radii
// (0 = half set). Raised enough that the front of the ring crosses it in the sky.
const float PLANET_LIFT = 0.35;
const vec2  PLANET_C  = vec2(0.0, HORIZON + PLANET_LIFT * PLANET_R);

// Water: the eye's height above it (for the wave perspective), and how fast
// the surface flows towards the viewer, in world units per second.
const float EYE_H      = 0.30;
const float WATER_FLOW = 0.2;

// Ring: a circle around the planet seen at an angle, so an ellipse. Its tilt
// (ringTilt, + = right side up) and how edge-on it is (ringFlat, lower = more
// edge-on) are rolled per launch in shell.qml.
// Edges of the ring bands, in planet radii: two bands with a gap between.
const float RING_IN    = 1.30;
const float RING_GAP_A = 1.62;
const float RING_GAP_B = 1.72;
const float RING_OUT   = 2.05;

float px;  // one pixel in scene units

vec3 grad(float t) { return mix(BLUE, GREEN, clamp(t, 0.0, 1.0)); }

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// Anti-aliased outline of a signed distance, plus a soft glow.
float stroke(float d, float w) {
    return smoothstep(w + px, w - px, abs(d));
}
float glow(float d, float k) {
    return exp(-abs(d) * k);
}

// Hash of a star cell and a channel k, 0-1 ("hash without sine"). It scales
// the cell index down before mixing, so it stays random however far the field
// has drifted (a float hash that scales up runs out of precision at large cell
// indices and the stars line up). No uint: the shader also builds as GLSL ES 1.0.
float starHash(vec2 cell, float k) {
    vec3 p3 = fract(vec3(cell.xyx + vec3(seed * 0.731, seed * 1.379, 0.0) + k * 17.17) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// The star field drifts sideways (left to right) at this many screen heights
// per second, so over time different stars come into view: about 25 minutes
// to cross a 16:9 screen. Wrapped so the cell lookup keeps its precision; the
// field jumps once every couple of days.
const float STAR_DRIFT = 0.0012;

float stars(vec2 p) {
    p.x -= mod(time * STAR_DRIFT, 200.0);
    float s = 0.0;
    const float CELL = 0.022;
    vec2 cell = floor(p / CELL);
    vec2 f = fract(p / CELL);
    float h = starHash(cell, 0.0);
    if (h > 0.90) {
        vec2 pos = vec2(starHash(cell, 1.0), starHash(cell, 2.0)) * 0.6 + 0.2;
        float d = length((f - pos) * CELL) / px;           // distance in pixels
        float size = mix(0.45, 1.1, pow(starHash(cell, 3.0), 3.0));
        float b = mix(0.25, 0.8, starHash(cell, 4.0));
        float tw = 0.75 + 0.25 * sin(time * mix(0.6, 1.8, h) + h * 60.0);
        s = b * tw * smoothstep(size + 0.8, size - 0.4, d);
    }
    return s;
}

// Ring geometry at point m (relative to the planet centre).
//   rho:   radius on the ring plane, in planet radii
//   gl:    |gradient of rho| per scene unit, to turn rho offsets into distances
//   front: 1 on the half nearer the viewer (lower half of the ellipse), 0 behind
void ring(vec2 m, out float rho, out float gl, out float front, out float along) {
    float c = cos(ringTilt), s = sin(ringTilt);
    vec2 r = vec2(c * m.x + s * m.y, -s * m.x + c * m.y) / PLANET_R;
    vec2 e = vec2(r.x, r.y / ringFlat);
    rho = length(e);
    gl = length(vec2(e.x, e.y / ringFlat)) / max(rho, 1e-4) / PLANET_R;
    front = smoothstep(0.15, -0.15, e.y / max(rho, 1e-4));
    along = r.x / (2.0 * RING_OUT) + 0.5;   // 0 at the left tip, 1 at the right
}

// Distance (scene units) from the ring edge at planet-radius k.
float ringEdge(float rho, float gl, float k) {
    return (rho - k) / gl;
}

// Distance from p to the segment a-b.
float segDist(vec2 p, vec2 a, vec2 b) {
    vec2 ab = b - a;
    float t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - a - ab * t);
}

// Satellites: SAT_COUNT of them, each on a circular orbit seen at an angle
// (an ellipse like the ring) with its own random tilt, squash (ellipse
// height / width), radius and direction. sin(th) < 0 is an orbit's near half (the lower half of the
// ellipse, as for the ring); th = -pi/2 is the middle of it.
//
// Every orbit is built so the middle of its near half is over the visible
// planet: within the disc (radius * squash < 1) and above the horizon (its
// height there, -radius * squash * cos(tilt), stays above the horizon with
// a margin). Each gets a random period within SAT_SPREAD of SAT_PERIOD.
// Their first passes through that middle point are spread evenly, one every
// SAT_PERIOD / SAT_COUNT seconds, and since each spends half its orbit on
// the near side, two or more keep one there almost all the time. With
// different speeds they slowly drift out of step, so the spread is kept
// moderate.
const int   SAT_COUNT  = 3;
const float SAT_PERIOD = 180.0;  // average seconds per orbit
const float SAT_SPREAD = 0.25;   // periods vary by up to +-25%
const float SAT_TRAIL  = 12.0;   // trail segments
const float PI = 3.14159265;

float satHash(float k, float j) {
    return hash21(vec2(k * 7.31 + 1.0, j * 3.17) + vec2(seed * 0.0131, seed * 0.0297));
}

// Orbit k: radius (planet radii), tilt, squash, direction (+1 / -1), period.
void satOrbit(float k, out float a, out float tilt, out float squash, out float dir,
              out float period) {
    a = 1.08 + 0.17 * satHash(k, 1.0);                   // low orbit, inside the ring
    tilt = (satHash(k, 2.0) * 2.0 - 1.0) * 75.0 * PI / 180.0;
    // Keep the middle of the near half over the disc and above the horizon.
    float maxFlat = min((PLANET_LIFT - 0.12) / (a * cos(tilt)), 0.9 / a);
    squash = mix(0.05, maxFlat, satHash(k, 3.0));
    dir = satHash(k, 4.0) < 0.5 ? -1.0 : 1.0;
    period = SAT_PERIOD * (1.0 + SAT_SPREAD * (satHash(k, 5.0) * 2.0 - 1.0));
}

// Position at orbit angle th, relative to the planet centre, in planet radii.
vec2 satPos(float a, float tilt, float squash, float th) {
    vec2 r = a * vec2(cos(th), squash * sin(th));
    float c = cos(tilt), s = sin(tilt);
    return vec2(c * r.x - s * r.y, s * r.x + c * r.y);
}

// 0 where the planet hides it: on the far half, in front of the disc.
float satShown(vec2 sp, float th) {
    float onDisc = smoothstep(1.0 + px / PLANET_R, 1.0 - px / PLANET_R, length(sp));
    return 1.0 - step(0.0, sin(th)) * onDisc;
}

// Satellite k at m (relative to the planet centre, in planet radii):
// x = brightness of the head, y = of its fading trail.
vec2 satellite(vec2 m, float k) {
    float a, tilt, squash, dir, period;
    satOrbit(k, a, tilt, squash, dir, period);
    // When it first passes the middle of its near half: spread evenly over an
    // average period, from a random start.
    float tMid = (satHash(0.0, 9.0) + k / float(SAT_COUNT)) * SAT_PERIOD;
    float th = -0.5 * PI + dir * 2.0 * PI * (time - tMid) / period;
    vec2 sp = satPos(a, tilt, squash, th);
    if (length(m - sp) > 0.4) return vec2(0.0);
    float d = length(m - sp) * PLANET_R / px;                // pixels
    float head = (smoothstep(1.9, 0.7, d) + 0.3 * exp(-d * 0.35)) * satShown(sp, th);
    float trail = 0.0;
    float back = -dir * 0.012;                               // trail step, radians
    vec2 prev = sp;
    for (float j = 1.0; j <= SAT_TRAIL; j += 1.0) {
        float tj = th + back * j;
        vec2 q = satPos(a, tilt, squash, tj);
        float dd = segDist(m, prev, q) * PLANET_R / px;
        float f = 1.0 - j / (SAT_TRAIL + 1.0);
        trail = max(trail, 0.345 * f * f * smoothstep(1.0, 0.0, dd) * satShown(q, tj));
        prev = q;
    }
    return vec2(head, trail);
}

// The sky: planet, ring, satellites and stars. Returns colour.
vec3 sky(vec2 p) {
    vec3 col = vec3(0.0);
    vec2 m = p - PLANET_C;
    float dm = length(m) - PLANET_R;
    // Gradient runs diagonally across the planet, top-left blue to bottom-right green.
    float gt = dot(m / PLANET_R, normalize(vec2(1.0, -1.0))) * 0.5 + 0.5;
    vec3 mc = grad(gt);

    float rho, gl, front, along;
    ring(m, rho, gl, front, along);
    bool inBand = rho > RING_IN && rho < RING_OUT && !(rho > RING_GAP_A && rho < RING_GAP_B);
    // Front of the ring hides the planet behind it; the planet hides the back of the ring.
    float frontCover = (inBand ? 1.0 : 0.0) * front;
    float planetCover = smoothstep(0.5 * px, -1.5 * px, dm) * (1.0 - front);

    float aPlanet = smoothstep(0.0, 0.6, intro);
    float aRing = smoothstep(0.25, 0.95, intro);

    // Planet outline (behind the front of the ring).
    col += mc * (stroke(dm, 1.4 * px) + 0.10 * glow(dm, 140.0)) * aPlanet * (1.0 - frontCover);

    // Ring: band edges as outlines, a faint fill, dimmer on the far side.
    vec3 rc = grad(along);
    float depth = mix(0.45, 1.0, front);
    float lines = stroke(ringEdge(rho, gl, RING_IN),    1.1 * px)
                + stroke(ringEdge(rho, gl, RING_GAP_A), 0.9 * px) * 0.8
                + stroke(ringEdge(rho, gl, RING_GAP_B), 0.9 * px) * 0.8
                + stroke(ringEdge(rho, gl, RING_OUT),   1.1 * px);
    float fill = inBand ? 0.035 : 0.0;
    float rglow = 0.06 * (glow(ringEdge(rho, gl, RING_IN), 160.0) + glow(ringEdge(rho, gl, RING_OUT), 160.0));
    col += rc * (lines + fill + rglow) * depth * aRing * (1.0 - planetCover);

    // Satellites. Their orbits are inside the ring, so the front of the ring
    // hides them (as it hides the planet) and they pass over the back of it.
    // Bright heads; trails in the gradient, blue on the left of the planet to
    // green on the right.
    vec3 tc = grad(0.5 + m.x / PLANET_R / 2.5);
    for (int k = 0; k < SAT_COUNT; k++) {
        vec2 sat = satellite(m / PLANET_R, float(k)) * aRing * (1.0 - frontCover);
        col += vec3(0.85, 0.97, 1.0) * sat.x + tc * sat.y;
    }

    // Stars only in open sky: not on the planet or the ring.
    if (dm > 0.0 && !inBand) {
        col += vec3(0.85, 0.95, 1.0) * stars(p) * smoothstep(0.4, 1.0, intro);
    }
    return col;
}

void main() {
    px = 1.0 / resolution.y;
    float aspect = resolution.x / resolution.y;
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, 0.5 - uv.y);   // y up, centre origin

    vec3 col;
    if (p.y >= HORIZON) {
        col = sky(p);
    } else {
        // The waves live on the water surface (x, z, seen from EYE_H above
        // it), the same as in ravine: larger up close, fading out towards the
        // horizon rather than bunching into stripes, and flowing slowly
        // towards the viewer as well as rolling on their own.
        float depth = HORIZON - p.y;
        float tw = EYE_H / max(depth, 1e-3);             // distance to the surface along the ray
        float wx = p.x * tw;
        float wz = tw + time * WATER_FLOW;
        float calm = smoothstep(0.0, 0.06, depth);
        float amp = 0.0045 * (0.25 + depth * 3.0) * calm;
        float dx = amp * (sin(wz * 5.0 - time * 1.6 + sin(wx * 1.7 + time * 0.5) * 1.5)
                        + 0.5 * sin(wz * 2.3 + wx * 3.1 - time * 1.1));
        float dy = 0.7 * amp * sin(wz * 7.0 - time * 2.2 + wx * 2.0);
        vec2 q = vec2(p.x + dx, HORIZON + depth + dy);
        float fade = 0.55 * exp(-depth * 2.2);
        // Faint dark ripple bands on the surface.
        float bands = 0.8 + 0.2 * calm * sin(wz * 14.0 - time * 2.6 + sin(wx * 2.2) * 0.8);
        col = sky(q) * fade * bands;
    }

    // Horizon line: grows out from the centre during the intro.
    float hx = abs(p.x) / (0.5 * aspect);
    float reach = smoothstep(0.0, 1.0, intro * 1.6);
    float hmask = smoothstep(reach, reach - 0.08, hx);
    float dh = p.y - HORIZON;
    vec3 hc = grad(uv.x);
    float edge = smoothstep(1.0, 0.55, hx);                // fade towards the screen edges
    col += hc * (stroke(dh, 0.9 * px) + 0.18 * glow(dh, 90.0)) * hmask * edge;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
