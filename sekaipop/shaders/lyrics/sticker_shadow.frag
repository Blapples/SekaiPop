#version 440
// The silhouette that the lifted shadow is made from.
//
// This exists because the shadow has to follow the sticker exactly - and "exactly" here means the
// same per-column wave the sticker's own shader applies: a held word does not just rise, it comes
// up under a crest that travels along it, so each column of the glyph is a different height at any
// given moment. A static copy of the text blurred underneath (which is what this used to be) kept
// its own flat shape while the letters rippled, and the two visibly disagreed during a held note.
//
// So: the same displacement, applied to the same soft mask, output as plain black alpha. The blur
// happens afterwards, on the QML side (MultiEffect), so this pass has no colour work at all.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 canvasSize;
    // The resting offset of the shadow, in px: the sticker sits on the wall and the light comes from
    // above-left, so even a flat word's shadow is a couple of pixels down and right. Only the extra
    // distance a lifted column gains is worked out below.
    vec2 shadowOffset;
    float glyphStart;
    float glyphWidth;
    float emphK;
    float emphProg;
    // A held word's whole-word lift in px (the crest rides on top of it), on the word's own
    // envelope: up as it starts, down whole on the marker's next strike (LyricsLine).
    float emphBase;
    float emphAdvance;
    // The float of an ordinary sung word (sticker.frag): the same weights, height, phase and fall.
    vec4 riseA;
    vec4 riseB;
    float riseN;
    float risePx;
    float riseProg;
    float riseDown;
    float riseLen;   // px the float's ramp is long (0 = 1.3 letters, the old default)
} u;
layout(binding = 1) uniform sampler2D source;

// Same shape as sticker.frag (see there for why: crest, steep leading edge, long tail, shallow
// trough behind it).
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

float risePick(float g) {
    if (g < 0.5) return u.riseA.x;
    if (g < 1.5) return u.riseA.y;
    if (g < 2.5) return u.riseA.z;
    if (g < 3.5) return u.riseA.w;
    if (g < 4.5) return u.riseB.x;
    if (g < 5.5) return u.riseB.y;
    if (g < 6.5) return u.riseB.z;
    return u.riseB.w;
}
// The same float as sticker.frag, in px for this column.
float riseAt(float col) {
    if (u.riseN < 0.5 || u.emphK > 0.0005 || u.riseDown <= 0.0005)
        return 0.0;
    float n = u.riseN;
    float gw = max(1.0, u.glyphWidth / n);
    float c = clamp(col / gw - 0.5, 0.0, n - 1.0);
    float i0 = floor(c);
    float w = mix(risePick(i0), risePick(min(n - 1.0, i0 + 1.0)), smoothstep(0.0, 1.0, c - i0));
    float front = clamp(u.riseProg, 0.0, 1.5) * (u.glyphWidth + 14.0);
    float len = max(6.0, u.riseLen > 0.0 ? u.riseLen : 1.3 * u.emphAdvance);
    float x = max(0.0, (front - col) / len);
    float z = 0.72;
    float wn = 6.0;
    float wd = wn * sqrt(1.0 - z * z);
    float st = (x <= 0.0) ? 0.0
        : 1.0 - exp(-z * wn * x) * (cos(wd * x) + z / sqrt(1.0 - z * z) * sin(wd * x));
    return u.risePx * w * st * u.riseDown;
}
const float EMPH_WAVE = 3.6;

void main() {
    // Two things move this shadow, and they are the two things that move the sticker.
    //
    // 1. The sheet's own wave. A held word does not rise as one piece: a crest travels along it, so
    //    each column sits at a different height, and what this pass reads must follow that column by
    //    column. Sampling the sheet where THIS column would be if the whole word were flat is what
    //    made the shadow look like a second sticker sliding underneath.
    // 2. The wall. The further a column stands off it, the further, the more sideways, and the
    //    fainter its shadow is - so the crest that has come up casts the palest part of the shadow
    //    and the flat stretch around it the most solid. That contrast IS the wave, read as depth.
    vec2 suv = uv;
    float liftPx = 0.0;
    if (u.emphK > 0.0005 || u.emphBase > 0.0005) {
        float crestFront = clamp(u.emphProg, 0.0, 1.5) * (u.glyphWidth + 14.0);
        float dxp = ((uv.x * u.canvasSize.x) - u.glyphStart) - crestFront;
        float prof = emphProfile(dxp, u.emphAdvance);
        float pastAdv = max(0.0, (crestFront - u.glyphWidth) / max(1.0, u.emphAdvance));
        float hump = min(smoothstep(0.0, 0.12, clamp(u.emphProg, 0.0, 1.5)),
                         1.0 - smoothstep(0.9, 2.6, pastAdv)) * u.emphK;
        liftPx = u.emphBase + u.emphK * EMPH_WAVE * prof * hump;
    }
    // A floated character (an ordinary sung word): its soft shadow does not rise with it, it stays
    // on the wall and spreads a little, fainter under the letters that are up.
    liftPx += 0.6 * riseAt((uv.x * u.canvasSize.x) - u.glyphStart);
    // The shadow keeps the sheet's shape and drops away from it: it is the silhouette seen from
    // below, so it is what the glyph looks like a little higher up the sheet. Sampling UP by the
    // lift is therefore the shadow moving DOWN by that much.
    // The resting offset, plus however much further this column has come off the wall.
    suv.y -= liftPx * 1.15 / u.canvasSize.y; suv.x -= liftPx * 0.10 / u.canvasSize.x;
    if (any(lessThan(suv, vec2(0.0))) || any(greaterThan(suv, vec2(1.0)))) {
        fragColor = vec4(0.0);
        return;
    }
    float a = textureLod(source, suv, 0.0).a;
    // A piece further off the wall throws a fainter shadow: light spreads with distance.
    a /= 1.0 + 0.55 * max(0.0, liftPx);
    fragColor = vec4(0.0, 0.0, 0.0, a) * u.qt_Opacity;
}
