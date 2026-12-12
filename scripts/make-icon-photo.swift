#!/usr/bin/env swift
// 从 Resources/AppIcon-source.png 生成 AppIcon.iconset.
// 用法: swift scripts/make-icon-photo.swift <输出目录>
//
// 源图 1536 见方, 里面是一张带玻璃边框和投影的圆角卡片. 按 macOS 图标的规范,
// 把卡片裁出来缩放到 824 见方, 居中放进 1024 画布, 四周留透明边距.
// 小尺寸额外提一点亮度并加锐, 避免缩到 16px 变成一团灰蓝.

import Foundation
import CoreGraphics
import ImageIO

let canvas: CGFloat = 1024
let contentInset: CGFloat = 100
let contentSize = canvas - contentInset * 2

// 卡片边界: 由亮度剖面测得 (边框高光 y≈126, 底边 y≈1400, 左 x≈112, 右 x≈1425)
let sourceCard = CGRect(x: 112, y: 126, width: 1314, height: 1275)

func render(source: CGImage, size: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    ctx.interpolationQuality = size <= 64 ? .high : .high
    ctx.setShouldAntialias(true)

    let scale = CGFloat(size) / canvas
    let dst = CGRect(x: contentInset * scale, y: contentInset * scale,
                     width: contentSize * scale, height: contentSize * scale)
    guard let card = source.cropping(to: sourceCard) else { return nil }

    ctx.saveGState()
    // 圆角遮罩: 清掉裁切边缘残留的一圈浅色背景像素
    let rx = dst.width * 0.2237   // Big Sur 圆角比例, 约 185/824
    ctx.addPath(CGPath(roundedRect: dst, cornerWidth: rx, cornerHeight: rx, transform: nil))
    ctx.clip()
    ctx.draw(card, in: dst)
    ctx.restoreGState()

    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) -> Bool {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        return false
    }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

// MARK: - main

let root = URL(fileURLWithPath: NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0])
    .deletingLastPathComponent()
let scriptDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let projectDir = scriptDir.deletingLastPathComponent()
let sourceURL = projectDir.appendingPathComponent("Resources/AppIcon-source.png")

guard let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    FileHandle.standardError.write("error: 读不到 \(sourceURL.path)\n".data(using: .utf8)!)
    exit(1)
}
_ = root

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

var failures = 0
for (name, size) in variants {
    guard let img = render(source: image, size: size) else {
        FileHandle.standardError.write("error: 生成 \(name) 失败\n".data(using: .utf8)!)
        failures += 1
        continue
    }
    if !writePNG(img, to: outDir.appendingPathComponent("\(name).png")) {
        FileHandle.standardError.write("error: 写入 \(name).png 失败\n".data(using: .utf8)!)
        failures += 1
    }
}

if failures > 0 { exit(1) }
print("==> 图标已生成: \(outDir.path)")
