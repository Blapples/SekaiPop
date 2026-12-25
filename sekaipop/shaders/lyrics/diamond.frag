#version 440
// The same paint the words wear, on the marker: the diamond is rendered flat, captured as a
// texture, and this lays the words' two-pigment cloud and weave over its fill - keeping whatever
// the shape drew dark (its outline) untouched. A QML gradient cannot do noise, so the marker needs
// a shader of its own to match the words.
//
// One difference: the marker tumbles as it hops and the paint must not turn with it. u.spin is that
// turn, and the pattern is read in the frame it is taken back out of, so the fill stays put while
// the sticker rolls over it.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 canvasSize;
    float time;
    float seed;
    float energy;
    float tint;
    // The marker's own turn, radians: the sticker rolls, the paint inside does not.
    float spin;
    // How far the beat has swollen the dot (0..1). The paint leans towards the first accent with it,
    // the way the plain fill used to before the shader painted over it.
    float pulse;
    // The gloss stripe: 0..1 across the face, and how strongly it shows.
    float sweep;
    float sweepAmt;
    // 0 for the glow behind the marker, 1 for the marker itself: see `rimLight` in MorphIndicator.
    float rimLight;
    vec4 accentA;
    vec4 accentB;
    vec4 baseColor;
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
float hash21(vec2 p) {
    p = fract(p * vec2(127.1, 311.7));
    p += dot(p, p + 19.19);
    return fract(p.x * p.y);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), w.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), w.x), w.y);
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
vec2 rot2(vec2 p, float a) {
    float s = sin(a), c = cos(a);
    return vec2(p.x * c - p.y * s, p.x * s + p.y * c);
}
void main() {
    vec4 src = texture(source, uv);
    float a = src.a;
    if (a < 0.004) {
        fragColor = vec4(0.0);
        return;
    }

    float t = u.time + u.seed * 13.37;
    float hA = rgb2hsv(u.accentA.rgb).x;
    float hB = rgb2hsv(u.accentB.rgb).x;
    float dh = hB - hA;
    if (dh > 0.5) dh -= 1.0;
    else if (dh < -0.5) dh += 1.0;
    float spread = dh >= 0.0 ? max(dh, 0.05) : min(dh, -0.05);

    // Read the pattern in the marker's unturned frame (see the note at the top).
    vec2 uvR = rot2(uv - 0.5, u.spin) + 0.5;

    float ang = fract(u.seed * 0.6180339887) * 6.28318;
    vec2 drift = vec2(cos(ang), sin(ang));
    // Finer than the words (a diamond is a fraction of a word's width).
    vec2 p = uvR * u.canvasSize / 15.0 + vec2(u.seed * 61.7, u.seed * 37.9);
    vec2 w = vec2(fbm3(p + drift * (t * 0.12)),
                  fbm3(p + drift * (t * 0.10) + 5.2));
    float e = clamp(u.energy, 0.0, 1.0);
    vec2 w2 = vec2(fbm3(p * 0.7 + w * (1.4 + 1.6 * e) + drift * (t * 0.05)),
                   fbm3(p * 0.7 - w * (1.4 + 1.6 * e) - drift * (t * 0.045)));
    float pigA = fbm3(p * 1.3 + w2 * 1.7 + drift * (t * 0.06));
    float pigB = fbm3(p * 1.7 - w2 * 1.4 - drift * (t * 0.09));
    float f1 = clamp(0.5 + (pigA - pigB) * 1.5, 0.0, 1.0);
    float f2 = clamp(0.5 + (pigA + pigB - 1.0) * 1.2, 0.0, 1.0);

    float hue = fract(hA + spread * (0.08 + 0.84 * f1));
    // No hue in the accents = no hue in the paint (see chromaK).
    float aK = max(chromaK(u.accentA), chromaK(u.accentB));
    vec3 paint = hsv2rgb(vec3(hue, aK * (0.42 + 0.30 * f2 + 0.08 * e),
                              0.78 + 0.34 * f2 + 0.08 * e));

    // The swell has to show in the colour, not only in the size: the paint leans towards the first
    // accent as the dot grows, which is what the plain fill used to do before this shader painted
    // over it. Without this the beat is invisible inside the marker.
    if (u.pulse > 0.001) {
        vec3 beat = hsv2rgb(vec3(hA, aK * (0.62 + 0.18 * u.pulse), 1.0));
        paint = mix(paint, beat, clamp(u.pulse, 0.0, 1.0) * 0.70);
    }

    // The same weave as the words.
    float twinkle = pow(max(0.0, sin(uvR.x * 240.0 + uvR.y * 170.0 - t * 6.5)), 8.0);
    vec3 film = hsv2rgb(vec3(fract(hue + 0.04), aK * 0.10, 1.0));
    paint = mix(paint, film, twinkle * 0.35);

    // The gloss stripe - the same crisp band the words wear, corner to corner, its slant the
    // line's own - run across the face once each time the dot swells on a beat.
    float gt = (fract(u.seed * 0.271) - 0.5) * 1.1;
    float gx = uvR.x + (1.0 - uvR.y) * gt;
    float head = mix(-0.45, 1.45, clamp(u.sweep, 0.0, 1.0));
    // A dot this size has room for one wide band and a soft shoulder around it; a thin crisp one
    // simply is not there at 12 px.
    float band = 1.0 - smoothstep(0.0, 0.32, abs(gx - head));
    float halo = 1.0 - smoothstep(0.0, 0.62, abs(gx - head));
    band = band * band;
    halo = halo * halo;
    // A hair of the accent kept in it: a dot this small goes white if the stripe is pure light.
    vec3 glossCol = hsv2rgb(vec3(fract(hue + 0.02), aK * 0.18, 0.99));
    float amt = clamp(u.sweepAmt, 0.0, 1.0);
    paint = mix(paint, glossCol, (band * 0.85 + halo * 0.35) * amt);
    // ...and the whole face lifts a little while the light is on it, so the sweep is not missed.
    float lift = sin(3.14159 * clamp(u.sweep, 0.0, 1.0));
    paint = mix(paint, glossCol, 0.30 * lift * amt);

    // ---- the bright lip along the inside of the rim ----
    //
    // The marker's counterpart of the words' `innerLip` (sticker.frag): a thin band of light just
    // inside the outline, which is what makes a sticker read as a cut piece of film rather than a
    // flat shape filled with colour.
    //
    // It CANNOT be found from the alpha, the way it is for the words. Their mask is the glyph alone,
    // so "inside but close to empty" is the ink's edge. A Shape's alpha covers fill AND stroke as one
    // opaque silhouette - sampling it only finds the outside of the stroke, which is already dark.
    //
    // So this works from LUMINANCE instead: the stroke is dark by definition (it is the outline
    // colour), the fill is bright. "A bright pixel with a dark pixel within 2 px" is therefore the
    // inner rim - exactly where a rim light sits - and nowhere else on the shape.
    // Whatever the shape drew dark is its outline: keep it.
    float lum = dot(src.rgb, vec3(0.299, 0.587, 0.114));
    float isLine = 1.0 - smoothstep(0.10, 0.42, lum);

    // The probe distance IS the band's width - there is no separate thickness. 0.75 px reads as a
    // hairline along the rim; 1.15 (the previous value, and the words' own order) was already too
    // broad on a 12-18 px diamond, where it covered a fifth of the face.
    const float LP = 0.75;
    // The probes walk the TEXTURE (the shape as drawn, which is what has to be lit), but the LIGHT
    // direction is fixed on SCREEN - the sun does not turn when the sticker tumbles.
    //
    // SIGN: the marker's Item is rotated by +spin on screen, so a screen point s sits on texture
    // point rot2(s, -spin). Walking a SCREEN direction therefore means stepping along
    // rot2(dir, -spin) in texture space. Using +spin here is not a small error - it rotates the probe
    // by twice the angle in the wrong direction, which is why the highlight kept rolling with the
    // diamond and only snapped back when spin returned to 0 on landing.
    vec2 dR  = rot2(vec2( LP, 0.0), -u.spin);
    vec2 dL  = rot2(vec2(-LP, 0.0), -u.spin);
    vec2 dD  = rot2(vec2(0.0,  LP), -u.spin);
    vec2 dU  = rot2(vec2(0.0, -LP), -u.spin);
    vec2 dDR = rot2(vec2( LP * 0.7071,  LP * 0.7071), -u.spin);
    vec2 dUL = rot2(vec2(-LP * 0.7071, -LP * 0.7071), -u.spin);
    vec2 dDL = rot2(vec2(-LP * 0.7071,  LP * 0.7071), -u.spin);
    vec2 dUR = rot2(vec2( LP * 0.7071, -LP * 0.7071), -u.spin);
    vec2 t2 = dR / u.canvasSize;
    vec2 tv = dD / u.canvasSize;
    vec2 td = dDR / u.canvasSize;
    vec2 te = dDL / u.canvasSize;
    // Eight probes, each keeping its own luminance so the DARKEST one also tells us which way the
    // stroke lies - i.e. the outward normal. That direction is what the rim light needs: light from
    // the upper left only lights the edges that face it.
    #define LUMAT(o) dot(texture(source, uv + (o)).rgb, vec3(0.299, 0.587, 0.114))
    float lR = LUMAT(t2),  lL = LUMAT(-t2);
    float lD = LUMAT(tv),  lU = LUMAT(-tv);
    float lDR = LUMAT(td), lUL = LUMAT(-td);
    float lDL = LUMAT(te), lUR = LUMAT(-te);
    #undef LUMAT
    float lumMin = min(min(min(lR, lL), min(min(lD, lU), min(min(lDR, lUL), min(lDL, lUR)))), lum);

    // The direction of the stroke, as a vector. Weighted by how much DARKER each probe is than the
    // brightest one - the darkest probe gets the full weight and points AT the stroke. Note the sign:
    // weighting by (probe - min) would hand all the weight to the BRIGHT probes instead, and the sum
    // would point away from the stroke, i.e. inwards. That flipped normal is why the light came out on
    // the far corner instead of the near one.
    float lumMax = max(max(max(lR, lL), max(max(lD, lU), max(max(lDR, lUL), max(lDL, lUR)))), lum);
    vec2 nSum = vec2(0.0);
    // Each probe's brightness comes from the TURNED texture, but the direction it is credited to is
    // the SCREEN vector it stands for - the unrotated constants below. That asymmetry is the whole
    // fix: the stroke moves under the probe as the diamond tumbles, so the probe that finds it dark
    // changes, and the highlight follows it around on screen instead of rolling with the shape.
    // (Writing rot2(dR, -u.spin) here would just be vec2(LP, 0) again - correct, but unreadable.)
    nSum += vec2( LP, 0.0) * max(0.0, lumMax - lR);
    nSum += vec2(-LP, 0.0) * max(0.0, lumMax - lL);
    nSum += vec2(0.0,  LP) * max(0.0, lumMax - lD);
    nSum += vec2(0.0, -LP) * max(0.0, lumMax - lU);
    nSum += vec2( LP * 0.7071,  LP * 0.7071) * max(0.0, lumMax - lDR);
    nSum += vec2(-LP * 0.7071, -LP * 0.7071) * max(0.0, lumMax - lUL);
    nSum += vec2(-LP * 0.7071,  LP * 0.7071) * max(0.0, lumMax - lDL);
    nSum += vec2( LP * 0.7071, -LP * 0.7071) * max(0.0, lumMax - lUR);
    // Points AT the stroke (outward, since the stroke is on the silhouette's outside), in SCREEN
    // space - which is why the light below can be a fixed vector.
    vec2 nOut = dot(nSum, nSum) > 1e-6 ? normalize(nSum) : vec2(0.0, -1.0);

    // Light from up-and-left, the same direction the drop shadow falls away from (shadow goes
    // down-right, so the light is up-left). 1 where the edge faces the light, 0 where it faces away.
    float lit = clamp(0.5 + 0.5 * dot(nOut, vec2(-0.7071, -0.7071)), 0.0, 1.0);
    lit = lit * lit;   // squared: a narrow highlight, not an even wash round the whole rim

    // "the stroke is within LP of here" - probe all eight directions and take the darkest.
    // The upper bound is 0.52, not 0.42: at a 0.75 px probe the sample often lands in the stroke's
    // anti-aliased ramp rather than on its dark core, and the tighter threshold cut those samples off,
    // leaving the band broken into dashes along the rim.
    float strokeNear = 1.0 - smoothstep(0.10, 0.52, lumMin);
    // Bright band on the FILL side only: `1 - isLine` keeps it off the stroke itself, so the outline
    // stays exactly as drawn.
    // Facing-away edges get essentially nothing; facing-the-light edges get the full band. Also a
    // touch of shade on the far side, which is what completes the illusion of a raised edge.
    // Gated on u.rimLight: the glow behind the marker shares this shader but has no rim to catch light,
    // and a rim on it drew a second, brighter outline floating behind the diamond.
    float rimOn = clamp(u.rimLight, 0.0, 1.0);
    float rimK = (1.0 - isLine) * strokeNear * a * lit * rimOn;
    float shadeK = (1.0 - isLine) * strokeNear * a * (1.0 - lit) * 0.35 * rimOn;
    // White, tinted a hair with the film so it reads as light on this sticker, not as a separate
    // material laid over it.
    vec3 rimCol = mix(vec3(1.0), film, 0.16);

    vec3 body = mix(u.baseColor.rgb, paint, clamp(u.tint, 0.0, 1.0));
    body = mix(body, body * 0.78, shadeK);
    // The rim's COVERAGE: higher = more opaque/brighter white, lower = more transparent. 0.62 was the
    // earlier value; this is deliberately below it, so the highlight reads as a sheen on the film
    // rather than a drawn white edge.
    // On a beat the rim catches more light (up to ~0.9 coverage), so the beat shows on the sticker
    // itself instead of as something floating around it.
    body = mix(body, rimCol, min(1.0, rimK * (0.44 + 0.46 * clamp(u.pulse, 0.0, 1.0))));
    fragColor = vec4(mix(body, src.rgb, isLine), a) * u.qt_Opacity;
}
