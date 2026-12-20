#version 440
// The coloured light the three interlude beads throw while they charge and collapse.
//
// Same two-step as the glyphs' foil (SmoothLyricsWord's foilCast): this pass only writes the
// SILHOUETTE in the theme's film colour, and QML puts a real gaussian over it afterwards. That is
// the only way the patch and the black drop shadow end up with the same softness - a hand-summed
// blur inside a shader reads as several offset stamps, which is the exact bug documented next door.
//
// Unlike the glyph version there is no travelling crest here: the beads do not rise and fall per
// column, the whole group swells and collapses as one. So the colour only has a slow drift, and the
// patch is simply the bead's own outline.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float seed;
    vec4 accentA;
    vec4 accentB;
} u;
layout(binding = 1) uniform sampler2D source;

vec3 rgb2hsv(vec3 c) {
    vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
    vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
vec3 hsv2rgb(vec3 c) {
    vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

// A palette with no chroma (the Monochrome theme, or a black-and-white cover's mono palette) has
// no hue to paint with: rgb2hsv() reports hue 0 for a grey, and hue 0 is red. Every layer below
// that builds its colour from an accent's hue has to switch that hue off when the accent has no
// saturation to begin with - otherwise a grey palette silently paints itself orange-red.
float chromaK(vec4 c) { return smoothstep(0.03, 0.10, rgb2hsv(c.rgb).y); }
void main() {
    float a = texture(source, uv).a;
    if (a <= 0.002) {
        fragColor = vec4(0.0);
        return;
    }
    // The hue walks slowly between the theme's two accents, each bead starting at its own point on
    // that arc - the same film the words and the marker wear.
    float hA = rgb2hsv(u.accentA.rgb).x;
    float hB = rgb2hsv(u.accentB.rgb).x;
    float dh = hB - hA;
    if (dh > 0.5) dh -= 1.0;
    else if (dh < -0.5) dh += 1.0;
    if (abs(dh) < 0.02) dh = 0.08;
    float walk = 0.5 + 0.5 * sin(u.time * 0.35 + u.seed * 6.28318);
    float hue = fract(hA + dh * walk);
    // Saturated but not neon: this is light bouncing off paper, not a light source.
    float aK = max(chromaK(u.accentA), chromaK(u.accentB));
    vec3 cc = hsv2rgb(vec3(hue, aK * 0.58, 1.0));
    // Premultiplied throughout this project.
    fragColor = vec4(cc * a, a) * u.qt_Opacity;
}
