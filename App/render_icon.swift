#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: render_icon.swift <input.png> <output.icns>\n", stderr)
    exit(1)
}

let srcPath = CommandLine.arguments[1]
let outIcnsPath = CommandLine.arguments[2]

guard let nsImg = NSImage(contentsOfFile: srcPath),
      let srcCG = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load image: \(srcPath)\n", stderr)
    exit(1)
}

guard let cs = srcCG.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpace(name: CGColorSpace.sRGB) else {
    fputs("Failed to resolve color space for image: \(srcPath)\n", stderr)
    exit(1)
}

func renderMaster(pixelSize: Int) -> CGImage {
    let s = CGFloat(pixelSize)
    // Match Apple macOS .icns proportion (824 / 1024 ≈ 0.805)
    let iconSize = (s * 824.0 / 1024.0).rounded()
    let origin = ((s - iconSize) / 2.0).rounded()
    let drawRect = CGRect(x: origin, y: origin, width: iconSize, height: iconSize)

    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("Failed to create CGContext for size \(pixelSize)\n", stderr)
        exit(1)
    }
    ctx.interpolationQuality = .high

    let shadowScale = s / 1024.0
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12.0 * shadowScale),
        blur: 24.0 * shadowScale,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28)
    )
    ctx.draw(srcCG, in: drawRect)
    ctx.restoreGState()

    ctx.draw(srcCG, in: drawRect)
    guard let rendered = ctx.makeImage() else {
        fputs("Failed to render CGImage for size \(pixelSize)\n", stderr)
        exit(1)
    }
    return rendered
}

let fm = FileManager.default
let tmpDir = NSTemporaryDirectory() + "loupe-iconset-\(UUID().uuidString).iconset"
try fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
defer { try? fm.removeItem(atPath: tmpDir) }

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

var cache: [Int: Data] = [:]
for (filename, px) in entries {
    let data: Data
    if let existing = cache[px] {
        data = existing
    } else {
        let img = renderMaster(pixelSize: px)
        let rep = NSBitmapImageRep(cgImage: img)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to encode PNG for size \(px)\n", stderr)
            exit(1)
        }
        data = png
        cache[px] = data
    }
    try data.write(to: URL(fileURLWithPath: "\(tmpDir)/\(filename)"))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir, "-o", outIcnsPath]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
