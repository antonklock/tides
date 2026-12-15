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

const vec3 BLUE  = vec3(0.149, 0.733, 0.851);   // #26BBD9
const vec3 GREEN = vec3(0.161, 0.827, 0.596);   // #29D398
const float PULSE_SPACING = 8.0;                 // divides Scene.qml's wrapLength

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

float hash11(float x)
{
    return fract(sin(x * 127.1 + 311.7) * 43758.5453);
}

void MAIN()
{
    if (vS < 0.0 || vS > tubeLen) discard;
    if (inJunction(vLocal, hubA, armA0, armA1, armA2, armA3, armA4, ownArmA)) discard;
    if (inJunction(vLocal, hubB, armB0, armB1, armB2, armB3, armB4, ownArmB)) discard;

    vec3 toCam = CAMERA_POSITION - vWorld;
    float dist = length(toCam);
    vec3 V = toCam / dist;
    vec3 N = normalize(vNormal);
    if (dot(N, V) < 0.0) N = -N;
    float ndv = max(dot(N, V), 0.0);
    float fall = 1.0 / (1.0 + 0.12 * dist * dist);

    vec3 col;
    vec3 glow = vec3(0.0);
    if (vLayer > 2.5 && vLayer < 3.5) {
        // A light cable: which of the six it is, from where it is round.
        float id = floor(vTone * 6.0);
        float ph = fract((vFlowS - flow) / PULSE_SPACING + hash11(id));
        float pulse = pow(ph, 6.0) * smoothstep(1.0, 0.97, ph);
        vec3 tint = mix(BLUE, GREEN, hash11(id + 7.0));
        col = vec3(0.0);
        glow = tint * (0.3 + 0.7 * ndv) * (0.45 + 2.2 * pulse);
    } else if (vLayer > 3.5) {
        // A building: dark metal, darker low down among the pipes, with
        // rows of windows up its sides, some of them lit.
        vec3 metal = mix(vec3(0.005, 0.0055, 0.007), vec3(0.017, 0.018, 0.022), vTone);
        float ao = mix(0.2, 1.0, smoothstep(0.1, 0.45, vHeight));
        col = metal * (0.06 + 1.8 * ndv * fall) * ao
            + vec3(0.50, 0.58, 0.68) * 0.18 * pow(ndv, 30.0) * fall * ao;

        if (vBox.z > 0.5) {
            // A mast: a light blinking at its tip.
            float ph = fract(flow * 11.0 / 96.0 + vBox.z);   // ~0.8 Hz, whole in the wrap
            float blink = smoothstep(0.0, 0.04, ph) * smoothstep(0.22, 0.1, ph);
            float tip = smoothstep(vBox.x - 0.02, vBox.x - 0.012, vHeight);
            glow = vec3(1.0, 0.22, 0.1) * (0.1 + 2.0 * blink) * tip;
        } else if (vFace.z < 0.5) {
            // Windows: a grid of floors and bays, from just off the ground
            // to just under the roof. Far off, their average.
            vec2 g = vec2(vFace.x / 0.02, vFace.y / 0.025);
            vec2 cell = floor(g), fr = fract(g);
            float pane = step(0.28, fr.x) * step(fr.x, 0.72) * step(0.3, fr.y) * step(fr.y, 0.72);
            float r = hash3(vec3(cell, vBox.y * 731.0));
            float lit = step(r, 0.32);
            float px = max(fwidth(g.x), fwidth(g.y));
            float near = 1.0 - smoothstep(0.35, 0.9, px);
            float on = mix(0.32 * 0.2, pane * lit, near)
                     * step(0.06, vFace.y) * step(vFace.y, vBox.x - 0.02);
            vec3 warm = vec3(1.0, 0.72, 0.42), cool = mix(BLUE, GREEN, 0.4);
            vec3 tint = mix(warm, cool, step(0.5, fract(vBox.y * 7.0 + r * 3.0)));
            glow = tint * on * (0.35 + 0.65 * fract(r * 13.7));
        }
    } else {
        vec3 metal = mix(vec3(0.004, 0.0045, 0.006), vec3(0.020, 0.022, 0.027), vTone);
        // Low down, among the other pipes, is shut in and dark; the tops
        // of the pipes higher up catch the light.
        float ao = mix(0.12, 1.0, smoothstep(0.0, 0.42, vHeight));
        col = metal * (0.05 + 1.9 * ndv * fall) * ao
            + vec3(0.50, 0.58, 0.68) * 0.22 * pow(ndv, 40.0) * fall * ao;
    }

    col *= exp(-dist * fogDensity);
    glow *= exp(-dist * fogDensity * 0.7);
    col = (col + glow) * intro;
    FRAGCOLOR = vec4(pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}
