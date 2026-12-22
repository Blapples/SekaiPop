.pragma library

// The shell's own font (issue #162; docs/SHELL-FONT.md). ThemeSet.qml reads the setting
// `appearance.shellFont` through these, and every text in the shell reads ThemeSet's
// `fontFamily`. No QML here, so tests/shell-font-test can run it under node.
//
// "" (the default) is the shell's own font. A family that isn't installed, or that Qt
// can't see (installed after the shell started), falls back to it too, so a preset or a
// dotfiles sync from another machine never leaves the shell in Qt's fallback font.

// The font the shell is designed in. Free since Nov 2025 on Google Fonts (SIL Open Font
// License); install.sh installs it, or drop the .ttf in ~/.local/share/fonts.
var DEFAULT_FAMILY = "Google Sans Flex";

// The style every bold text asks for next to `font.weight: Font.ExtraBold`. Google Sans
// Flex is a variable font and Qt doesn't always pick the instance you want from the weight
// alone, so the style is named outright. Black was too heavy at the small sizes (the
// 7-10px pill text clogs up). See what yours has with:  fc-list "Google Sans Flex" style
var DEFAULT_BOLD_STYLE = "ExtraBold";

// The desktop lyrics stickers are designed in this family; the lyrics font picker can
// override it, and the shell font is the fallback when it is not installed.
var LYRICS_FAMILY = "Maple Mono NF CN";

// The font stack for lyric text: the picked family (or LYRICS_FAMILY), then the shell font.
function lyricsStack(chosen, shellFamily) {
    // One family only: QML font.family takes a single name, and a comma-joined
    // stack matches no installed font, so the choice silently did nothing.
    return clean(chosen) !== "" ? clean(chosen) : LYRICS_FAMILY;
}

// A typed or saved name, tidied: a string, spaces trimmed. Anything else is "".
function clean(name) {
    if (typeof name !== "string")
        return "";
    return name.trim();
}

// The installed family `chosen` names (any case), spelled as installed, or "" when there
// is none. `installed`: a list of family names (Qt.fontFamilies()).
function find(chosen, installed) {
    var c = clean(chosen).toLowerCase();
    if (c === "" || !installed)
        return "";
    for (var i = 0; i < installed.length; i++) {
        if (String(installed[i]).toLowerCase() === c)
            return String(installed[i]);
    }
    return "";
}

// The family the shell's texts use: the chosen one when it is installed, else `fallback`
// (DEFAULT_FAMILY when not given).
function resolve(chosen, installed, fallback) {
    var f = find(chosen, installed);
    if (f !== "")
        return f;
    return fallback !== undefined ? fallback : DEFAULT_FAMILY;
}

// True when a family was chosen and it can't be used (so the Settings can say so).
function missing(chosen, installed) {
    return clean(chosen) !== "" && find(chosen, installed) === "";
}

// The style name bold texts ask for in `family`. The named style is the default font's
// own; another font may have no style of that name, so it gets "" and its weight alone
// (`font.weight: Font.ExtraBold`, set beside every bold style) picks the face.
function boldStyle(family, defaultFamily, defaultStyle) {
    var d = defaultFamily !== undefined ? defaultFamily : DEFAULT_FAMILY;
    var s = defaultStyle !== undefined ? defaultStyle : DEFAULT_BOLD_STYLE;
    return String(family).toLowerCase() === String(d).toLowerCase() ? s : "";
}
