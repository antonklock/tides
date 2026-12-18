// cables: outside, in space (see space.vert and Scene.qml's "space"). The
// sky: black, with stars a pixel or so across. The planet: quite black,
// but for what the light at its pipes' openings falls on. An opening shows
// what's down its pipe in a simple way, until the ship is close enough for
// the pipe itself to be drawn (then there's a hole).

VARYING vec3 vPos;
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING vec3 vPart;
VARYING vec4 vShape;

float hash3(vec3 p)
{
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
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

// The pipes' palette, as pipes.frag's.
const vec3 OXBLOOD   = vec3(0.30, 0.050, 0.030);
const vec3 DEEP_RUST = vec3(0.46, 0.090, 0.035);
const vec3 SOOT  = vec3(0.085, 0.055, 0.040);

// The same noise, with its slope: xyz the gradient, w the value (as pipes.frag's).
vec4 noiseSlope(vec3 p)
{
    vec3 i = floor(p), f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f), du = 6.0 * f * (1.0 - f);
    float a = hash3(i), b = hash3(i + vec3(1, 0, 0));
    float c = hash3(i + vec3(0, 1, 0)), d = hash3(i + vec3(1, 1, 0));
    float e = hash3(i + vec3(0, 0, 1)), g = hash3(i + vec3(1, 0, 1));
    float h = hash3(i + vec3(0, 1, 1)), k = hash3(i + vec3(1, 1, 1));
    vec4 x = mix(vec4(a, c, e, h), vec4(b, d, g, k), u.x);
    vec2 y = mix(x.xz, x.yw, u.y);
    vec4 dx = vec4(b - a, d - c, g - e, k - h);
    vec2 dxy = mix(dx.xz, dx.yw, u.y);
    return vec4(du.x * mix(dxy.x, dxy.y, u.z),
                du.y * mix(x.y - x.x, x.w - x.z, u.z),
                du.z * (y.y - y.x),
                mix(y.x, y.y, u.z));
}

// A pipe's colour at an opening, as inside (pipes.frag's grime): between
// oxblood and rust, caked with soot in patches (more on its underside, and
// in streaks along it), its surface pitted (tilting N), the bolts round its
// flanges catching the light. Each size of detail fades out as it closes
// to a pixel. Scaled so plain rust is about 1 in red.
vec3 pipeGrime(inout vec3 N, float px)
{
    vec3 p = vPos;
    float a = vShape.x, r = vShape.y;
    vec4 big = noiseSlope(p * 7.0), mid = vec4(0.0, 0.0, 0.0, 0.5), fine = mid;
    float midK = 1.0 - smoothstep(0.008, 0.02, px), fineK = 1.0 - smoothstep(0.002, 0.006, px);
    if (midK > 0.0) mid = mix(mid, noiseSlope(p * 31.0 + 5.3), midK);
    if (fineK > 0.0) fine = mix(fine, noiseSlope(p * 110.0 + 9.1), fineK);
    float low = 0.5 - 0.5 * dot(N, normalize(vPos));                 // 1 underneath
    float blot = fogNoise(p * 2.3 + 17.0);                          // big patches, to show from a way off
    float caked = smoothstep(0.4, 0.62, 0.35 * blot + 0.35 * big.w + 0.2 * mid.w + 0.1 * fine.w + 0.35 * (low - 0.4));
    float streak = fogNoise(vec3(cos(a) * r * 90.0, sin(a) * r * 90.0, vPart.z * 1.3 + 4.0));
    caked = max(caked, smoothstep(0.6, 0.78, streak) * (1.0 - smoothstep(0.01, 0.03, px)));
    vec3 g = (0.22 * big.xyz + 0.30 * mid.xyz + 0.28 * fine.xyz) * 2.6 * mix(0.6, 1.0, caked);
    g -= N * dot(N, g);
    N = normalize(N - g);
    float rust = smoothstep(0.3, 0.7, 0.4 * fract(vShape.z * 7.3) + 1.4 * (big.w - 0.5) + 0.7 * (mid.w - 0.5) + 0.3);
    vec3 paint = mix(mix(OXBLOOD * 0.55, DEEP_RUST * 2.2, rust), SOOT * 0.2, 0.97 * caked) * (0.65 + 0.7 * fine.w);
    // Bolts round each flange (see the lengths in MAIN), more on a wider pipe.
    float by = (0.5 - abs(fract(vPart.z / 0.62) - 0.5)) * 0.62, n = floor(r * 160.0) + 6.0;
    vec2 bq = vec2((fract(a / 6.2831853 * n) - 0.5) * 6.2831853 * r / n, by - 0.024);
    float bolt = (1.0 - smoothstep(0.0035, 0.006, length(bq))) * (1.0 - smoothstep(0.003, 0.009, px));
    paint = mix(paint, vec3(0.36, 0.2, 0.15), bolt);
    return paint / 0.42;
}

