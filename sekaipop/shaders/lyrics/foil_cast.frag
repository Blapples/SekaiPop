#version 440
// The coloured light a lifted sticker throws onto the wallpaper.
//
// This is a SEPARATE pass, blurred afterwards by the same MultiEffect gaussian the black drop
// shadow uses - that is the whole point of it. It used to be computed inside sticker.frag as a
// hand-written sum of texture taps, and no number of taps makes that a gaussian: a sum of taps is
// a set of stamps, and what landed on the paper read as several copies of the letter offset from
// each other. Sixteen taps on a golden spiral made it look fuzzier, not smoother.
//
// So this pass only draws the SILHOUETTE, in the film's colour, lifted exactly the way the sticker
// lifts (same per-column crest, so the patch answers the wave). The QML side blurs it and blends it
// under the letters - the same two-step the shadow takes, so the two materials cannot drift apart.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 canvasSize;
    float glyphStart;
    float glyphWidth;
    float emphK;
    float emphProg;
    // A held word's whole-word lift in px (the crest rides on top of it), on the word's own
    // envelope: up as it starts, down whole on the marker's next strike (LyricsLine).
    float emphBase;
    float emphAdvance;
    vec4 litColor;
} u;
layout(binding = 1) uniform sampler2D source;

float alphaAt(vec2 p) {
    if (any(lessThan(p, vec2(0.0))) || any(greaterThan(p, vec2(1.0))))
        return 0.0;
    return textureLod(source, p, 0.0).a;
}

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

// Identical to sticker.frag: crest, steep leading edge, long tail, shallow trough behind it.
float emphProfile(float d, float adv) {
    float sigF = max(3.6, adv * 0.36);
    float sigT = max(5.4, adv * 0.95);
    float sp = (d > 0.0) ? sigF : sigT;
    float crest = exp(-(d * d) / (2.0 * sp * sp));
    float d2 = d + adv * 1.80;
    float s2 = max(4.8, adv * 0.72);
    float trough = exp(-(d2 * d2) / (2.0 * s2 * s2));
    return crest - 0.40 * trough;
}

const float EMPH_WAVE = 3.6;

void main() {
    vec2 suv = uv;
    float liftPx = 0.0;
    float slope = 0.0;
    if (u.emphK > 0.0005 || u.emphBase > 0.0005) {
        float crestFront = clamp(u.emphProg, 0.0, 1.5) * (u.glyphWidth + 14.0);
        float dxp = ((uv.x * u.canvasSize.x) - u.glyphStart) - crestFront;
        float prof = emphProfile(dxp, u.emphAdvance);
        float dProf = (emphProfile(dxp + 1.5, u.emphAdvance)
                     - emphProfile(dxp - 1.5, u.emphAdvance)) / 3.0;
        float pastAdv = max(0.0, (crestFront - u.glyphWidth) / max(1.0, u.emphAdvance));
        float hump = min(smoothstep(0.0, 0.12, clamp(u.emphProg, 0.0, 1.5)),
                         1.0 - smoothstep(0.9, 2.6, pastAdv)) * u.emphK;
        liftPx = u.emphBase + u.emphK * EMPH_WAVE * prof * hump;
        slope = clamp(dProf * u.emphAdvance * 0.33, -1.0, 1.0) * hump;
        suv.y += liftPx / u.canvasSize.y;
    }
    float a = alphaAt(suv);
    // Only the part that actually came off the paper throws anything: a flat word is lying on it.
    // The whole held word throws a soft coloured bounce - that glow is what tells a long note from
    // the words around it - and the crest, turned up into the light, throws the most. The base
    // counts for part of it only; counting all of it made a flat cloud, counting none of it left
    // a held word looking like any other.
    float riseK = clamp(0.45 * min(1.0, u.emphBase / 2.0) + (liftPx - u.emphBase) / 2.4, 0.0, 1.0);
    a *= riseK;
    if (a <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }
    // The film's colour turns with the crest's own slope, exactly as it does inside the letters.
    vec3 cc = hsv2rgb(vec3(fract(rgb2hsv(u.litColor.rgb).x + slope * 0.22),
                           chromaK(u.litColor) * 0.62, 0.98));
    // Premultiplied: Qt Quick composites in premultiplied alpha, and a custom shader that returns
    // full-brightness RGB next to a small alpha draws a white halo (that bug has been here before).
    fragColor = vec4(cc * a, a) * u.qt_Opacity;
}
