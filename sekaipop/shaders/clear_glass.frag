#version 440

// macOS 26+ Clear Liquid Glass compositor for launcher tiles over a pre-blurred
// wallpaper texture (bgTex). maskTex carries perceptual (R=lightening, G=darkening,
// B=specular, A=squircleMask) from IconRendering's system-glass output.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 uvRect;      // normalized (x, y, w, h) inside bgTex
    float darkMode;   // 0.0 = Clear Light, 1.0 = Clear Dark
} ubuf;

layout(binding = 1) uniform sampler2D maskTex;
layout(binding = 2) uniform sampler2D bgTex;

void main() {
    vec4 m = texture(maskTex, qt_TexCoord0);
    float mask = m.a;

    // Soft outer drop shadow around the squircle (~0.094..0.906)
    vec2 sp = qt_TexCoord0 - vec2(0.5, 0.512);
    vec2 boxHalf = vec2(0.406);
    float cornerR = 0.185;
    vec2 q = abs(sp) - (boxHalf - vec2(cornerR));
    float sdf = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - cornerR;
    float shadowAlpha = (1.0 - smoothstep(-0.01, 0.068, sdf)) * 0.34 * (1.0 - mask);

    if (mask <= 0.002) {
        fragColor = vec4(0.0, 0.0, 0.0, shadowAlpha) * ubuf.qt_Opacity;
        return;
    }

    float fgLight = clamp(m.r / mask, 0.0, 1.0);
    float fgDark  = clamp(m.g / mask, 0.0, 1.0);
    float spec    = clamp(m.b / mask, 0.0, 1.0);

    // Neighbor samples for physical element elevation: drop shadow below & inner bevel edge highlight
    vec4 mUp   = texture(maskTex, clamp(qt_TexCoord0 - vec2(0.0, 0.013), vec2(0.0), vec2(1.0)));
    vec4 mUpL  = texture(maskTex, clamp(qt_TexCoord0 - vec2(0.007, 0.009), vec2(0.0), vec2(1.0)));
    vec4 mDnR  = texture(maskTex, clamp(qt_TexCoord0 + vec2(0.007, 0.009), vec2(0.0), vec2(1.0)));
    float fgUp   = mUp.a > 0.002 ? clamp(mUp.r / mUp.a, 0.0, 1.0) : 0.0;
    float fgUpL  = mUpL.a > 0.002 ? clamp(mUpL.r / mUpL.a, 0.0, 1.0) : 0.0;
    float fgDnR  = mDnR.a > 0.002 ? clamp(mDnR.r / mDnR.a, 0.0, 1.0) : 0.0;

    // Subtle convex glass refraction toward the squircle bevel
    vec2 c = qt_TexCoord0 - vec2(0.5);
    float bevelPull = smoothstep(0.16, 0.43, length(c));
    vec2 refractedUv = qt_TexCoord0 - c * (0.08 * bevelPull);
    vec2 bgUv = clamp(ubuf.uvRect.xy + refractedUv * ubuf.uvRect.zw, vec2(0.001), vec2(0.999));

    vec3 bg = texture(bgTex, bgUv).rgb;

    float isDark = step(0.5, ubuf.darkMode);
    // Keep the blurred chiclet recessed enough that raised clear glass elements on top clearly pop.
    vec3 lightGlass = mix(bg * 0.80, vec3(0.84, 0.88, 0.93), 0.28);
    vec3 darkGlass  = mix(bg * 0.44, vec3(0.04, 0.05, 0.08), 0.46);
    vec3 glass = mix(lightGlass, darkGlass, isDark);

    // Contact shadow cast underneath raised elements onto the blurred chiclet
    float castShadow = max(0.0, fgUp - fgLight) * 0.65;
    float totalShadow = clamp(fgDark * mix(0.62, 0.82, isDark) + castShadow * mix(0.35, 0.55, isDark), 0.0, 0.78);
    glass *= (1.0 - totalShadow);

    // Raised clear glass elements on top (distinct from chiclet blur while remaining translucent)
    float elemCurve = smoothstep(0.04, 0.92, fgLight);
    vec3 elemTint = mix(vec3(0.98, 0.99, 1.00), vec3(0.90, 0.93, 0.98), isDark);
    float elemMix = elemCurve * mix(0.66, 0.62, isDark);
    glass = mix(glass, elemTint, elemMix) + elemTint * (elemCurve * mix(0.18, 0.14, isDark)) * (1.0 - glass);

    // Crisp inner element bevel highlight (top-left edge catchlight) + outer squircle specular rim
    float elemBevel = clamp((fgLight - fgUpL) * 2.2, 0.0, 1.0) * 0.55
                    + clamp((fgLight - fgDnR) * 1.4, 0.0, 1.0) * 0.20;
    float specStrength = clamp(spec * mix(0.90, 0.74, isDark) + elemBevel * mix(0.65, 0.55, isDark), 0.0, 0.95);
    glass = mix(glass, vec3(1.0), specStrength);

    vec4 glassOut = vec4(glass * mask, mask);
    vec4 shadowOut = vec4(0.0, 0.0, 0.0, shadowAlpha * (1.0 - mask));
    fragColor = (glassOut + shadowOut) * ubuf.qt_Opacity;
}