// One star at most in each cell of a grid on a cube round the ship, N cells
// to a side. px: the angle of a pixel.
vec3 stars(vec3 dir, float N, float share, float most, float px)
{
    vec3 a = abs(dir);
    float face;
    vec2 uv;
    if (a.x > a.y && a.x > a.z) { face = dir.x > 0.0 ? 0.0 : 1.0; uv = dir.yz / a.x; }
    else if (a.y > a.z)         { face = dir.y > 0.0 ? 2.0 : 3.0; uv = dir.xz / a.y; }
    else                        { face = dir.z > 0.0 ? 4.0 : 5.0; uv = dir.xy / a.z; }
    vec2 cell = floor((uv * 0.5 + 0.5) * N);
    float r = hash3(vec3(cell, face + N));
    if (r > share) return vec3(0.0);
    float r1 = hash3(vec3(cell, face + N + 11.0)), r2 = hash3(vec3(cell, face + N + 23.0));
    float r3 = hash3(vec3(cell, face + N + 37.0));
    vec2 at = ((cell + 0.15 + 0.7 * vec2(r1, r2)) / N - 0.5) * 2.0;
    vec3 s = face < 1.5 ? vec3(face < 0.5 ? 1.0 : -1.0, at)
           : face < 3.5 ? vec3(at.x, face < 2.5 ? 1.0 : -1.0, at.y)
           : vec3(at, face < 4.5 ? 1.0 : -1.0);
    float d = length(normalize(s) - dir) / px;
    vec3 tint = mix(vec3(1.0, 0.80, 0.62), vec3(0.68, 0.82, 1.0), smoothstep(0.1, 0.6, r2));
    return tint * most * (0.12 + 0.88 * pow(r3, 4.0)) * (1.0 - smoothstep(0.55, 1.25, d));
}

// Which of an opening's sectors pipes come in over (as space.vert's).
const float SECTORS = 6.0;
bool pipesIn(float k, float s)
{
    if (s < 0.5) return true;
    if (abs(s - 3.0) < 0.5) return false;
    return hash3(vec3(k, s, planetSeed + 21.3)) < 0.45;
}

