#!/usr/bin/env swift
import AppKit
import Foundation

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let args = CommandLine.arguments
let autoCopy = args.contains("-a") || args.contains("--autocopy")

let sampler = NSColorSampler()
sampler.show { color in
    guard let color = color else {
        exit(1)
    }

    let rgb = color.usingColorSpace(.sRGB) ?? color
    let r = Int(round(max(0, min(1, rgb.redComponent)) * 255.0))
    let g = Int(round(max(0, min(1, rgb.greenComponent)) * 255.0))
    let b = Int(round(max(0, min(1, rgb.blueComponent)) * 255.0))
    let hex = String(format: "#%02x%02x%02x", r, g, b)

    if autoCopy {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(hex, forType: .string)
    }

    print(hex)
    fflush(stdout)
    exit(0)
}

app.run()
