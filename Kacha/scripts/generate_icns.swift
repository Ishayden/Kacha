#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_icns.swift <source-1024.png> <output.icns>\n", stderr)
    exit(1)
}

let inputPath = CommandLine.arguments[1]
let outputIcnsPath = CommandLine.arguments[2]

guard let srcData = try? Data(contentsOf: URL(fileURLWithPath: inputPath)),
      let srcRep = NSBitmapImageRep(data: srcData),
      let srcCG = srcRep.cgImage else {
    fputs("Error: Failed to load source PNG at \(inputPath)\n", stderr)
    exit(1)
}

/// 生成遵循 Apple macOS HIG 图标网格规范的 1024x1024 主母版（824x824 圆角主体 + 透明四周安全边距 + 柔和投影 + 玻璃高光边）
func composeMasterMacOSIcon(artwork: CGImage) -> CGImage? {
    let canvasSide = 1024
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: canvasSide,
        height: canvasSide,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    ctx.interpolationQuality = .high

    // Apple HIG 1024 网格：824x824 居中（边距 100px，向下微偏 4px 平衡底部投影），圆角约 22.5% (185.4px)
    let bodyRect = CGRect(x: 100, y: 104, width: 824, height: 824)
    let cornerRadius: CGFloat = 185.4
    let squirclePath = CGPath(
        roundedRect: bodyRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // 1. 绘制 macOS 标准悬浮底部阴影
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 28,
        color: CGColor(srgbRed: 0.02, green: 0.04, blue: 0.14, alpha: 0.36)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.10, blue: 0.24, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. 裁剪圆角并铺满绘制原画（微缩进 2% 以裁去边缘可能存在的杂像素）
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()
    let drawRect = bodyRect.insetBy(dx: -8, dy: -8)
    ctx.draw(artwork, in: drawRect)

    // 3. 叠加细腻的顶部毛玻璃内缘高光描边
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()
}

func writeResizedPNG(_ master: CGImage, pixelSide: Int, to url: URL) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSide,
        height: pixelSide,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    ctx.interpolationQuality = .high
    ctx.draw(master, in: CGRect(x: 0, y: 0, width: pixelSide, height: pixelSide))
    guard let scaled = ctx.makeImage() else {
        throw NSError(domain: "IconGen", code: 2)
    }
    let rep = NSBitmapImageRep(cgImage: scaled)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    try png.write(to: url)
}

guard let master = composeMasterMacOSIcon(artwork: srcCG) else {
    fputs("Error: Failed to compose master icon\n", stderr)
    exit(1)
}

let tempIconset = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("Kacha_\(UUID().uuidString).iconset", isDirectory: true)
try FileManager.default.createDirectory(at: tempIconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempIconset) }

let specs: [(String, Int)] = [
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

for (name, px) in specs {
    try writeResizedPNG(master, pixelSide: px, to: tempIconset.appendingPathComponent(name))
}

let outURL = URL(fileURLWithPath: outputIcnsPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

// 同时保存一张合成后的 1024x1024 透明圆角预览图便于查看
let previewURL = outURL.deletingLastPathComponent().appendingPathComponent("AppIcon-Preview.png")
try writeResizedPNG(master, pixelSide: 1024, to: previewURL)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempIconset.path, "-o", outURL.path]
try proc.run()
proc.waitUntilExit()

guard proc.terminationStatus == 0 else {
    fputs("Error: iconutil exited with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
print("Generated \(outURL.path) successfully.")