// What's built round an opening (space.vert's kinds): its own lights, at
// p on it (vShape), its normal N. px: a pixel's size there; t: the time.
vec3 builtLights(float kind, vec4 sh, vec3 N, vec3 o, vec3 tint, float px, float t)
{
    vec3 warm = vec3(1.0, 0.72, 0.42), cool = vec3(0.55, 0.8, 1.0), red = vec3(1.0, 0.16, 0.06);
    bool box = vPart.x < 5.5, roof = box && sh.z > 0.5;
    float dot_ = max(0.004, 0.8 * px);
    float blink = step(fract(t * 0.8 + fract(kind * 0.37 + sh.w * 0.013)), 0.12);
    vec3 col = vec3(0.0);
    if (kind > 20.5 && kind < 21.5 && !roof) {
        // A building's windows, a few lit.
        vec2 g = sh.xy / vec2(0.034, 0.05);
        vec2 f = abs(fract(g) - 0.5);
        float r = hash3(vec3(floor(g), floor(sh.w) + 3.0));
        float on = step(r, 0.14) * step(max(f.x * 1.3, f.y), 0.25) * step(0.04, sh.y);
        // Too small to draw far off: dimmer, spread out.
        on = mix(on, 0.14 * 0.2 * 0.5 * step(0.04, sh.y), smoothstep(0.008, 0.025, px));
        col += mix(warm, cool, step(0.6, fract(r * 13.1))) * on * 0.9;
    } else if (kind > 19.5 && kind < 20.5 && roof) {
        // A landing bay: lights round its edge, chasing in, and a lit cross.
        vec2 e = vec2(0.5, 0.4) - abs(sh.xy);
        float edge = step(min(e.x, e.y), dot_) * step(abs(fract(length(sh.xy) / 0.06) - 0.5), 0.25);
        float chase = pow(fract(-length(sh.xy) * 2.0 + t * 0.7), 6.0);
        float cross_ = step(min(abs(sh.x), abs(sh.y)), dot_ * 0.6) * step(max(abs(sh.x), abs(sh.y)), 0.16);
        col += cool * edge * (0.5 + 3.0 * chase) + warm * cross_ * 0.8;
    } else if (kind > 9.5 && kind < 10.5 && roof) {
        // Solar panels: deep blue cells, their frames catching the light.
        vec2 g = abs(fract(sh.xy / vec2(0.045, 0.054)) - 0.5);
        float frame = step(0.42, max(g.x, g.y)) * (1.0 - smoothstep(0.003, 0.01, px));
        col += tint * 0.08 * frame + vec3(0.02, 0.05, 0.16) * 0.25;
    } else if ((kind > 10.5 && kind < 11.5) || (kind > 1.5 && kind < 2.5)) {
        // Substations, plant: a lamp or two.
        col += (kind > 10.5 ? tint : warm) * 1.4 * step(length(sh.xy - vec2(0.0, 0.08)), dot_);
    } else if (kind > 30.5 && kind < 31.5) {
        // The ring the power line's cables come into: a groove of their
        // light round its top, and where they join it, their terminals.
        float a = mod(sh.x - 2.0 / SECTORS * 6.2831853 + 3.14159265, 6.2831853) - 3.14159265;
        col += tint * 0.5 * step(abs(sh.y - 1.5707963), 0.22);
        col += tint * 2.5 * step(abs(a), 0.2) * step(abs(sh.y - 1.5707963), 0.9);
    } else if (kind > 16.5 && kind < 17.5) {
        // A power line tower's spike: a red light blinking at its tip.
        col += red * (0.4 + 7.0 * blink) * step(0.92, sh.z) + tint * 0.05 * (1.0 - sh.z);
    } else if (kind > 15.5 && kind < 16.5) {
        // Its arm: the insulators the cables hang from, glowing their light.
        float z = abs(sh.x), d = min(z, abs(z - 0.26));
        col += tint * (0.08 + 2.0 * step(d, 0.022) * step(sh.y, 0.012));
    } else if (kind > 14.5 && kind < 15.5) {
        // Its legs, caught by the cables' light up top.
        col += tint * 0.07 * sh.z * sh.z * sh.z;
    } else if (kind < 0.5 && !roof) {
        // A shed: lit doors along it.
        float d = step(abs(fract(sh.x / 0.16) - 0.5), 0.12) * step(sh.y, 0.09);
        col += warm * 0.7 * d;
    } else if (kind > 21.5 && kind < 22.5) {
        // An observatory: its dome's slit open, lit inside; lamps round its foot.
        float slit = step(abs(mod(sh.x + 0.6, 6.2831853) - 3.14159), 0.09) * step(0.62, sh.z);
        float ring = step(abs(sh.y - 0.03), dot_) * step(abs(fract(sh.x / 6.2831853 * 20.0) - 0.5), 0.15);
        col += warm * 0.6 * slit + cool * 1.2 * ring;
    } else if ((kind > 22.5 && kind < 23.5) || (kind > 13.5 && kind < 14.5) || (kind > 3.5 && kind < 4.5)) {
        // Masts, pylons, columns: a red light blinking at the tip, and
        // the columns lamps all the way up.
        col += red * (0.3 + 6.0 * blink) * step(0.97, sh.z);
        if (kind < 4.5) col += warm * 1.1 * step(abs(fract(sh.y / 0.22) - 0.5), 0.06) * step(abs(fract(sh.x / 6.2831853 * 4.0) - 0.5), 0.08);
    } else if (kind > 4.5 && kind < 5.5) {
        // A flare stack: burning at the top, flickering.
        float fl = 0.7 + 0.3 * sin(t * 13.0 + sh.w) * sin(t * 7.3);
        col += vec3(1.0, 0.45, 0.12) * 14.0 * fl * smoothstep(0.93, 0.99, sh.z);
    } else if (kind > 2.5 && kind < 3.5) {
        // A tank: lamps round its shoulder.
        col += warm * 1.2 * step(abs(sh.z - 0.33), 0.012) * step(abs(fract(sh.x / 6.2831853 * 14.0) - 0.5), 0.12);
    } else if (kind > 11.5 && kind < 12.5) {
        // A cooling tower: glowing faintly from inside, over its lip, and
        // red lamps round its top.
        col += tint * 0.5 * smoothstep(0.92, 1.0, sh.z)
             + red * 1.5 * step(abs(sh.z - 0.9), 0.008) * step(abs(fract(sh.x / 6.2831853 * 8.0) - 0.5), 0.1);
    } else if (kind > 12.5 && kind < 13.5) {
        // A reactor: a band of the cable's light round its drum.
        col += tint * 2.5 * step(abs(sh.y - 0.15), 0.012);
    } else if (kind > 23.5) {
        col += cool * 0.8 * step(0.96, sh.z);
    }
    return col;
}

