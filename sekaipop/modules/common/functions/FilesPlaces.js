.pragma library

var iconOptions = [
    { id: "auto", label: "Automatic", icon: "auto_awesome" },
    { id: "folder", label: "Folder", icon: "folder" },
    { id: "music_note", label: "Music", icon: "music_note" },
    { id: "description", label: "Documents", icon: "description" },
    { id: "image", label: "Pictures", icon: "image" },
    { id: "movie", label: "Videos", icon: "movie" },
    { id: "download", label: "Downloads", icon: "download" },
    { id: "desktop_windows", label: "Desktop", icon: "desktop_windows" },
    { id: "home", label: "Home", icon: "home" },
    { id: "code", label: "Code", icon: "code" },
    { id: "sports_esports", label: "Games", icon: "sports_esports" },
    { id: "cloud", label: "Cloud", icon: "cloud" },
    { id: "storage", label: "Storage", icon: "storage" },
    { id: "work", label: "Work", icon: "work" },
    { id: "school", label: "Study", icon: "school" },
    { id: "favorite", label: "Favorite", icon: "favorite" },
    { id: "star", label: "Star", icon: "star" },
    { id: "delete", label: "Trash", icon: "delete" }
]

function isIcon(value) {
    return iconOptions.some(option => option.id === value)
}

function automaticIcon(path) {
    const name = String(path).replace(/\/+$/, "").split("/").pop().toLowerCase()
    const names = {
        music: "music_note", musics: "music_note", musiques: "music_note",
        document: "description", documents: "description", docs: "description",
        pictures: "image", images: "image", photos: "image",
        video: "movie", videos: "movie", movies: "movie", films: "movie",
        download: "download", downloads: "download",
        desktop: "desktop_windows", projects: "code", code: "code",
        games: "sports_esports", trash: "delete"
    }
    return Object.prototype.hasOwnProperty.call(names, name) ? names[name] : "folder"
}

function iconChoice(item) {
    if (isIcon(item.iconChoice))
        return item.iconChoice
    // Earlier versions always wrote icon:"folder". Treat that as automatic,
    // unless the new iconChoice field explicitly requests the generic folder.
    return item.icon !== "folder" && isIcon(item.icon) ? item.icon : "auto"
}

// Stored as JSON strings so the existing settings/IPC format stays unchanged.
function array(text) {
    try {
        const value = JSON.parse(text)
        return Array.isArray(value) ? value : []
    } catch (error) {
        return []
    }
}

function custom(text) {
    const seen = new Set()
    return array(text).filter(item => {
        if (!item || typeof item !== "object" || typeof item.key !== "string"
                || !/^CUSTOM_[A-Z0-9_]+$/.test(item.key) || seen.has(item.key)
                || typeof item.path !== "string" || !item.path.startsWith("/"))
            return false
        seen.add(item.key)
        return true
    }).map(item => ({
        key: item.key, path: item.path,
        label: String(item.label || item.path.split("/").filter(p => p).pop() || "/")
            .replace(/[\r\n\t]+/g, " ").slice(0, 80),
        iconChoice: iconChoice(item),
        icon: iconChoice(item) === "auto" ? automaticIcon(item.path) : iconChoice(item),
        custom: true
    }))
}

function hidden(text) {
    return array(text).filter(key => typeof key === "string")
}

function visible(places, hiddenKeys) {
    return places.filter(place => hiddenKeys.indexOf(place.key) < 0)
}

function page(places, slots, index) {
    const size = Math.max(1, Math.min(10, Math.floor(Number(slots) || 6)))
    const count = Math.max(1, Math.ceil(places.length / size))
    const current = Math.max(0, Math.min(count - 1, Math.floor(Number(index) || 0)))
    return { count: count, index: current, items: places.slice(current * size, (current + 1) * size) }
}
