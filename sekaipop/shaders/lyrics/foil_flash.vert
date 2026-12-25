#version 440
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 uv;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    float seed;
    vec4 accentA;
    vec4 accentB;
} u;
out gl_PerVertex { vec4 gl_Position; };
void main() { uv = qt_MultiTexCoord0; gl_Position = u.qt_Matrix * qt_Vertex; }
