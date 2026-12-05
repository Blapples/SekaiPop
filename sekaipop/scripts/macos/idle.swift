#!/usr/bin/env swift
import AppKit
import Foundation
import IOKit
import IOKit.pwr_mgt

func getIdleSeconds() -> Double {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
    guard service != 0 else { return 0 }
    defer { IOObjectRelease(service) }
    if let prop = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
        if let ns = prop as? UInt64 {
            return Double(ns) / 1_000_000_000.0
        }
        if let num = prop as? NSNumber {
            return num.doubleValue / 1_000_000_000.0
        }
    }
    return 0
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

func assertionState() -> (displayInhibited: Bool, sleepInhibited: Bool) {
    var displayInhibited = false
    var sleepInhibited = false

    var byProcRef: Unmanaged<CFDictionary>?
    if IOPMCopyAssertionsByProcess(&byProcRef) == kIOReturnSuccess,
       let byProc = byProcRef?.takeRetainedValue() as? [NSNumber: [[String: Any]]] {
        for (_, list) in byProc {
            for item in list {
                let type = item[kIOPMAssertionTypeKey as String] as? String ?? ""
                let proc = item["Process Name"] as? String ?? ""
                if type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion" {
                    displayInhibited = true
                    sleepInhibited = true
                } else if (type == "PreventUserIdleSystemSleep" || type == "NoIdleSleepAssertion")
                    && proc != "powerd" && proc != "bluetoothd" {
                    sleepInhibited = true
                }
            }
        }
    } else {
        var statusRef: Unmanaged<CFDictionary>?
        if IOPMCopyAssertionsStatus(&statusRef) == kIOReturnSuccess,
           let status = statusRef?.takeRetainedValue() as? [String: Any] {
            if let d = status["PreventUserIdleDisplaySleep"] as? Int, d > 0 {
                displayInhibited = true
                sleepInhibited = true
            }
        }
    }

    return (displayInhibited, sleepInhibited)
}

func readPmsetTimers() -> (displaysleep: Int, sleep: Int) {
    let proc = Process()
    let pipe = Pipe()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    proc.arguments = ["-g"]
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    do {
        try proc.run()
        proc.waitUntilExit()
    } catch {
        return (-1, -1)
    }

    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    guard let out = String(data: data, encoding: .utf8) else {
        return (-1, -1)
    }

    var displayMin = -1
    var sleepMin = -1
    for raw in out.split(separator: "\n") {
        let parts = raw.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2 else { continue }
        if parts[0] == "displaysleep", let v = Int(parts[1]) {
            displayMin = v
        } else if parts[0] == "sleep", let v = Int(parts[1]) {
            sleepMin = v
        }
    }
    return (displayMin, sleepMin)
}

let args = CommandLine.arguments
let cmd = args.count > 1 ? args[1] : "status"

switch cmd {
case "status":
    let timers = readPmsetTimers()
    let idle = Int(getIdleSeconds().rounded(.down))
    let inh = assertionState()
    print("displaysleep=\(timers.displaysleep)")
    print("sleep=\(timers.sleep)")
    print("idle=\(idle)")
    print("displayInhibited=\(inh.displayInhibited ? "true" : "false")")
    print("sleepInhibited=\(inh.sleepInhibited ? "true" : "false")")
    exit(0)

case "watch":
    guard args.count >= 5,
          let lockSec = Int(args[2]), lockSec >= 0,
          let screenOffSec = Int(args[3]), screenOffSec >= 0,
          let sleepSec = Int(args[4]), sleepSec >= 0 else {
        fputs("Usage: idle.swift watch <lockSec> <screenOffSec> <sleepSec>\n", stderr)
        exit(2)
    }

    var prevRawIdle = getIdleSeconds()
    var prevTick = Date()
    var displayBaseIdle = 0.0
    var sleepBaseIdle = 0.0
    var firedLock = false
    var firedScreenOff = false
    var firedSleep = false

    func resetCycle(rebaseToCurrent: Bool) {
        let nowIdle = rebaseToCurrent ? getIdleSeconds() : 0.0
        displayBaseIdle = nowIdle
        sleepBaseIdle = nowIdle
        prevRawIdle = nowIdle
        firedLock = false
        firedScreenOff = false
        firedSleep = false
    }

    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
        resetCycle(rebaseToCurrent: true)
    }
    ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
        resetCycle(rebaseToCurrent: true)
    }
    let dnc = DistributedNotificationCenter.default()
    dnc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
        resetCycle(rebaseToCurrent: true)
    }

    Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
        let now = Date()
        let tickGap = now.timeIntervalSince(prevTick)
        prevTick = now

        let rawIdle = getIdleSeconds()
        if tickGap > 5.0 {
            resetCycle(rebaseToCurrent: true)
            return
        }

        if rawIdle + 0.5 < prevRawIdle || (rawIdle < 1.5 && prevRawIdle >= 1.5) {
            displayBaseIdle = 0.0
            sleepBaseIdle = 0.0
            firedLock = false
            firedScreenOff = false
            firedSleep = false
        }
        prevRawIdle = rawIdle

        let inh = assertionState()
        if inh.displayInhibited {
            displayBaseIdle = rawIdle
        }
        if inh.sleepInhibited {
            sleepBaseIdle = rawIdle
        }

        let displayIdle = max(0.0, rawIdle - displayBaseIdle)
        let sleepIdle = max(0.0, rawIdle - sleepBaseIdle)

        if lockSec > 0 && !firedLock && !inh.displayInhibited && displayIdle >= Double(lockSec) {
            firedLock = true
            if !isScreenLocked() {
                print("event=lock")
                fflush(stdout)
            }
        }
        if screenOffSec > 0 && !firedScreenOff && !inh.displayInhibited && displayIdle >= Double(screenOffSec) {
            firedScreenOff = true
            print("event=screenoff")
            fflush(stdout)
        }
        if sleepSec > 0 && !firedSleep && !inh.sleepInhibited && sleepIdle >= Double(sleepSec) {
            firedSleep = true
            print("event=sleep")
            fflush(stdout)
        }
    }

    print("watching")
    fflush(stdout)
    RunLoop.main.run()

default:
    fputs("Usage: idle.swift [status | watch <lockSec> <screenOffSec> <sleepSec>]\n", stderr)
    exit(2)
}
