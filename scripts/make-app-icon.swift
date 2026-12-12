#!/usr/bin/env swift
// 时迹 app 图标生成器: 用 CoreGraphics 矢量绘制, 按需输出各尺寸 PNG.
// 用法: swift scripts/make-app-icon.swift <输出目录>
//
// 设计: 靛蓝渐变底 + 未闭合的进度环 + 时钟指针, 环外的渐隐小圆点表示"迹"(记录在继续).
// 小尺寸会加粗线条并省略细节, 保证 16px 下仍然是可辨认的"环 + 指针".

import Foundation
import CoreGraphics
import ImageIO

let canvas: CGFloat = 1024
/// macOS 图标内容区留白 (1024 画布里留 100).
let inset: CGFloat = 100

// MARK: - 形状

/// 连续曲率的圆角方块 (superellipse), 比圆角矩形更接近系统图标轮廓.
func squirclePath(rect: CGRect, n: CGFloat = 5) -> CGPath {
    let path = CGMutablePath()
    let cx = rect.midX, cy = rect.midY
    let a = rect.width / 2, b = rect.height / 2
    let steps = 900
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = cx + a * copysign(pow(abs(ct), 2 / n), ct)
        let y = cy + b * copysign(pow(abs(st), 2 / n), st)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
        else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

// MARK: - 绘制

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func drawIcon(in ctx: CGContext, size: Int) {
    let space = CGColorSpaceCreateDeviceRGB()
    let rect = CGRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)

    // 背景: 上方偏亮靛蓝 -> 下方近黑蓝
    ctx.saveGState()
    ctx.addPath(squirclePath(rect: rect))
    ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [
        rgb(46, 62, 138), rgb(12, 17, 46)
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg,
                           start: CGPoint(x: rect.midX, y: rect.maxY),
                           end: CGPoint(x: rect.midX, y: rect.minY),
                           options: [])
    // 右上角一抹冷光, 避免整块底色发闷
    let glow = CGGradient(colorsSpace: space, colors: [
        rgb(120, 170, 255, 0.42), rgb(120, 170, 255, 0)
    ] as CFArray, locations: [0, 1])!
    let gc = CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY + rect.height * 0.84)
    ctx.drawRadialGradient(glow, startCenter: gc, startRadius: 0,
                           endCenter: gc, endRadius: rect.width * 0.60, options: [])
    ctx.restoreGState()

    // 小尺寸要加粗, 否则 16px 下线会被抗锯齿吃掉
    let bold: CGFloat = size <= 32 ? 2.4 : (size <= 128 ? 1.3 : 1.0)
    let center = CGPoint(x: canvas / 2, y: canvas / 2)
    let ringRadius: CGFloat = 292
    let lineWidth: CGFloat = 44 * bold

    ctx.setLineCap(.round)
    ctx.setLineWidth(lineWidth)

    // 底环: 一圈很淡的完整环
    ctx.setStrokeColor(rgb(255, 255, 255, 0.13))
    ctx.addArc(center: center, radius: ringRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    // 进度弧: 差 18 度没走完, 缺口朝右下
    ctx.setStrokeColor(rgb(122, 176, 255))
    ctx.addArc(center: center, radius: ringRadius,
               startAngle: .pi * (-0.2), endAngle: .pi * 1.7, clockwise: false)
    ctx.strokePath()

    // 缺口里的三个渐隐点 = 还在往上长
    if size > 128 {
        for k in 1...3 {
            let angle = CGFloat.pi * (-0.2 - Double(k) * 0.075)
            let r: CGFloat = 15 - CGFloat(k) * 1.5
            let p = CGPoint(x: center.x + cos(angle) * ringRadius,
                            y: center.y + sin(angle) * ringRadius)
            ctx.setFillColor(rgb(122, 176, 255, 0.45 - CGFloat(k) * 0.13))
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
    }

    // 分针: 12 点方向
    ctx.setLineWidth(42 * bold)
    ctx.setStrokeColor(rgb(255, 255, 255))
    ctx.move(to: CGPoint(x: center.x, y: center.y - 30))
    ctx.addLine(to: CGPoint(x: center.x, y: center.y + 190))
    ctx.strokePath()

    // 时针: 约 2 点方向 (只在较大尺寸出现, 小图会糊成一团)
    if size > 64 {
        ctx.setLineWidth(42 * bold)
        ctx.setStrokeColor(rgb(255, 255, 255, 0.78))
        let angle = CGFloat.pi * 0.24
        ctx.move(to: center)
        ctx.addLine(to: CGPoint(x: center.x + cos(angle) * 132,
                                y: center.y + sin(angle) * 132))
        ctx.strokePath()
    }

    // 轴心
    let hub: CGFloat = 46 * (size <= 32 ? 1.5 : 1.0)
    ctx.setFillColor(rgb(255, 255, 255))
    ctx.fillEllipse(in: CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2))
}

func makeImage(size: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    drawIcon(in: ctx, size: size)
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

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

// iconset 的文件名与像素尺寸是 iconutil 的硬约定
let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

var failures = 0
for (name, size) in variants {
    guard let image = makeImage(size: size) else {
        FileHandle.standardError.write("error: 生成 \(name) 失败\n".data(using: .utf8)!)
        failures += 1
        continue
    }
    let url = outDir.appendingPathComponent("\(name).png")
    if !writePNG(image, to: url) {
        FileHandle.standardError.write("error: 写入 \(name).png 失败\n".data(using: .utf8)!)
        failures += 1
    }
}

if failures > 0 { exit(1) }
print("==> 图标已生成: \(outDir.path)")
