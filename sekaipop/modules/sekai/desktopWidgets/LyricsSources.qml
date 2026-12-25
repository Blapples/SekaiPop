import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick.Effects
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// The lyrics source picker: where the words of the song come from, and what each place
// found for the song that is on now.
//
//   Auto        the best provider for each song (word by word over synced, then the one
//               cut to the song's length). This is the way it starts.
//   a provider  use that one whenever it has the song (the best of the others when it does
//               not). Each row says what it found: WORD BY WORD, SYNCED, Not found, or
//               Unreachable (a click on "Try again" asks them all again). The rows are in the
//               order the providers are liked: Boidu first (see LyricsService.providers).
//               The same choice is in Settings -> Desktop, under the Lyrics switch.
//
// Opened by the "sources" key that appears when you point at the lyrics (LyricsWidget.qml)
// or `qs -c sekaipop ipc call lyrics picker`. It is the same card as the desktop's
// right-click menu (DesktopMenu.qml) in a full-screen transparent Overlay window that
// exists only while it is open, so a click anywhere else (or Esc) closes it. The service
// side is services/LyricsService.qml (`preferred`, `sourceStates`, `providers`).
PanelWindow {
    id: win

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    // A local copy of this monitor's theme, so the lyrics appearance
    // choice (light / dark / auto) only repaints the lyrics surfaces.
    readonly property var baseTheme: ThemeSet {
        pal: Theme.of(win.screen).pal
        darkOverride: LyricsService.lyricsDark
    }
    // With cover colour on, the picker wears the lyrics' cover palette (LyricsWidget publishes it),
    // so the two read as one thing; a local copy, nothing else is repainted.
    readonly property var coverTheme: ThemeSet {
        pal: LyricsService.coverPal || ThemeService.palette
        darkOverride: LyricsService.lyricsDark
    }
    readonly property var mt: (LyricsService.coverColor && LyricsService.coverPal) ? win.coverTheme : win.baseTheme

    readonly property string wantedScreen: LyricsService.pickerScreen
    screen: Quickshell.screens.find(s => s.name === win.wantedScreen) ?? DesktopMonitors.fallbackScreen

    readonly property real uiScale: ShellScale.forScreen(win.screen)
    readonly property real roomW: win.width / win.uiScale
    readonly property real roomH: win.height / win.uiScale

    // Where the lyrics card is, in the same design pixels as pickerX. The source list opens
    // clear of the widget itself (above when there is room, below otherwise) instead of being
    // forced over it by the screen edge.
    readonly property bool anchored: LyricsService.pickerY >= 0
    readonly property real anchorTop: LyricsService.pickerY
    readonly property real anchorBottom: LyricsService.pickerY + Math.max(0, LyricsService.pickerH)
    readonly property real aboveRoom: win.anchored ? Math.max(0, win.anchorTop - 6 - 8) : 0
    readonly property real belowRoom: win.anchored ? Math.max(0, win.roomH - win.anchorBottom - 6 - 8) : 0

    // The three preferences fold away: the picker is mainly for choosing a source and should
    // not grow a row longer every time another switch is added.
    property bool optionsOpen: false
    // The sources with nothing for this song, folded into one line under the list.
    property bool restOpen: false
    // Searching by hand, under the title: opens by itself when nothing was found.
    property bool searchOpen: false
    // The picker's own language (Settings > Menu language): English or Chinese.
    readonly property bool menuZh: LyricsService.menuLang === "zh"
    function tr(en, zh) { return win.menuZh ? zh : en }
    readonly property var providerNamesEn: ({
        spicy: "Apple Music", netease: "NetEase Cloud Music", qq: "QQ Music", kuwo: "Kuwo Music",
        boidu: "Boidu", lyricsplus: "LyricsPlus", lrclib: "LRCLIB",
        youtubemusic: "YouTube Music", simpmusic: "SimpMusic", kugou: "Kugou Music"
    })
    readonly property var providerNamesZh: ({
        spicy: "苹果音乐 Apple Music", netease: "网易云音乐", qq: "QQ 音乐", kuwo: "酷我音乐",
        boidu: "Boidu 歌词库", lyricsplus: "LyricsPlus 歌词库", lrclib: "LRCLIB 歌词库",
        youtubemusic: "YouTube Music", simpmusic: "SimpMusic 歌词库", kugou: "酷狗音乐"
    })
    function providerLabel(id, fallback) {
        const names = win.menuZh ? win.providerNamesZh : win.providerNamesEn
        return names[id] || fallback
    }
    // Apple Music (Spicy Lyrics) key guidance, kept inside the picker itself: no key -> a
    // link to the developer dashboard and a field to paste it; a refused key -> the same field
    // opens again so it can be replaced. The key itself lives in settings.json, never here.
    property bool keyOpen: false
    property string keyDraft: ""
    // Settings is its own page, so the source list does not grow a row every time a switch is added.
    property bool settingsOpen: false
    property bool langOpen: false
    // Settings > Lyrics font: a subpage like the language picker.
    property bool fontOpen: false
    property var fontList: []
    property string fontFilter: ""
    property bool fontInstalling: false
    property bool fontFailed: false
    property string fontInstallOut: ""
    property string fontStatus: ""
    property bool mapleInstalled: false
    readonly property var filteredFonts: {
        const q = win.fontFilter.trim().toLowerCase()
        const list = win.fontList || []
        return q === "" ? list : list.filter(f => f.toLowerCase().indexOf(q) >= 0)
    }
    readonly property string lyricFontStack: mt.lyricsFontStack(LyricsService.lyricFont)
    readonly property string lyricLabel: LyricsService.lyricFont === "" ? win.tr("Default", "默认") : LyricsService.lyricFont
    function refreshFonts() {
        const seen = {}
        const out = []
        for (const f of Qt.fontFamilies()) {
            if (typeof f !== "string" || f === "" || f.charAt(0) === "." || seen[f])
                continue
            seen[f] = true
            out.push(f)
        }
        out.sort((a, b) => a.localeCompare(b))
        win.fontList = out
        win.mapleInstalled = out.indexOf("Maple Mono NF CN") >= 0
    }
    function openFontPage() {
        win.fontOpen = true
        win.fontStatus = ""
        win.fontFailed = false
        win.fontFilter = ""
        if (fontSearch)
            fontSearch.text = ""
        win.refreshFonts()
    }
    function chooseFont(name) {
        LyricsService.setLyricFont(name)
        win.fontOpen = false
    }
    function startFontInstall() {
        if (win.fontInstalling)
            return
        if (win.mapleInstalled) {
            win.chooseFont("Maple Mono NF CN")
            return
        }
        win.fontInstalling = true
        win.fontStatus = ""
        win.fontFailed = false
        win.fontInstallOut = ""
        fontInstall.running = true
    }
    function finishFontInstall(code) {
        win.fontInstalling = false
        const out = win.fontInstallOut
        const last = out.split("\n").map(s => s.trim()).filter(s => s !== "").pop() || ""
        if (code === 0 && last.indexOf("installed") === 0) {
            if (last === "installed-now" || last === "installed-unregistered")
                LyricsService.loadUserFonts()
            win.fontStatus = win.tr("Installed", "已安装")
            win.fontFailed = false
            LyricsService.setLyricFont("Maple Mono NF CN")
            fontListRefresh.restart()
        } else {
            win.fontFailed = true
            win.fontStatus = last.indexOf("download-failed") === 0
                ? win.tr("Download failed", "下载失败")
                : win.tr("Install failed", "安装失败")
        }
    }
    function openMapleRelease() {
        Qt.openUrlExternally("https://github.com/subframe7536/maple-font/releases/latest")
    }
    Process {
        id: fontInstall
        running: false
        command: ["sh", Directories.script("lyrics/install-maple-font.sh")]
        stdout: StdioCollector {
            onStreamFinished: win.fontInstallOut = String(text).trim()
        }
        onExited: (code, status) => {
            Qt.callLater(() => win.finishFontInstall(code))
        }
    }
    Timer {
        id: fontListRefresh
        interval: 250
        onTriggered: win.refreshFonts()
    }
    readonly property var translationLangs: [
        { id: "zh-CN", label: "简体中文", sourceFirst: true }, { id: "zh-TW", label: "繁體中文", sourceFirst: true }, { id: "en", label: "English" },
        { id: "ja", label: "日本語" }, { id: "ko", label: "한국어" }, { id: "fr", label: "Français" },
        { id: "de", label: "Deutsch" }, { id: "es", label: "Español" }, { id: "pt", label: "Português" },
        { id: "it", label: "Italiano" }, { id: "ru", label: "Русский" }, { id: "uk", label: "Українська" },
        { id: "pl", label: "Polski" }, { id: "nl", label: "Nederlands" }, { id: "tr", label: "Türkçe" },
        { id: "ar", label: "العربية" }, { id: "fa", label: "فارسی" }, { id: "hi", label: "हिन्दी" },
        { id: "th", label: "ไทย" }, { id: "vi", label: "Tiếng Việt" }, { id: "id", label: "Bahasa Indonesia" },
        { id: "ms", label: "Bahasa Melayu" }, { id: "sv", label: "Svenska" }, { id: "da", label: "Dansk" },
        { id: "no", label: "Norsk" }, { id: "fi", label: "Suomi" }, { id: "cs", label: "Čeština" },
        { id: "hu", label: "Magyar" }, { id: "ro", label: "Română" }, { id: "el", label: "Ελληνικά" },
        { id: "he", label: "עברית" }
    ]
    function langNote(id) {
        if (id === "zh-CN")
            return win.tr("source first", "源优先")
        if (id === "zh-TW")
            return win.tr("source first · Simplified → Traditional", "源优先 · 简转繁")
        return ""
    }
    function langLabel(id) {
        const l = win.translationLangs.find(x => x.id === id)
        if (!l) return id
        // The note (source first / Simplified -> Traditional) lives on the language chips, not in
        // this row: spelling it out here ran into the row's title on the 360 px card.
        return l.label
    }
    function translationStatusText() {
        if (!LyricsService.showTranslation)
            return win.tr("Translation is off", "翻译已关闭")
        const provider = win.providerLabel(LyricsService.source, LyricsService.providerName(LyricsService.source))
        switch (LyricsService.translationOrigin) {
        case "machine": return win.tr("Machine translation", "机器翻译")
        case "source": return win.tr("Source translation (" + provider + ")",
            "歌词源翻译（" + provider + "）")
        case "asking": return win.tr("Machine translating…", "正在机器翻译…")
        case "off": return win.tr("Off", "已关闭")
        default: return win.tr("None", "暂无")
        }
    }
    readonly property string spicyKey: String(SettingsService.get("lyrics.spicyKey") || "").trim()
    readonly property string spicyKind: win.kinds["spicy"] ?? ""
    readonly property bool keyNeeded: win.spicyKind === "key" || win.spicyKind === "badkey"
    function openKeyPanel() {
        win.keyDraft = win.spicyKey
        win.keyOpen = true
        keyField.text = win.keyDraft
        Qt.callLater(() => {
            keyField.forceActiveFocus()
            keyField.selectAll()
        })
    }
    function saveKey() {
        // The field is the source of truth: `keyDraft` is only seeded when the panel opens and
        // is not updated by typing, so reading it here saved the old (usually empty) key.
        const key = keyField.text.trim()
        win.keyDraft = key
        LyricsService.setSpicyKey(key)
        win.keyOpen = false
    }
    function openKeyDashboard() {
        Qt.openUrlExternally(LyricsService.spicyDashboardUrl)
    }
    function submitSearch() {
        if (titleField.text.trim() === "") {
            titleField.forceActiveFocus()
            return
        }
        LyricsService.searchAs(artistField.text, titleField.text)
        win.searchOpen = false
    }
    onSearchOpenChanged: {
        if (win.searchOpen) {
            titleField.text = LyricsService.queryTitle
            artistField.text = LyricsService.queryArtist
            titleField.forceActiveFocus()
            titleField.selectAll()
        } else {
            escCatcher.forceActiveFocus()
        }
    }

    // What a source found for the song that is on: "word" | "synced" | "loading" | "none" |
    // "absent" | "offline" | "throttled" | "key" | "badkey" | "" (not asked - after a
    // cache hit only the one used is known).
    function kindOf(id) {
        // A source resting because the service told us to slow down: say that, not "not found"
        // (the probe's own summary would overwrite it otherwise).
        if (LyricsService.cooling(id))
            return "throttled"
        const s = LyricsService.sourceStates[id]
        if (s !== undefined)
            return s
        return LyricsService.source === id ? LyricsService.sourceKind : ""
    }
    // The list shows what can be picked for this song first - word by word, then whole line,
    // then the ones still looking - and the source this song is set to even when it came up
    // empty. Everything else folds away. Within a kind, the providers keep their liked order.
    readonly property var kinds: {
        const m = {}
        const _ = LyricsService.sourceStates   // re-evaluate on every probe update
        const __ = LyricsService.source
        for (const p of LyricsService.providers)
            m[p.id] = win.kindOf(p.id)
        return m
    }
    function shownInMain(id) {
        const k = win.kinds[id]
        return k === "word" || k === "synced" || k === "loading" || k === "key" || k === "badkey"
            || LyricsService.effectivePreferred === id
            || LyricsService.trackSources[LyricsService.trackId] === id
    }
    readonly property var mainIds: {
        const rank = { word: 0, synced: 1, loading: 2 }
        const ids = LyricsService.providers.map(p => p.id).filter(id => win.shownInMain(id))
        return ids.map((id, i) => ({ id: id, i: i, r: rank[win.kinds[id]] ?? 3 }))
            .sort((a, b) => a.r - b.r || a.i - b.i).map(o => o.id)
    }
    readonly property var restIds: LyricsService.providers.map(p => p.id).filter(id => !win.shownInMain(id))
    readonly property string restLabel: {
        const n = win.restIds.length
        const down = win.restIds.filter(id => win.kinds[id] === "offline" || win.kinds[id] === "throttled").length
        const empty = win.restIds.filter(id => win.kinds[id] === "none" || win.kinds[id] === "absent").length
        if (down > 0)
            return win.tr("other " + n + " · " + down + " unreachable", "其余 " + n + " 个 · " + down + " 个连不上")
        return empty === n
            ? win.tr("other " + n + " do not have this song", "其余 " + n + " 个没有这首歌")
            : win.tr("other " + n, "其余 " + n + " 个")
    }
    // The small line under a source's name: only what is true for this song.
    function noteFor(id) {
        if (LyricsService.trackSources[LyricsService.trackId] === id)
            return win.tr("remembered for this song", "已记住：这首歌用它")
        if (LyricsService.source !== id || LyricsService.status !== "ready")
            return ""
        switch (LyricsService.translationOrigin) {
        case "source": return win.tr("showing · with translation", "正在显示 · 带翻译")
        case "machine": return win.tr("showing · machine translated", "正在显示 · 机器翻译")
        case "asking": return win.tr("showing · machine translating…", "正在显示 · 正在机器翻译…")
        default: return win.tr("showing", "正在显示")
        }
    }
    onOptionsOpenChanged: if (win.optionsOpen) settleScroll.restart()

    visible: LyricsService.pickerOpen

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "sekaipop-lyrics-sources"
    WlrLayershell.keyboardFocus: LyricsService.pickerOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Click anywhere outside the card: close.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: LyricsService.closePicker()
    }

    Item {
        id: escCatcher
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: LyricsService.closePicker()
    }

    Component.onCompleted: { win.refreshFonts(); card.pop() }

    onVisibleChanged: {
        if (win.visible) {
            win.optionsOpen = false
            win.settingsOpen = false
            win.langOpen = false
            win.fontOpen = false
            win.restOpen = false
            win.searchOpen = LyricsService.status === "none"
            card.pop()
        }
    }

    // One input of the search box.
    component SearchField: Rectangle {
        id: field
        property alias text: input.text
        property string hint: ""
        signal submitted()
        function forceActiveFocus() { input.forceActiveFocus() }
        function selectAll() { input.selectAll() }
        height: 30
        radius: 9
        color: mt.surfaceHover
        border.width: input.activeFocus ? 1.5 : 0
        border.color: mt.accentCyan
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: mt.ink
            selectionColor: mt.accentCyan
            selectedTextColor: mt.surface
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            selectByMouse: true
            onAccepted: field.submitted()
            Keys.onEscapePressed: win.searchOpen = false
            Keys.onTabPressed: field.nextInChain()
        }
        signal nextInChain()
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: input.text === ""
            text: field.hint
            color: mt.inkSub
            opacity: 0.7
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }


    // A password-style field for the Spicy Lyrics key, kept inside the picker's own card.
    component KeyField: Rectangle {
        id: field
        property alias text: input.text
        signal submitted()
        function forceActiveFocus() { input.forceActiveFocus() }
        function selectAll() { input.selectAll() }
        height: 30
        radius: 9
        color: mt.surfaceDivider
        border.width: input.activeFocus ? 1.5 : 0
        border.color: mt.accentCyan
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            echoMode: TextInput.Password
            color: mt.ink
            selectionColor: mt.accentCyan
            selectedTextColor: mt.surface
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
            selectByMouse: true
            onAccepted: field.submitted()
            Keys.onEscapePressed: win.keyOpen = false
        }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            visible: input.text === ""
            text: win.tr("Paste your Spicy Lyrics key", "粘贴 Spicy Lyrics 密钥")
            color: mt.inkSub
            opacity: 0.7
            font.family: mt.fontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }

    component SettingRow: Item {
        id: row
        property string title: ""
        property string value: ""
        property bool accent: false
        signal clicked()
        width: parent ? parent.width : 360
        height: 42
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            radius: 9
            color: mt.surfaceHover
            opacity: area.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 110 } }
        }
        Text {
            id: titleText
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: row.title
            color: mt.ink
            font.family: mt.fontFamily
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.left: titleText.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: row.value
            color: row.accent ? mt.accentCyan : mt.inkSub
            font.family: mt.fontFamily
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.clicked()
        }
    }

    // One line of the list: its logo, the name, and on the right what it found.
    component SourceRow: Item {
        id: row

        // The picker's theme (its cover palette with cover colour on), or this monitor's own.
        readonly property var mt: win.mt

        property string name: ""
        property string note: ""          // under the name, small
        property string logo: ""          // file id under assets/images/lyrics-sources
        property string kind: ""          // "word" | "synced" | "loading" | "none" | "offline" | "throttled" | ""
        property bool selected: false
        property bool inUse: false
        property bool autoChoice: false
        signal picked
        signal retry

        readonly property bool dim: row.kind === "none" || row.kind === "offline" || row.kind === "throttled"
        readonly property bool selectable: row.autoChoice || row.kind === "word" || row.kind === "synced"
            || row.kind === "key" || row.kind === "badkey"

        // Two lines when there is something true to say about this song, one otherwise.
        height: row.note !== "" ? 40 : 34

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            radius: 9
            color: row.selected ? mt.surfaceTint : mt.surfaceHover
            opacity: row.selected ? 1 : (area.containsMouse ? 1 : 0)

            Behavior on opacity {
                NumberAnimation { duration: 110 }
            }
            Behavior on color {
                ColorAnimation { duration: 150 }
            }
        }

        // The chosen row is marked by the wash and a short bar on the left, not a radio ring.
        Rectangle {
            x: 5
            anchors.verticalCenter: parent.verticalCenter
            width: 3
            height: 20
            radius: 1.5
            color: mt.accentCyan
            opacity: row.selected ? (row.dim ? 0.45 : 1) : 0
            scale: row.selected ? 1 : 0.6

            Behavior on opacity {
                NumberAnimation { duration: 140 }
            }
            Behavior on scale {
                NumberAnimation { duration: 160; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
            }
        }

        // The source's own mark: a brand logo for the providers, a spark for Auto.
        Item {
            id: mark
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18

            Image {
                anchors.fill: parent
                visible: !row.autoChoice && row.logo !== ""
                source: row.logo !== "" ? "file://" + Directories.asset("images/lyrics-sources/" + row.logo + ".svg") : ""
                sourceSize: Qt.size(36, 36)
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                opacity: row.inUse ? 1.0 : (row.dim ? 0.4 : 0.62)
                layer.enabled: row.logo !== "" && !row.autoChoice
                layer.effect: MultiEffect {
                    saturation: row.inUse ? 0 : -1

                    Behavior on saturation {
                        NumberAnimation { duration: 160 }
                    }
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: row.autoChoice
                name: "auto_awesome"
                size: 16
                color: row.selected ? mt.accentCyan : mt.inkSub
                opacity: row.dim ? 0.5 : 1.0
            }
        }

        Column {
            anchors.left: mark.right
            anchors.leftMargin: 9
            anchors.right: status.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter

            Text {
                width: parent.width
                text: row.name
                elide: Text.ElideRight
                color: mt.ink
                opacity: row.dim ? 0.45 : 1
                font.family: mt.fontFamily
                font.pixelSize: 15
                font.weight: (row.inUse || row.selected) ? Font.ExtraBold : Font.DemiBold
                font.styleName: (row.inUse || row.selected) ? mt.fontStyleBold : ""
            }

            Text {
                visible: row.note !== ""
                width: parent.width
                text: row.note
                elide: Text.ElideRight
                color: mt.inkSub
                font.family: mt.fontFamily
                font.pixelSize: 11
            }
        }

        // what it found
        Row {
            id: status
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            Text {
                visible: row.kind === "offline"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Unreachable", "连不上")
                color: mt.inkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }

            Text {
                visible: row.kind === "offline"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Try again", "重试")
                color: mt.accentCyan
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.underline: retryArea.containsMouse

                MouseArea {
                    id: retryArea
                    anchors.fill: parent
                    anchors.margins: -5
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: row.retry()
                }
            }

            Text {
                visible: row.kind === "throttled"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Rate limited · try again later", "限流 · 稍后再试")
                color: mt.inkSub
                opacity: 0.8
                font.family: mt.fontFamily
                font.pixelSize: 12
            }

            Text {
                visible: row.kind === "throttled"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Try again", "重试")
                color: mt.accentCyan
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.underline: throttleRetry.containsMouse

                MouseArea {
                    id: throttleRetry
                    anchors.fill: parent
                    anchors.margins: -5
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: row.retry()
                }
            }

            Text {
                visible: row.kind === "absent"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Not provided", "官方不提供")
                color: mt.inkSub
                opacity: 0.7
                font.family: mt.fontFamily
                font.pixelSize: 12
            }

            Text {
                visible: row.kind === "none"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Not found", "没找到")
                color: mt.inkSub
                opacity: 0.7
                font.family: mt.fontFamily
                font.pixelSize: 12
            }

            Text {
                visible: row.kind === "key"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Needs key", "需要密钥")
                color: mt.accentCyan
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }

            Text {
                visible: row.kind === "badkey"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Key not accepted", "密钥无效")
                color: mt.accentCyan
                font.family: mt.fontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }

            Text {
                visible: row.kind === "loading"
                anchors.verticalCenter: parent.verticalCenter
                text: win.tr("Looking…", "正在查找…")
                color: mt.inkSub
                font.family: mt.fontFamily
                font.pixelSize: 12
            }

            Rectangle {
                visible: row.kind === "word" || row.kind === "synced"
                anchors.verticalCenter: parent.verticalCenter
                width: badge.implicitWidth + 16
                height: 22
                radius: 11
                color: row.kind === "word"
                    ? Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.2)
                    : Qt.rgba(mt.ink.r, mt.ink.g, mt.ink.b, 0.12)

                Text {
                    id: badge
                    anchors.centerIn: parent
                    text: row.kind === "word" ? win.tr("WORD BY WORD", "逐字") : win.tr("SYNCED", "整行")
                    color: row.kind === "word" ? mt.accentCyan : mt.ink
                    font.family: mt.fontFamily
                    font.pixelSize: 10
                    font.weight: Font.ExtraBold
                    font.letterSpacing: 0.8
                }
            }
        }

        MouseArea {
            id: area
            anchors.fill: parent
            z: -1
            enabled: row.selectable
            hoverEnabled: row.selectable
            cursorShape: row.selectable ? Qt.PointingHandCursor : Qt.ArrowCursor
            acceptedButtons: row.selectable ? Qt.LeftButton : Qt.NoButton
            onClicked: row.picked()
        }
    }

    ScaleHost {
        anchors.fill: parent
        factor: win.uiScale

        Pill {
            id: card

            readonly property real innerWidth: 360
            readonly property real wantX: LyricsService.pickerX < 0 ? win.roomW / 2 : LyricsService.pickerX
            readonly property real chromeH: 10 + card.ringWidth * 2 + mt.shadowOffset
            readonly property real naturalH: (win.settingsOpen ? settingsHost.height : col.implicitHeight) + card.chromeH
            readonly property real fitH: Math.min(card.naturalH, Math.max(160, win.roomH - 16))
            readonly property bool placeAbove: win.anchored && (win.aboveRoom >= card.fitH
                || (win.belowRoom < card.fitH && win.aboveRoom >= win.belowRoom))
            readonly property real slotH: !win.anchored ? Math.max(160, win.roomH - 16)
                : Math.min(win.roomH - 16, Math.max(180, card.placeAbove ? win.aboveRoom : win.belowRoom))
            readonly property real shownH: Math.min(card.fitH, card.slotH)
            readonly property real contentH: Math.max(0, card.height - card.chromeH)
            readonly property real wantY: !win.anchored ? (win.roomH - card.height) / 2
                : (card.placeAbove ? win.anchorTop - 6 - card.height : win.anchorBottom + 6)

            // Centred under the lyrics (or on the screen), pushed back in when it would
            // hang off.
            x: Math.max(8, Math.min(card.wantX - card.width / 2, win.roomW - card.width - 8))
            y: Math.max(8, Math.min(card.wantY, win.roomH - card.height - 8))

            cornerRadius: mt.radiusOuter
            ringWidth: mt.borderWidth
            innerRing: mt.cardRing
            fillColor: mt.surface
            implicitWidth: card.innerWidth + 10 + card.ringWidth * 2
            width: implicitWidth
            height: card.shownH

            Behavior on height {
                NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
            }

            property real popProgress: 1

            function pop() {
                flick.contentY = 0
                popAnim.restart()
            }

            SequentialAnimation {
                id: popAnim
                ScriptAction { script: card.popProgress = 0 }
                PauseAnimation { duration: 40 }
                NumberAnimation {
                    target: card
                    property: "popProgress"
                    from: 0
                    to: 1
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }

            // Comes up the way the lyrics card does: condensing out of a soft blur, a touch large
            // and see-through, drawing in to sharp - no overshoot.
            opacity: Math.min(1, card.popProgress * 1.6)
            transform: Scale {
                origin.x: card.width / 2
                origin.y: win.anchored ? (card.placeAbove ? card.height : 0) : card.height / 2
                xScale: 1.04 - 0.04 * card.popProgress
                yScale: 1.04 - 0.04 * card.popProgress
            }
            layer.enabled: card.popProgress < 0.998
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: Math.pow(1 - card.popProgress, 1.4)
                blurMax: 40
            }

            // Takes the clicks that land on the card, so they do not close it.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            }

            Flickable {
                id: flick
                x: 5
                y: 5
                width: card.innerWidth
                height: Math.max(0, card.contentH)
                contentWidth: width
                contentHeight: col.implicitHeight
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                visible: card.contentH > 0 && !win.settingsOpen
                enabled: !win.settingsOpen

            // Blank parts of the list still belong to the card: a click there must not fall
            // through to the backdrop and close the picker.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            }

            Column {
                id: col
                width: flick.width

                Item {
                    width: col.width
                    height: 30

                    Text {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Lyrics source", "歌词源")
                        color: mt.inkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.ExtraBold
                        font.letterSpacing: 0.6
                        font.capitalization: Font.AllUppercase
                    }

                    // Search by hand: the player's title is wrong, or nothing was found.
                    Item {
                        id: searchToggle
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        width: searchLabel.implicitWidth + 36
                        height: 24

                        Rectangle {
                            anchors.fill: parent
                            radius: 12
                            color: mt.surfaceHover
                            opacity: searchArea.containsMouse || win.searchOpen ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 110 } }
                        }
                        MaterialIcon {
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter
                            name: "search"
                            size: 15
                            color: win.searchOpen || LyricsService.activeFix ? mt.accentCyan : mt.inkSub
                        }
                        Text {
                            id: searchLabel
                            x: 27
                            anchors.verticalCenter: parent.verticalCenter
                            text: win.tr("Manual search", "手动搜索")
                            color: win.searchOpen || LyricsService.activeFix ? mt.accentCyan : mt.inkSub
                            font.family: mt.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: searchArea
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.searchOpen = !win.searchOpen
                        }
                    }
                }

                // The search box: the song's title and artist, as the sources should be asked.
                Item {
                    id: searchBox
                    width: col.width
                    height: win.searchOpen ? searchCol.implicitHeight : 0
                    clip: true
                    enabled: win.searchOpen
                    visible: height > 0.5

                    Behavior on height {
                        NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                    }
                    property real openK: win.searchOpen ? 1 : 0
                    Behavior on openK {
                        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                    }

                    Column {
                        id: searchCol
                        width: parent.width
                        topPadding: 2
                        bottomPadding: 8
                        spacing: 6
                        opacity: Math.min(1, searchBox.openK * 1.3)
                        layer.enabled: searchBox.openK > 0.002 && searchBox.openK < 0.998
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: Math.pow(1 - searchBox.openK, 1.4)
                            blurMax: 32
                        }

                        Row {
                            x: 8
                            spacing: 6
                            SearchField {
                                id: titleField
                                width: col.width - 16 - 112 - 34 - 12
                                hint: win.tr("Song title", "歌名")
                                onSubmitted: win.submitSearch()
                                onNextInChain: artistField.forceActiveFocus()
                            }
                            SearchField {
                                id: artistField
                                width: 112
                                hint: win.tr("Artist (optional)", "歌手（可不填）")
                                onSubmitted: win.submitSearch()
                                onNextInChain: titleField.forceActiveFocus()
                            }
                            Rectangle {
                                width: 34
                                height: 30
                                radius: 9
                                color: mt.accentCyan
                                opacity: titleField.text.trim() === "" ? 0.4 : (goArea.pressed ? 0.8 : 1)
                                MaterialIcon {
                                    anchors.centerIn: parent
                                    name: "arrow_forward"
                                    size: 16
                                    color: mt.surface
                                }
                                MouseArea {
                                    id: goArea
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.submitSearch()
                                }
                            }
                        }

                        // Searched by hand before: the player's title struck through, what it is asked
                        // as instead, and the way back. The correction reads as a correction.
                        Item {
                            x: 12
                            width: col.width - 20
                            height: LyricsService.activeFix ? 24 : 0
                            visible: height > 0

                            Item {
                                id: fixChip
                                height: 24
                                width: parent.width - 30
                                readonly property string was: LyricsService.lastArgs
                                    ? String(LyricsService.lastArgs[1] || "") + (String(LyricsService.lastArgs[0] || "") !== "" ? " · " + String(LyricsService.lastArgs[0]) : "")
                                    : ""
                                readonly property string now: LyricsService.activeFix
                                    ? LyricsService.activeFix.title + (LyricsService.activeFix.artist !== "" ? " · " + LyricsService.activeFix.artist : "")
                                    : ""
                                // Long names: when both do not fit, the new name keeps at least 60% of
                                // the line and the struck one gives way first; each elides on its own.
                                readonly property real budget: fixChip.width - fixArrow.width - 10
                                readonly property real nowW: wasMeasure.advanceWidth + nowMeasure.advanceWidth <= fixChip.budget
                                    ? nowMeasure.advanceWidth
                                    : Math.min(nowMeasure.advanceWidth, Math.max(fixChip.budget * 0.6, fixChip.budget - wasMeasure.advanceWidth))
                                TextMetrics { id: wasMeasure; text: fixChip.was; font: wasText.font }
                                TextMetrics { id: nowMeasure; text: fixChip.now; font: nowText.font }
                                Text {
                                    id: wasText
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, Math.min(wasMeasure.advanceWidth, fixChip.budget - fixChip.nowW))
                                    elide: Text.ElideRight
                                    text: fixChip.was
                                    color: mt.inkSub
                                    opacity: 0.75
                                    font.family: mt.fontFamily
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                    font.strikeout: true
                                }
                                MaterialIcon {
                                    id: fixArrow
                                    anchors.left: wasText.right
                                    anchors.leftMargin: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "arrow_forward"
                                    size: 13
                                    color: mt.inkSub
                                }
                                Text {
                                    id: nowText
                                    anchors.left: fixArrow.right
                                    anchors.leftMargin: 5
                                    width: fixChip.nowW + 1
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    text: fixChip.now
                                    color: mt.accentCyan
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.ExtraBold
                                }
                            }
                            Rectangle {
                                anchors.right: parent.right
                                anchors.leftMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24
                                height: 24
                                radius: 12
                                color: mt.surfaceHover
                                opacity: undoArea.containsMouse ? 1 : 0.6
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                                // The Solar undo-left-round glyph sits 1.5/24 above its box's middle
                                // (its curve spans y 3.25..17.75): pushed down by that much.
                                MaterialIcon {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: size * 1.5 / 24
                                    name: "undo_left_round"
                                    size: 14
                                    color: undoArea.containsMouse ? mt.accentCyan : mt.inkSub
                                }
                                MouseArea {
                                    id: undoArea
                                    anchors.fill: parent
                                    anchors.margins: -3
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        LyricsService.clearSearch()
                                        win.searchOpen = false
                                    }
                                }
                            }
                        }
                    }
                }

                SourceRow {
                    width: col.width
                    name: win.tr("Auto", "自动")
                    autoChoice: true
                    note: LyricsService.trackSources[LyricsService.trackId] !== undefined
                        ? win.tr("Pinned to ", "已固定用 ")
                            + win.providerLabel(LyricsService.trackSources[LyricsService.trackId],
                                LyricsService.providerName(LyricsService.trackSources[LyricsService.trackId]))
                            + win.tr(" (click to go back to Auto)", "（点这里恢复自动）")
                        : win.tr("Best source picked for each song", "每首歌自动挑最好的")
                    selected: LyricsService.effectivePreferred === "auto"
                    onPicked: LyricsService.useAuto()
                }

                Repeater {
                    model: win.mainIds.map(id => LyricsService.providers.find(p => p.id === id))

                    delegate: SourceRow {
                        id: line

                        required property var modelData

                        width: col.width
                        name: win.providerLabel(line.modelData.id, line.modelData.name)
                        logo: line.modelData.id
                        selected: LyricsService.effectivePreferred === line.modelData.id
                        note: win.noteFor(line.modelData.id)
                        inUse: LyricsService.source === line.modelData.id && LyricsService.status === "ready"
                        kind: win.kinds[line.modelData.id] ?? ""
                        onPicked: {
                            if (line.modelData.id === "spicy" && (line.kind === "key" || line.kind === "badkey"))
                                win.openKeyPanel()
                            else
                                LyricsService.setTrackSource(line.modelData.id, true)
                        }
                        onRetry: LyricsService.refresh()
                    }
                }

                // The sources with nothing for this song (not found, not asked, unreachable) fold
                // into one line, so the list is the handful that can actually be picked.
                Item {
                    id: restToggle
                    visible: win.restIds.length > 0
                    width: col.width
                    height: visible ? 32 : 0

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: restArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    Text {
                        x: 41
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.restLabel
                        color: mt.inkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    MaterialIcon {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: "expand_more"
                        size: 15
                        color: mt.inkSub
                        rotation: win.restOpen ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        id: restArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.restOpen = !win.restOpen
                    }
                }

                Item {
                    id: restBox
                    width: col.width
                    height: win.restOpen ? restCol.implicitHeight : 0
                    clip: true
                    enabled: win.restOpen
                    visible: height > 0.5

                    Behavior on height {
                        NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
                    }

                    property real openK: win.restOpen ? 1 : 0
                    Behavior on openK {
                        NumberAnimation { duration: 260; easing.type: Easing.OutCubic }
                    }

                    Column {
                        id: restCol
                        width: parent.width
                        opacity: Math.min(1, restBox.openK * 1.3)
                        layer.enabled: restBox.openK > 0.002 && restBox.openK < 0.998
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: Math.pow(1 - restBox.openK, 1.4)
                            blurMax: 32
                        }

                        Repeater {
                            model: win.restIds.map(id => LyricsService.providers.find(p => p.id === id))

                            delegate: SourceRow {
                                id: rline

                                required property var modelData

                                width: col.width
                                name: win.providerLabel(rline.modelData.id, rline.modelData.name)
                                logo: rline.modelData.id
                                selected: LyricsService.effectivePreferred === rline.modelData.id
                                note: win.noteFor(rline.modelData.id)
                                inUse: LyricsService.source === rline.modelData.id && LyricsService.status === "ready"
                                        kind: win.kinds[rline.modelData.id] ?? ""
                                onPicked: {
                                    if (rline.modelData.id === "spicy" && (rline.kind === "key" || rline.kind === "badkey"))
                                        win.openKeyPanel()
                                    else
                                        LyricsService.setTrackSource(rline.modelData.id, true)
                                }
                                onRetry: LyricsService.refresh()
                            }
                        }
                    }
                }

                // Apple Music (Spicy Lyrics) key: the guide lives in the picker, not in a log
                // message. With no key or a refused key the box opens itself; the settings row
                // below lets you change a working key too.
                Item {
                    id: keyBox
                    visible: win.keyOpen || win.keyNeeded
                    width: col.width
                    height: visible ? keyCol.implicitHeight + 12 : 0

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                    }

                    Column {
                        id: keyCol
                        x: 12
                        y: 6
                        width: parent.width - 24
                        spacing: 6

                        Row {
                            spacing: 6
                            MaterialIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "key"
                                size: 15
                                color: mt.accentCyan
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.spicyKind === "badkey"
                                    ? win.tr("Apple Music key not accepted", "Apple Music 密钥无效")
                                    : win.spicyKey === "" ? win.tr("Apple Music needs a Spicy Lyrics key", "Apple Music 需要 Spicy Lyrics 密钥")
                                    : win.tr("Apple Music key", "Apple Music 密钥")
                                color: mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                        }

                        Text {
                            text: win.spicyKind === "badkey"
                                ? win.tr("That key was refused. Paste a new one, or get one from the Spicy Lyrics dashboard.",
                                    "这个密钥被拒绝了。粘贴新的密钥，或去 Spicy Lyrics 申请页面重新获取。")
                                : win.tr("Get a free key from the Spicy Lyrics developer dashboard, then paste it here.",
                                    "去 Spicy Lyrics 开发者申请页面获取免费密钥，然后粘贴到这里。")
                            color: mt.inkSub
                            font.family: mt.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                            width: parent.width
                        }

                        Row {
                            spacing: 14
                            Text {
                                text: win.tr("Open dashboard", "打开申请页面")
                                color: mt.accentCyan
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                font.underline: dashArea.containsMouse
                                MouseArea {
                                    id: dashArea
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.openKeyDashboard()
                                }
                            }
                            Text {
                                text: win.keyOpen ? win.tr("Cancel", "取消") : (win.spicyKey === "" ? win.tr("Set key", "填写密钥") : win.tr("Change key", "更换密钥"))
                                color: mt.accentCyan
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                                font.underline: toggleArea.containsMouse
                                MouseArea {
                                    id: toggleArea
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (win.keyOpen) win.keyOpen = false
                                        else win.openKeyPanel()
                                    }
                                }
                            }
                        }

                        Row {
                            visible: win.keyOpen
                            spacing: 6
                            KeyField {
                                id: keyField
                                width: keyCol.width - saveKeyBtn.width - clearKeyBtn.width - 12
                                onTextChanged: win.keyDraft = text
                                onSubmitted: win.saveKey()
                            }
                            Rectangle {
                                id: saveKeyBtn
                                width: 54
                                height: 30
                                radius: 9
                                color: mt.accentCyan
                                opacity: keyField.text.trim() === "" ? 0.4 : (saveArea.pressed ? 0.8 : 1)
                                Text {
                                    anchors.centerIn: parent
                                    text: win.tr("Save", "保存")
                                    color: mt.surface
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    id: saveArea
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: win.saveKey()
                                }
                            }
                            Rectangle {
                                id: clearKeyBtn
                                width: 54
                                height: 30
                                radius: 9
                                color: mt.surfaceDivider
                                Text {
                                    anchors.centerIn: parent
                                    text: win.tr("Clear", "清除")
                                    color: mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        keyField.text = ""
                                        win.keyDraft = ""
                                        LyricsService.setSpicyKey("")
                                    }
                                }
                            }
                        }
                    }
                }

                // Settings live under the list: the title above is about the sources, and the
                // switches are not sources.
                Rectangle {
                    x: 12
                    width: col.width - 24
                    height: 1
                    color: mt.inkSub
                    opacity: 0.18
                }

                // Room to scroll the last rows clear of the pinned footer.
                Item { width: col.width; height: 40 }
            }

                SekaiScrollBar {}
            }


            // Settings entry, pinned under the source list so a short card
            // never hides it below the fold.
            Item {
                id: settingsFooter
                x: 5
                y: 5 + Math.max(0, card.contentH - 34)
                width: card.innerWidth
                height: 34
                visible: !win.settingsOpen
                z: 2

                // The list scrolls under the footer and fades into the card
                // colour instead of being cut off by a solid strip.
                Rectangle {
                    x: 0
                    y: -30
                    width: parent.width
                    height: 64
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(mt.surface.r, mt.surface.g, mt.surface.b, 0) }
                        GradientStop { position: 0.47; color: Qt.rgba(mt.surface.r, mt.surface.g, mt.surface.b, 0.92) }
                        GradientStop { position: 1; color: mt.surface }
                    }
                }

                        Item {
                            id: optionsToggle
                            x: 4
                            anchors.verticalCenter: parent.verticalCenter
                            width: optLabel.implicitWidth + optArrow.width + 20
                            height: 24

                            Rectangle {
                                anchors.fill: parent
                                radius: 12
                                color: mt.surfaceHover
                                opacity: optionsArea.containsMouse || win.optionsOpen ? 1 : 0.55
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }

                            Text {
                                id: optLabel
                                x: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.tr("Settings", "设置")
                                color: win.optionsOpen ? mt.accentCyan : mt.inkSub
                                font.family: mt.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }

                            MaterialIcon {
                                id: optArrow
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chevron_right"
                                size: 15
                                color: mt.inkSub
                            }

                            MouseArea {
                                id: optionsArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { win.settingsOpen = true; win.langOpen = false; win.fontOpen = false }
                            }
                        }
            }

            // Settings header, pinned above the scrolling settings so the
            // way back is always in sight, however short the card is.
            Item {
                id: settingsHeader
                x: 5
                y: 5
                width: card.innerWidth
                height: 36
                visible: win.settingsOpen
                z: 3
                // Settings scroll under the header and fade into the card
                // colour instead of being cut off by a solid strip.
                Rectangle {
                    x: 0
                    y: 0
                    width: parent.width
                    height: 66
                    gradient: Gradient {
                        GradientStop { position: 0; color: mt.surface }
                        GradientStop { position: 0.55; color: Qt.rgba(mt.surface.r, mt.surface.g, mt.surface.b, 0.92) }
                        GradientStop { position: 1; color: Qt.rgba(mt.surface.r, mt.surface.g, mt.surface.b, 0) }
                    }
                }
                Item {
                    id: settingsBack
                    x: 6
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    MaterialIcon { anchors.centerIn: parent; name: "chevron_left"; size: 18; color: mt.inkSub }
                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -4
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (win.langOpen) win.langOpen = false
                            else if (win.fontOpen) win.fontOpen = false
                            else win.settingsOpen = false
                        }
                    }
                }
                Text {
                    anchors.left: settingsBack.right
                    anchors.leftMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.langOpen ? win.tr("Translation language", "翻译语言")
                        : win.fontOpen ? win.tr("Lyrics font", "歌词字体")
                        : win.tr("Settings", "设置")
                    color: mt.ink
                    font.family: mt.fontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }

            Flickable {
                id: settingsFlick
                x: 5
                y: 5
                width: card.innerWidth
                height: Math.max(0, card.contentH)
                contentWidth: width
                contentHeight: settingsHost.height
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                visible: win.settingsOpen
                z: 2

                Rectangle {
                    anchors.fill: parent
                    color: mt.surface
                }

                Item {
                    id: settingsHost
                    width: settingsFlick.width
                    height: (win.langOpen ? langCol.implicitHeight : win.fontOpen ? fontCol.implicitHeight : settingsCol.implicitHeight) + 48

                    Column {
                        id: settingsCol
                        y: 36
                        width: parent.width
                        visible: !win.langOpen && !win.fontOpen
                        spacing: 0

                        Item {
                            width: settingsCol.width
                            height: 22
                            Text {
                                x: 14
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                text: win.tr("Translation", "翻译")
                                color: mt.inkSub
                                opacity: 0.8
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8
                            }
                        }

                        // Translation on/off, so the state is visible inside the picker too.
                        Item {
                            id: translationRow
                            width: settingsCol.width
                            height: 42

                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: translationArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.tr("Translation", "翻译字幕")
                                color: mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }

                            Rectangle {
                                id: translationSwitch
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38
                                height: 20
                                radius: 10
                                opacity: (LyricsService.translationAvailable || LyricsService.showTranslation) ? 1 : 0.4
                                color: LyricsService.showTranslation ? mt.accentMint : mt.surfaceDivider
                                border.width: 1
                                border.color: LyricsService.showTranslation ? mt.accentMint : mt.line
                                Behavior on color { ColorAnimation { duration: 150 } }

                                Rectangle {
                                    width: 14
                                    height: 14
                                    radius: 7
                                    y: 3
                                    x: LyricsService.showTranslation ? parent.width - width - 3 : 3
                                    color: "#ffffff"
                                    Behavior on x {
                                        NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                                    }
                                }
                            }

                            MouseArea {
                                id: translationArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: LyricsService.translationAvailable || LyricsService.showTranslation
                                onClicked: LyricsService.toggleTranslation()
                            }
                        }

                        SettingRow {
                            title: win.tr("Translation language", "翻译语言")
                            value: win.langLabel(LyricsService.machineLang)
                            accent: true
                            onClicked: { win.langOpen = true; settingsFlick.contentY = 0 }
                        }

                        Text {
                            x: 14
                            width: settingsCol.width - 28
                            topPadding: 2
                            bottomPadding: 6
                            text: win.translationStatusText()
                            color: mt.inkSub
                            opacity: 0.75
                            font.family: mt.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }

                        // Apple Music's key can be changed even when the current one works.
                        Item {
                            width: settingsCol.width
                            height: 42
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: keyRowArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }
                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                MaterialIcon {
                                    name: "key"
                                    size: 16
                                    color: win.keyNeeded ? mt.accentCyan : mt.inkSub
                                }
                                Text {
                                    text: win.tr("Apple Music key", "Apple Music 密钥")
                                    color: mt.ink
                                    font.family: mt.fontFamily
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.spicyKind === "badkey" ? win.tr("Not accepted", "无效") : win.spicyKey === "" ? win.tr("Not set", "未设置") : win.tr("Set", "已设置")
                                color: win.keyNeeded ? mt.accentCyan : mt.inkSub
                                font.family: mt.fontFamily
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: keyRowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { win.settingsOpen = false; win.langOpen = false; win.fontOpen = false; win.openKeyPanel() }
                            }
                        }

                        // Menu language: the picker itself can be English or Chinese, saved with the lyrics state.
                        Item {
                            width: settingsCol.width
                            height: 42
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: langRowArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }
                            MouseArea {
                                id: langRowArea
                                anchors.fill: parent
                                hoverEnabled: true
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.tr("Menu language", "菜单语言")
                                color: mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 14
                                Text {
                                    text: "English"
                                    color: LyricsService.menuLang === "en" ? mt.accentCyan : mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: LyricsService.menuLang === "en" ? Font.DemiBold : Font.Normal
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -5
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.setMenuLang("en")
                                    }
                                }
                                Text {
                                    text: "中文"
                                    color: LyricsService.menuLang === "zh" ? mt.accentCyan : mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: LyricsService.menuLang === "zh" ? Font.DemiBold : Font.Normal
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -5
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.setMenuLang("zh")
                                    }
                                }
                            }
                        }

                        Item {
                            width: settingsCol.width
                            height: 22
                            Text {
                                x: 14
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                text: win.tr("Appearance", "外观")
                                color: mt.inkSub
                                opacity: 0.8
                                font.family: mt.fontFamily
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8
                            }
                        }

                        // Light / dark / auto, like the menu language row.
                        Item {
                            width: settingsCol.width
                            height: 42
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: appearanceArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }
                            MouseArea {
                                id: appearanceArea
                                anchors.fill: parent
                                hoverEnabled: true
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.tr("Appearance", "外观")
                                color: mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 14
                                Repeater {
                                    model: [
                                        { id: "light", en: "Light", zh: "浅色" },
                                        { id: "dark", en: "Dark", zh: "深色" },
                                        { id: "auto", en: "Auto", zh: "自动" }
                                    ]
                                    delegate: Text {
                                        required property var modelData
                                        text: win.tr(modelData.en, modelData.zh)
                                        color: LyricsService.appearance === modelData.id ? mt.accentCyan : mt.inkSub
                                        font.family: mt.fontFamily
                                        font.pixelSize: 12
                                        font.weight: LyricsService.appearance === modelData.id ? Font.DemiBold : Font.Normal
                                        MouseArea {
                                            anchors.fill: parent
                                            anchors.margins: -5
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: LyricsService.setAppearance(modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        // Global lyric offset: + is later, - is earlier, tap the value to reset.
                        Item {
                            width: settingsCol.width
                            height: 42
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: delayArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }
                            MouseArea {
                                id: delayArea
                                anchors.fill: parent
                                hoverEnabled: true
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.tr("Lyric offset", "歌词偏移")
                                color: mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 14
                                Text {
                                    text: "\u2212"
                                    color: mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 16
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.nudgeAll(50)
                                        onPressAndHold: delayMinusTimer.start()
                                        onReleased: delayMinusTimer.stop()
                                        Timer { id: delayMinusTimer; interval: 90; repeat: true; onTriggered: LyricsService.nudgeAll(50) }
                                    }
                                }
                                Text {
                                    width: 64
                                    horizontalAlignment: Text.AlignHCenter
                                    text: (-LyricsService.syncMs) + " ms"
                                    color: LyricsService.syncMs !== 0 ? mt.accentCyan : mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: LyricsService.syncMs !== 0 ? Font.DemiBold : Font.Normal
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -5
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.setSync(0)
                                    }
                                }
                                Text {
                                    text: "+"
                                    color: mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 16
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.nudgeAll(-50)
                                        onPressAndHold: delayPlusTimer.start()
                                        onReleased: delayPlusTimer.stop()
                                        Timer { id: delayPlusTimer; interval: 90; repeat: true; onTriggered: LyricsService.nudgeAll(-50) }
                                    }
                                }
                            }
                        }


                        // This song's offset only (remembered per track): + is later, - is
                        // earlier, tap the value to clear it for this song.
                        Item {
                            width: settingsCol.width
                            height: 42
                            opacity: LyricsService.trackId !== "" ? 1 : 0.45
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: trackDelayArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }
                            MouseArea {
                                id: trackDelayArea
                                anchors.fill: parent
                                hoverEnabled: true
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.tr("This song offset", "当前歌曲偏移")
                                color: mt.ink
                                font.family: mt.fontFamily
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 14
                                Text {
                                    text: "\u2212"
                                    color: mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 16
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.setTrackOffset(LyricsService.trackOffsetMs + 50)
                                        onPressAndHold: trackDelayMinusTimer.start()
                                        onReleased: trackDelayMinusTimer.stop()
                                        Timer { id: trackDelayMinusTimer; interval: 90; repeat: true; onTriggered: LyricsService.setTrackOffset(LyricsService.trackOffsetMs + 50) }
                                    }
                                }
                                Text {
                                    width: 64
                                    horizontalAlignment: Text.AlignHCenter
                                    text: (-LyricsService.trackOffsetMs) + " ms"
                                    color: LyricsService.trackOffsetMs !== 0 ? mt.accentCyan : mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 12
                                    font.weight: LyricsService.trackOffsetMs !== 0 ? Font.DemiBold : Font.Normal
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -5
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.setTrackOffset(0)
                                    }
                                }
                                Text {
                                    text: "+"
                                    color: mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 16
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -6
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: LyricsService.setTrackOffset(LyricsService.trackOffsetMs - 50)
                                        onPressAndHold: trackDelayPlusTimer.start()
                                        onReleased: trackDelayPlusTimer.stop()
                                        Timer { id: trackDelayPlusTimer; interval: 90; repeat: true; onTriggered: LyricsService.setTrackOffset(LyricsService.trackOffsetMs - 50) }
                                    }
                                }
                            }
                        }

                // Paint the lyric stickers with the playing track's cover colours. This is
                // deliberately local to the lyrics widget; the rest of the shell keeps its theme.
                Item {
                    id: coverColorRow
                    width: settingsCol.width
                    height: 42

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: coverColorArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    // The title, and beside it the playing track's cover colours as two small chips:
                    // what the switch would paint the lyrics with, read straight off the cover. Full
                    // strength with the switch on, faded with it off (the theme is in charge then).
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 9

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: win.tr("Cover colours", "封面取色")
                            color: mt.ink
                            font.family: mt.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                        }

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            visible: LyricsService.coverPal !== null
                            opacity: LyricsService.coverColor ? 1 : 0.4
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                            Repeater {
                                model: [win.coverTheme.accentCyan, win.coverTheme.accentMint]
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 10
                                    height: 10
                                    radius: 3
                                    color: modelData
                                    border.width: 1
                                    border.color: Qt.rgba(1, 1, 1, 0.18)
                                }
                            }
                        }
                    }

                    Rectangle {
                        id: coverSwitch
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.coverColor ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.coverColor ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.coverColor ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }

                    MouseArea {
                        id: coverColorArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleCoverColor()
                    }
                }

                SettingRow {
                    title: win.tr("Lyrics font", "歌词字体")
                    value: win.lyricLabel
                    accent: true
                    onClicked: { win.openFontPage(); settingsFlick.contentY = 0 }
                }

                Item {
                    width: settingsCol.width
                    height: 28
                    Text {
                        x: 14
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        text: win.tr("Motion", "动效")
                        color: mt.inkSub
                        opacity: 0.8
                        font.family: mt.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }
                }

                // Characters float up by their sung length; the word drops whole on the next strike.
                Item {
                    id: charRiseRow
                    width: settingsCol.width
                    height: 42

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: charRiseArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    // The title performs the setting (MotionTitle): still at rest, played on hover
                    // and once when it is switched.
                    MotionTitle {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: charRiseSwitch.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Character float", "逐字上浮")
                        kind: "rise"
                        on: LyricsService.charRise
                        hovered: charRiseArea.containsMouse
                        ink: mt.ink
                        accent: mt.accentMint
                        fontFamily: win.lyricFontStack
                        pixelSize: 15
                    }

                    Rectangle {
                        id: charRiseSwitch
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.charRise ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.charRise ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.charRise ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }

                    MouseArea {
                        id: charRiseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleCharRise()
                    }
                }

                // How the diamond gets from one line to the next: jumps across, or fades and grows in.
                Item {
                    id: markerJumpRow
                    width: settingsCol.width
                    height: 42

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: markerJumpArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    // The title performs the setting (MotionTitle): still at rest, played on hover
                    // and once when it is switched.
                    MotionTitle {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: markerJumpSwitch.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Diamond line jump", "菱形跨行跳跃")
                        kind: "jump"
                        on: LyricsService.markerJump
                        hovered: markerJumpArea.containsMouse
                        ink: mt.ink
                        accent: mt.accentMint
                        fontFamily: win.lyricFontStack
                        pixelSize: 15
                    }

                    Rectangle {
                        id: markerJumpSwitch
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.markerJump ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.markerJump ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.markerJump ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }

                    MouseArea {
                        id: markerJumpArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleMarkerJump()
                    }
                }

                // How the diamond moves along a line: stands on each word and hops late, or bounces the whole way.
                Item {
                    id: markerStandRow
                    width: settingsCol.width
                    height: 42

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: markerStandArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    // The title performs the setting (MotionTitle): still at rest, played on hover
                    // and once when it is switched.
                    MotionTitle {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: markerStandSwitch.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Diamond stands on words", "菱形踩字")
                        kind: "stand"
                        on: LyricsService.markerStand
                        hovered: markerStandArea.containsMouse
                        ink: mt.ink
                        accent: mt.accentMint
                        fontFamily: win.lyricFontStack
                        pixelSize: 15
                    }

                    Rectangle {
                        id: markerStandSwitch
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.markerStand ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.markerStand ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.markerStand ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }

                    MouseArea {
                        id: markerStandArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleMarkerStand()
                    }
                }

                // Low-pass on the word-to-word hop: smoother, or direct curve when off.
                Item {
                    id: hopLowPassRow
                    width: settingsCol.width
                    height: 66

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: hopLowPassArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    Text {
                        id: hopLowPassTitle
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: hopLowPassSwitch.left
                        anchors.rightMargin: 10
                        anchors.top: parent.top
                        anchors.topMargin: 10
                        text: win.tr("Hop low-pass", "跳跃低通")
                        color: mt.ink
                        font.family: mt.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: hopLowPassSwitch.left
                        anchors.rightMargin: 10
                        anchors.top: hopLowPassTitle.bottom
                        anchors.topMargin: 2
                        text: win.tr("First-order low-pass on word-to-word hop position; reduces velocity jumps at the cost of slight landing lag. Off follows the curve directly.",
                            "词间跳跃位置做一阶低通滤波，减少速度突变，代价是落地略滞后；关闭后直接跟随曲线。")
                        color: mt.inkSub
                        opacity: 0.8
                        font.family: mt.fontFamily
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }

                    Rectangle {
                        id: hopLowPassSwitch
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.hopLowPass ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.hopLowPass ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }

                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.hopLowPass ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }

                    MouseArea {
                        id: hopLowPassArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleHopLowPass()
                    }
                }

                // Which curve the line stack climbs with. Click to switch:
                //   spring - the damped spring fitted to Apple's scroll (default)
                //   smooth - the original cubic ease, no overshoot and no stagger
                Item {
                    id: motionRow
                    width: settingsCol.width
                    height: 42

                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: motionArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }

                    // The title performs the setting (MotionTitle): still at rest, played on hover
                    // and once when it is switched.
                    MotionTitle {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.right: motionTag.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Line motion", "换行运动")
                        kind: "climb"
                        on: true
                        style: LyricsService.motionStyle
                        hovered: motionArea.containsMouse
                        ink: mt.ink
                        accent: mt.accentMint
                        fontFamily: win.lyricFontStack
                        pixelSize: 15
                    }

                    Text {
                        id: motionTag
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: LyricsService.motionStyle === "smooth" ? win.tr("Cubic ease", "三次缓动") : win.tr("Damped spring", "阻尼弹簧")
                        color: LyricsService.motionStyle === "spring" ? mt.accentMint : mt.inkSub
                        font.family: mt.fontFamily
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }

                    MouseArea {
                        id: motionArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleMotionStyle()
                    }
                }

                Item {
                    width: settingsCol.width
                    height: 28
                    Text {
                        x: 14
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        text: win.tr("Layers", "图层")
                        color: mt.inkSub
                        opacity: 0.8
                        font.family: mt.fontFamily
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        font.letterSpacing: 0.8
                    }
                }

                // The two blurred layers under a lifted line; off leaves the hard shadow at full strength.
                Item {
                    id: softShadowRow
                    width: settingsCol.width
                    height: 42
                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: softShadowArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Soft shadow", "软阴影")
                        color: mt.ink
                        font.family: mt.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.softShadow ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.softShadow ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.softShadow ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }
                    MouseArea {
                        id: softShadowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleSoftShadow()
                    }
                }

                // The coloured bounce a held word throws under itself; the lift animation stays.
                Item {
                    id: foilGlowRow
                    width: settingsCol.width
                    height: 42
                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: foilGlowArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Foil glow", "彩色反光")
                        color: mt.ink
                        font.family: mt.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.foilGlow ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.foilGlow ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.foilGlow ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }
                    MouseArea {
                        id: foilGlowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleFoilGlow()
                    }
                }

                // The sticker ring and its crisp shadow, painted in the sticker shader.
                Item {
                    id: outlineShadowRow
                    width: settingsCol.width
                    height: 42
                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: outlineShadowArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Outline & hard shadow", "描边与硬阴影")
                        color: mt.ink
                        font.family: mt.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.outlineShadow ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.outlineShadow ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.outlineShadow ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }
                    MouseArea {
                        id: outlineShadowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleOutlineShadow()
                    }
                }

                // The mixing-paint fill inside the line being sung.
                Item {
                    id: holoPaintRow
                    width: settingsCol.width
                    height: 42
                    Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 9
                        color: mt.surfaceHover
                        opacity: holoPaintArea.containsMouse ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.tr("Holo paint", "高光颜料")
                        color: mt.ink
                        font.family: mt.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        width: 38
                        height: 20
                        radius: 10
                        color: LyricsService.holoPaint ? mt.accentMint : mt.surfaceDivider
                        border.width: 1
                        border.color: LyricsService.holoPaint ? mt.accentMint : mt.line
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Rectangle {
                            width: 14
                            height: 14
                            radius: 7
                            y: 3
                            x: LyricsService.holoPaint ? parent.width - width - 3 : 3
                            color: "#ffffff"
                            Behavior on x {
                                NumberAnimation { duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
                            }
                        }
                    }
                    MouseArea {
                        id: holoPaintArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LyricsService.toggleHoloPaint()
                    }
                }
                    
                        Item { width: settingsCol.width; height: 8 }
                    }

                    Column {
                        id: langCol
                        y: 36
                        width: parent.width
                        visible: win.langOpen
                        spacing: 0

                        Text {
                            x: 12
                            width: langCol.width - 24
                            text: win.tr("Chinese: domestic source translation first (Traditional converts Simplified to Traditional), machine only if none. Other languages: always machine translation.",
                                "中文：优先使用国内歌词源自带翻译（繁體中文会自动简转繁），没有才机翻；其他语言：始终机翻。")
                            color: mt.inkSub
                            font.family: mt.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }

                        Flow {
                            x: 12
                            width: langCol.width - 24
                            spacing: 8
                            Repeater {
                                model: win.translationLangs
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool sourceFirst: modelData.sourceFirst === true
                                    width: Math.max(langText.implicitWidth, langNote.implicitWidth) + 20
                                    height: sourceFirst ? 46 : 30
                                    radius: 9
                                    color: LyricsService.machineLang === modelData.id ? mt.surfaceTint : mt.surfaceHover
                                    border.width: LyricsService.machineLang === modelData.id ? 1 : 0
                                    border.color: mt.accentCyan
                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 1
                                        Text {
                                            id: langText
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: modelData.label
                                            color: LyricsService.machineLang === modelData.id ? mt.accentCyan : mt.ink
                                            font.family: mt.fontFamily
                                            font.pixelSize: 12
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            id: langNote
                                            visible: sourceFirst
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: win.langNote(modelData.id)
                                            color: LyricsService.machineLang === modelData.id ? mt.accentCyan : mt.inkSub
                                            opacity: 0.8
                                            font.family: mt.fontFamily
                                            font.pixelSize: 9
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { LyricsService.setMachineLang(modelData.id); win.langOpen = false }
                                    }
                                }
                            }
                        }
                        Item { width: langCol.width; height: 10 }
                    }

                    Column {
                        id: fontCol
                        y: 36
                        width: parent.width
                        visible: win.fontOpen
                        spacing: 0

                        SettingRow {
                            title: win.tr("Default", "默认")
                            value: "Maple Mono NF CN"
                            accent: LyricsService.lyricFont === ""
                            onClicked: win.chooseFont("")
                        }

                        // Maple Mono NF CN: select it when present, install it when not.
                        Item {
                            width: fontCol.width
                            height: 48
                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: 2
                                anchors.rightMargin: 2
                                radius: 9
                                color: mt.surfaceHover
                                opacity: mapleArea.containsMouse ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: 110 } }
                            }
                            Column {
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    text: "Maple Mono NF CN"
                                    color: mt.ink
                                    font.family: mt.fontFamily
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
                                    text: win.fontInstalling
                                        ? win.tr("Downloading and installing (~150 MB)…", "正在下载安装（约 150 MB）…")
                                        : win.mapleInstalled
                                            ? win.tr("Installed · click to use", "已安装 · 点击使用")
                                            : win.tr("One-click install (~150 MB)", "一键安装（约 150 MB）")
                                    color: win.mapleInstalled ? mt.accentMint : mt.inkSub
                                    font.family: mt.fontFamily
                                    font.pixelSize: 11
                                    elide: Text.ElideRight
                                }
                            }
                            MouseArea {
                                id: mapleArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !win.fontInstalling
                                onClicked: win.startFontInstall()
                            }
                        }

                        Text {
                            visible: win.fontStatus !== ""
                            x: 12
                            width: fontCol.width - 24
                            text: win.fontStatus
                            color: win.fontStatus === win.tr("Installed", "已安装") ? mt.accentMint : mt.accentCyan
                            font.family: mt.fontFamily
                            font.pixelSize: 11
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            visible: win.fontFailed
                            x: 12
                            topPadding: 2
                            text: win.tr("Open release page", "打开下载页")
                            color: mt.accentCyan
                            font.family: mt.fontFamily
                            font.pixelSize: 11
                            font.underline: releaseArea.containsMouse
                            MouseArea {
                                id: releaseArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.openMapleRelease()
                            }
                        }

                        SearchField {
                            id: fontSearch
                            x: 8
                            width: fontCol.width - 16
                            hint: win.tr("Search fonts", "搜索字体")
                            onTextChanged: win.fontFilter = text
                        }

                        Item { width: fontCol.width; height: 8 }

                        Flow {
                            x: 12
                            width: fontCol.width - 24
                            spacing: 8
                            Repeater {
                                model: win.filteredFonts
                                delegate: Rectangle {
                                    required property string modelData
                                    width: Math.min(fontCol.width - 24, fontChipText.implicitWidth + 20)
                                    height: 30
                                    radius: 9
                                    color: LyricsService.lyricFont === modelData ? mt.surfaceTint : mt.surfaceHover
                                    border.width: LyricsService.lyricFont === modelData ? 1 : 0
                                    border.color: mt.accentCyan
                                    Text {
                                        id: fontChipText
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, fontCol.width - 44)
                                        text: modelData
                                        color: LyricsService.lyricFont === modelData ? mt.accentCyan : mt.ink
                                        font.family: mt.fontFamily
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: win.chooseFont(modelData)
                                    }
                                }
                            }
                        }
                        Item { width: fontCol.width; height: 10 }
                    }
                }

                SekaiScrollBar {}
            }

            WheelScroll { scroller: flick }
            WheelScroll { scroller: settingsFlick }

            // Opening the settings at the bottom of a long list: bring them into view once the
            // box has made room.
            Timer {
                id: settleScroll
                interval: 190
                onTriggered: flick.contentY = Math.max(0, flick.contentHeight - flick.height)
            }
        }
    }
}