// What's built round an opening, by its biome: dark steel for energy,
// deep blue for a city, rust for the pipes' plant.
vec3 bodyOf(float biome) { return biome > 1.5 ? vec3(0.3, 0.45, 1.0) : biome > 0.5 ? vec3(0.55, 0.65, 0.8) : vec3(1.0, 0.36, 0.22); }

vec3 tintOf(float biome) { return biome < 0.5 ? tint0 : biome < 1.5 ? tint1 : biome < 2.5 ? tint2 : tint3; }

// Down an opening's pipe, from p on the ground in it, looking along dir:
// its wall, lit from the rim, sinking into the fog.
vec3 downPipe(vec3 p, vec3 dir, vec4 m)
{
    const float R = 0.72;
    vec3 o = m.xyz;
    vec3 q = p - o * dot(p, o), w = dir - o * dot(dir, o);
    float a = max(dot(w, w), 1e-6), b = dot(q, w), c = dot(q, q) - R * R;
    float far = (-b + sqrt(max(b * b - a * c, 0.0))) / a;
    float deep = -far * dot(dir, o);
    vec3 at = q + w * far;
    vec3 e = normalize(cross(o, cross(east, o)));
    float turn = atan(dot(at, cross(o, e)), dot(at, e)) / 6.2831853 + 0.5;
    vec3 tint = tintOf(m.w);
    vec3 col = tint * 0.05 * exp(-1.1 * deep) * (0.5 + 0.5 * hash3(vec3(floor(turn * 40.0), floor(deep * 2.0), 3.0)));
    if (m.w > 1.5) {
        vec2 g = vec2(turn * 110.0, deep * 14.0);
        float r = hash3(vec3(floor(g), 5.0));
        vec2 f = abs(fract(g) - 0.5);
        col += tint * step(r, 0.12) * step(max(f.x, f.y), 0.3) * 0.5;
    } else if (m.w > 0.5) {
        col += tint * smoothstep(0.06, 0.03, abs(fract(turn * 6.0) - 0.5)) * 0.35;
    }
    float clear = exp(-pow(max(far - fogStart, 0.0) / fogRange, 2.0));
    float ahead = max(dot(dir, normalize(CAMERA_DIRECTION)), 0.0);
    return col * clear + fogLight * fogLight * (0.12 + 1.6 * pow(ahead, 6.0))
                       * (1.0 - clear) * smoothstep(fogGlowNear, fogGlowFar, far);
}

