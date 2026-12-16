#!/usr/bin/env swift
import CoreWLAN
import Foundation

@objc private protocol CWInterfacePrivate {
    @objc optional func cachedScanResults() -> Set<CWNetwork>
    @objc optional func lastPreferredNetworkJoined() -> NSObject
}

let client = CWWiFiClient.shared()
guard let iface = client.interface() else {
    print("wifi=disabled\nssid=\ninterface=\nsignal=0")
    exit(0)
}
let ifName = iface.interfaceName ?? "en0"
let priv = iface as AnyObject

func getActiveSSID() -> String {
    guard iface.powerOn() && iface.wlanChannel() != nil else { return "" }
    if let prof = priv.lastPreferredNetworkJoined?() {
        if let s = prof.value(forKey: "ssid") as? String, !s.isEmpty {
            return s
        }
    }
    if let s = iface.ssid(), !s.isEmpty {
        return s
    }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
    proc.arguments = ["-listpreferredwirelessnetworks", ifName]
    let pipe = Pipe()
    proc.standardOutput = pipe
    if (try? proc.run()) != nil {
        proc.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        if let out = String(data: data, encoding: .utf8) {
            let lines = out.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.count > 1 && !lines[1].isEmpty {
                return lines[1]
            }
        }
    }
    return ""
}

let cmd = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "status"

switch cmd {
case "status":
    let power = iface.powerOn()
    let ssid = getActiveSSID()
    let rssi = (power && !ssid.isEmpty) ? iface.rssiValue() : 0
    let sigPercent = (rssi == 0 && ssid.isEmpty) ? 0 : max(0, min(100, 2 * (rssi + 100)))
    print("wifi=\(power ? "enabled" : "disabled")")
    print("ssid=\(ssid)")
    print("interface=\(ifName)")
    print("signal=\(sigPercent)")

case "scan":
    let force = CommandLine.arguments.contains("--force") || CommandLine.arguments.contains("-f")
    var networks: [CWNetwork] = []
    if !force, let cached = priv.cachedScanResults?(), !cached.isEmpty {
        networks = Array(cached)
    } else {
        if let scanned = try? iface.scanForNetworks(withSSID: nil) {
            networks = Array(scanned)
        } else if let cached = priv.cachedScanResults?() {
            networks = Array(cached)
        }
    }

    let activeSSID = getActiveSSID()
    var dict = [String: CWNetwork]()
    for net in networks {
        guard let ssid = net.ssid, !ssid.isEmpty else { continue }
        if let existing = dict[ssid] {
            if net.rssiValue > existing.rssiValue {
                dict[ssid] = net
            }
        } else {
            dict[ssid] = net
        }
    }

    let sortedNets = dict.values.sorted { a, b in
        let aConnected = (a.ssid == activeSSID)
        let bConnected = (b.ssid == activeSSID)
        if aConnected != bConnected { return aConnected }
        return a.rssiValue > b.rssiValue
    }

    var printedActive = false
    for net in sortedNets {
        guard let ssid = net.ssid else { continue }
        let sig = max(0, min(100, 2 * (net.rssiValue + 100)))
        let isOpen = net.supportsSecurity(.none)
        let sec = isOpen ? "--" : "WPA2"
        let inUse = (ssid == activeSSID) ? "*" : ""
        if inUse == "*" { printedActive = true }
        print("\(sig)|\(sec)|\(inUse)|\(ssid)")
    }
    if !activeSSID.isEmpty && !printedActive {
        let sig = max(0, min(100, 2 * (iface.rssiValue() + 100)))
        print("\(sig)|WPA2|*|\(activeSSID)")
    }

case "connect":
    guard CommandLine.arguments.count >= 3 else {
        FileHandle.standardError.write(Data("Usage: wifi.swift connect <ssid> [password]\n".utf8))
        exit(1)
    }
    let targetSsid = CommandLine.arguments[2]
    let password = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : nil

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
    var args = ["-setairportnetwork", ifName, targetSsid]
    if let p = password, !p.isEmpty {
        args.append(p)
    }
    proc.arguments = args
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = pipe
    do {
        try proc.run()
        proc.waitUntilExit()
    } catch {
        FileHandle.standardError.write(Data("Failed to execute networksetup: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let out = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if proc.terminationStatus != 0 || out.contains("Failed") || out.contains("Error") || out.contains("Could not find") {
        let msg = out.isEmpty ? "Failed to connect to \(targetSsid)" : out
        FileHandle.standardError.write(Data("\(msg)\n".utf8))
        exit(proc.terminationStatus != 0 ? proc.terminationStatus : 1)
    }

case "disconnect":
    iface.disassociate()

case "power":
    let targetState: String
    if CommandLine.arguments.count > 2 {
        let arg = CommandLine.arguments[2].lowercased()
        if arg == "toggle" {
            targetState = iface.powerOn() ? "off" : "on"
        } else if arg == "on" || arg == "off" {
            targetState = arg
        } else {
            targetState = "on"
        }
    } else {
        targetState = iface.powerOn() ? "off" : "on"
    }

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
    proc.arguments = ["-setairportpower", ifName, targetState]
    try? proc.run()
    proc.waitUntilExit()
    exit(proc.terminationStatus)

case "interface":
    print(ifName)

default:
    FileHandle.standardError.write(Data("Unknown command: \(cmd)\n".utf8))
    exit(1)
}
