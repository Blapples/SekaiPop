import QtQuick
import QtQuick.Effects
import Quickshell
import qs.services
import qs.modules.common

// The shade an object throws on the paper under it.
//
// Built the same way the letters' shadow is (SmoothLyricsWord), because that rig has already been
// argued over and measured, and anything built differently reads as a different material:
//
//     hidden capture  ->  flat-tone shader  ->  TWO gaussians  ->  placed under the object
//
// ===== WHY TWO LAYERS =====
//
// One gaussian was the whole problem. A single soft layer whose centre sits almost on the object
// leaves only a thin ring of half-tone showing past the silhouette, and the eye reads that ring as
// an OUTLINE - the shade looks welded to the object, which is exactly what got reported. Measured:
// at the marker's real size (18 px drawn) a 2.3/3.8 px offset against a 1.8 px blur leaves barely
// 1.7 px of visible shade. That is a halo, not a shadow.
//
// So there are two, as in the glyph shadow:
//
//   * TIGHT: small radius, high alpha - the contact darkening where the object meets the paper. It
//     is what anchors the object to the surface.
//   * WIDE:  large radius, low alpha - light spilling out around it. THIS is the layer that actually
//     says "the thing is off the paper"; a tight layer alone always looks glued on.
//
// ===== HEIGHT =====
//
// `lift` (0 on the paper, 1 held high) does three things and only these three: both layers grow
// wider, both lose alpha, and both slide further down-right - light from up-left throws a shadow
// further out the higher the thing casting it is. Geometry otherwise stays put, and the shade is
// always the object's own size, so a shrunken bead never leaves a full-size patch behind.
Item {
    id: root

    // The outline to cast, already in the object's current pinched/squashed form.
    //
    // Two ways in: an `Item` (captured here, one FBO), or a `sharedTexture` - an already-captured
    // ShaderEffectSource handed over by the object itself. The markers use the second: their
    // MorphIndicator already captures its own Shape for the paint, so the shadow and the colour flash
    // read that one instead of building two more identical framebuffers every frame.
    property Item silhouette: null
    property var sharedTexture: null
    readonly property bool useShared: root.sharedTexture !== null
    // The object's own size multiplier (hop arch, beat swell, bead pop).
    property real sizeK: 1
    property real lift: 0
    readonly property real liftK: Math.max(0, Math.min(1, root.lift))
    // The glyph shadow next door runs its two layers at alpha 1.55 and 0.85 (SmoothLyricsWord) -
    // that is what makes the ink's edge sit in REAL black. A shade at 0.3 total is a grey haze, and
    // a haze next to a hard-edged sticker reads as neither: too faint to be a contact shadow, too
    // even to be light spill. The number here is deliberately of the same order as the glyph's.
    property real strength: 1.0

    // Size comes from whichever source is in play: the shared texture carries its own,
    // the per-call Item its width/height.
    readonly property real baseW: root.useShared
        ? (root.sharedTexture.width || 0)
        : (root.silhouette ? root.silhouette.width : 0)
    readonly property real baseH: root.useShared
        ? (root.sharedTexture.height || 0)
        : (root.silhouette ? root.silhouette.height : 0)
    readonly property real srcW: root.baseW * root.sizeK
    readonly property real srcH: root.baseH * root.sizeK
    readonly property real texel: (QsWindow.window && QsWindow.window.screen)
        ? QsWindow.window.screen.devicePixelRatio * ShellScale.forScreen(QsWindow.window.screen) : 1

    // Resting offset, as a fraction of the object (a constant in px is wrong: a 12 px diamond and a
    // 30 px one need different offsets for the same look). The wide layer adds its own push on top.
    //
    // The RATIO is what has to match the letters, not the absolute numbers. The glyph shadow
    // (SmoothLyricsWord, 38 px type) sits at about (1.6, 5.5) px - a 1:3.4 ratio, i.e. almost straight
    // DOWN with only a slight rightwards lean, because the light there is high and slightly to the
    // left. The marker's shade was at 1:1.6, more than twice as far right for its drop, which is why
    // it read as leaning harder down-right than the ink does.
    //
    // These are fractions of the object's width, so the ratio holds at any size: 1:3.3, matching the
    // letters' tight layer.
    readonly property real offXK: 0.045
    readonly property real offYK: 0.150

    implicitWidth: root.srcW
    implicitHeight: root.srcH

    // Hidden capture of the outline, same as the glyph mask next door. Only used when the caller did
    // not hand over a shared capture.
    ShaderEffectSource {
        id: ownGrab
        sourceItem: root.useShared ? null : root.silhouette
        hideSource: false
        visible: false
        live: !root.useShared && root.visible
        smooth: true
        recursive: false
        width: root.srcW
        height: root.srcH
    }
    readonly property var grab: root.useShared ? root.sharedTexture : ownGrab

    Repeater {
        // ===== ONE layer, and that is the whole point for a FILLED shape =====
        //
        // The glyph shadow next door is two layers, and copying that here was what made the shade
        // show as two stacked steps. Two gaussians at different radii (0.17 and 0.42 of the object)
        // produce two DIFFERENT fall-off gradients; both start at the silhouette's edge, but they
        // reach zero at different distances, so the places where each one's slope changes read as
        // visible terraces. A 3 px stroke hides that: at a 10 / 30 px radius both layers have already
        // smeared into one smooth wash long before the eye gets there. An 18 px FILLED diamond does
        // not - its edge is a long straight run with nothing to break up the steps.
        //
        // A filled shape only needs one gaussian. The reason the glyph's edge looks dense is that its
        // mask is mostly empty, so even alpha 1.55 comes out as a thinnish dark wash; a filled shape
        // at that alpha is a black plate. So: a single layer, a radius comparable to the object's own
        // size (the blur has to actually round the rim off - a 1.5 px gaussian on an 18 px shape does
        // nothing and leaves the crisp edge), and an alpha picked for FULL coverage.
        model: [
            // radiusK: gaussian radius as a fraction of the object's width.
            // alpha:   darkness, chosen for a filled silhouette (see above).
            //
            // A wide gaussian also DILUTES: spreading an 18 px block over a 22 px radius drops the
            // peak density, so the shade came out soft and too pale. The alpha is raised to pay that
            // back - a filled shape needs a real darkness to read as a shadow once it is this soft.
            { "radiusK": 0.260, "alpha": 0.80 }
        ]

        delegate: Item {
            id: layerBox
            required property var modelData

            readonly property real radius: Math.max(0.9, root.srcW * layerBox.modelData.radiusK)
            // Padding has to hold the blur skirt AND however far the offset pushes the shade.
            readonly property real room: Math.ceil(layerBox.radius * 2.5 + 4
                                                  + root.srcW * (root.offXK + root.offYK) * 2.2)

            width: root.srcW + 2 * layerBox.room
            height: root.srcH + 2 * layerBox.room
            // Centred on the silhouette (hence -room), then pushed. The padding cancels out, so
            // there is no half-a-box error to make.
            x: -layerBox.room + root.srcW * root.offXK * (1 + 0.9 * root.liftK)
            y: -layerBox.room + root.srcW * root.offYK * (1 + 0.9 * root.liftK)
            opacity: Math.max(0, Math.min(1, root.opacity)) * root.strength
                     * layerBox.modelData.alpha * (1 - 0.55 * root.liftK)
            layer.enabled: (root.useShared || root.silhouette !== null) && root.visible
            layer.smooth: true
            layer.effect: MultiEffect {
                autoPaddingEnabled: true
                blurEnabled: true
                // `blur` is the AMOUNT (0..1 of blurMax) and `blurMax` is the scale it is measured
                // against. Setting only blurMax and leaving blur at its default of 0 is the bug that
                // made this a crisp cut-out for several rounds: the gaussian was never applied at
                // all. blurMax alone does nothing.
                blur: 1.0
                // blurMax is the kernel radius in PHYSICAL pixels, so the design-pixel radius goes
                // through the texel scale (and rising widens it: half of "further off the paper" is
                // the edge going soft, not just pale).
                blurMax: Math.max(3, Math.round(layerBox.radius
                                               * (1 + 1.10 * root.liftK)
                                               * root.texel * 2.0))
            }

            ShaderEffect {
                x: layerBox.room
                y: layerBox.room
                width: root.srcW
                height: root.srcH
                vertexShader: Directories.shader("lyrics/silhouette.vert.qsb")
                fragmentShader: Directories.shader("lyrics/silhouette.frag.qsb")
                property variant source: grab
                property color tint: "#000000"
            }
        }
    }
}
