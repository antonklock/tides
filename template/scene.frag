#version 440
// __NAME__: describe the scene here.
//
// Coordinates in main(): p has its origin at the screen centre, y up, and the
// screen height is 1 (so x runs about -aspect/2 .. aspect/2). `px` is one pixel
// in those units, handy for anti-aliased lines.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

// Shared uniforms (driven by the runner). Add your own after `seed` and
// declare a property with the same name in Scene.qml.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;       // seconds since start
    float intro;      // 0 -> 1 reveal
    float seed;       // random per launch, 0 - 1000
    vec2 resolution;  // pixels
};

const vec3 BLUE  = vec3(0x26, 0xBB, 0xD9) / 255.0;
const vec3 GREEN = vec3(0x29, 0xD3, 0x98) / 255.0;

float px;

vec3 grad(float t) { return mix(BLUE, GREEN, clamp(t, 0.0, 1.0)); }

// Anti-aliased line along a signed distance d, w = half width.
float stroke(float d, float w) { return smoothstep(w + px, w - px, abs(d)); }
float glow(float d, float k) { return exp(-abs(d) * k); }

void main() {
    px = 1.0 / resolution.y;
    float aspect = resolution.x / resolution.y;
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect, 0.5 - uv.y);

    // Placeholder: a breathing gradient circle.
    float r = 0.2 + 0.01 * sin(time * 1.5 + seed);
    float d = length(p) - r * intro;
    vec3 col = grad(uv.x) * (stroke(d, 1.2 * px) + 0.15 * glow(d, 80.0));

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
