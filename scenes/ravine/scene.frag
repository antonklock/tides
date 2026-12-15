#version 440
// ravine: flying slowly forward over the liquid from planet-ring, down a
// snaking ravine. The ravine is a row of flat cross-sections (left and right
// cliff walls standing in the water), each with its own width, a small offset
// from the winding centre line, wall slopes and cliff heights, so they layer
// behind each other like stage flats. The bends are tight enough that the far
// end is always walled off: the horizon only shows during the intro, before
// the walls have risen. Drawn as outlines in the blue -> green accent
// gradient, with the planet-ring water, wavy reflections and stars. Random
// per launch: the bends, section shapes and star layout (seed).
//
// World: water at y = 0, the camera at CAM_H moving down +z, turned (yaw)
// to look along the bend. Section k sits at z = k * SPACING. A pixel's ray
// is (p.x, p.y - HORIZON, F) turned by the yaw; where it meets a section's
// plane below the water, it has already hit the surface, so it reflects
// (y -> -y).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;       // seconds since start
    float intro;      // 0 -> 1 reveal
    float seed;       // random per launch: section shapes, star layout
    vec2 resolution;  // pixels
};

const vec3 BLUE  = vec3(0x26, 0xBB, 0xD9) / 255.0;
const vec3 GREEN = vec3(0x29, 0xD3, 0x98) / 255.0;

const float HORIZON = -0.14;  // y of the horizon (screen height = 1, centre = 0)
const float F       = 1.0;    // focal length, in screen heights
const float CAM_H   = 0.30;   // camera height above the water
const float SPEED   = 0.20;   // world units per second
const float SPACING = 1.0;    // distance between sections
const int   COUNT   = 26;     // sections drawn
const float NEAR    = 0.04;   // sections closer than this are skipped
const float FAR     = 25.0;   // sections fade in from here
const float REFL_EASE = 0.05; // reflection gap (screen heights) over which the waves build up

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
// field jumps once every couple of days. Same as planet-ring.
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

// Random value k (0 - 1) of section i. The index wraps so the hash keeps its
// precision on long runs (the ravine repeats every 997 sections, ~80 minutes).
float sec(float i, float k) {
    return hash21(vec2(mod(i, 997.0), k) + vec2(seed * 0.0173, seed * 0.0311));
}

// The ravine's winding centre line at z: two bends of different lengths
// with random phases, so the pattern doesn't repeat. Long enough to see a
// few sections down, curved enough that the view closes off within FAR.
float path(float z) {
    return 2.0 * sin(z * 0.22 + seed * 0.37) + 0.9 * sin(z * 0.13 + seed * 0.71);
}

// Centre of section i: on the path, a little offset left or right.
float secCentre(float i) { return path(i * SPACING) + (sec(i, 1.0) - 0.5) * 0.3; }

// A random value of section i that drifts slowly from section to section
// (eased between new values every DRIFT sections), so neighbouring blocks get
// similar shapes and the shapes change over the flight.
const float DRIFT = 5.0;
float drift(float i, float k) {
    float a = i / DRIFT;
    float f = floor(a);
    return mix(sec(f, k), sec(f + 1.0, k), smoothstep(0.0, 1.0, a - f));
}

// Roughness along a wall, -0.5 .. 0.5: smooth noise over x with bumps about
// BUMP wide, drifting between sections like drift(). It's smooth in x (not a
// fresh random value per vertex) so that vertices close together, as they
// are near the face, get similar heights: independent values there made
// needle-thin spikes.
const float BUMP = 0.4;
float bumps(float i, float k, float x) {
    float a = x / BUMP;
    float c = floor(a);
    return mix(drift(i, k + c * 7.13), drift(i, k + (c + 1.0) * 7.13), smoothstep(0.0, 1.0, a - c)) - 0.5;
}

// One cliff's outline: a polyline from the water's edge outwards. Vertex j
// sits at x = step * j^1.5 out from the ravine face (fine detail near the
// face, broad shapes further out). Its height is the wall's overall shape
// (env) plus roughness, sampled at the vertex, so the outline stays faceted.
// Vertex 0 is at the water's edge, and negative ones drop steeply away on
// the ravine side. grow (0 -> 1 in the intro) raises the wall out of the
// water. The rest are the wall's shape values (see cliff()).
vec2 vert(float j, float i, float b, float step, float T, float sc, float climb,
          float pkH, float pkX, float pkW, float rough, float grow) {
    vec2 v;
    if (j < 0.5) {
        v = vec2(j, -0.05 + 8.0 * j);
    } else {
        float x = step * pow(j, 1.5);
        float env = T * (1.0 - exp(-x / sc))                 // cliff (small sc) .. slope (large sc)
                  + climb * x                                // climbing away from the ravine
                  + pkH * exp(-pow((x - pkX) / pkW, 2.0));   // a peak or a dip
        v = vec2(x, max(env + rough * bumps(i, b + 30.0, x), 0.02));
    }
    v.y = v.y * grow - (1.0 - grow) * 0.3;
    return v;
}

