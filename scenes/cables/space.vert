// cables: outside, in space (see Scene.qml's "space"). With isSky = 1 the
// grid mesh as a sphere round the ship, for the stars; otherwise the planet
// (its mesh has no shape of its own, only what each vertex is part of,
// UV1.x): its ground, the black blocks standing all over it, and at each
// of its pipes' openings a rim and a few blocks. In the model's own space,
// whose middle is the planet's.

VARYING vec3 vPos;      // model space
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING vec3 vPart;     // x: which part (as UV1.x); blocks: y its shade; pipes: y its shade, z how far along; rims: y round (radians), z the radius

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

// The way out at (x, y) units over the ground from the planet's top.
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

void MAIN()
{
    vec3 p, n;
    vPart = vec3(UV1.x, 0.0, 0.0);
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
        clear -= max(size.x, size.y) * 1.42 + 3.0;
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
        if (UV1.x > 3.5) {
            // A pipe: VERTEX how far along (0..1), and round it.
            float n_ = UV0.y;
            vec4 rnd = vec4(hash3(vec3(UV0, planetSeed + 12.1)), hash3(vec3(UV0, planetSeed + 13.7)),
                            hash3(vec3(UV0, planetSeed + 15.1)), hash3(vec3(UV0, planetSeed + 16.9)));
            float r = mix(0.016, 0.058, rnd.x * rnd.x);
            if (mod(n_, 6.0) < 0.5) r = mix(0.065, 0.1, rnd.y);
            float start = mix(5.5, 13.0, rnd.w), deep = mix(1.6, 3.8, rnd.z);
            float angle = (n_ + 0.5 * rnd.y) / UV1.y * 6.2831853;
            vec3 C = pipeAt(VERTEX.x, rnd, angle, start, deep, r, o, e, f);
            vec3 T = normalize(pipeAt(VERTEX.x + 0.004, rnd, angle, start, deep, r, o, e, f)
                             - pipeAt(VERTEX.x - 0.004, rnd, angle, start, deep, r, o, e, f));
            vec3 A = normalize(cross(T, cos(angle + 1.5707963) * e + sin(angle + 1.5707963) * f + 0.001 * o)), B = cross(T, A);
            n = cos(VERTEX.z) * A + sin(VERTEX.z) * B;
            p = C + n * r;
            vPart.y = mix(0.2, 0.95, rnd.z);
            vPart.z = (VERTEX.x < 0.35 ? VERTEX.x / 0.35 * (start - 2.3)
                                       : mix(start - 2.3, start + deep + 1.6, (VERTEX.x - 0.35) / 0.65)) + rnd.x * 9.0;
        } else if (UV1.x < 2.5) {
            // A block by an opening, set square to it.
            float r0 = hash3(vec3(UV0, planetSeed + 6.1)), r1 = hash3(vec3(UV0, planetSeed + 7.9));
            float r2 = hash3(vec3(UV0, planetSeed + 9.3));
            float t = (UV0.y + 0.6 * r0) / 18.0 * 6.2831853;
            vec3 X = cos(t) * e + sin(t) * f, Z = cross(X, o);
            bool rib = mod(UV0.y, 3.0) < 0.5;     // a duct running out from the rim
            float far = rib ? 2.6 : mix(1.9, 4.6, r1);
            vec3 size = rib ? vec3(1.2, 0.16 + 0.1 * r2, 0.09) : vec3(mix(0.1, 0.4, r2), mix(0.1, 0.7, r0 * r0), mix(0.08, 0.35, r1));
            p = o * (planetRadius - 0.1 + (size.y + 0.1) * VERTEX.y) + X * (far + size.x * VERTEX.x) + Z * size.z * VERTEX.z;
            n = X * NORMAL.x + o * NORMAL.y + Z * NORMAL.z;
            vPart.y = mix(0.25, 1.5, r2);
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
