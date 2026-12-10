// ribbons: polished coloured metal. Metal has no diffuse colour of its own:
// all it shows is the room reflected, tinted by its colour face on and going
// white at grazing angles (Schlick fresnel). The room is env() below, a white
// photo studio worked out from the reflected direction: bright floor and
// horizon, a darker ceiling so the tops of the bands read deep, and three
// softboxes for the highlights. Far away it fades into the white like the
// rest of the room.

VARYING vec3 vPos;
VARYING vec3 vNormal;
VARYING vec2 vRib;
VARYING float vHeight;

vec3 toLinear(vec3 c) { return pow(c, vec3(2.2)); }

// A soft rectangle in (azimuth, elevation), edges blurred by roughness.
float softbox(float az, float el, vec4 box, float blur)
{
    vec2 d = abs(vec2(az, el) - box.xy) - box.zw;
    return 1.0 - smoothstep(-blur, blur, max(d.x, d.y));
}

vec3 env(vec3 r)
{
    float blur = 0.015 + 0.25 * roughness;
    float el = asin(clamp(r.y, -1.0, 1.0));
    float az = atan(r.x, -r.z);            // 0 = straight ahead, + = right

    // The floor (looking down) is white, brightest at the horizon; above
    // it the walls drop off quickly to grey and the ceiling to dark. That
    // sharp step is what makes the bands read as polished metal.
    float room = mix(floorLevel, 1.0, smoothstep(-0.5, 0.0, el));
    room = mix(room, wallLevel, smoothstep(0.02, 0.10 + blur, el));
    room = mix(room, ceilingLevel, smoothstep(0.4, 1.3, el));

    // A long panel overhead and two tall strips at the sides.
    float light = softbox(az, el, vec4(0.0, 1.05, 1.4, 0.10), blur)
                + softbox(az, el, vec4(-1.2, 0.45, 0.06, 0.32), blur)
                + softbox(az, el, vec4(1.4, 0.40, 0.08, 0.30), blur);
    return vec3(room + softboxLevel * light);
}

void MAIN()
{
    vec3 V = normalize(CAMERA_POSITION - vPos);
    vec3 N = normalize(vNormal);
    if (dot(N, V) < 0.0) N = -N;          // two-sided band

    vec3 f0 = toLinear(color);
    float ndv = clamp(dot(N, V), 0.0, 1.0);
    // Schlick, kept below white at grazing angles so far-off ribbons, seen
    // nearly edge on, keep their colour.
    vec3 F = f0 + (1.0 - f0) * edgeWhite * pow(1.0 - ndv, 5.0);

    vec3 col = F * env(reflect(-V, N));

    // Push the colour away from grey: the white and grey room it reflects
    // washes the tint out, most of all at grazing angles.
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = max(mix(vec3(luma), col, saturation), 0.0);

    // Into the white with distance.
    float d = max(length(vPos - CAMERA_POSITION) - fogStart, 0.0) / fogRange;
    col = mix(col, vec3(1.0), 1.0 - exp(-d * d));

    // Tonemapping is off in Scene.qml, so the output is taken as is: encode
    // it for the screen here.
    FRAGCOLOR = vec4(pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2)), 1.0);
}
