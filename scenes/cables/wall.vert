// cables: bends the grid mesh (UV0.x along, UV0.y round) into a pipe
// segment, or with isHub = 1 into a junction's sphere. All in the model's
// own space: a pipe's starts at its first node, a junction's at its centre.
//
// A pipe's centre line, at distance s along it (Scene.qml's segPoint):
//     s < leadA:              straight from the start, heading d0
//     s > tubeLen - leadB:    straight into endPos, heading d1
//     otherwise:              the Bezier b0..b3
// The ring round it is square to the line, its frame set by refUp (kept at
// right angles to the line), so the wall pattern turns smoothly with the
// pipe and carries on into the next one.

VARYING vec3 vLocal;    // model space, for the junction tests
VARYING vec3 vWorld;    // world space, for lighting and fog
VARYING vec3 vNormal;   // into the pipe (or chamber)
VARYING vec2 vWall;     // x: distance along the path, wrapped; y: round, 0..1
VARYING vec3 vAlong;    // the wall's direction along x
VARYING vec3 vRound;    // and round (y increasing)

vec3 bez(float t)
{
    float m = 1.0 - t;
    return m * m * m * b0 + 3.0 * m * m * t * b1 + 3.0 * m * t * t * b2 + t * t * t * b3;
}

vec3 bezD(float t)
{
    float m = 1.0 - t;
    return 3.0 * m * m * (b1 - b0) + 6.0 * m * t * (b2 - b1) + 3.0 * t * t * (b3 - b2);
}

void MAIN()
{
    float a = UV0.y * 6.2831853;
    vec3 p;
    vec3 n;
    if (isHub > 0.5) {
        float th = UV0.x * 3.14159265;
        vec3 r = vec3(sin(th) * cos(a), cos(th), sin(th) * sin(a));
        p = hubRadius * r;
        n = -r;
        // On the sphere: x is distance from pole to pole.
        vWall = vec2(UV0.x * 3.14159265 * hubRadius, UV0.y);
        vAlong = vec3(cos(th) * cos(a), -sin(th), cos(th) * sin(a));
        vRound = vec3(-sin(a), 0.0, cos(a));
    } else {
        float s = UV0.x * tubeLen;
        vec3 C;
        vec3 T;
        if (s < leadA) {
            C = d0 * s;
            T = d0;
        } else if (s > tubeLen - leadB) {
            C = endPos - d1 * (tubeLen - s);
            T = d1;
        } else {
            float t = clamp((s - leadA) / bezLen, 0.0, 1.0);
            C = bez(t);
            T = normalize(bezD(t));
        }
        vec3 N = normalize(refUp - dot(refUp, T) * T);
        vec3 B = cross(T, N);
        vec3 r = cos(a) * N + sin(a) * B;
        p = C + tubeRadius * r;
        n = -r;
        vWall = vec2(s + sOffset, UV0.y);
        vAlong = T;
        vRound = -sin(a) * N + cos(a) * B;
    }

    vLocal = p;
    vWorld = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
    vNormal = n;
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(p, 1.0);
}
