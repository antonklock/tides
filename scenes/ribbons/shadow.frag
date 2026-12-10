// ribbons: the soft shadow on the floor under a ribbon (ribbon.vert lays it
// flat with shadowPass = 1). Dark and tight where the band nearly touches
// the floor, fading out as it rises; it fades with distance like the rest.

VARYING vec3 vPos;
VARYING vec3 vNormal;
VARYING vec2 vRib;
VARYING float vHeight;

void MAIN()
{
    float across = exp(-vRib.x * vRib.x * 2.2);
    float height = exp(-vHeight * shadowFalloff);
    float head = smoothstep(0.0, 6.0 * halfWidth, vRib.y);

    float d = max(length(vPos - CAMERA_POSITION) - fogStart, 0.0) / fogRange;
    float fog = exp(-d * d);

    float a = shadowStrength * across * height * head * fog;
    // Premultiplied: a grey that darkens the white floor by a.
    FRAGCOLOR = vec4(vec3(shadowTint * a), a);
}
