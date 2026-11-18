#!/usr/bin/env swift
import Cocoa

let blacklistNames: Set<String> = [
    "loginwindow", "universalAccessAuthWarn", "UserNotificationCenter",
    "MenuBarAgent", "WindowManager", "PowerChime", "DockHelper",
    "CoreServicesUIAgent", "AquaAppearanceHelper", "SoftwareUpdateNotificationManager",
    "BackgroundTaskManagementAgent", "IOUIAgent", "com.apple.hiservices-xpcservice",
    "Dock", "SystemUIServer", "TextInputSwitcher", "coreautha", "AirPlayUIAgent",
    "TextInputMenuAgent", "AccessibilityUIServer", "ViewBridgeAuxiliary", "CursorUIViewService",
    "imklaunchagent", "sharingd", "UIKitSystem", "CampoRemoteService", "AuthenticationServicesAgent"
]

let blacklistBundles: Set<String> = [
    "org.quickshell.shell", "org.python.python", "com.apple.WebKit.WebContent",
    "com.apple.WebKit.GPU", "com.apple.WebKit.Networking", "com.apple.Safari.SandboxBroker"
]

let knownTrayBundles: Set<String> = [
    "ru.keepcoder.Telegram", "com.tinyspeck.slackmacgap", "com.hnc.Discord",
    "com.spotify.client", "org.keepassxc.keepassxc", "com.valvesoftware.steam",
    "org.videolan.vlc", "com.getdropbox.dropbox", "io.tailscale.ipn.macos",
    "com.docker.docker", "com.electron.dockerdesktop", "com.1password.1password",
    "com.raycast.macos", "com.runningwithcrayons.Alfred", "com.obdev.LittleSnitchAgent",
    "com.surteesstudios.Bartender", "com.jordanbaird.Ice", "com.dwarvesv.minimalbar"
]

func escapeJson(_ str: String) -> String {
    return str
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
        .replacingOccurrences(of: "\t", with: "\\t")
}

func shouldIncludeApp(_ app: NSRunningApplication, extraIds: Set<String>) -> Bool {
    let bid = app.bundleIdentifier ?? ""
    let name = app.localizedName ?? ""
    let path = app.bundleURL?.path ?? app.executableURL?.path ?? ""

    if blacklistBundles.contains(bid) || blacklistNames.contains(name) { return false }
    if name == "Quickshell" || bid == "org.quickshell.shell" { return false }
    if path.contains("WebKit") || path.contains("XPCServices") || name.contains("Web Content") { return false }
    if path.hasSuffix(".exe") { return false }

    if extraIds.contains(bid) || extraIds.contains(name) {
        return true
    }

    if app.activationPolicy == .accessory {
        if path.hasPrefix("/System/Library") && !path.contains("ControlCenter") {
            return false
        }
        return true
    }

    if app.activationPolicy == .regular {
        if knownTrayBundles.contains(bid) {
            return true
        }
    }

    return false
}

