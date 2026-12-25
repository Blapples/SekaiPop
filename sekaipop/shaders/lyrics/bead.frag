#version 440
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 baseColor;
    float hardness;
} u;
void main() {
    // Distance from the centre, 0 at the middle and 1 at the rim of the quad.
    vec2 p = uv * 2.0 - 1.0;
    float d2 = dot(p, p);
    if (d2 >= 1.0) {
        fragColor = vec4(0.0);
        return;
    }
    // A point of light: flat and opaque in the middle, then a gaussian falloff that reaches zero
    // EXACTLY at the rim, so there is no edge and no clipping ring.
    //
    // The previous form (exp(-k d^2) minus its value at the rim, divided by its centre value) is
    // mathematically the same gaussian but spends its whole budget on the falloff: at the centre it
    // only reaches about a third of the colour's alpha, and the bead came out as a faint smudge
    // beside the crisp crystal it replaced.
    //
    // u.hardness is the radius of the solid core, 0..1. Outside it the falloff is
    // exp(-((d - h) / (1 - h))^2 * 3): a full gaussian over the remaining width.
    float d = sqrt(d2);
    float h = clamp(u.hardness, 0.0, 0.85);
    float a;
    if (d <= h) {
        a = 1.0;
    } else {
        float t = (d - h) / max(1e-4, 1.0 - h);
        // A wide, even bell - k = 2.2, not 6.
        //
        // The point is a blur, so the brightness has to fall off evenly across the WHOLE bead.
        // With a narrow bell (k = 6) the inner third sat at high alpha and the rest collapsed, and
        // the result was a bright pip inside a grey ring: a soap bubble. The half-value radius is
        // what sets this: at k = 2.2 it is 56% of the way out, so the bead is bright to just past
        // the middle and then eases to nothing - the shape a gaussian blur of a dot actually has.
        //
        // k = 2.2 still has 11% left at the rim, so the last stretch is taken to zero by hand
        // rather than ending on a faint circle.
        a = exp(-2.2 * t * t);
        a *= 1.0 - smoothstep(0.72, 1.0, t);
    }
    // ---- and it is DIM: a blurred dot does not have an opaque middle ----
    //
    // This is the part that made every earlier attempt read as a bubble. Blurring a small dot does
    // not just soften its rim - it spreads the whole thing out, so the CENTRE of the result only
    // reaches a fraction of the source's alpha. Keeping the peak at 1.0 (as a brightness gain, or
    // simply by not scaling it) leaves an opaque core inside a soft rim, which is a solid bead with
    // a halo, and the eye reads the boundary of that core as the outline of a bubble.
    //
    // ---- PREMULTIPLIED ----
    //
    // This is what every "white halo" was. Qt Quick composites premultiplied layers, so a pixel's
    // colour has to be scaled by its own alpha: `vec4(rgb, a)`. Writing `vec4(rgb, a)` - the un-
    // premultiplied form - leaves every pixel of the falloff at FULL brightness while only its
    // coverage drops, and what the compositor then draws is a disc of pure colour fading out by
    // transparency. On a dark wallpaper that is a white halo with a solid white middle, whatever
    // hue the colour had: the hue is there, but it is drowned by the colour never dimming.
    //
    // sticker.frag next door has always done this (`vec4(color.rgb * fa, fa)`); this file did not.
    float alpha = u.baseColor.a * a * u.qt_Opacity;
    fragColor = vec4(u.baseColor.rgb * alpha, alpha);
}