// Distance from p to the segment a-b.
float segDist(vec2 p, vec2 a, vec2 b) {
    vec2 ab = b - a;
    float t = clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0);
    return length(p - a - ab * t);
}

// Triangle wave, -0.5 .. 0.5: piecewise linear, so the rock stays faceted.
float tri(float x) { return abs(fract(x) - 0.5) * 2.0 - 0.5; }

// One cliff wall. u: distance out from the ravine's centre line, y: height,
// hw: half-width at the water, b: which side's random values, grow: 0 -> 1
// as it rises out of the water in the intro. d: signed distance to the wall
// (world units), din: to a contour inset into it, for the ledge line.
//
// The distance is to the actual segments around the point (the one under it
// and its neighbours), not to the line through the segment under it: that
// line runs on past the segment's ends, and at a sharp corner (a steep face
// meeting a flat top) it drew a thin spike up out of the corner.
void cliff(float u, float y, float hw, float i, float b, float grow,
           out float d, out float din) {
    float T     = 0.45 + 1.9 * drift(i, b + 1.0);
    float sc    = mix(0.02, 1.4, pow(drift(i, b + 2.0), 2.0));
    float climb = 0.3 * drift(i, b + 3.0) - 0.06;
    float rough = 0.04 + 0.55 * pow(drift(i, b + 4.0), 1.5);
    float step  = 0.05 + 0.3 * drift(i, b + 5.0);
    float pkH   = (drift(i, b + 6.0) - 0.35) * 2.4;
    float pkX   = 0.2 + 2.2 * drift(i, b + 7.0);
    float pkW   = 0.15 + 0.9 * drift(i, b + 8.0);

    // Kinks in the face: the outline shifts in and out with height.
    float ph = sec(i, b + 11.0) * 10.0;
    float jag = (0.03 + 0.12 * drift(i, b + 9.0)) * (tri(y * 2.1 + ph) + 0.5 * tri(y * 5.3 + ph * 1.7));
    vec2 p = vec2(u - hw - jag, y);

    float j = p.x < 0.0 ? -1.0 : floor(pow(p.x / step, 1.0 / 1.5));
    vec2 v0 = vert(j - 1.0, i, b, step, T, sc, climb, pkH, pkX, pkW, rough, grow);
    vec2 v1 = vert(j,       i, b, step, T, sc, climb, pkH, pkX, pkW, rough, grow);
    vec2 v2 = vert(j + 1.0, i, b, step, T, sc, climb, pkH, pkX, pkW, rough, grow);
    vec2 v3 = vert(j + 2.0, i, b, step, T, sc, climb, pkH, pkX, pkW, rough, grow);
    float dist = min(segDist(p, v0, v1), min(segDist(p, v1, v2), segDist(p, v2, v3)));
    // Inside the wall: below the outline's height at this x.
    float h = mix(v1.y, v2.y, clamp((p.x - v1.x) / (v2.x - v1.x), 0.0, 1.0));
    d = y < h ? -dist : dist;
    din = d + 0.08;
}

// Section i at world point w. rise: 0 -> 1 as the walls grow out of the
// water during the intro.
void section(float i, vec2 w, float rise, out float d, out float din) {
    float c  = secCentre(i);
    float hw = 0.42 + 0.55 * mix(drift(i, 2.0), sec(i, 2.0), 0.3);
    float dL, dLi, dR, dRi;
    cliff(c - w.x, w.y, hw, i, 100.0, rise, dL, dLi);
    cliff(w.x - c, w.y, hw, i, 200.0, rise, dR, dRi);
    d = min(dL, dR);
    din = min(dLi, dRi);
}

