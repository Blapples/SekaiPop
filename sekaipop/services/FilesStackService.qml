pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import "../modules/common/functions/FilesPlaces.js" as FP

// === files stack ===
// What the dock's Files key (Dock.qml, DockFilesCard.qml) needs that is not drawing:
// which folder it starts in, how things are sorted, how a file is described, and the
// few things you can do to a file. It holds no file list and watches nothing: the
// card owns the local watcher or remote snapshot reader.
//
// Settings (Settings -> Desktop -> Files stack):
//   dock.filesMode         "stack" (the key opens the card) | "manager" (the old behaviour:
//                          it runs `dock.filesCommand`)
//   dock.files.folder      where the stack starts: "" uses the first chosen folder / Home;
//                          old place names remain readable for compatibility
//   dock.files.view        grid | list
//   dock.files.sort        name | date | type
//   dock.files.reverse     flip the order (dates start with the newest)
//   dock.files.hidden      show dotfiles
//   dock.files.foldersFirst  keep folders above the files (off: one list, sorted together)
//   dock.files.modified    only what was modified: any | today | week | month | year
//   dock.files.places.*    overrides for Downloads, Documents, Pictures, Videos, Music
//   dock.files.readMode    auto | safe | live (auto isolates FUSE / network reads)
//   dock.files.readTimeout / entryLimit  bounds for the safe snapshot reader
//   dock.files.thumbnails auto (local only) | all | off
//   dock.files.folderList  the complete user-selected list (no fixed categories)
//
// Every path that reaches a process goes in as its own argument (or as $1 / $2 of a
// fixed script), never spliced into a command line, so a name with spaces, quotes or
// a leading dash is just a name.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME") || ""

    // ===== settings =====
    readonly property string mode: SettingsService.get("dock.filesMode")
    readonly property bool stackOn: root.mode !== "manager"
    readonly property string view: SettingsService.get("dock.files.view") === "list" ? "list" : "grid"
    readonly property string sortBy: {
        const s = SettingsService.get("dock.files.sort")
        return s === "date" || s === "type" ? s : "name"
    }
    readonly property bool reverse: SettingsService.flag("dock.files.reverse")
    readonly property bool showHidden: SettingsService.flag("dock.files.hidden")
    readonly property bool foldersFirst: SettingsService.flag("dock.files.foldersFirst")
    readonly property string readMode: SettingsService.get("dock.files.readMode")
    readonly property int readTimeout: Math.max(3, Math.min(120, Number(SettingsService.get("dock.files.readTimeout")) || 15))
    readonly property int entryLimit: Math.max(100, Math.min(50000, Number(SettingsService.get("dock.files.entryLimit")) || 5000))
    readonly property string thumbnails: SettingsService.get("dock.files.thumbnails")

    // The "modified" filter: everything, or only what changed since then. It applies to
    // folders too (a folder's date is when something was last added to it or removed).
    readonly property var modifiedOptions: [
        { id: "any",   label: "Any time",     icon: "all_inclusive" },
        { id: "today", label: "Today",        icon: "today" },
        { id: "week",  label: "Past 7 days",  icon: "date_range" },
        { id: "month", label: "Past 30 days", icon: "calendar_month" },
        { id: "year",  label: "Past year",    icon: "event" }
    ]
    readonly property string modified: {
        const m = String(SettingsService.get("dock.files.modified"))
        return root.modifiedOptions.some(o => o.id === m) ? m : "any"
    }

    function modifiedLabel(id) {
        const o = root.modifiedOptions.find(x => x.id === id)
        return o ? o.label : ""
    }

    // The oldest modification time (ms) that still passes the filter; 0 for "any".
    // `tick` only exists so a binding can ask again (midnight passes while a card is kept).
    function cutoffFor(id, tick) {
        const now = new Date()
        const day = 86400000
        if (id === "today")
            return new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        if (id === "week")
            return now.getTime() - 7 * day
        if (id === "month")
            return now.getTime() - 30 * day
        if (id === "year")
            return now.getTime() - 365 * day
        return 0
    }

    // ===== where things are =====
    // Read config and /proc mount metadata only; never stat a network path here.
    property var userDirs: ({})
    property var networkMounts: []
    property bool pathsKnown: false

    readonly property var placeNames: ({
        DOWNLOAD: "Downloads", DOCUMENTS: "Documents", PICTURES: "Pictures",
        VIDEOS: "Videos", MUSIC: "Music", DESKTOP: "Desktop", TRASH: "Trash"
    })

    // One editable list, initially the usual folders with familiar icons.
    // Explicit custom lists and an intentionally empty [] are never overwritten.
    readonly property string folderListJson: SettingsService.get("dock.files.folderList")
    readonly property string customFoldersJson: SettingsService.get("dock.files.customPlaces")
    readonly property string hiddenFoldersJson: SettingsService.get("dock.files.hiddenPlaces")
    readonly property var legacyCustomFolders: FP.custom(root.customFoldersJson)
    readonly property var hiddenFolders: FP.hidden(root.hiddenFoldersJson)
    readonly property var folders: root.folderListJson === "" ? root.initialFolders() : FP.custom(root.folderListJson)
    readonly property var allPlaces: root.folders
    readonly property var places: root.folders
    readonly property int placeSlots: Math.max(1, Math.min(10, Number(SettingsService.get("dock.files.placeSlots")) || 6))
    readonly property var folderIconChoices: FP.iconOptions

    function defaultFolders() {
        const icons = {
            DOWNLOAD: "download", DOCUMENTS: "description", PICTURES: "image",
            VIDEOS: "movie", MUSIC: "music_note", TRASH: "delete"
        }
        const folders = []
        for (const key of Object.keys(icons)) {
            const path = key === "TRASH" ? root.trashPath
                : root.absolutePath(root.placeOverride(key) || root.userDirs[key] || root.home + "/" + root.placeNames[key])
            folders.push({ key: "CUSTOM_DEFAULT_" + key, label: root.placeNames[key],
                           path: path, iconChoice: icons[key] })
        }
        return FP.custom(JSON.stringify(folders))
    }

    function initialFolders() {
        const legacy = root.legacyFolders()
        return legacy.length > 0 || root.legacyCustomFolders.length > 0 || root.hiddenFolders.length > 0
            ? legacy : root.defaultFolders()
    }

    function restoreDefaultFolders() {
        const folders = root.defaultFolders()
        SettingsService.set("dock.files.folderList", JSON.stringify(folders))
        SettingsService.set("dock.files.folder", folders[0].path)
    }

    function legacyFolders() {
        const folders = []
        for (const key of Object.keys(root.placeNames)) {
            const override = root.placeOverride(key)
            if (override !== "" && root.hiddenFolders.indexOf(key) < 0) {
                const path = root.absolutePath(override)
                folders.push({ key: "CUSTOM_" + key, label: root.titleFor(path), path: path,
                               iconChoice: "auto", custom: true })
            }
        }
        return folders.concat(FP.visible(root.legacyCustomFolders, root.hiddenFolders))
    }

    function folderPage(index) {
        return FP.page(root.folders, root.placeSlots, index)
    }

    function folderEntry(path) {
        const absolute = root.absolutePath(String(path).trim())
        const key = "CUSTOM_" + Date.now().toString(36).toUpperCase() + "_"
            + Math.random().toString(36).slice(2, 10).toUpperCase()
        return { key: key, label: root.titleFor(absolute), path: absolute, iconChoice: "auto" }
    }

    function addFolder(path) {
        if (String(path).trim() === "")
            return
        const folder = root.folderEntry(path)
        if (root.folders.some(item => item.path === folder.path))
            return
        const first = root.folders.length === 0
        SettingsService.set("dock.files.folderList", JSON.stringify(root.folders.concat([folder])))
        if (first)
            SettingsService.set("dock.files.folder", folder.path)
    }

    function replaceFolders(path) {
        if (String(path).trim() === "")
            return
        const folder = root.folderEntry(path)
        SettingsService.set("dock.files.folderList", JSON.stringify([folder]))
        SettingsService.set("dock.files.folder", folder.path)
    }

    function clearFolders() {
        SettingsService.set("dock.files.folderList", "[]")
        SettingsService.set("dock.files.folder", root.home)
    }

    function updateFolder(key, label, path) {
        const old = root.folders.find(folder => folder.key === key)
        if (!old)
            return
        const start = root.configuredRoot === old.path
        const absolute = root.absolutePath(path)
        const folders = root.folders.map(folder => folder.key !== key ? folder : ({
            key: key, label: label, path: absolute, iconChoice: old.iconChoice || "auto"
        }))
        SettingsService.set("dock.files.folderList", JSON.stringify(folders))
        if (start)
            SettingsService.set("dock.files.folder", absolute)
    }

    function removeFolder(key) {
        const old = root.folders.find(folder => folder.key === key)
        const start = old && root.configuredRoot === old.path
        const folders = root.folders.filter(folder => folder.key !== key)
        SettingsService.set("dock.files.folderList", JSON.stringify(folders))
        if (start)
            SettingsService.set("dock.files.folder", folders.length > 0 ? folders[0].path : root.home)
    }

    function moveFolder(key, direction) {
        if (direction !== -1 && direction !== 1)
            return
        const folders = root.folders.slice()
        const from = folders.findIndex(folder => folder.key === key)
        const to = from + direction
        if (from < 0 || to < 0 || to >= folders.length)
            return
        const folder = folders.splice(from, 1)[0]
        folders.splice(to, 0, folder)
        SettingsService.set("dock.files.folderList", JSON.stringify(folders))
    }

    function setPlacePath(key, path) {
        const folder = root.folders.find(item => item.key === key)
        if (folder)
            root.updateFolder(key, root.titleFor(root.absolutePath(path)), path)
    }

    function setFolderIcon(key, icon) {
        if (!FP.isIcon(icon) || !root.folders.some(folder => folder.key === key))
            return
        const folders = root.folders.map(folder => folder.key !== key ? folder
            : Object.assign({}, folder, { iconChoice: icon }))
        SettingsService.set("dock.files.folderList", JSON.stringify(folders))
    }

    function isTrashPlace(key) {
        return root.placePath(key) === root.trashPath
    }

    // The phone steps aside via QuickPanel while the native chooser is open.
    property string pickingFor: ""
    property string pickedFolder: ""
    property string folderNote: ""
    readonly property bool folderPicking: root.pickingFor !== ""

    function pickFolder(target) {
        if (root.folderPicking)
            return
        root.pickedFolder = ""
        root.folderNote = ""
        root.pickingFor = target
        folderPicker.exec(["env", "SEKAIPOP_CHOOSER=" + SettingsService.get("files.chooser"),
                           "sh", Directories.script("system/pick-folder.sh"), root.home])
    }

    Process {
        id: folderPicker
        stdout: StdioCollector {
            onStreamFinished: root.pickedFolder = text.replace(/[\r\n]+$/, "")
        }
        stderr: StdioCollector {
            onStreamFinished: root.folderNote = text.trim()
        }
        onExited: (code, status) => {
            if (code === 0 && root.pickedFolder.startsWith("/")) {
                if (root.pickingFor === "add")
                    root.addFolder(root.pickedFolder)
                else if (root.pickingFor === "replace")
                    root.replaceFolders(root.pickedFolder)
                else if (root.pickingFor === "root")
                    SettingsService.set("dock.files.folder", root.pickedFolder)
                else
                    root.setPlacePath(root.pickingFor, root.pickedFolder)
            } else if (code !== 1 && root.folderNote === "") {
                root.folderNote = "Could not choose a folder. You can still enter its path."
            }
            root.pickingFor = ""
        }
    }

    // ===== the trash =====
    // The freedesktop trash of the home partition: files/ holds what was deleted, info/
    // holds one .trashinfo per item (where it came from, when it was deleted).
    readonly property string dataHome: Quickshell.env("XDG_DATA_HOME") || (root.home + "/.local/share")
    readonly property string trashDir: root.dataHome + "/Trash"
    readonly property string trashPath: root.trashDir + "/files"

    function inTrash(path) {
        const p = String(path)
        return p === root.trashPath || p.startsWith(root.trashPath + "/")
    }

    // Is this one of the trash's own items (not something inside a trashed folder)?
    function isTrashItem(path) {
        const p = String(path)
        return p.startsWith(root.trashPath + "/") && p.indexOf("/", root.trashPath.length + 1) < 0
    }

    // Which place of the row a path is in (the deepest one), or "".
    function placeKeyOf(path) {
        const p = String(path)
        let best = ""
        let bestLen = 0
        for (const pl of root.places) {
            const base = root.placePath(pl.key)
            if ((p === base || p.startsWith(base === "/" ? "/" : base + "/")) && base.length > bestLen) {
                best = pl.key
                bestLen = base.length
            }
        }
        return best
    }

    function refreshPlaces() {
        if (!pathReader.running)
            pathReader.running = true
    }

    Component.onCompleted: root.refreshPlaces()

    Process {
        id: pathReader
        command: ["python3", Directories.script("system/files-stack.py"), "paths"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text)
                    root.userDirs = result.places
                    root.networkMounts = result.mounts
                    root.pathsKnown = true
                } catch (error) {
                    console.warn("FilesStackService: could not read folder paths")
                }
            }
        }
    }

    function placeOverride(key) {
        const setting = "dock.files.places." + String(key).toLowerCase()
        return SettingsService.defaults[setting] !== undefined ? String(SettingsService.get(setting) || "").trim() : ""
    }

    function absolutePath(value) {
        let s = String(value)
        if (s === "~" || s === "$HOME")
            s = root.home
        else if (s.startsWith("~/"))
            s = root.home + s.substring(1)
        else if (s.startsWith("$HOME/"))
            s = root.home + s.substring(5)
        else if (!s.startsWith("/"))
            s = root.home + "/" + s
        s = s.replace(/\/{2,}/g, "/")
        return s.length > 1 ? s.replace(/\/+$/, "") : s
    }

    function placePath(key) {
        const k = String(key).toUpperCase()
        const folder = root.folders.find(item => item.key === k)
        if (folder)
            return folder.path
        if (k === "TRASH")
            return root.trashPath
        const custom = root.placeOverride(k)
        if (custom !== "")
            return root.absolutePath(custom)
        const p = root.userDirs[k]
        if (p && p.startsWith("/"))
            return p
        return root.home + "/" + (root.placeNames[k] ?? "Downloads")
    }

    function isNetworkPath(path) {
        const p = root.absolutePath(path)
        return root.networkMounts.some(base => p === base || p.startsWith(base === "/" ? "/" : base + "/"))
    }

    function safeReadFor(path) {
        if (root.readMode === "safe")
            return true
        if (root.readMode === "live")
            return false
        return !root.pathsKnown || root.isNetworkPath(path)
    }

    function thumbnailsFor(path) {
        return root.thumbnails === "all"
            || (root.thumbnails !== "off" && root.pathsKnown && !root.safeReadFor(path) && !root.isNetworkPath(path))
    }

    // What the setting means as an absolute path.
    function resolve(setting) {
        let s = String(setting ?? "").trim()
        if (s === "")
            return root.folders.length > 0 ? root.folders[0].path : root.home
        for (const k of Object.keys(root.placeNames)) {
            if (s.toLowerCase() === root.placeNames[k].toLowerCase())
                return root.placePath(k)
        }
        return root.absolutePath(s)
    }

    readonly property string configuredRoot: root.resolve(SettingsService.get("dock.files.folder"))

    // The right-click menu of the Files key picks a place for the next opening only
    // (the card takes it when it opens).
    property string override: ""

    function takeOverride() {
        const o = root.override
        root.override = ""
        return o
    }

    function titleFor(path) {
        if (path === "/")
            return "/"
        if (path === root.home)
            return "Home"
        if (path === root.trashPath)
            return "Trash"
        const parts = String(path).split("/").filter(p => p !== "")
        return parts.length > 0 ? parts[parts.length - 1] : "/"
    }

    // ===== describing a file =====
    readonly property var imageSuffixes: ["png", "jpg", "jpeg", "webp", "bmp", "gif", "svg"]
    // A picture bigger than this shows its type icon, not a thumbnail (decoding it
    // just to draw 48 px is not worth the memory).
    readonly property real thumbMaxBytes: 24 * 1024 * 1024

    // suffix -> [what it is, icon name in the icon theme]
    readonly property var kinds: {
        const k = {}
        const add = (list, label, icon) => list.forEach(s => k[s] = [label, icon])
        add(["png", "jpg", "jpeg", "webp", "bmp", "gif", "tif", "tiff", "avif", "heic", "ico", "raw"], "Image", "image-x-generic")
        add(["svg"], "Vector image", "image-svg+xml")
        add(["mp4", "mkv", "webm", "mov", "avi", "m4v", "flv", "wmv", "mpg", "mpeg", "3gp", "ogv"], "Video", "video-x-generic")
        add(["mp3", "flac", "ogg", "opus", "wav", "m4a", "aac"], "Audio", "audio-x-generic")
        add(["pdf"], "PDF", "application-pdf")
        add(["zip", "tar", "gz", "xz", "bz2", "zst", "7z", "rar", "tgz"], "Archive", "package-x-generic")
        add(["iso", "img"], "Disk image", "application-x-cd-image")
        add(["txt", "log"], "Text", "text-x-generic")
        add(["md", "markdown", "rst"], "Markdown", "text-x-markdown")
        add(["doc", "docx", "odt", "rtf"], "Document", "x-office-document")
        add(["xls", "xlsx", "ods", "csv", "tsv"], "Spreadsheet", "x-office-spreadsheet")
        add(["ppt", "pptx", "odp"], "Presentation", "x-office-presentation")
        add(["sh", "bash", "zsh", "fish"], "Shell script", "text-x-script")
        add(["py", "js", "ts", "qml", "c", "h", "cpp", "hpp", "rs", "go", "java", "lua", "css", "html", "json", "toml", "yaml", "yml", "xml", "ini", "conf"], "Code", "text-x-generic")
        add(["deb", "rpm", "appimage", "flatpakref"], "Package", "application-x-executable")
        add(["ttf", "otf", "woff", "woff2"], "Font", "font-x-generic")
        add(["epub", "mobi"], "E-book", "application-epub+zip")
        return k
    }

    // ===== video thumbnails =====
    // A video's picture is one frame, made by ffmpegthumbnailer (or ffmpeg when that is what
    // is installed) into ~/.cache/sekaipop/video-thumbs/<key>.jpg, 256 px wide, once: the key
    // is made from the path, size and date, so a changed file gets a new one. Nothing is made
    // for a video the card is not showing (a job that has not started is dropped when its
    // icon goes away), at most two run at a time, and a file that can't be read keeps its
    // type icon. With neither tool installed nothing is tried again this session. Thumbnails
    // not touched for 60 days are deleted (checked on the first job of a session); deleting
    // the whole folder is always safe.
    readonly property string cacheHome: Quickshell.env("XDG_CACHE_HOME") || (root.home + "/.cache")
    readonly property string thumbDir: root.cacheHome + "/sekaipop/video-thumbs"

    property bool videoThumbsOk: true
    // key -> true once its jpg exists / once it can't be made (replaced as a whole, so bindings see it)
    property var videoDone: ({})
    property var videoFailed: ({})
    property var thumbQueue: []
    property bool thumbPruned: false
    // What the two workers (jobA, jobB below) are making now, or null.
    property var thumbJobs: [null, null]

    function isVideo(suffix) {
        const k = root.kinds[String(suffix).toLowerCase()]
        return !!k && k[0] === "Video"
    }

    function videoThumbKey(path, bytes, modified) {
        return Qt.md5(String(path) + "|" + Number(bytes) + "|" + Number(modified))
    }

    function videoThumbUrl(key) {
        return root.fileUrl(root.thumbDir + "/" + key + ".jpg")
    }

    function requestVideoThumb(key, path) {
        if (!root.thumbnailsFor(path) || !root.videoThumbsOk || root.videoDone[key] === true || root.videoFailed[key] === true)
            return
        if (root.thumbQueue.some(j => j.key === key) || root.thumbJobs.some(j => j !== null && j.key === key))
            return
        root.thumbQueue = root.thumbQueue.concat([{ key: key, path: path }])
        root.pumpThumbs()
    }

    // The icon went away before its job started.
    function cancelVideoThumb(key) {
        root.thumbQueue = root.thumbQueue.filter(j => j.key !== key)
    }

    function pumpThumbs() {
        const workers = [jobA, jobB]
        root.thumbQueue = root.thumbQueue.filter(j => root.thumbnailsFor(j.path))
        for (let i = 0; i < workers.length; i++) {
            if (root.thumbQueue.length === 0 || !root.videoThumbsOk)
                return
            if (root.thumbJobs[i] !== null)
                continue
            const j = root.thumbQueue[0]
            root.thumbQueue = root.thumbQueue.slice(1)
            const jobs = root.thumbJobs.slice()
            jobs[i] = j
            root.thumbJobs = jobs
            const prune = root.thumbPruned ? "0" : "1"
            root.thumbPruned = true
            workers[i].exec(["sh", "-c", root.thumbScript, "sh", j.path, root.thumbDir + "/" + j.key + ".jpg", root.thumbDir, prune])
        }
    }

    function thumbFinished(i, code) {
        const j = root.thumbJobs[i]
        const jobs = root.thumbJobs.slice()
        jobs[i] = null
        root.thumbJobs = jobs
        if (j) {
            const m = {}
            m[j.key] = true
            if (code === 0)
                root.videoDone = Object.assign({}, root.videoDone, m)
            else
                root.videoFailed = Object.assign({}, root.videoFailed, m)
        }
        if (code === 3) {
            // No ffmpegthumbnailer and no ffmpeg.
            root.videoThumbsOk = false
            root.thumbQueue = []
        }
        root.pumpThumbs()
    }

    Process {
        id: jobA
        onExited: code => root.thumbFinished(0, code)
    }

    Process {
        id: jobB
        onExited: code => root.thumbFinished(1, code)
    }

    readonly property string thumbScript: (
            "path=$1\n"
            + "out=$2\n"
            + "dir=$3\n"
            + "prune=$4\n"
            + "mkdir -p -- \"$dir\" || exit 1\n"
            + "[ \"$prune\" = 1 ] && find \"$dir\" -type f -mtime +60 -delete 2>/dev/null\n"
            + "[ -s \"$out\" ] && exit 0\n"
            + "[ -r \"$path\" ] || exit 1\n"
            + "T=\"\"\n"
            + "command -v timeout >/dev/null 2>&1 && T=\"timeout 20\"\n"
            + "tmp=\"$out.tmp.jpg\"\n"
            + "if command -v ffmpegthumbnailer >/dev/null 2>&1; then\n"
            + "  $T ffmpegthumbnailer -i \"$path\" -o \"$tmp\" -s 256 -q 6 >/dev/null 2>&1\n"
            + "elif command -v ffmpeg >/dev/null 2>&1; then\n"
            + "  $T ffmpeg -nostdin -v error -y -ss 2 -i \"$path\" -frames:v 1 -vf scale=256:-2 \"$tmp\" >/dev/null 2>&1\n"
            + "  [ -s \"$tmp\" ] || $T ffmpeg -nostdin -v error -y -i \"$path\" -frames:v 1 -vf scale=256:-2 \"$tmp\" >/dev/null 2>&1\n"
            + "else\n"
            + "  exit 3\n"
            + "fi\n"
            + "if [ -s \"$tmp\" ]; then\n"
            + "  mv -f -- \"$tmp\" \"$out\"\n"
            + "else\n"
            + "  rm -f -- \"$tmp\"\n"
            + "  exit 1\n"
            + "fi\n"
    )

    // Special folders get their own icon when the theme has one.
    readonly property var folderIcons: ({
        "Downloads": "folder-download", "Documents": "folder-documents", "Pictures": "folder-pictures",
        "Videos": "folder-videos", "Music": "folder-music", "Desktop": "user-desktop"
    })

    function suffixOf(name) {
        const i = String(name).lastIndexOf(".")
        return i > 0 ? String(name).substring(i + 1).toLowerCase() : ""
    }

    function isImage(suffix) {
        return root.imageSuffixes.indexOf(String(suffix).toLowerCase()) >= 0
    }

    function iconNameFor(isDir, suffix, name) {
        if (isDir)
            return root.folderIcons[name] ?? "folder"
        const k = root.kinds[String(suffix).toLowerCase()]
        return k ? k[1] : "text-x-generic"
    }

    function typeLabel(isDir, suffix) {
        if (isDir)
            return "Folder"
        const k = root.kinds[String(suffix).toLowerCase()]
        if (k)
            return k[0]
        return suffix !== "" ? String(suffix).toUpperCase() + " file" : "File"
    }

    function sizeText(bytes) {
        const b = Number(bytes)
        if (!(b >= 0))
            return ""
        if (b < 1000)
            return b + " B"
        const units = ["kB", "MB", "GB", "TB"]
        let v = b / 1000
        let i = 0
        while (v >= 999.5 && i < units.length - 1) {
            v /= 1000
            i++
        }
        return (v >= 100 ? v.toFixed(0) : v.toFixed(1)) + " " + units[i]
    }

    // Today: the time. This year: day and month. Older: with the year.
    function dateText(date) {
        const d = new Date(date)
        if (isNaN(d.getTime()))
            return ""
        const now = new Date()
        if (d.toDateString() === now.toDateString())
            return Qt.formatTime(d, "hh:mm")
        if (d.getFullYear() === now.getFullYear())
            return Qt.formatDate(d, "d MMM")
        return Qt.formatDate(d, "d MMM yyyy")
    }

    // A name for one line: a newline inside it would break the row.
    function oneLine(name) {
        return String(name).replace(/[\r\n\t]+/g, " ")
    }

    // ===== doing things with a path =====
    function fileUrl(path) {
        return IconCursorService.fileUrl(path)
    }

    // The default application (folders: the default file manager).
    function open(path) {
        Quickshell.execDetached(["xdg-open", path])
    }

    function openInManager(dir) {
        Quickshell.execDetached(["xdg-open", dir])
    }

    // The file manager with the item selected (FileManager1 over D-Bus); the folder
    // that holds it, when no file manager answers.
    function reveal(path) {
        const dir = path.substring(0, Math.max(1, path.lastIndexOf("/")))
        Quickshell.execDetached(["sh", "-c",
            "gdbus call --session --dest org.freedesktop.FileManager1 --object-path /org/freedesktop/FileManager1 "
            + "--method org.freedesktop.FileManager1.ShowItems \"[\\\"$1\\\"]\" \"\" >/dev/null 2>&1 || xdg-open \"$2\"",
            "sh", root.fileUrl(path), dir])
    }

    function copyPath(path) {
        Quickshell.execDetached(["wl-copy", "--", path])
    }

    // On the clipboard as a file: paste it in a file manager.
    function copyFile(path) {
        Quickshell.execDetached(["sh", "-c", "printf '%s\\r\\n' \"$1\" | wl-copy --type text/uri-list", "sh", root.fileUrl(path)])
    }

    function addToShelf(path) {
        ShelfService.addFile(path)
    }

    // Empties the trash (gio when there is one, else the two folders' contents).
    function emptyTrash() {
        Quickshell.execDetached(["sh", "-c",
            "gio trash --empty >/dev/null 2>&1 || find \"$1/files\" \"$1/info\" -mindepth 1 -delete >/dev/null 2>&1",
            "sh", root.trashDir])
    }

    // Puts a trashed item back where it was deleted from (its .trashinfo says where). If
    // something is there now, it comes back as "name (restored)". Only for the trash's own
    // items; a relative Path= (a trash on another disk) is left alone.
    function restore(path) {
        Quickshell.execDetached(["bash", "-c",
            "f=$1\n"
            + "n=${f##*/}\n"
            + "t=${f%/files/*}\n"
            + "info=\"$t/info/$n.trashinfo\"\n"
            + "[ -f \"$info\" ] || exit 1\n"
            + "p=$(sed -n 's/^Path=//p' \"$info\" | head -n 1)\n"
            + "p=$(printf '%s' \"$p\" | sed 's/\\\\/\\\\\\\\/g; s/%/\\\\x/g')\n"
            + "p=$(printf '%b' \"$p\")\n"
            + "case $p in /*) ;; *) exit 1;; esac\n"
            + "dir=${p%/*}\n"
            + "[ -n \"$dir\" ] || dir=/\n"
            + "mkdir -p -- \"$dir\" || exit 1\n"
            + "d=$p\n"
            + "i=1\n"
            + "while [ -e \"$d\" ] || [ -L \"$d\" ]; do\n"
            + "  if [ $i -eq 1 ]; then d=\"$p (restored)\"; else d=\"$p (restored $i)\"; fi\n"
            + "  i=$((i+1))\n"
            + "done\n"
            + "mv -- \"$f\" \"$d\" && rm -f -- \"$info\"\n",
            "bash", path])
    }

    // Opens the trash in the file manager (trash:/// when gio knows it).
    function openTrashInManager() {
        Quickshell.execDetached(["sh", "-c",
            "gio open trash:/// >/dev/null 2>&1 || xdg-open \"$1\"", "sh", root.trashPath])
    }

    function useAsStackFolder(path) {
        SettingsService.set("dock.files.folder", path)
    }
}
