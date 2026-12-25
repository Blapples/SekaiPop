import QtQuick
import QtQuick.Effects
import Quickshell
import qs.services
import qs.modules.common

Item {
    id: root
    property var theme: null
    readonly property var mt: theme || Theme.of(QsWindow.window)
    property string text: ""
    property int pixelSize: 38
    property color fillColor: "#FFFFFF"
    property color litColor: mt.accentCyan
    property color outlineColor: mt.colBorder
    property real sung: 0
    property bool withFill: false
    // Holographic foil on the sticker (see sticker.frag): 0 for no foil, the line being sung
    // sets it. holoOffset/holoWidth are this word's slice of the line, 0..1, so the ribbon runs
    // across the whole line instead of restarting on every word.
    property real holo: 0
    property real holoTime: 0
    property real holoOffset: 0
    property real holoWidth: 1
    property real holoProgress: 0
    // Subtitle entrance: 0 hides the word behind a soft left-to-right front, 1 is fully there.
    // It is a mask, not a second set of layout tokens, so CJK stays one unbroken phrase.
    property real reveal: 1
    // Number of characters the reveal walks through. One keeps the old whole-word behaviour.
    property int revealCount: 1
    property color holoA: mt.accentCyan
    property color holoB: mt.accentMint
    property real holoSeed: 0
    property real holoEnergy: 0
    // A held word (LyricsMath.emphasis): how much of its lift is in force, 0..1. Zero for every
    // other word, and a zero changes nothing. Where the crest sits is not passed in - it rides the
    // paint front, which the shader already has as `progress`.
    property real emphK: 0
    // A held word's whole-word lift in px (the crest rides on it); see LyricsLine.
    property real emphBase: 0
    // The crest's phase, deliberately allowed past 1 so the wave can travel out of the word.
    property real emphProg: 0
    // Every other sung word: how high each character may float (weights, LyricsMath.riseWeights),
    // the full height in px, the float's phase and the word's share while it falls (sticker.frag).
    property vector4d riseA: Qt.vector4d(0, 0, 0, 0)
    property vector4d riseB: Qt.vector4d(0, 0, 0, 0)
    property real riseN: 0
    property real risePx: 0
    property real riseProg: 0
    property real riseDown: 0
    // The lifted shadow has a clock of its own (LyricsLine): it settles in slower than the paint and
    // lingers a little on the way out, so it never blinks on with the foil.
    property real shadowLift: root.holo
    readonly property real outline: Math.max(1.5, pixelSize * 0.040)
    readonly property real shadowDx: Math.max(2, pixelSize * 0.040)
    readonly property real shadowDy: Math.max(2.5, pixelSize * 0.055)
    readonly property real edge: Math.ceil(outline) + 1
    // The render canvas, which is BIGGER than the item's layout box: it has to hold the outline, the
    // flat shadow's offset and the ring, or those parts are sampled outside the texture. The layout
    // size is the separate `implicitWidth/Height` pair below - the two must not be confused, see the
    // note on `width` further down.
    readonly property real shadowBlurPx: Math.max(9.0, pixelSize * 0.42)
    readonly property real liftPadX: Math.ceil(shadowBlurPx * 1.25 + 8)
    readonly property real liftPadY: Math.ceil(shadowBlurPx * 1.25 + 10)
    readonly property real paintW: Math.ceil(glyph.implicitWidth + 2 * edge + shadowDx + liftPadX)
    readonly property real paintH: Math.ceil(glyph.implicitHeight + 2 * edge + shadowDy + liftPadY)
    implicitWidth: Math.ceil(glyph.implicitWidth + 2 * edge + shadowDx)
    implicitHeight: Math.ceil(glyph.implicitHeight + 2 * edge + shadowDy)
    // What the ROW should reserve for this word: the glyph plus its outline, with none of the
    // shadow's spill. `paintW/paintH` above are the canvas the sticker is drawn on; these are the
    // numbers the layout is allowed to see (LyricsWord.qml pins its Loader to them).
    //
    // Written out from the glyph rather than read back off implicitWidth: once `width` is set on an
    // Item, its implicit width follows that width, so reading it here would hand the layout the
    // padded number all over again.
    readonly property real wordWidth: Math.ceil(glyph.implicitWidth + 2 * edge + shadowDx)
    readonly property real wordHeight: Math.ceil(glyph.implicitHeight + 2 * edge + shadowDy)
    readonly property real texel: (QsWindow.window && QsWindow.window.screen)
        ? QsWindow.window.screen.devicePixelRatio * ShellScale.forScreen(QsWindow.window.screen)
        : (Qt.application.screens.length > 0 ? Qt.application.screens[0].devicePixelRatio : 1)

    // How long the float's ramp is, in px. The lyrics font is monospaced with double-width CJK, so
    // a Han character is two latin letters wide. A CJK word's ramp is 1.3 characters; a latin
    // word's used to be 1.3 LETTERS - half as wide - so its letters snapped up one after another
    // with the spring's overshoot, which read as a judder on fast English. It is now the same
    // physical width as the CJK ramp: 2.6 letters.
    readonly property real riseLenPx: {
        const n = root.text.length
        if (n <= 0) return 0
        const adv = Math.max(1, glyph.implicitWidth / n)
        return /[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/.test(root.text) ? 1.3 * adv : 2.6 * adv
    }

    // The mask is a render target, not layout.
    //
    // It must NOT be sized from a binding that loops through glyph.implicitWidth while the glyph is
    // its child: an Item clamps a Text child to its own width, so sizing the item from the text's
    // measured width and the text from the item's width gives one of them a truncated value - and
    // the truncated one was the GLYPH, not the shadow. The glyph then measured short and the whole
    // canvas came out too small, which is what cut the shadow off at a straight edge.
    //
    // anchorChildren-free, generous interior: the size is fixed from the root's own paint size.
    Item {
        id: mask
        width: root.paintW
        height: root.paintH
        Text {
            id: glyph
            x: root.edge; y: root.edge
            text: root.text
            color: "white"
            font.family: root.mt.lyricsFontStack(LyricsService.lyricFont)
            font.pixelSize: root.pixelSize
            font.weight: Font.DemiBold
            font.styleName: root.mt.fontStyleBold
            onTextChanged: { if (glyphTexture) glyphTexture.scheduleUpdate() }
            onFontChanged: { if (glyphTexture) glyphTexture.scheduleUpdate() }
            onImplicitWidthChanged: { if (glyphTexture) glyphTexture.scheduleUpdate() }
            onImplicitHeightChanged: { if (glyphTexture) glyphTexture.scheduleUpdate() }
        }
    }
    ShaderEffectSource {
        id: glyphTexture
        sourceItem: mask
        hideSource: true
        visible: false
        live: false
        smooth: true
        // The lifted shadow is blended from successive mip levels: a real blur, not a fan of copies.
        mipmap: true
        textureSize: Qt.size(Math.ceil(mask.width * root.texel), Math.ceil(mask.height * root.texel))
        onTextureSizeChanged: scheduleUpdate()
        Component.onCompleted: scheduleUpdate()
    }
    // `live: false` keeps the glyph texture from the one render it was asked for. When the window's
    // graphics are torn down and rebuilt (moving the layer surface between Overlay and Bottom on
    // unpin, a compositor restart, the window being remapped), that texture comes back EMPTY and
    // nothing asks for it again: the lines already on screen drew only their sticker plates, while
    // lines built afterwards were fine. Re-render it whenever the window or its scene graph returns.
    readonly property var hostWindow: root.Window.window
    onHostWindowChanged: glyphTexture.scheduleUpdate()
    Connections {
        target: root.hostWindow
        ignoreUnknownSignals: true
        function onSceneGraphInitialized() { glyphTexture.scheduleUpdate() }
        function onVisibleChanged() { glyphTexture.scheduleUpdate() }
    }
    // ===== the lifted shadow, in two layers =====
    // A shadow this soft cannot be done with one gaussian. A gaussian AVERAGES alpha, so the peak of
    // the result is the source alpha times the ratio of stroke width to kernel width: at a 16 px
    // radius on a two-pixel stroke that is about a sixteenth, and the shadow is invisible no matter
    // how far up its opacity is turned (turning it up over 1.0 only clips the rim).
    //
    // So: a TIGHT layer that keeps the core dense, and a WIDE layer that supplies the haze. They
    // add up to a shadow that is solid under the letters and still fades out well past them - which
    // is how an Apple-style drop shadow reads. Two cheap blurs, not one that has to be both.
    Repeater {
        model: [
            { "blur": 0.34, "alpha": 1.55, "dy": 2.2 },
            { "blur": 1.00, "alpha": 0.85, "dy": 3.4 }
        ]
        delegate: Item {
            id: shadowLayer
            required property var modelData
            // Nothing here may switch OFF while it still has strength: that is what made a line
            // flick as it settled. The guard used to be `shadowLift > 0.004`, and at that number
            // sqrt() still left the tight layer at 0.10 of full - with its alpha of 1.55 that is a
            // 15 % black sheet right under the letters, and the line is drawn at the old slot's
            // 0.36 opacity, so the sheet is what shows THROUGH the glyphs. Cutting it in the frame
            // the lift crossed the threshold stepped the letters 3 % brighter and back (measured
            // offscreen: shadow mass 195773 -> 20528 in one frame, ink mean +14.6).
            //
            // sqrt(lift) reaches zero continuously, so the guard is now exactly zero and the fade
            // runs all the way down by itself. The curve on the opacity below is what makes that
            // honest - see there.
            visible: LyricsService.softShadow && root.shadowLift > 0
            // The layer carries the RESTING offset (down and to the right, as a sticker on a wall
            // would cast); the silhouette shader only adds the extra distance a lifted column gains.
            // Both used to apply a full offset, which threw the shadow so far off that it read as a
            // symmetrical cloud around the letters instead of one under them.
            x: root.shadowDx * 0.8
            y: root.shadowDy * shadowLayer.modelData.dy
            width: root.paintW
            height: root.paintH
            // sqrt, not linear. The line this shadow belongs to is DIMMED as it leaves the stage
            // (pose opacity x dim, about 0.62), so a linear ramp had the outgoing line's soft shadow
            // down to half strength at the very moment it should still be readable - it lost to the
            // crisp shadow of the line below. sqrt puts the soft shadow on screen early: at half way
            // through the hand-over it is at 0.76 of full instead of 0.5, and the hard shadow in the
            // shader is scaled by the complement so the two always add up to one shadow, never two.
            // sqrt OF A SMOOTHSTEP, not of the lift itself.
            //
            // Plain sqrt has an infinite slope at zero. It reaches zero continuously, so nothing
            // jumps - but in the last few frames of a settle the lift is 0.03, 0.02, 0.01, 0.003,
            // and sqrt turns those into 0.17, 0.13, 0.10, 0.055: still steps of 4-6 % of a 1.55
            // alpha sheet, which is a visible last tick right as the line comes to rest.
            // smoothstep first flattens both ends, and sqrt then puts the mid-range back where it
            // was - at half lift the value is 0.707 either way, so the hand-over is unchanged and
            // only the two ends get their shoulders. The complement in sticker.frag is written from
            // this same expression; the two must stay equal or the shadow stops summing to one.
            readonly property real liftS: {
                const x = Math.max(0, Math.min(1, root.shadowLift))
                return x * x * (3 - 2 * x)
            }
            // Item opacity is clamped to 1 (measured: opacity 1.55 reads back as 1), so an alpha over
            // one only makes the layer reach full SOONER: the tight layer (1.55) is at full strength
            // from about four tenths of the lift on. Written out here so the number on screen is the
            // number in the code; sticker.frag's hard-shadow complement is taken from this same
            // clamped curve of the tight layer, or the two overlap through the middle of the hand-over.
            opacity: Math.min(1, Math.sqrt(liftS) * shadowLayer.modelData.alpha)

            layer.enabled: true
            layer.smooth: true
            // The layer's texture has to be the PAINT size, not the item's layout size. `layer.enabled`
            // defaults the texture to the item's own bounds, so a shadow drawn past the item's right or
            // bottom edge was simply not in the texture - the blur then had nothing to fade with and the
            // shadow stopped at the layout box.
            layer.textureSize: Qt.size(Math.ceil(root.paintW * root.texel),
                                       Math.ceil(root.paintH * root.texel))
            layer.effect: MultiEffect {
                // Auto padding ON. With it off the kernel samples past the layer's texture and Qt
                // clamps to the edge pixel, which smears the layer's rectangle into a visible box.
                autoPaddingEnabled: true
                blurEnabled: true
                blur: shadowLayer.modelData.blur
                // blurMax is the kernel radius in PHYSICAL pixels, so the design-pixel radius has to
                // go through the texel scale or the haze shrinks on a scaled screen.
                blurMax: Math.max(8, Math.round(root.shadowBlurPx * root.texel * 1.9))
            }

            // The silhouette comes from a shader, not from a Text: a held word is not merely raised,
            // it comes up under a crest that travels along it, so every column of the glyph sits at
            // a different height. A flat copy of the text blurred underneath kept its own shape
            // while the letters rippled, and the two visibly disagreed. This pass applies the same
            // displacement as the sticker itself (sticker_shadow.frag), so the two cannot drift.
            ShaderEffect {
                anchors.fill: parent
                vertexShader: Directories.shader("lyrics/sticker_shadow.vert.qsb")
                fragmentShader: Directories.shader("lyrics/sticker_shadow.frag.qsb")
                property variant source: glyphTexture
                property vector2d canvasSize: Qt.vector2d(width, height)
                property vector2d shadowOffset: Qt.vector2d(root.shadowDx, root.shadowDy)
                property real glyphStart: root.edge
                property real glyphWidth: Math.max(1, glyph.implicitWidth)
                property real emphK: root.emphK
                property real emphBase: root.emphBase
                property real emphProg: root.emphProg
                property real emphAdvance: root.text.length > 0
                    ? Math.max(1, glyph.implicitWidth / root.text.length) : 1
                property vector4d riseA: root.riseA
                property vector4d riseB: root.riseB
                property real riseN: root.riseN
                property real risePx: root.risePx
                property real riseProg: root.riseProg
                property real riseDown: root.riseDown
                property real riseLen: root.riseLenPx
            }
        }
    }
    // ===== the foil's coloured bounce =====
    //
    // This is a LAYER, not a few extra taps inside the sticker shader - and that is the whole
    // point. The black shadow above is a MultiEffect gaussian; a shadow that soft cannot be
    // reproduced by summing texture taps, and the attempt showed: sixteen taps on a golden spiral
    // only made twelve earlier stamps look fuzzier, and the patch still read as several offset
    // copies of the letter rather than as light on paper.
    //
    // So the colour gets exactly the treatment the shadow gets: a silhouette pass
    // (foil_cast.frag draws the glyph, lifted by the same crest, in the film's hue), a real
    // gaussian on top of it, and the result sits UNDER the letters. The two materials then share
    // one blur signature instead of disagreeing.
    Item {
        id: foilCast
        visible: LyricsService.foilGlow && root.emphK > 0.004
        // The light falls down and to the right, the same way the shadow does - and it has to be
        // pushed further than the shadow is, or the blur swallows the offset and the patch reads as
        // a halo all the way round the letter instead of light lying on the paper below it.
        //
        // Both the offset and the blur follow the CREST, not just the fact that the word is held:
        // as the wave lifts a column further off the paper, the light it throws lands further away and
        // spreads wider. Same reasoning as ContactShadow's `lift` - displacement grows with height.
        // `emphK` is 0..1 for how much of the lift is in force, so it scales both directly.
        readonly property real liftK: Math.max(0, Math.min(1, root.emphK))
        // A little closer than the black shadow: bounced light lands near what threw it.
        x: (Math.max(2, root.pixelSize * 0.07) + root.pixelSize * 0.045 * liftK)
        y: (Math.max(3, root.pixelSize * 0.10) + root.pixelSize * 0.06 * liftK)
        width: root.paintW
        height: root.paintH
        // ...and it thins as it goes: the same light over more paper.
        opacity: Math.min(1, root.emphK) * (1 - 0.22 * liftK)

        layer.enabled: visible
        layer.smooth: true
        layer.textureSize: Qt.size(Math.ceil(root.paintW * root.texel),
                                   Math.ceil(root.paintH * root.texel))
        layer.effect: MultiEffect {
            autoPaddingEnabled: true
            blurEnabled: true
            // Wide, but not so wide that it drowns its own offset: this is light on paper a few
            // pixels away from the sticker, and it must still read as being UNDER it.
            blur: 0.75
            // Widening with the crest: a column that has come up throws a softer patch.
            blurMax: Math.max(8, Math.round(root.shadowBlurPx * (1 + 0.35 * foilCast.liftK)
                                            * root.texel * 1.1))
        }

        ShaderEffect {
            anchors.fill: parent
            vertexShader: Directories.shader("lyrics/foil_cast.vert.qsb")
            fragmentShader: Directories.shader("lyrics/foil_cast.frag.qsb")
            property variant source: glyphTexture
            property vector2d canvasSize: Qt.vector2d(width, height)
            property real glyphStart: root.edge
            property real glyphWidth: Math.max(1, glyph.implicitWidth)
            property real emphK: root.emphK
                property real emphBase: root.emphBase
            property real emphProg: root.emphProg
            property color litColor: root.litColor
            property real emphAdvance: root.text.length > 0
                ? Math.max(1, glyph.implicitWidth / root.text.length) : 1
        }
    }
    ShaderEffect {
        width: root.paintW; height: root.paintH
        vertexShader: Directories.shader("lyrics/sticker.vert.qsb")
        fragmentShader: Directories.shader("lyrics/sticker.frag.qsb")
        property variant source: glyphTexture
        property vector2d canvasSize: Qt.vector2d(width, height)
        property vector2d shadowOffset: Qt.vector2d(root.shadowDx, root.shadowDy)
        property real outlineRadius: root.outline
        property real progress: root.withFill ? Math.max(0, Math.min(1, root.sung)) : 0
        property real glyphStart: root.edge
        property real glyphWidth: Math.max(1, glyph.implicitWidth)
        property color baseColor: root.fillColor
        property color litColor: root.litColor
        property color borderColor: LyricsService.outlineShadow ? root.outlineColor
            : Qt.rgba(root.outlineColor.r, root.outlineColor.g, root.outlineColor.b, 0)
        property real holo: LyricsService.holoPaint ? root.holo : 0
        property real holoTime: root.holoTime
        property real holoOffset: root.holoOffset
        property real holoWidth: root.holoWidth
        property real holoProgress: root.holoProgress
        property real reveal: root.reveal
        property int revealCount: root.revealCount
        property color holoA: root.holoA
        property color holoB: root.holoB
        property real holoSeed: root.holoSeed
        property real holoEnergy: root.holoEnergy
        property real shadowLift: LyricsService.softShadow ? root.shadowLift : 0
        property real emphK: root.emphK
                property real emphBase: root.emphBase
        property real emphProg: root.emphProg
        property vector4d riseA: root.riseA
        property vector4d riseB: root.riseB
        property real riseN: root.riseN
        property real risePx: root.risePx
        property real riseProg: root.riseProg
        property real riseDown: root.riseDown
        property real riseLen: root.riseLenPx
        // One glyph's advance in texture pixels: how wide the crest is, so it is one letter being
        // lifted whether that is eight latin letters or five CJK characters.
        property real emphAdvance: root.text.length > 0
            ? Math.max(1, glyph.implicitWidth / root.text.length) : 1
    }
}
