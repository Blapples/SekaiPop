#!/usr/bin/env swift
import AppKit
import Foundation

func callSACLock() {
    let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)
    if let handle = handle {
        if let sym = dlsym(handle, "SACLockScreenImmediate") {
            let fn = unsafeBitCast(sym, to: (@convention(c) () -> Void).self)
            fn()
        }
        dlclose(handle)
    }
}

func isScreenLocked() -> Bool {
    if let dict = CGSessionCopyCurrentDictionary() as? [String: Any] {
        if let locked = dict["CGSSessionScreenIsLocked"] as? Bool {
            return locked
        }
        if let lockedNum = dict["CGSSessionScreenIsLocked"] as? Int {
            return lockedNum != 0
        }
    }
    return false
}

let args = CommandLine.arguments
let cmd = args.count > 1 ? args[1] : "status"

switch cmd {
case "lock":
    callSACLock()
    print("locked")
    exit(0)

case "status":
    let locked = isScreenLocked()
    print("locked=\(locked ? "true" : "false")")
    exit(0)

case "sleep":
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    proc.arguments = ["displaysleepnow"]
    try? proc.run()
    proc.waitUntilExit()
    exit(0)

case "watch":
    let dnc = DistributedNotificationCenter.default()
    dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
        print("event=locked")
        fflush(stdout)
    }
    dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
        print("event=unlocked")
        fflush(stdout)
    }

    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
        print("event=screensleep")
        fflush(stdout)
    }
    ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
        print("event=screenwake")
        fflush(stdout)
    }

    print("watching")
    fflush(stdout)
    RunLoop.main.run()

default:
    print("Usage: lock.swift [lock|status|sleep|watch]")
    exit(1)
}
