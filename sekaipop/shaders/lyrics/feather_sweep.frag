#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float feather;
} ubuf;

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 tex = texture(source, qt_TexCoord0);
    float f = max(0.001, ubuf.feather);
    // Expand progress so 1.0 reaches edge beyond 1.0 + f, ensuring 100% full fill at the end
    float edge = ubuf.progress * (1.0 + f);
    float alpha = smoothstep(edge, edge - f, qt_TexCoord0.x);
    fragColor = tex * alpha * ubuf.qt_Opacity;
}
