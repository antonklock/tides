// cables: the pipe and chamber walls.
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
// Shading (a first go, to get the pipe look right): black steel lit by a
// light at the camera, grooved rings at panel joints, and energy stripes
// running along the pipe in recessed channels, with pulses flowing down
// them. Rims glow where a pipe opens into a chamber. Everything fades into
// the dark with distance.

VARYING vec3 vLocal;
VARYING vec3 vWorld;
VARYING vec3 vNormal;
VARYING vec2 vWall;

const vec3 BLUE  = vec3(0.149, 0.733, 0.851);   // #26BBD9
const vec3 GREEN = vec3(0.161, 0.827, 0.596);   // #29D398
const vec3 STEEL = vec3(0.010, 0.011, 0.014);  // near black

const float STRIPES = 6.0;       // round the pipe
const float RING_SPACING = 1.5;  // panel joints; divides Scene.qml's wrapLength
const float PULSE_SPACING = 8.0; // between pulses on a stripe; divides it too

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

// How far p on the sphere is from the rim of the hole arm cuts (in world
// units, roughly), large when the arm isn't there.
float rimDist(vec3 q, vec4 arm)
{
    if (arm.w < 0.5) return 100.0;
    float t = dot(q, arm.xyz);
    if (t <= 0.0) return 100.0;
    return abs(length(q - arm.xyz * t) - tubeRadius);
}

float hash11(float x)
{
    return fract(sin(x * 127.1 + 311.7) * 43758.5453);
}

// A thin line of half width w at distance d, its edge blurred by aa.
float line(float d, float w, float aa)
{
    return 1.0 - smoothstep(w - aa, w + aa, abs(d));
}

void MAIN()
{
    if (inJunction(vLocal, hubA, armA0, armA1, armA2, armA3, armA4, ownArmA)) discard;
    if (inJunction(vLocal, hubB, armB0, armB1, armB2, armB3, armB4, ownArmB)) discard;

    vec3 toCam = CAMERA_POSITION - vWorld;
    float dist = length(toCam);
    vec3 V = toCam / dist;
    vec3 N = normalize(vNormal);
    if (dot(N, V) < 0.0) N = -N;
    float ndv = max(dot(N, V), 0.0);

    // The light rides with the camera.
    float fall = 1.0 / (1.0 + 0.12 * dist * dist);
    float diffuse = ndv * fall;
    float spec = pow(ndv, 24.0) * fall;

    vec3 col = STEEL * (0.12 + 1.5 * diffuse) + vec3(0.35, 0.40, 0.48) * 0.04 * spec;
    vec3 glow = vec3(0.0);

    if (isHub < 0.5) {
        float s = vWall.x;
        float around = vWall.y * STRIPES;
        // World units per unit of s and of `around`, for anti-aliasing.
        float circ = 6.2831853 * tubeRadius / STRIPES;
        float aaS = max(fwidth(s), 0.002);
        float aaA = max(fwidth(around) * circ, 0.002);

        // Panel joints: a dark groove with a lit lip on the far side.
        float rs = (fract(s / RING_SPACING) - 0.5) * RING_SPACING;
        float groove = line(rs, 0.03, aaS);
        float lip = line(rs - 0.06, 0.02, aaS);
        col *= 1.0 - 0.75 * groove;
        col += STEEL * 2.0 * lip * diffuse;

        // Stripes: a recessed channel and a glowing line down it.
        float id = floor(around);
        float ac = (fract(around) - 0.5) * circ;
        float channel = line(ac, 0.05, aaA);
        col *= 1.0 - 0.55 * channel;
        float core = line(ac, 0.012, aaA);
        float halo = exp(-ac * ac * 1400.0);

        // Pulses flow forward along each stripe: a bright head, a fading
        // tail behind it.
        float ph = fract((s - flow) / PULSE_SPACING + hash11(id));
        float pulse = pow(ph, 6.0) * smoothstep(1.0, 0.97, ph);
        vec3 tint = mix(BLUE, GREEN, hash11(id + 7.0));
        glow += tint * (core * (0.35 + 2.2 * pulse) + halo * (0.08 + 0.7 * pulse));
    }

    // Glowing rims where a pipe meets a chamber, on both sides of the seam.
    float rim = 100.0;
    if (isHub > 0.5) {
        vec3 q = vLocal - hubA.xyz;
        rim = min(rim, rimDist(q, armA0));
        rim = min(rim, rimDist(q, armA1));
        rim = min(rim, rimDist(q, armA2));
        rim = min(rim, rimDist(q, armA3));
        rim = min(rim, rimDist(q, armA4));
    } else {
        if (hubA.w > 0.5) rim = min(rim, abs(length(vLocal - hubA.xyz) - hubRadius));
        if (hubB.w > 0.5) rim = min(rim, abs(length(vLocal - hubB.xyz) - hubRadius));
    }
    glow += mix(BLUE, GREEN, 0.5) * (exp(-rim * 30.0) * 1.2 + exp(-rim * 6.0) * 0.12);

    // Into the dark: the glow carries a little farther than the walls.
    col *= exp(-dist * fogDensity);
    glow *= exp(-dist * fogDensity * 0.7);
    col = (col + glow) * intro;

    // Tonemapping is off in Scene.qml: encode for the screen here.
    FRAGCOLOR = vec4(pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}