// A block by an opening (space.vert's part 2): not a plain box but plated,
// with a dark line at each floor, seams between panels of different
// shades, here and there a door or vent at its foot, its base shut in and
// dark and its top edge catching the light; a roof of hatches. A duct
// (w >= 2) is ribbed along its length. Grimy all over. px: a pixel's size.
float blockDetail(vec4 sh, float tone, float px)
{
    float fine = 1.0 - smoothstep(0.006, 0.02, px);
    float k = 0.4 + 1.2 * fogNoise(vPos * 9.0 + 3.0) * fogNoise(vPos * 23.0);       // grime
    bool roof = mod(sh.w, 2.0) > 0.5, duct = sh.w > 1.5;
    if (duct) {
        float rib = 0.5 - abs(fract(sh.x / 0.09) - 0.5);
        k *= mix(1.0, rib < 0.08 ? 1.45 : rib < 0.12 ? 0.35 : 1.0, fine);
        return k;
    }
    if (roof) {
        vec2 g = sh.xy / 0.05, c = floor(g), e = 0.5 - abs(fract(g) - 0.5);
        float hatch = hash3(vec3(c, tone * 13.0)) < 0.25 ? 0.45 : mix(0.8, 1.1, hash3(vec3(c, tone * 13.0 + 1.0)));
        return k * 0.8 * mix(1.0, hatch * smoothstep(0.03, 0.09, min(e.x, e.y)), fine);
    }
    float up = sh.y, tall = sh.z;
    float panel = floor(sh.x / 0.05 + 50.0), level = floor(up / 0.06);
    float r = hash3(vec3(panel, level, tone * 7.0));
    float seam = 0.5 - abs(fract(sh.x / 0.05) - 0.5), floorLine = 0.5 - abs(fract(up / 0.06) - 0.5);
    float face = mix(0.4, 1.3, r) * mix(0.2, 1.0, smoothstep(0.02, 0.08, seam)) * mix(0.15, 1.0, smoothstep(0.04, 0.12, floorLine));
    if (level < 0.5 && r < 0.18) face *= 0.25;                              // a door or vent
    k *= mix(1.0, face, fine);
    k *= mix(0.15, 1.0, smoothstep(-0.05, max(tall, 0.1), up));            // shut in towards its foot
    k *= 1.0 + 0.6 * smoothstep(tall - 0.02, tall, up);                      // its top edge lit
    return k;
}

