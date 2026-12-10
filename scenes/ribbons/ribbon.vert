// ribbons: bends a flat strip (UV0.x along it, 0 = head; UV0.y across) into
// one ribbon. Shared by the ribbon itself and its shadow (shadowPass = 1),
// which lies the same strip flat on the floor under it.
//
// The ribbon's centre line, at distance u behind its head:
//     y     = base.y + amp.x sin(phase.x - freq.x u) + amp.y sin(phase.y - freq.y u)
//     x     = base.x + amp.z sin(phase.z - freq.z u)
//     twist = base.z + amp.w sin(phase.w - freq.w u)
//     z     = u - lead
// The phases hold how far the head has travelled (worked out in Scene.qml in
// double precision and wrapped to 0..2pi), so the body follows the path the
// head took: a point on the ribbon stays put in the world while the head
// moves on, and the head bobs as it goes. Scene.qml's headAt() is the same
// maths for u = 0.

VARYING vec3 vPos;      // world position
VARYING vec3 vNormal;   // ribbon: band normal
VARYING vec2 vRib;      // x: across (-1..1 ribbon, -2..2 shadow), y: u
VARYING float vHeight;  // shadow: height of the band's lowest edge here

void MAIN()
{
    float u = UV0.x * ribbonLength;
    float v = UV0.y * 2.0 - 1.0;

    vec4 ph = phase - freq * u;
    vec4 s = sin(ph);
    vec4 c = cos(ph);
    float y  = base.y + amp.x * s.x + amp.y * s.y;
    float x  = base.x + amp.z * s.z;
    float tw = base.z + amp.w * s.w;
    float dy = -(amp.x * freq.x * c.x + amp.y * freq.y * c.y);
    float dx = -amp.z * freq.z * c.z;

    // Frame along the line: T forward, S level and sideways, U up; the band
    // runs along T and across (S turned by the twist).
    vec3 T = normalize(vec3(dx, dy, 1.0));
    vec3 S = normalize(vec3(T.z, 0.0, -T.x));
    vec3 U = cross(T, S);
    vec3 across = cos(tw) * S + sin(tw) * U;

    // Rounded head: the width grows from 0 over the first few widths.
    float hw = halfWidth * sqrt(clamp(u / (3.0 * halfWidth), 0.0, 1.0));
    vec3 C = vec3(x, y, u - lead);

    vec3 p;
    vec3 n;
    if (shadowPass > 0.5) {
        // Flat on the floor, wider (and softer) the higher the band is.
        float low = max(y - abs(across.y) * hw, 0.0);
        float spread = abs(dot(across, S)) * hw + shadowSoftness * (0.12 + 0.5 * low);
        p = vec3(C.x, 0.002, C.z) + S * v * 2.0 * spread;
        n = vec3(0.0, 1.0, 0.0);
        vHeight = low;
        vRib = vec2(v * 2.0, u);
    } else {
        p = C + across * v * hw;
        n = normalize(cross(across, T));
        vHeight = y;
        vRib = vec2(v, u);
    }

    vPos = p;
    vNormal = n;
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(p, 1.0);
}
