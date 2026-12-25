#version 440
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 uv;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 canvasSize;
    vec2 shadowOffset;
    float glyphStart;
    float glyphWidth;
    float emphK;
    float emphProg;
    // A held word's whole-word lift in px (the crest rides on top of it), on the word's own
    // envelope: up as it starts, down whole on the marker's next strike (LyricsLine).
    float emphBase;
    float emphAdvance;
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
