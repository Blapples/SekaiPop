#version 440
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 uv;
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
out gl_PerVertex { vec4 gl_Position; };
void main() { uv = qt_MultiTexCoord0; gl_Position = u.qt_Matrix * qt_Vertex; }
