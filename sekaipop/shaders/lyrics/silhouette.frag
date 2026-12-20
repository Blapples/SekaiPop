#version 440
// Paints a captured silhouette in one flat tone, keeping its alpha. That is exactly what a shadow
// is: the object's outline, with no colour of its own.
//
// This exists because MultiEffect's `colorization` is not usable everywhere it looks like it should
// be, and gets the tone wrong on a source that is already partly transparent. Doing it here is two
// lines and cannot disagree with itself.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 tint;
} u;
layout(binding = 1) uniform sampler2D source;
void main() {
    float a = texture(source, uv).a;
    // Premultiplied, like every other shader in this project: Qt Quick composites that way, and the
    // un-premultiplied form draws a bright halo.
    float outA = a * u.tint.a * u.qt_Opacity;
    fragColor = vec4(u.tint.rgb * outA, outA);
}