func listApps(extraIds: Set<String>) {
    var items: [[String: Any]] = []
    var seenIds = Set<String>()

    // 1. Native Menu Bar Peek entry
    let peekId = "com.apple.menubar.peek"
    items.append([
        "id": peekId,
        "title": "Menu Bar",
        "icon": "image://icon/Mission Control",
        "bundleId": peekId,
        "path": "/System/Applications/Mission Control.app",
        "pid": 0,
        "policy": "system",
        "status": 1
    ])
    seenIds.insert(peekId)

    // 2. Control Center entry
    let ccId = "com.apple.controlcenter"
    items.append([
        "id": ccId,
        "title": "Control Center",
        "icon": "image://icon/" + ccId,
        "bundleId": ccId,
        "path": "/System/Library/CoreServices/ControlCenter.app",
        "pid": 0,
        "policy": "system",
        "status": 1
    ])
    seenIds.insert(ccId)

    // 3. Running user & accessory apps
    for app in NSWorkspace.shared.runningApplications {
        if shouldIncludeApp(app, extraIds: extraIds) {
            let bid = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? ""
            let id = !bid.isEmpty ? bid : name
            if id.isEmpty || seenIds.contains(id) { continue }
            seenIds.insert(id)

            let path = app.bundleURL?.path ?? app.executableURL?.path ?? ""
            let policy = app.activationPolicy == .accessory ? "accessory" : "regular"
            let iconTarget = !bid.isEmpty ? bid : name
            let iconUri = "image://icon/" + iconTarget

            items.append([
                "id": id,
                "title": name,
                "icon": iconUri,
                "bundleId": bid,
                "path": path,
                "pid": Int(app.processIdentifier),
                "policy": policy,
                "status": 1
            ])
        }
    }

    // Format output as JSON
    var jsonParts: [String] = []
    for item in items {
        let id = escapeJson(item["id"] as? String ?? "")
        let title = escapeJson(item["title"] as? String ?? "")
        let icon = escapeJson(item["icon"] as? String ?? "")
        let bundleId = escapeJson(item["bundleId"] as? String ?? "")
        let path = escapeJson(item["path"] as? String ?? "")
        let pid = item["pid"] as? Int ?? 0
        let policy = escapeJson(item["policy"] as? String ?? "accessory")
        let status = item["status"] as? Int ?? 1

        let obj = "{\"id\":\"\(id)\",\"title\":\"\(title)\",\"icon\":\"\(icon)\",\"bundleId\":\"\(bundleId)\",\"path\":\"\(path)\",\"pid\":\(pid),\"policy\":\"\(policy)\",\"status\":\(status)}"
        jsonParts.append(obj)
    }

    print("[" + jsonParts.joined(separator: ",") + "]")
}

func activateApp(target: String) {
    if target == "com.apple.controlcenter" {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"]
        try? proc.run()
        return
    }

    if let pid = Int32(target), let app = NSRunningApplication(processIdentifier: pid) {
        if #available(macOS 14.0, *) {
            app.activate()
        } else {
            app.activate(options: .activateIgnoringOtherApps)
        }
        return
    }

    for app in NSWorkspace.shared.runningApplications {
        if app.bundleIdentifier == target || app.localizedName == target {
            if #available(macOS 14.0, *) {
                app.activate()
            } else {
                app.activate(options: .activateIgnoringOtherApps)
            }
            return
        }
    }

    // Fallback: open command
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    if target.contains(".") {
        proc.arguments = ["-b", target]
    } else {
        proc.arguments = ["-a", target]
    }
    try? proc.run()
}

func quitApp(target: String) {
    if let pid = Int32(target), let app = NSRunningApplication(processIdentifier: pid) {
        app.terminate()
        return
    }
    for app in NSWorkspace.shared.runningApplications {
        if app.bundleIdentifier == target || app.localizedName == target {
            app.terminate()
            return
        }
    }
}

func getAutohide() -> Bool {
    let script = "tell application \"System Events\" to tell dock preferences to get autohide menu bar"
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-e", script]
    let pipe = Pipe()
    proc.standardOutput = pipe
    if (try? proc.run()) != nil {
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        if let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
            return out == "true"
        }
    }
    return false
}

func setAutohide(_ val: Bool) {
    let script = "tell application \"System Events\" to tell dock preferences to set autohide menu bar to \(val)"
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-e", script]
    try? proc.run()
    proc.waitUntilExit()
    print("autohide=\(val)")
}

let args = CommandLine.arguments
let cmd = args.count > 1 ? args[1] : "list"

switch cmd {
case "list":
    var extraIds = Set<String>()
    if args.count > 2 && !args[2].isEmpty {
        let parts = args[2].split(separator: ",").map { String($0) }
        extraIds.formUnion(parts)
    }
    listApps(extraIds: extraIds)

case "activate":
    guard args.count > 2 else { exit(1) }
    activateApp(target: args[2])

case "quit":
    guard args.count > 2 else { exit(1) }
    quitApp(target: args[2])

case "autohide":
    if args.count > 2 {
        let sub = args[2]
        if sub == "toggle" {
            let cur = getAutohide()
            setAutohide(!cur)
        } else if sub == "set", args.count > 3 {
            setAutohide(args[3] == "true" || args[3] == "1")
        } else {
            print("autohide=\(getAutohide())")
        }
    } else {
        print("autohide=\(getAutohide())")
    }

case "settings":
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    proc.arguments = ["x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"]
    try? proc.run()

default:
    print("Usage: menubar.swift [list [extras] | activate <id|pid> | quit <id|pid> | autohide [get|set <bool>|toggle] | settings]")
}
