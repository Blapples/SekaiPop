#version 440

layout(std140, binding = 0) uniform buf
{
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 bedRectSize;
    vec2 gridSize;
    vec2 cellSize;
    vec2 capSize;
    vec2 capShift;
    float bedPad;
    float gap;
    float capR;
    float px;
    float flatKeys;
    vec4 wellDeep;
    vec4 shadowColor;
} ubuf;

layout(binding = 1) uniform sampler2D colorTex;
layout(binding = 2) uniform sampler2D stateTex;

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

float sdRoundRect(vec2 p, vec2 b, float r)
{
    vec2 q = abs(p) - b + vec2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec4 blendOver(vec4 dst, vec4 src)
{
    return src + dst * (1.0 - src.a);
}

void main()
{
    vec2 p = qt_TexCoord0 * ubuf.bedRectSize - vec2(ubuf.bedPad);
    float fCols = ubuf.gridSize.x;
    float fRows = ubuf.gridSize.y;
    float fc0 = clamp(floor(p.x / ubuf.cellSize.x), 0.0, fCols - 1.0);
    float fr0 = clamp(floor(p.y / ubuf.cellSize.y), 0.0, fRows - 1.0);

    vec2 halfBase = ubuf.capSize * 0.5;
    float halfPx = max(0.35, 0.5 * ubuf.px);
    vec4 col = vec4(0.0);

    for (int dr = -1; dr <= 1; dr++) {
        float fr = fr0 + float(dr);
        if (fr < 0.0 || fr >= fRows) continue;
        for (int dc = -1; dc <= 1; dc++) {
            float fc = fc0 + float(dc);
            if (fc < 0.0 || fc >= fCols) continue;

            vec2 org = vec2(fc, fr) * ubuf.cellSize + vec2(ubuf.gap * 0.5);

            // Hard shadow under the key
            vec2 shCenter = org + ubuf.capShift + halfBase;
            float dSh = sdRoundRect(p - shCenter, halfBase, ubuf.capR);
            float aSh = smoothstep(halfPx, -halfPx, dSh);
            if (aSh > 0.001) {
                float sa = ubuf.shadowColor.a * aSh;
                col = blendOver(col, vec4(ubuf.shadowColor.rgb * sa, sa));
            }

            // Keycap position, scale, gradient, and glint/shade
            vec2 uv = (vec2(fc, fr) + vec2(0.5)) / ubuf.gridSize;
            vec4 st = texture(stateTex, uv);
            float dNorm = (st.r * 255.0 * 256.0 + st.g * 255.0) / 65535.0;
            float dVal = (dNorm - 0.5) * 2.7;
            float gVal = st.b;
            float tr = clamp(dVal, -1.25, 1.1);
            float sc = 1.0 - 0.12 * tr;

            vec2 capCenter = org + tr * ubuf.capShift * 0.92 + halfBase;
            vec2 halfSz = halfBase * sc;
            float rad = ubuf.capR * sc;
            float dCap = sdRoundRect(p - capCenter, halfSz, rad);
            float aCap = smoothstep(halfPx, -halfPx, dCap);
            if (aCap > 0.001) {
                vec3 baseCol = texture(colorTex, uv).rgb;
                vec3 capRgb = baseCol;
                if (ubuf.flatKeys < 0.5) {
                    float gradT = clamp((p.y - (capCenter.y - halfSz.y)) / max(1.0, 2.0 * halfSz.y), 0.0, 1.0);
                    vec3 topCol = min(vec3(1.0), baseCol * 1.14);
                    capRgb = mix(topCol, baseCol, gradT);
                }
                vec3 ovRgb;
                float ovA;
                if (gVal > 0.02) {
                    ovRgb = vec3(1.0);
                    ovA = min(0.85, max(gVal * 0.8, -dVal * 0.2));
                } else if (dVal < 0.0) {
                    ovRgb = vec3(1.0);
                    ovA = min(0.3, -dVal * 0.22);
                } else {
                    ovRgb = ubuf.wellDeep.rgb;
                    ovA = min(0.4, dVal * 0.3);
                }
                capRgb = mix(capRgb, ovRgb, ovA);
                col = blendOver(col, vec4(capRgb * aCap, aCap));
            }
        }
    }

    fragColor = col * ubuf.qt_Opacity;
}