void main() {
    px = 1.0 / resolution.y;
    float aspect = resolution.x / resolution.y;
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, 0.5 - uv.y);   // y up, centre origin

    // Camera: forward at SPEED along the centre line, turned to look at the
    // centre line LOOK units ahead, with a slow bob.
    float cz = time * SPEED / SPACING;   // position in sections
    float base = floor(cz);
    float fr = cz - base;
    float camX = path(cz * SPACING);
    float camY = CAM_H + 0.015 * sin(time * 0.37);
    const float LOOK = 3.0;
    float yaw = atan((path(cz * SPACING + LOOK) - camX) / LOOK);
    float cy = cos(yaw), sy = sin(yaw);

    // Below the horizon: reflections, run through the planet-ring waves.
    bool water = p.y < HORIZON;
    float depth = max(HORIZON - p.y, 0.0);
    // The waves live on the water surface (world x, z), so they slide past as
    // the camera flies, as well as rolling on their own. Their screen size
    // shrinks with distance; near the horizon they fade out rather than shimmer.
    float tw = camY / max(depth, 1e-3);                  // distance to the surface along the ray
    float wx = camX + (cy * p.x + sy * F) * tw;
    float wz = cz * SPACING + (cy * F - sy * p.x) * tw;
    float calm = smoothstep(0.0, 0.06, depth);
    float amp = 0.0045 * (0.25 + depth * 3.0) * calm;
    float wdx = amp * (sin(wz * 5.0 - time * 1.6 + sin(wx * 1.7 + time * 0.5) * 1.5)
                     + 0.5 * sin(wz * 2.3 + wx * 3.1 - time * 1.1));
    float wdy = 0.7 * amp * sin(wz * 7.0 - time * 2.2 + wx * 2.0);
    vec2 pw = p + vec2(wdx, wdy);
    float bands = 0.8 + 0.2 * calm * sin(wz * 14.0 - time * 2.6 + sin(wx * 2.2) * 0.8);
    float refl = 0.55 * exp(-depth * 2.2) * bands;

    // Sections, front to back: each adds its outlines over what's behind,
    // then covers what's behind with its dark fill.
    vec3 col = vec3(0.0);
    float trans = 1.0;   // how much of the pixel is still uncovered
    vec3 rc = grad(uv.x * 1.2 - 0.1);
    for (int k = 1; k <= COUNT; k++) {
        float d = (float(k) - fr) * SPACING;
        if (d < NEAR) continue;
        float i = base + float(k);

        // Where this pixel's ray meets the plane: t along the ray (whose
        // forward part is F before the yaw), so the plane is t world units
        // per screen unit away.
        float tz = cy * F - sy * p.x;            // ray's z per unit t
        if (tz < 0.05) continue;                 // plane is behind, off to the side
        float t = d / tz;
        float wy = camY + (p.y - HORIZON) * t;   // height where the ray meets the plane
        bool reflected = wy < 0.0;
        // The waves bend a reflection less the closer it is to what it
        // mirrors: gap is the screen distance from this pixel up to its
        // source (twice the point's height), so where a wall stands in the
        // water its reflection joins it cleanly and ripples further down.
        float gap = 2.0 * max(-wy, 0.0) / t;
        vec2 q = reflected ? mix(p, pw, 1.0 - exp(-gap / REFL_EASE)) : p;
        t = d / max(cy * F - sy * q.x, 0.05);
        vec2 w = vec2(camX + (cy * q.x + sy * F) * t, camY + (q.y - HORIZON) * t);
        if (reflected) w.y = abs(w.y);

        float rise = smoothstep(0.0, 1.0, intro * 1.4 - d / FAR * 0.4);
        float sd, sdi;
        section(i, w, rise, sd, sdi);
        float scale = 1.0 / t;   // world units -> screen units on this plane
        sd *= scale;
        sdi *= scale;

        // Distant sections fade in out of the dark.
        float fade = exp(-d * 0.07) * smoothstep(FAR, FAR - 7.0, d);
        float a = smoothstep(FAR, FAR - 3.0, d);
        float cov = smoothstep(px, -px, sd) * a;
        float lines = stroke(sd, 1.0 * px) + 0.10 * glow(sd, 160.0)
                    + 0.22 * stroke(sdi, 0.7 * px);
        vec3 c = rc * (lines * fade + 0.03 * fade * cov);
        col += trans * c * (reflected ? refl : 1.0);
        trans *= 1.0 - cov;
        if (trans < 0.005) break;
    }

    // Open sky behind the ravine: stars, mirrored in the water.
    float aStars = smoothstep(0.4, 1.0, intro);
    // Stars are at infinity: they only pan with the yaw.
    vec2 sp = water ? vec2(pw.x, 2.0 * HORIZON - pw.y) : p;
    sp.x += yaw * F;
    col += trans * vec3(0.85, 0.95, 1.0) * stars(sp) * aStars * (water ? refl : 1.0);

    // Horizon line: grows out from the centre during the intro.
    float hx = abs(p.x) / (0.5 * aspect);
    float reach = smoothstep(0.0, 1.0, intro * 1.6);
    float hmask = smoothstep(reach, reach - 0.08, hx);
    float dh = p.y - HORIZON;
    vec3 hc = grad(uv.x);
    float edge = smoothstep(1.0, 0.55, hx);                // fade towards the screen edges
    col += trans * hc * (stroke(dh, 0.9 * px) + 0.18 * glow(dh, 90.0)) * hmask * edge;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
