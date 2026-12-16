// cables: outside, in space (see space.vert and Scene.qml's "space"). The
// sky: black, with stars a pixel or so across. The planet: quite black,
// but for what the light at its pipes' openings falls on. An opening shows
// what's down its pipe in a simple way, until the ship is close enough for
// the pipe itself to be drawn (then there's a hole).

VARYING vec3 vPos;
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING vec3 vPart;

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

void MAIN()
{
    vec3 to = vWorld - CAMERA_POSITION;
    float dist = length(to);
    vec3 dir = to / dist;
    vec4 mouths[12] = vec4[12](mouth0, mouth1, mouth2, mouth3, mouth4, mouth5,
                               mouth6, mouth7, mouth8, mouth9, mouth10, mouth11);
    vec3 col = vec3(0.0);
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
        bool pipe = vPart.x > 3.5;
        if (pipe) under = exp(2.4 * min(length(vPos) - planetRadius, 0.0));
        else if (vPart.x > 2.5) under *= mix(0.04, 1.0, smoothstep(-0.35, 0.1, length(vPos) - planetRadius));
        float px = length(fwidth(vPos));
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
            float fall = 1.0 / (1.0 + 0.5 * d * d + 0.12 * d * d * d * d) * (1.0 - smoothstep(8.0, 24.0, d));
            // Plates, rings of them round the opening, worn unevenly, with
            // dark seams (too fine to draw far off).
            float shade = vPart.x < 2.5 || pipe ? vPart.y : 0.8;
            vec3 e = normalize(cross(m.xyz, cross(east, m.xyz)));
            float turn = atan(dot(vPos, cross(m.xyz, e)), dot(vPos, e)) / 6.2831853 + 0.5;
            float seamFade = 1.0 - smoothstep(0.02, 0.08, px);
            if (vPart.x < 0.5) {
                float ring = floor(off / 0.55), n = floor(6.2831853 * ring * 0.55 / 0.9) + 3.0;
                vec2 g = vec2(off / 0.55, turn * n);
                float r = hash3(vec3(ring, floor(g.y), float(i) + 2.0));
                vec2 edge = (0.5 - abs(fract(g) - 0.5)) * vec2(0.55, 6.2831853 * off / n);
                shade = mix(0.35, 1.1, r) * mix(1.0, smoothstep(0.008, 0.03, min(edge.x, edge.y)), seamFade);
            } else if (vPart.x > 2.5 && !pipe) {
                float edge = (0.5 - abs(fract(turn * 12.0) - 0.5)) * 6.2831853 * off / 12.0;
                shade *= mix(1.0, smoothstep(0.004, 0.015, edge), seamFade);
            }
            if (pipe) {
                // Lengths of different shades, joined by flanges.
                float at = vPart.z / 0.62, part = floor(at), by = (0.5 - abs(fract(at) - 0.5)) * 0.62;
                shade *= mix(0.5, 1.3, hash3(vec3(part, vPart.y * 91.0, 4.0)));
                shade *= mix(1.0, by < 0.012 ? 0.15 : by < 0.035 ? 1.5 : 1.0, seamFade);
            }
            shade *= under * (0.55 + 0.9 * fogNoise(vPos * 3.1) * fogNoise(vPos * 13.0 + 7.0) * 2.0);
            col += tintOf(m.w) * mouthLight * 0.20 * fall * shade * (0.05 + max(dot(N, L / d), 0.0))
                 * (pipe ? vec3(1.0, 0.74, 0.54) : vec3(1.0));
            if (vPart.x > 2.5 && !pipe && off < 1.75) {
                // Lamps round its rim.
                float lamp = step(abs(fract(vPart.y / 6.2831853 * 24.0) - 0.5), 0.07) * step(abs(vPart.z - 1.17), max(0.035, 0.5 * px));
                col += mix(tintOf(m.w), vec3(1.0), 0.25) * lamp * 1.6 * mouthLight * under;
            }
        }
    }

    // Near the ship it's darker, as in the pipes.
    if (isSky < 0.5) col *= mix(0.22, 1.0, smoothstep(1.0, 9.0, dist));

    // A haze of light over each opening.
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
        col += tintOf(m.w) * mouthLight * 0.015 * lit / (dot(q, q) - max(mid, 0.0) * mid + 0.8) * smoothstep(0.0, 3.0, up);
    }

    col = volumetricFog(col, dir, dist);
    FRAGCOLOR = vec4(pow(clamp(col * intro, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}
