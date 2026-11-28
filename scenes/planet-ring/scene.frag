#version 440
// planet-ring: a ringed planet over a liquid horizon, drawn as outlines in the
// blue -> green accent gradient. Everything is procedural. Above the horizon is
// static (apart from a faint star twinkle); below it, the scene is mirrored and
// run through a wave distortion. Random per launch: star layout (seed), ring
// tilt and ring flatness (rolled in Scene.qml).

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
const float PLANET_R  = 0.25;
// How far the planet's centre sits above the horizon, in planet radii
// (0 = half set). Raised enough that the front of the ring crosses it in the sky.
const float PLANET_LIFT = 0.35;
const vec2  PLANET_C  = vec2(0.0, HORIZON + PLANET_LIFT * PLANET_R);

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

float stars(vec2 p) {
    float s = 0.0;
    const float CELL = 0.022;
    vec2 cell = floor(p / CELL);
    vec2 f = fract(p / CELL);
    vec2 sv = vec2(seed * 0.0137, seed * 0.0291);
    float h = hash21(cell + sv);
    if (h > 0.90) {
        vec2 pos = vec2(hash21(cell + sv + 7.1), hash21(cell + sv + 3.7)) * 0.6 + 0.2;
        float d = length((f - pos) * CELL) / px;           // distance in pixels
        float size = mix(0.45, 1.1, pow(hash21(cell + sv + 1.3), 3.0));
        float b = mix(0.25, 0.8, hash21(cell + sv + 9.2));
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

// The static sky: planet, ring and stars. Returns colour.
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
        float depth = HORIZON - p.y;
        // Waves get larger further from the horizon (closer to the viewer).
        float amp = 0.25 + depth * 3.0;
        float dx = 0.0035 * amp * sin(depth * 160.0 / (0.15 + depth) - time * 1.3 + sin(p.x * 2.5 + time * 0.4) * 1.5);
        float dy = 0.0025 * amp * sin(depth * 220.0 / (0.15 + depth) - time * 1.9 + p.x * 4.0);
        vec2 q = vec2(p.x + dx, HORIZON + depth + dy);
        float fade = 0.55 * exp(-depth * 2.2);
        // Faint dark ripple bands across the water.
        float bands = 0.8 + 0.2 * sin(depth * 900.0 / (0.2 + depth) - time * 2.4);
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
