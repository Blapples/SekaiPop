#version 440
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 uv;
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
    vec4 riseA;
    vec4 riseB;
    float riseN;
    float risePx;
    float riseProg;
    float riseDown;
    float riseLen;   // px the float's ramp is long (0 = 1.3 letters, the old default)
} u;
out gl_PerVertex { vec4 gl_Position; };
void main() { uv = qt_MultiTexCoord0; gl_Position = u.qt_Matrix * qt_Vertex; }
