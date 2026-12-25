#version 440
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 canvasSize;
    vec2 shadowOffset;
    float outlineRadius;
    float progress;
    float glyphStart;
    float glyphWidth;
    vec4 baseColor;
    vec4 litColor;
    vec4 borderColor;
    float holo;
    float holoTime;
    float holoOffset;
    float holoWidth;
    float holoProgress;
    // 0 hides the word behind a soft left-to-right front, 1 leaves it fully visible.
    float reveal;
    float revealCount;
    vec4 holoA;
    vec4 holoB;
    float holoSeed;
    float holoEnergy;
    // The lifted shadow's own amount: it settles slower than the foil, so it does not blink on with
    // the paint.
    float shadowLift;
    // A held word: how much of its lift is in force (0..1), and one glyph's advance in texture
    // pixels - how wide the bulge is.
    float emphK;
    float emphAdvance;
    // The crest's own phase, NOT clamped to 1: the wave keeps travelling past the end of the word so
    // it exits at the speed it arrived at, instead of stopping there and being switched off.
    float emphProg;
    // A held word's whole-word lift in px (the crest rides on top of it), on the word's own
    // envelope: up as it starts, down whole on the marker's next strike (LyricsLine).
    float emphBase;
    // Every other sung word: how high each of its characters may float (0..1 weights by sung
    // length, up to 8 groups, riseN in use; 0 = off), the full height in px, where the float has
    // got to (riseProg, the colour's phase, allowed past 1 so the last letter finishes rising), and
    // the whole word's share while it falls (riseDown).
    vec4 riseA;
    vec4 riseB;
    float riseN;
    float risePx;
    float riseProg;
    float riseDown;
    float riseLen;   // px the float's ramp is long (0 = 1.3 letters, the old default)
} u;
// A held word rides up a couple of pixels and a crest travels through it as the voice goes by.
// More than this tears the type apart; less does not read at all - at 38 px a one-pixel bulge is
// nothing, which is exactly how invisible the first try was (it also moved the ink and its own
// shadow together, so raising the letter looked like nothing happening at all).
// The whole-word lift is no longer a constant here: it is emphBase, worked out with the word's
// envelope in LyricsLine and as tall as the float of an ordinary word at its highest, so a held
// note never ends up sitting lower than its neighbours once its crest has gone by.
const float EMPH_WAVE = 3.6;     // px the crest adds on top of that
// The shape the wave gives the sheet, as a function of the distance from the crest (px, positive =
// ahead of it). One letter is up at a time; the leading edge is steep and the tail long (the peel
// front); and BEHIND the crest the sheet does not just go flat - it swings past level into a shallow
// trough before settling, which is what a pulled elastic sheet actually does. Without that trough
// the wave reads as a bump sliding along; with it, the surface reads as springing back.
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
layout(binding = 1) uniform sampler2D source;
float alphaAt(vec2 p) {
    if (any(lessThan(p, vec2(0))) || any(greaterThan(p, vec2(1)))) return 0.0;
    // Explicit level 0: with the mip chain switched on for the lifted shadow, an auto-LOD sample
    // here averaged the pad into the glyph and drew a faint box around every word.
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
// The same mask, blurred. Level 1.5 spreads the silhouette over a couple of pixels, and that
// spread is the only cheap way to know where an edge is: level 0 is a hard mask with no falloff
// to measure. Everything about the sticker's surface below is built on this.
float softAt(vec2 p) {
    if (any(lessThan(p, vec2(0.0))) || any(greaterThan(p, vec2(1.0)))) return 0.0;
    // Level 1.0, not 1.5: a CJK stroke is only three or four pixels wide here, and a blur two
    // pixels either side covers the whole of it - the edge treatment then reads as the type going
    // soft, which on a flat sticker is the one thing it must not do.
    return textureLod(source, p, 1.0).a;
}

// Value noise and a small fBm. Holo foil is read through the fact that its bands are NEVER
// straight - they wander. Two or three octaves of this is what turns a gradient into a surface.
float hash21(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 19.19);
    return fract(p.x * p.y);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm3(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p *= 2.03;
        a *= 0.5;
    }
    return v;
}
void main() {
    // ---- the lift of a held word ----
    // Nothing is added to the silhouette (adding to it is what turned the type soft before): the
    // whole sticker - ink, outline and shadow together - is READ a pixel or two off its place,
    // column by column, on a crest that rides the paint front. The wave and the wipe are the same
    // motion: the letter the voice has just reached is the letter that is up. A ripple running the
    // whole word at once read as the sticker flapping, not as one being peeled up.
    vec2 suv = uv;
    float emphSlope = 0.0;   // -1 .. 1: which flank of the crest this pixel is on, and how hard
    float emphHump = 0.0;    // 0 .. 1: how much of the crest is showing at all
    float emphBump = 0.0;    // 0 .. 1: this pixel's place on the crest (1 at its top)
    float emphFront = 0.0;   // where the crest is, in px along the glyph (the paint front)
    if (u.emphK > 0.0005 || u.emphBase > 0.0005) {
        // Where the sung colour has just got to, in pixels along the glyph (the same `front` the
        // wipe below uses, so the two cannot drift apart).
        float wipeFront = u.progress * (u.glyphWidth + 14.0);      // the colour sweep: 0..1 only
        emphFront = wipeFront;
        // The crest rides the same speed but is NOT clamped at the word's end: emphProg keeps going so
        // the wave leaves the word instead of parking on the last letter.
        float crestFront = clamp(u.emphProg, 0.0, 1.5) * (u.glyphWidth + 14.0);
        float dxp = ((uv.x * u.canvasSize.x) - u.glyphStart) - crestFront;
        // The shape is emphProfile: crest, steep leading edge, long tail, and a shallow trough
        // behind it (see the function). The slope is taken off that same profile by reading it a
        // pixel and a half either side, so the shading and the foil's colour can never disagree
        // with the shape they are drawn on.
        float prof = emphProfile(dxp, u.emphAdvance);
        float dProf = (emphProfile(dxp + 1.5, u.emphAdvance)
                     - emphProfile(dxp - 1.5, u.emphAdvance)) / 3.0;
        emphBump = clamp(prof, 0.0, 1.0);
        // Amplitude: full while the crest is over the word, and let go over the last ~1.2 advances
        // AFTER it has left the right edge. Measured in ADVANCES, not in percent of the word: a
        // percentage made the tail 2.5x faster than the wave itself, which is the "it suddenly speeds
        // up and finishes" that a listener hears as a cut. It also had the crest parked on the last
        // letter while it faded - the wave evaporated instead of sweeping out.
        float pastAdv = max(0.0, (crestFront - u.glyphWidth) / max(1.0, u.emphAdvance));
        emphHump = min(smoothstep(0.0, 0.12, clamp(u.emphProg, 0.0, 1.5)),
                       1.0 - smoothstep(0.9, 2.6, pastAdv)) * u.emphK;
        emphSlope = clamp(dProf * u.emphAdvance * 0.33, -1.0, 1.0) * emphHump;
        suv.y += (u.emphBase + u.emphK * EMPH_WAVE * prof * emphHump) / u.canvasSize.y;
    }
    float riseUp = 0.0;    // px this column has floated (an ordinary sung word)
    if (u.riseN > 0.5 && u.emphK <= 0.0005 && u.riseDown > 0.0005) {
        float n = u.riseN;
        float col = (uv.x * u.canvasSize.x) - u.glyphStart;
        // how high this column may go: the weights eased from one character's middle to the next,
        // so a long syllable stands a little taller than its neighbours without a step between them
        float gw = max(1.0, u.glyphWidth / n);
        float c = clamp(col / gw - 0.5, 0.0, n - 1.0);
        float i0 = floor(c);
        float w = mix(risePick(i0), risePick(min(n - 1.0, i0 + 1.0)), smoothstep(0.0, 1.0, c - i0));
        // how far up it is: a ramp just behind the colour's front, about a character and a third
        // long, on a gently overshooting curve. The front moves at the syllables' own speed, so a
        // long note rises slowly and a quick one at once - with no character starting on a frame
        // of its own.
        float front = clamp(u.riseProg, 0.0, 1.5) * (u.glyphWidth + 14.0);
        float len = max(6.0, u.riseLen > 0.0 ? u.riseLen : 1.3 * u.emphAdvance);
        float x = max(0.0, (front - col) / len);
        float z = 0.72;
        float wn = 6.0;
        float wd = wn * sqrt(1.0 - z * z);
        float st = (x <= 0.0) ? 0.0
            : 1.0 - exp(-z * wn * x) * (cos(wd * x) + z / sqrt(1.0 - z * z) * sin(wd * x));
        riseUp = u.risePx * w * st * u.riseDown;
        suv.y += riseUp / u.canvasSize.y;
    }
    float ink = alphaAt(suv);
    float border = ink;
    // How far this pixel's piece of sticker stands off the wall, in px: 0 for a flat word, a few px
    // for a held one while the crest passes. Everything about the shadow answers to this - a piece
    // further off the wall throws its shadow further away, softer and fainter, and the wave shows
    // up in the shadow's own outline instead of the shadow sitting there like a decal.
    float upPx = u.emphBase + u.emphK * EMPH_WAVE * emphBump * emphHump;
    // A floated character leaves its shadow on the wall: the shadow does not come up with it but
    // stays where it was and drifts a little further down and right, so the gap opening between
    // letter and shadow is what reads as the letter coming off the wall (1.3 down cancels the
    // float and adds a third of it; the held lift above keeps its own rule).
    vec2 shift = (u.shadowOffset + vec2(0.40, 0.60) * upPx + vec2(0.35, 1.30) * riseUp) / u.canvasSize;
    float shadow = alphaAt(suv - shift);
    // The WIDE lifted shadow is not here at all: it is a MultiEffect gaussian on its own layer
    // (SmoothLyricsWord.qml), because the only soft read available in this shader is mip level 1,
    // which is two pixels wide - taps far apart land on steps and the falloff comes out blotchy,
    // and adding taps until it smooths out costs hundreds of texture fetches per pixel. What stays
    // here is the flat contact shadow above (`shadow`), plus the outline ring.
    // Circular dilation; keep the original modest outline and hard shadow.
    for (int i = 0; i < 16; i++) {
        float angle = float(i) * 0.3926990817;
        vec2 ring = vec2(cos(angle), sin(angle)) * u.outlineRadius / u.canvasSize;
        border = max(border, alphaAt(suv + ring));
        shadow = max(shadow, alphaAt(suv - shift + ring * 0.7));
    }
    // The sticker's own hard shadow is handed over to the soft one while the line is lifted: two
    // shadows of different depth never blend into each other, they just look stacked. This has to
    // happen AFTER the dilation above - before it, the loop's max() simply put the hard shadow back.
    // The complement of the QML side's curve (SmoothLyricsWord.qml, the shadow layers' opacity),
    // which is sqrt(smoothstep(lift)), not sqrt(lift): the
    // smoothstep is what gives the ramp a shoulder at both ends (see SmoothLyricsWord.qml). These
    // two expressions must stay equal or the soft and crisp shadows stop summing to one and the
    // total visibly dips in the middle of the hand-over.
    //
    // 2026-12-20: the complement of the TIGHT layer as it is actually drawn. Its alpha is 1.55 and
    // Qt clamps an item's opacity to 1, so it is min(1, 1.55 * sqrt(smoothstep(lift))) - full from
    // about 0.42 of the lift on. The complement of the unclamped curve left the hard shadow at a
    // third of its strength under a soft core that was already at full: two shadows stacked through
    // the middle of every hand-over. 1.55 must match the tight layer's alpha in SmoothLyricsWord.
    float liftX = clamp(u.shadowLift, 0.0, 1.0);
    shadow *= (1.0 - min(1.0, 1.55 * sqrt(liftX * liftX * (3.0 - 2.0 * liftX))));
    // ---- the surface ----
    // Dials, each independent; 0.0 turns one off.
    const float GRAIN = 0.0;        // keep the printed face clean; no static speckle
    const float RING_GRAIN = 0.0;   // and no speckle on the outlined edge either
    const float EMBOSS = 0.30;      // how hard the strokes' own edges take the light
    // A real sticker is not a vector shape lying on the wallpaper: it is ink printed on a film,
    // and the ink sits a hair above it. Two things read as that, and neither draws an edge of its
    // own - the surface is never perfectly even, and a stroke's edge towards the light catches a
    // little of it while the far edge falls into its own shade. Nothing is added to the silhouette,
    // so the letters gain thickness without gaining a second outline.
    float inkSoft = softAt(suv);
    // A band along the stroke's edge, raised to a power so it stays an edge accent instead of
    // spreading across the stroke and taking the crispness with it.
    float inkBand = 4.0 * inkSoft * (1.0 - inkSoft);
    float inkEdge = inkBand * inkBand * 1.6 + inkBand * 0.35;
    // Which way that edge turns: a central difference of the blurred mask, two taps each way. The
    // mask rises going inward, so the outward normal is the negative of its gradient. The step
    // follows the font size: a CJK stroke is only two or three pixels wide at a small size, and a
    // step wider than the stroke reads both of its sides at once and comes back as noise.
    float gR = max(1.25, 0.9 * u.outlineRadius);
    vec2 eR = vec2(gR, 0.0) / u.canvasSize;
    vec2 eU = vec2(0.0, gR) / u.canvasSize;
    vec2 nGrad = vec2(softAt(suv + eR) - softAt(suv - eR), softAt(suv + eU) - softAt(suv - eU));
    float nLen = length(nGrad);
    vec2 nOut = nLen > 0.01 ? -nGrad / nLen : vec2(0.0, -1.0);
    // The same light the shadow already obeys: it falls down-right, so it comes from up-left.
    float lit = 0.5 + 0.5 * dot(nOut, vec2(-0.7071, -0.7071));
    // A desaturated, brightened reading of the sticker's own outline colour rather than plain
    // white, so the highlight stays this theme's sticker.
    vec3 rimCol = hsv2rgb(vec3(rgb2hsv(u.borderColor.rgb).x,
                                0.12 * chromaK(u.borderColor), 1.0));
    // The hard lip is sampled inside the glyph; the old emboss supplies the softer bevel. They
    // are combined below into one edge pass, not two successive mixes.
    float innerLip = ink * (1.0 - alphaAt(suv + nOut * 1.3 / u.canvasSize));
    vec3 lipCol = mix(vec3(1.0), rimCol, 0.18);
    float x = (uv.x * u.canvasSize.x - u.glyphStart) / u.glyphWidth;
    // Where this pixel sits on the sticker, in line pixels. The sweep's x is already this word's
    // slice of the line, so one divide gives the whole line's width; sampled in that, the surface
    // runs across the words as one sheet instead of restarting on every one of them.
    float lineW = max(1.0, u.glyphWidth / max(u.holoWidth, 0.001));
    vec2 lp = vec2((u.holoOffset + x * u.holoWidth) * lineW, uv.y * u.canvasSize.y);
    // The grain: two octaves, coarse over fine, a few per cent deep, anchored to the sticker so it
    // travels with the word the way a real one would.
    float grain = vnoise(lp * 0.34) * 0.62 + vnoise(lp * 0.91 + 13.7) * 0.38;
    float feather = 14.0 / u.glyphWidth;
    float front = u.progress * (1.0 + feather);
    float sweep = u.progress <= 0.0 ? 0.0 : 1.0 - smoothstep(front - feather, front, x);
    vec4 color = mix(u.baseColor, u.litColor, sweep);

    // Paint inside the words, for the line being sung (u.holo is 0 everywhere else).
    // Domain-warped noise: the noise is fed back through noise, and that is the whole trick behind
    // every "mixing paint" backdrop - a single octave only ever looks like fog, but warped noise
    // marbles, colours folding into each other the way slow ink does. Worked from the theme's two
    // accents, so it stays this song's colour, and it turns on its own slow clock.
    if (u.holo > 0.001) {
        float s = u.holoOffset + x * u.holoWidth;                   // 0..1 across the line
        // Time as well as place: every line's clock starts at zero, so without this every line
        // played the same first second of the same animation. The seed pushes each line to its own
        // point in the cycle (and, below, to its own patch of the field).
        float t = u.holoTime + u.holoSeed * 13.37;

        // The theme's two accents, as a hue arc (never the whole wheel: that is a generic rainbow).
        float hA = rgb2hsv(u.holoA.rgb).x;
        float hB = rgb2hsv(u.holoB.rgb).x;
        float dh = hB - hA;
        if (dh > 0.5) dh -= 1.0;
        else if (dh < -0.5) dh += 1.0;
        float spread = dh >= 0.0 ? max(dh, 0.05) : min(dh, -0.05);

        // The field: two warp octaves, then the colour layer, then a finer one on top (the fine
        // layer is what keeps it from reading as fog and makes it read as pigment).
        // The field is sampled in the LINE's own space, not each word's: a word quad is only
        // 40-odd pixels wide, so word-local noise gave every word the same blob. holoSeed shifts
        // the sample per line, so each line gets its own weather.
        vec2 p = lp / 26.0;
        p += vec2(u.holoSeed * 61.7, u.holoSeed * 37.9);
        // Direction, per line: the drift used to be one fixed vector, so every line's paint ran
        // the same way (up-right to down-left, forever). The seed picks the angle now.
        float ang = fract(u.holoSeed * 0.6180339887) * 6.28318;
        vec2 drift = vec2(cos(ang), sin(ang));
        vec2 w = vec2(fbm3(p + drift * (t * 0.12)),
                      fbm3(p + drift * (t * 0.10) + 5.2));
        // The music: loud passages churn the warp harder and brighten the paint, quiet ones let it
        // go still. (The speed of the whole field is also tied to the same number, in LyricsLine.)
        float e = clamp(u.holoEnergy, 0.0, 1.0);
        // Two pigments, each carried by its own current, with the mix between them deciding the
        // colour here. One field slid through noise only ever MOVE (the pattern travels, nothing
        // combines); this is domain warping twice over, so the fields fold into each other and the
        // blend itself changes shape - which is what reads as paint mixing rather than as fog.
        vec2 w2 = vec2(fbm3(p * 0.7 + w * (1.4 + 1.6 * e) + drift * (t * 0.05)),
                       fbm3(p * 0.7 - w * (1.4 + 1.6 * e) - drift * (t * 0.045)));
        float pigA = fbm3(p * 1.3 + w2 * 1.7 + drift * (t * 0.06));
        float pigB = fbm3(p * 1.7 - w2 * 1.4 - drift * (t * 0.09));
        // How much of one is in the other here, and how much light the fold catches.
        float f1 = clamp(0.5 + (pigA - pigB) * 1.5, 0.0, 1.0);
        float f2 = clamp(0.5 + (pigA + pigB - 1.0) * 1.2, 0.0, 1.0);

        // Colour: the first accent to the second across that mix, with light where the pigments
        // fold into each other.
        float hue = fract(hA + spread * (0.08 + 0.84 * f1));
        // No hue in the accents = no hue in the paint. The field still mixes and catches light
        // (value only), it just does it in silver instead of a made-up red.
        float hK = max(chromaK(u.holoA), chromaK(u.holoB));
        vec3 paint = hsv2rgb(vec3(hue, hK * (0.42 + 0.30 * f2 + 0.08 * e),
                                  0.78 + 0.34 * f2 + 0.08 * e));
        vec3 sheenCol = hsv2rgb(vec3(fract(hue + 0.04), hK * 0.10, 1.0));

        // The film: one gloss stripe, tilted corner to corner.
        // The stripe is the most read-able thing here, so its ANGLE has to change too - flipping
        // only which way it travels still leaves every line with the same upper-right-to-lower-left
        // slant.
        float gdir = fract(u.holoSeed * 0.37) < 0.5 ? -1.0 : 1.0;
        float tilt = (fract(u.holoSeed * 0.271) - 0.5) * 1.5;      // -0.75 .. +0.75
        float sd = s + (1.0 - uv.y) * tilt;
        float flow = fract((sd * 0.85 + t * 0.20) * gdir);
        // The band's SHAPE: a bell, not a plateau. The old two-sided smoothstep left a flat top with
        // a shoulder at each end, and a shoulder is the one thing a reflection never has - light off
        // a curved film ramps in and ramps out. Same footprint as before (flow 0 .. 0.42), so the
        // width a line gets is unchanged; only the edges are let go.
        float bandX = clamp(flow / 0.42, 0.0, 1.0);
        // max() is load-bearing: 3.14159265 as a float is 3.14159274, a hair over pi, so at
        // bandX == 1 the sine is a tiny negative and pow(negative, 1.35) is NaN on Intel
        // (AMD swallows it). The NaN rode the mix into the whole word canvas and composited
        // as a dark box around every word, transparent pixels included.
        float gloss = pow(max(0.0, sin(3.14159265 * bandX)), 1.35);

        // The weave (moire against the pixel grid): a light surface texture, kept quiet now that
        // the paint is doing the work.
        float twinkle = pow(max(0.0, sin(uv.x * 240.0 + uv.y * 170.0 - t * 6.5)), 8.0);

        // The film comes with the voice and stops where the voice has got to.
        float swept = 1.0 - smoothstep(u.holoProgress - 0.05, u.holoProgress + 0.12, s);
        float head = 1.0 - smoothstep(0.0, 0.14, abs(s - u.holoProgress));
        head *= head;

        // Flat layers, all mixes: paint, a breath of light over it, the gloss stripe, the weave.
        color.rgb = mix(color.rgb, paint, 0.88 * u.holo * swept);
        color.rgb = mix(color.rgb, sheenCol, 0.30 * f2 * u.holo * swept);
        color.rgb = mix(color.rgb, sheenCol, gloss * 0.42 * u.holo * swept);
        color.rgb = mix(color.rgb, sheenCol, twinkle * 0.25 * u.holo * swept);
        color.rgb = mix(color.rgb, paint, head * 0.45 * u.holo);
    }
    // The bulge of a held word takes the light on its up-slope and falls into its own shade on the
    // down-slope, and a sticker standing a little proud of the wallpaper catches a touch more of
    // everything. Inside the silhouette only, so nothing new is ever drawn on the background.
    if (emphHump > 0.0005) {
        float upSlope = max(0.0, emphSlope);
        float dnSlope = max(0.0, -emphSlope);
        color.rgb = mix(color.rgb, rimCol, 0.30 * upSlope);
        color.rgb = mix(color.rgb, color.rgb * 0.78, 0.28 * dnSlope);
        color.rgb = min(vec3(1.0), color.rgb * (1.0 + 0.08 * emphHump));
    }
    color.rgb = clamp(color.rgb * (1.0 + (grain - 0.5) * GRAIN), 0.0, 1.0);
    // ---- foil print on the crest of a held word ----
    // A foil has no printed stripes on it: the spectrum comes from a grating far finer than the
    // eye, so what shows is a soft iridescence that rolls as the sheet turns. Periodic bands (what
    // this was a version ago) read as a pattern printed on the word - a stripe, not a sheen.
    // Warped noise has no period to read, and it is sampled off the crest, so the field turns as
    // the wave crosses.
    if (emphHump > 0.01) {
        float crestK = smoothstep(0.20, 0.85, emphBump * emphHump);
        if (crestK > 0.002) {
            vec2 pp = suv * u.canvasSize;
            vec2 q = pp / 12.0 + vec2(u.holoSeed * 7.3, u.holoSeed * 3.1);
            float w1 = fbm3(q + vec2(u.holoTime * 0.06, u.holoTime * 0.02));
            float w2 = fbm3(q * 1.6 - vec2(u.holoTime * 0.04, 0.0) + w1 * 1.5);
            // The film's own unevenness: transfer foil is never a clean sheet.
            float field = clamp(0.5 + 0.9 * (w2 - 0.5), 0.0, 1.0);
            // A foil's colour is decided by WHERE THE SURFACE POINTS, not by where it is: that is
            // what a grating does - it splits light by reflection angle. emphSlope IS the bulge's own
            // slope, so the two flanks of the crest land on two different hues with the ridge between
            // them. That is the one thing the eye reads as holographic film and not as a gradient.
            float h0 = rgb2hsv(u.litColor.rgb).x;
            float hue = fract(h0 + emphSlope * 0.22 + (field - 0.5) * 0.05);
            // ...and the flank turned into the light throws more of it back.
            // The slope only reaches about +-0.67, so the full swing is needed to get the value
            // range a metal needs (0.70 near black-side, 1.06 at the specular side).
            float sheen = clamp(0.5 + 0.75 * emphSlope, 0.0, 1.0);
            // METAL, not a coloured light. The tell is never the hue - it is the RANGE of value:
            // one flank blown bright, the other dropped clearly into shade, with only a faint tint.
            // Saturated plus flat-bright (what this was) is exactly how a coloured beam looks, and
            // at a 3 px stroke the hue cannot vary across a letter anyway, so the whole patch came
            // out one mint-green band sliding along the word.
            float lK = chromaK(u.litColor);
            vec3 fo = hsv2rgb(vec3(hue, lK * (0.30 - 0.16 * field), 0.70 + 0.36 * sheen));
            // Stamped, not washed: transfer foil is an OPAQUE layer pressed on top of the printed
            // ink, so the core of the patch has to cover. At 0.34-0.74 the paint under it kept its
            // own gloss stripe and twinkle and the two speculars fought on the same surface - it read
            // as a coloured haze over the word instead of a piece of metal stuck to it. Covering
            // also settles the material order by itself: the paint's highlights are simply hidden.
            float cover = crestK * (0.72 + 0.16 * field);
            color.rgb = mix(color.rgb, fo, cover);
            // The ridge of the bulge is the one place the film turns straight into the light.
            float glint = pow(clamp(1.0 - abs(emphSlope) * 1.15, 0.0, 1.0), 3.0);
            color.rgb = mix(color.rgb, hsv2rgb(vec3(fract(hue + 0.03), lK * 0.10, 1.0)), glint * crestK * 0.25);
        }
    }
    // Foil is a printed area INSIDE the sticker; the physical lip and bevel must sit on top of it.
    // Applying the edge before this pass let every bright crest erase the embossed contour and
    // made a held word suddenly look flat. Reapply a little grain to the foil, then the one edge
    // pass last.
    color.rgb = clamp(color.rgb * (1.0 + (grain - 0.5) * GRAIN * 0.55), 0.0, 1.0);
    float edgeAmt = clamp(innerLip * 0.34 + inkEdge * EMBOSS, 0.0, 0.72);
    vec3 edgeTarget = mix(color.rgb * 0.72, rimCol, lit);
    edgeTarget = mix(edgeTarget, lipCol, innerLip * 0.45 * lit);
    color.rgb = mix(color.rgb, edgeTarget, edgeAmt);
    // The film the sticker is cut from wears the same surface, and a touch more of it.
    vec3 ringCol = u.borderColor.rgb * (1.0 + (grain - 0.5) * RING_GRAIN);
    float a = max(border, shadow) * u.borderColor.a;
    vec4 back = vec4(ringCol * a, a);
    // (The coloured bounce that used to be summed here is a separate blurred layer now -
    // see SmoothLyricsWord.qml's foilCast and shaders/lyrics/foil_cast.frag. A sum of taps is not
    // a gaussian, and next to the REAL gaussian behind the black shadow it read as several offset
    // copies of the letter. Do not bring it back.)
    // A subtitle arrives a character at a time from behind the sung line, not as a scanning
    // wipe. The text remains one unbroken token; only the alpha of each character column is
    // held back until its turn. The row itself does the small downward drop in LyricsLine.
    // The subtitle entrance.
    //
    // `x` is measured along the GLYPH, but this mask used to be evaluated at every pixel of the
    // canvas - and the canvas is wider than the glyph (it has to be: the shadow spills into that
    // margin). So the margin's x ran past 1, clamp() pinned it to 1, and the last "character" came
    // out with a threshold of (1 + 0.5) / count - which nothing ever reaches. The result was a hard
    // vertical edge where the mask fell to zero, cutting the shadow's right side off. Everything
    // outside the glyph is not a character; it is always shown.
    float revealChars = max(1.0, u.revealCount);
    float revealOrder = (floor(clamp(x, 0.0, 1.0) * revealChars) + 0.5) / revealChars;
    float revealMask = smoothstep(revealOrder - 0.12, revealOrder + 0.12, u.reveal * 1.12);
    revealMask = x > 1.0 ? 1.0 : revealMask;
    float fa = ink * color.a * revealMask;
    back *= revealMask;
    fragColor = (vec4(color.rgb * fa, fa) + back * (1.0 - fa)) * u.qt_Opacity;
}