void MAIN()
{
    vec3 to = vWorld - CAMERA_POSITION;
    float dist = length(to);
    vec3 dir = to / dist;
    vec4 mouths[12] = vec4[12](mouth0, mouth1, mouth2, mouth3, mouth4, mouth5,
                               mouth6, mouth7, mouth8, mouth9, mouth10, mouth11);
    vec3 col = vec3(0.0), hot = vec3(0.0);      // hot: lights that may go past white
    float sink = 1.0;                           // down an opening: black, haze and fog and all
    float inPipe = 0.0;                         // (but not seen from inside its pipe)
    if (isSky > 0.5) {
        float px = length(fwidth(dir)) * 0.7071;
        // More of them in some parts than in others.
        float thick = smoothstep(0.3, 0.75, 0.7 * fogNoise(dir * 2.3 + 40.0) + 0.3 * fogNoise(dir * 7.0 + 9.0));
        col = stars(dir, 22.0, 0.45, 3.5, px)
            + stars(dir, 75.0, mix(0.12, 0.4, thick), 1.6, px)
            + stars(dir, 190.0, mix(0.04, 0.4, thick), 0.5, px);
        col *= starLight;
    } else {
        vec3 N = normalize(vNormal);
        // Seen from below (leaving a pipe), the rim only catches a little.
        float under = 1.0;
        if (dot(N, dir) > 0.0) { N = -N; under = 0.12; }
        // And its light doesn't reach far down inside it.
        bool pipe = vPart.x > 3.5 && vPart.x < 4.5;
        bool rim = vPart.x > 2.5 && vPart.x < 3.5;
        bool cable = vPart.x > 6.5 && vPart.x < 7.5;
        // What goes down into an opening (its pipes, its rim and ducts)
        // goes black as it sinks below the ground.
        if ((vPart.x > 1.5 && vPart.x < 4.5)) sink = smoothstep(-0.45, 0.12, length(vPos) - planetRadius);
        bool car = vPart.x > 9.5;
        bool built = vPart.x > 4.5 && !cable && !car;
        if (pipe) under = exp(6.0 * min(length(vPos) - planetRadius, 0.0));
        else if (rim) under *= mix(0.04, 1.0, smoothstep(-0.35, 0.1, length(vPos) - planetRadius));
        float px = length(fwidth(vPos));
        vec3 smoothN = N;
        vec3 paint = pipe ? pipeGrime(N, px) : vec3(1.0);
        bool block = vPart.x > 1.5 && vPart.x < 2.5;
        float blockK = block ? blockDetail(vShape, vPart.z, px) : 1.0;
        for (int i = 0; i < 12; i++) {
            vec4 m = mouths[i];
            if (m.w < -0.5) continue;
            float off = length(vPos - m.xyz * dot(vPos, m.xyz));
            if (vPart.x < 0.5 && off < 0.9 && dot(vPos, m.xyz) > 0.0) {
                // The opening itself. real: how far the pipe itself has
                // taken over.
                float real = i == 0 ? openReal.x : i == 1 ? openReal.y : 0.0;
                if (hash3(vec3(floor(FRAGCOORD.xy), 1.0)) < real) discard;
                col = downPipe(vPos, dir, m);
                break;
            }
            // Its light, a little above it.
            vec3 L = m.xyz * (planetRadius + 1.1) - vPos;
            float d = length(L);
            if (d > 24.0) continue;
            // (Over the pipes and ducts it's as strong as it is a way out,
            // not stronger and stronger up to the lip: they go dark there.)
            bool lipped = pipe || (vPart.x > 1.5 && vPart.x < 2.5);
            if (lipped) d = max(d, 2.8);
            float fall = 1.0 / (1.0 + 0.5 * d * d + 0.12 * d * d * d * d) * (1.0 - smoothstep(8.0, 24.0, d));
            // Plates, rings of them round the opening, worn unevenly, with
            // dark seams (too fine to draw far off).
            float shade = rim ? 0.8 : built ? 0.4 * vPart.y : vPart.y;
            if (block) shade *= blockK;
            // Into the hole it's black: the pipes go dark over its lip.
            if (lipped) shade *= smoothstep(0.78, 1.7, off);
            vec3 e = normalize(cross(m.xyz, cross(east, m.xyz)));
            float turn = atan(dot(vPos, cross(m.xyz, e)), dot(vPos, e)) / 6.2831853 + 0.5;
            float seamFade = 1.0 - smoothstep(0.02, 0.08, px);
            // The sector it's in, as space.vert's (from e, round towards m x e).
            float th = atan(dot(vPos, cross(m.xyz, e)), dot(vPos, e));
            float sector = mod(floor(th / 6.2831853 * SECTORS + SECTORS), SECTORS);
            bool piped = pipesIn(float(i), sector);
            if (vPart.x < 0.5 && !piped && off > 1.75) {
                // Where it's built on, the ground is laid out square with
                // the sector, in lots.
                float mid = (sector + 0.5) / SECTORS * 6.2831853;
                vec3 X = cos(mid) * e + sin(mid) * cross(m.xyz, e), Z = cross(X, m.xyz);
                vec2 q = vec2(dot(vPos, X), dot(vPos, Z)) / 0.42;
                float r = hash3(vec3(floor(q), float(i) + 5.0));
                vec2 edge = (0.5 - abs(fract(q) - 0.5)) * 0.42;
                shade = mix(0.3, 0.8, r) * mix(1.0, smoothstep(0.008, 0.03, min(edge.x, edge.y)), seamFade);
            } else if (vPart.x < 0.5) {
                float ring = floor(off / 0.55), n = floor(6.2831853 * ring * 0.55 / 0.9) + 3.0;
                vec2 g = vec2(off / 0.55, turn * n);
                float r = hash3(vec3(ring, floor(g.y), float(i) + 2.0));
                vec2 edge = (0.5 - abs(fract(g) - 0.5)) * vec2(0.55, 6.2831853 * off / n);
                shade = mix(0.35, 1.1, r) * mix(1.0, smoothstep(0.008, 0.03, min(edge.x, edge.y)), seamFade);
            } else if (rim) {
                float edge = (0.5 - abs(fract(turn * 12.0) - 0.5)) * 6.2831853 * off / 12.0;
                shade *= mix(1.0, smoothstep(0.004, 0.015, edge), seamFade);
            }
            if (pipe) {
                // Lengths of different shades, joined by flanges.
                float at = vPart.z / 0.62, part = floor(at), by = (0.5 - abs(fract(at) - 0.5)) * 0.62;
                shade *= mix(0.2, 1.6, hash3(vec3(part, vPart.y * 91.0, 4.0)));
                shade *= mix(1.0, by < 0.012 ? 0.15 : by < 0.035 ? 1.5 : 1.0, seamFade);
            }
            shade *= under * (0.55 + 0.9 * fogNoise(vPos * 3.1) * fogNoise(vPos * 13.0 + 7.0) * 2.0);
            // (The pipes in hard light: black where it doesn't reach, and
            // their undersides shut in against the ground and each other.)
            float lambert = pipe ? (0.002 + 2.6 * pow(max(dot(N, normalize(L)), 0.0), 2.4))
                                   * mix(1.0, 0.1, smoothstep(0.3, 0.85, 0.5 - 0.5 * dot(smoothN, normalize(vPos))))
                                 : 0.05 + max(dot(N, normalize(L)), 0.0);
            // (The opening the ship dives into is lit far less, mostly its
            // ground and rim, so what's on them shows against it.)
            if (i == 1) fall *= pipe || block || built ? 0.75 : 0.3;
            col += tintOf(m.w) * mouthLight * 0.20 * fall * shade * lambert
                 * (pipe ? paint : built ? bodyOf(m.w) : vec3(1.0));     // the pipes deep rust, as inside
            if (pipe) {
                // And a dark red sheen on their edges, toward the light.
                // And a glint off the clean metal, which shows its relief.
                vec3 Ln = normalize(L);
                float fres = pow(1.0 - abs(dot(N, dir)), 5.0);
                float glint = pow(max(dot(reflect(dir, N), Ln), 0.0), 28.0);
                col += tintOf(m.w) * mouthLight * fall * under * max(dot(N, Ln), 0.0) * vec3(1.0, 0.56, 0.43)
                     * (0.08 * fres + 2.0 * glint * clamp(paint.r, 0.0, 1.0));
            }
            if (rim && off < 1.75 && piped) {
                // Lamps round its rim.
                float lamp = step(abs(fract(vPart.y / 6.2831853 * 24.0) - 0.5), 0.07) * step(abs(vPart.z - 1.17), max(0.035, 0.5 * px));
                col += mix(tintOf(m.w), vec3(1.0), 0.25) * lamp * 1.6 * mouthLight * under;
            }
        }
        if (cable) {
            // A power line's cable: glowing as those inside do, its pulses
            // running out along it, bright past white.
            float c = vShape.x, k = floor(vShape.w / 100.0 + 0.001);
            vec3 tint = mix(vec3(0.149, 0.733, 0.851), vec3(0.161, 0.827, 0.596), fract(sin((c + 7.0 + k) * 12.9898) * 43758.5453));
            // (Out of the opening the ship leaves by, into the one it goes in by.)
            float way = k > 0.5 && k < 1.5 ? -1.0 : 1.0;
            float ph = fract((way * vPart.z - fogTime * 7.0) / 12.0 + fract(c * 0.381966 + k * 0.17));
            float pulse = pow(ph, 6.0) * smoothstep(1.0, 0.97, ph);
            float ndv = abs(dot(N, dir));
            hot = tint * (0.3 + 0.7 * ndv) * (0.5 + 6.0 * pulse);
        }
        if (car) {
            // Traffic (space.vert's routes): dark, with white headlights,
            // red tail lights, a truck's amber markers.
            float kind = mod(vPart.z, 2.0), b = floor(vPart.z / 2.0 + 0.01), face = vShape.w;
            bool cab = b < 0.5, back = kind > 0.5 ? b > 0.5 && b < 1.5 : cab;
            col = col * 0.05 + vec3(0.003, 0.003, 0.0028) * (0.3 + max(dot(N, -dir), 0.0));
            float lamp = length(vec2(abs(vShape.y) - 0.62, (vShape.z - 0.55) * 1.6));
            if (face > 0.5 && face < 1.5 && cab) hot += vec3(1.0, 0.93, 0.8) * (1.0 - smoothstep(0.16, 0.3, lamp)) * 9.0;
            if (face < 0.5 && back) hot += vec3(1.0, 0.07, 0.03) * (1.0 - smoothstep(0.2, 0.34, lamp)) * 5.0;
            if (face > 1.5 && face < 2.5 && back && kind > 0.5)
                hot += vec3(1.0, 0.55, 0.12) * (1.0 - smoothstep(0.3, 0.55, length(vec2((fract(vShape.x * 2.0 + 0.5) - 0.5) * 2.2, (vShape.z - 0.82) * 6.0)))) * 2.5;
            // And a beacon on its roof, blinking, to show from above.
            if (face > 3.5 && (kind > 0.5 ? b < 0.5 : b > 0.5 && b < 1.5))
                hot += vec3(1.0, 0.6, 0.2) * (1.0 - smoothstep(0.25, 0.45, length(vShape.xy))) * step(fract(fogTime * 1.3 + vPart.y), 0.4) * 6.0;
            // Black down an opening, as what else goes into it.
            sink = smoothstep(-0.9, 0.0, length(vPos) - planetRadius);
        }
        if (built) {
            // Their own lights.
            float w = vShape.w, k = floor(w / 100.0 + 0.001);
            vec4 m = mouths[int(k)];
            col += builtLights(w - 100.0 * k, vShape, N, m.xyz, tintOf(m.w), px, fogTime) * mouthLight;
        }
        // But from inside a pipe (the ship not yet out, or back in), what's
        // gone down into it is part of that pipe: lit as its own lining is
        // (pipes.frag's shadeIn: by the light ahead, a dark red sheen on
        // its edges), and in its fog, not black on top of it.
        float camUp = length(CAMERA_POSITION - planet.xyz) - planetRadius;
        inPipe = 1.0 - smoothstep(-0.4, 0.8, camUp);
        if (inPipe > 0.0 && sink < 1.0) {
            float tone = vPart.y;
            vec3 base = pipe ? mix(0.004, 0.020, clamp(tone, 0.0, 1.0)) * 0.42 * paint
                      : car ? vec3(0.003)
                      : mix(0.004, 0.014, clamp(tone, 0.0, 1.0)) * vec3(0.6, 0.5, 0.45);
            // (Its smooth shape: the grime's relief is too fine to light from in here.)
            float key = max(dot(smoothN, normalize(CAMERA_DIRECTION)), 0.0);
            float fres = pow(1.0 - max(dot(smoothN, -dir), 0.0), 6.0);
            float near = 1.0 / (1.0 + 0.05 * dist * dist);
            vec3 lining = base * (0.001 + 0.25 * key * near)
                        + vec3(0.46, 0.26, 0.20) * fres * 0.2 * key * (0.25 + 0.75 * near);
            col = mix(col, lining, inPipe * (1.0 - sink));
        }
    }

    // Near the ship it's darker, as in the pipes.
    if (isSky < 0.5) col *= mix(0.22, 1.0, smoothstep(1.0, 9.0, dist));

    // A haze of light over each opening: faint over the one the ship dives
    // into (mouth 1), so what's round it isn't washed out as it closes in,
    // and stronger over the rest, to pick them out over the ground.
    vec3 C = CAMERA_POSITION - planet.xyz;
    float up = length(C) - planetRadius;
    for (int i = 0; i < 12; i++) {
        vec4 m = mouths[i];
        if (m.w < -0.5) continue;
        vec3 q = m.xyz * (planetRadius + 0.5) - C;
        float mid = dot(q, dir);
        float h = sqrt(max(dot(q, q) - mid * mid, 0.0) + 0.8);
        float lit = (atan((dist - mid) / h) + atan(mid / h)) / h;
        // (Not while the ship's still in the pipe, nor from behind it.)
        lit *= smoothstep(0.0, 0.7, mid / max(length(q), 1e-3));
        float haze = i == 1 ? 0.15 : 1.4;
        col += tintOf(m.w) * mouthLight * 0.015 * haze * lit / (dot(q, q) - max(mid, 0.0) * mid + 0.8) * smoothstep(0.0, 3.0, up);
    }

    col = volumetricFog(col + hot, dir, dist) * mix(sink, 1.0, inPipe);
    FRAGCOLOR = vec4(pow(clamp(col * intro, 0.0, dot(hot, hot) > 0.0 ? 64.0 : 1.0), vec3(1.0 / 2.2)), 1.0);
}
