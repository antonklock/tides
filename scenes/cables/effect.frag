#version 440
// cables: a glow round the lights, and film grain, over the whole picture
// (the view and the cockpit), laid over it by Scene.qml as a layer effect.
//
// The glow: the picture blurred at several sizes (from its mipmaps), in
// linear light, so the lights spread far and the dim surfaces hardly at
// all, added back on. The picture keeps light past white (a half-float
// layer), so the brightest lights, the pulses, glow widest.
//
// The grain: new each frame,
// soft, a little clumped (two sizes of noise mixed), strongest in the
// midtones as on film, faint in the blacks so they still breathe, and
// colour only slightly (mostly in brightness).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;         // seconds
    float grain;        // strength
    float grainSize;    // a grain's size in pixels
    float grainColour;  // how much it differs between red, green and blue (0..1)
    float glow;         // the glow's strength (0: none)
    vec2 resolution;    // pixels
};
layout(binding = 1) uniform sampler2D source;

float hash(vec3 p)
{
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.x + p.y) * p.z);
}

// Smooth noise on the pixel grid (of grains), new each frame f.
float noise(vec2 p, float f)
{
    vec2 i = floor(p), u = fract(p);
    u = u * u * (3.0 - 2.0 * u);
    float a = hash(vec3(i, f)), b = hash(vec3(i + vec2(1.0, 0.0), f));
    float c = hash(vec3(i + vec2(0.0, 1.0), f)), d = hash(vec3(i + vec2(1.0, 1.0), f));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Grain, -1..1 (about), for frame f and channel k.
float grainAt(vec2 px, float f, float k)
{
    vec2 p = px / grainSize;
    float fine = noise(p, f + k * 17.0);
    float clump = noise(p * 0.43 + 5.1, f + k * 17.0 + 7.0);
    return (fine * 0.7 + clump * 0.3) * 2.0 - 1.0;
}

// The picture blurred over about 2^lod pixels, in linear light: four
// bilinear taps about the middle smooth the mip's blocks.
vec3 blurred(vec2 uv, float lod)
{
    vec2 t = exp2(lod) / resolution * 0.75;
    vec3 c = textureLod(source, uv + vec2(t.x, t.y), lod).rgb + textureLod(source, uv + vec2(-t.x, t.y), lod).rgb
           + textureLod(source, uv + vec2(t.x, -t.y), lod).rgb + textureLod(source, uv + vec2(-t.x, -t.y), lod).rgb;
    return pow(c * 0.25, vec3(2.2));
}

void main()
{
    vec4 src = texture(source, qt_TexCoord0);
    if (glow > 0.0) {
        vec3 b = blurred(qt_TexCoord0, 2.0) * 0.30 + blurred(qt_TexCoord0, 3.0) * 0.25
               + blurred(qt_TexCoord0, 4.0) * 0.20 + blurred(qt_TexCoord0, 5.0) * 0.15
               + blurred(qt_TexCoord0, 6.0) * 0.10;
        // Only what's properly lit glows: a faint veil would grey the blacks.
        float lit = max(b.r, max(b.g, b.b));
        b *= max(lit - 0.012, 0.0) / max(lit, 1e-5);
        vec3 lin = pow(max(src.rgb, 0.0), vec3(2.2)) + glow * b;
        // Light past white (the layer keeps it) burns out to white, as on
        // film: what's over spills into the other channels.
        float peak = max(lin.r, max(lin.g, lin.b));
        lin += 0.4 * max(peak - 1.0, 0.0);
        src.rgb = pow(min(lin, vec3(1.0)), vec3(1.0 / 2.2));
    }
    vec2 px = qt_TexCoord0 * resolution;
    float f = floor(time * 24.0);       // a new frame of grain 24 times a second

    float mono = grainAt(px, f, 0.0);
    vec3 g = vec3(mono) + grainColour * (vec3(grainAt(px, f, 1.0), grainAt(px, f, 2.0), grainAt(px, f, 3.0)) - mono);

    // Strongest in the midtones; a floor so the blacks still move.
    float luma = dot(src.rgb, vec3(0.299, 0.587, 0.114));
    float amount = grain * (0.05 + 0.9 * luma * (1.0 - luma) + 0.08 * sqrt(luma));
    vec3 col = max(src.rgb + g * amount, 0.0);
    fragColor = vec4(col, 1.0) * src.a * qt_Opacity;
}
