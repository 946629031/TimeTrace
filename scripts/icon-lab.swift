#!/usr/bin/env swift
// 时迹 icon 备选方案实验室: 一次渲染多种风格, 供挑选后再替换 Resources/AppIcon.icns.
// 用法: swift scripts/icon-lab.swift <输出目录>
//
// 每个方案都画在 1024 画布的同一条 superellipse 轮廓里, 只比较内部视觉.
// 全部 CoreGraphics 矢量绘制, 无外部依赖.

import Foundation
import CoreGraphics
import ImageIO

let canvas: CGFloat = 1024
/// macOS 图标内容区留白 (1024 画布里留 100).
let inset: CGFloat = 100
let cardRect = CGRect(x: inset, y: inset, width: canvas - inset * 2, height: canvas - inset * 2)
let center = CGPoint(x: canvas / 2, y: canvas / 2)

// MARK: - 基础工具

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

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

/// 竖向渐变的圆角底, 上亮下暗.
func setBg(_ ctx: CGContext, _ colors: [CGColor]) {
    ctx.saveGState()
    ctx.addPath(squirclePath(rect: cardRect))
    ctx.clip()
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colors as CFArray, locations: nil) {
        ctx.drawLinearGradient(g,
                               start: CGPoint(x: cardRect.midX, y: cardRect.maxY),
                               end: CGPoint(x: cardRect.midX, y: cardRect.minY),
                               options: [])
    }
    ctx.restoreGState()
}

/// 径向渐变的圆角底.
func setRadialBg(_ ctx: CGContext, _ inner: CGColor, _ outer: CGColor, at c: CGPoint, radius: CGFloat) {
    ctx.saveGState()
    ctx.addPath(squirclePath(rect: cardRect))
    ctx.clip()
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [inner, outer] as CFArray, locations: nil) {
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
    }
    ctx.restoreGState()
}

func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect {
    CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
}

// MARK: - 方案 1: 三色分类环

/// 三段彩色弧对应 学习 / 工作 / 娱乐, 中心一颗深色"定位"点.
func styleTriRing(_ ctx: CGContext) {
    setBg(ctx, [rgb(255, 255, 255), rgb(224, 231, 244)])

    let r: CGFloat = 266
    let gap = CGFloat.pi * 0.055
    let span = 2 * CGFloat.pi / 3
    let colors: [CGColor] = [rgb(74, 128, 240), rgb(139, 92, 246), rgb(245, 158, 11)]

    ctx.setLineCap(.round)
    ctx.setLineWidth(58)
    for i in 0..<3 {
        ctx.setStrokeColor(colors[i])
        let s = CGFloat.pi * 0.5 + CGFloat(i) * span + gap / 2
        ctx.addArc(center: center, radius: r, startAngle: s, endAngle: s + span - gap, clockwise: false)
        ctx.strokePath()
    }

    ctx.setFillColor(rgb(38, 48, 72))
    ctx.fillEllipse(in: circle(center, 104))
    ctx.setLineWidth(20)
    ctx.setStrokeColor(rgb(255, 255, 255, 0.92))
    ctx.addArc(center: center, radius: 44, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    ctx.strokePath()
}

// MARK: - 方案 2: 深空光带

/// 一条 S 形渐层光带, 两端各一颗节点, 表示"时间在流动".
func styleRibbon(_ ctx: CGContext) {
    setBg(ctx, [rgb(30, 36, 62), rgb(8, 10, 19)])

    let a = CGPoint(x: 296, y: 320)
    let b = CGPoint(x: 722, y: 634)
    let path = CGMutablePath()
    path.move(to: a)
    path.addCurve(to: b,
                  control1: CGPoint(x: 400, y: 722),
                  control2: CGPoint(x: 612, y: 228))

    ctx.saveGState()
    ctx.addPath(path)
    ctx.setLineWidth(100)
    ctx.setLineCap(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [rgb(94, 234, 212), rgb(96, 124, 255)] as CFArray,
                          locations: [0, 1]) {
        ctx.drawLinearGradient(g, start: a, end: b, options: [])
    }
    ctx.restoreGState()

    // 终点: 当前这一刻, 光在带子端头里透出来
    ctx.saveGState()
    if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [rgb(255, 255, 255, 0.92), rgb(255, 255, 255, 0)] as CFArray,
                          locations: [0, 1]) {
        ctx.drawRadialGradient(g, startCenter: b, startRadius: 0,
                               endCenter: b, endRadius: 96, options: [])
    }
    ctx.restoreGState()
}

// MARK: - 方案 3: 暖色沙漏

/// 暖橙渐变底 + 简笔沙漏, 上半部残沙, 下半部堆沙.
func styleHourglass(_ ctx: CGContext) {
    setBg(ctx, [rgb(252, 196, 88), rgb(226, 96, 63)])

    let cx: CGFloat = 512
    let topY: CGFloat = 698
    let botY: CGFloat = 326
    let waist: CGFloat = 512
    let half: CGFloat = 132
    let h: CGFloat = topY - waist   // 一个三角的高度

    // 沙漏本体的蝴蝶结轮廓: 两个尖对尖的三角
    let body = CGMutablePath()
    body.move(to: CGPoint(x: cx - half, y: topY))
    body.addLine(to: CGPoint(x: cx + half, y: topY))
    body.addLine(to: CGPoint(x: cx, y: waist))
    body.addLine(to: CGPoint(x: cx + half, y: botY))
    body.addLine(to: CGPoint(x: cx - half, y: botY))
    body.addLine(to: CGPoint(x: cx, y: waist))
    body.closeSubpath()

    // 上半部残留的沙: 只占顶部一段
    let remain: CGFloat = 0.42
    let upper = CGMutablePath()
    upper.move(to: CGPoint(x: cx - half, y: topY))
    upper.addLine(to: CGPoint(x: cx + half, y: topY))
    upper.addLine(to: CGPoint(x: cx + half * (1 - remain), y: topY - h * remain))
    upper.addLine(to: CGPoint(x: cx - half * (1 - remain), y: topY - h * remain))
    upper.closeSubpath()

    // 下半部堆积的沙
    let pile: CGFloat = 0.58
    let lower = CGMutablePath()
    lower.move(to: CGPoint(x: cx - half, y: botY))
    lower.addLine(to: CGPoint(x: cx + half, y: botY))
    lower.addLine(to: CGPoint(x: cx + half * pile, y: botY + h * pile))
    lower.addLine(to: CGPoint(x: cx - half * pile, y: botY + h * pile))
    lower.closeSubpath()

    ctx.setFillColor(rgb(255, 255, 255, 0.40))
    ctx.addPath(upper)
    ctx.fillPath()

    ctx.setFillColor(rgb(255, 255, 255, 0.97))
    ctx.addPath(lower)
    ctx.fillPath()

    // 沙漏轮廓
    ctx.setLineWidth(15)
    ctx.setLineJoin(.round)
    ctx.setStrokeColor(rgb(255, 255, 255, 0.88))
    ctx.addPath(body)
    ctx.strokePath()

    // 腰部下落的细沙
    ctx.setLineCap(.round)
    ctx.setLineWidth(11)
    ctx.setStrokeColor(rgb(255, 255, 255, 0.85))
    ctx.move(to: CGPoint(x: cx, y: waist - 16))
    ctx.addLine(to: CGPoint(x: cx, y: waist - 76))
    ctx.strokePath()

    // 上下盖子
    for y in [topY + 6, botY - 40] {
        let cap = CGRect(x: 350, y: y, width: 324, height: 32)
        ctx.addPath(CGPath(roundedRect: cap, cornerWidth: 16, cornerHeight: 16, transform: nil))
        ctx.setFillColor(rgb(255, 255, 255, 0.96))
        ctx.fillPath()
    }
}

// MARK: - 方案 4: 使用时长柱

/// 三根错落的圆角柱 + 一条"今天"基准线, 直接对应看板的用量图.
func styleBars(_ ctx: CGContext) {
    setBg(ctx, [rgb(20, 40, 34), rgb(7, 14, 12)])

    let baseline: CGFloat = 300
    let bars: [(x: CGFloat, h: CGFloat, base: CGColor, tip: CGColor)] = [
        (348, 190, rgb(22, 158, 110), rgb(61, 220, 151)),
        (468, 396, rgb(46, 192, 156), rgb(142, 246, 206)),
        (588, 288, rgb(198, 162, 64), rgb(250, 229, 140)),
    ]
    for bar in bars {
        let rect = CGRect(x: bar.x, y: baseline, width: 88, height: bar.h)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil))
        ctx.clip()
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [bar.base, bar.tip] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g,
                                   start: CGPoint(x: rect.midX, y: rect.minY),
                                   end: CGPoint(x: rect.midX, y: rect.maxY),
                                   options: [])
        }
        ctx.restoreGState()
    }

    // 基线
    ctx.setLineWidth(9)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(rgb(255, 255, 255, 0.26))
    ctx.move(to: CGPoint(x: 302, y: baseline - 16))
    ctx.addLine(to: CGPoint(x: 722, y: baseline - 16))
    ctx.strokePath()
}

// MARK: - 方案 5: 极简折线

/// 浅色底 + 一笔深墨趋势线, 终点一颗橙色圆点.
func styleTrend(_ ctx: CGContext) {
    setBg(ctx, [rgb(255, 255, 255), rgb(255, 242, 220)])

    let pts = [CGPoint(x: 320, y: 372), CGPoint(x: 452, y: 550),
               CGPoint(x: 570, y: 428), CGPoint(x: 700, y: 672)]
    let line = CGMutablePath()
    line.move(to: pts[0])
    for p in pts.dropFirst() { line.addLine(to: p) }

    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.setLineWidth(54)
    ctx.setStrokeColor(rgb(31, 42, 60))
    ctx.addPath(line)
    ctx.strokePath()

    let end = pts[3]
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 60, color: rgb(255, 122, 69, 0.42))
    ctx.setFillColor(rgb(255, 122, 69))
    ctx.fillEllipse(in: circle(end, 46))
    ctx.restoreGState()
    ctx.setFillColor(rgb(255, 255, 255, 0.95))
    ctx.fillEllipse(in: circle(end, 16))
}

// MARK: - 方案 6: 同心轨道

/// 深紫底 + 两道同心轨道, 一颗暖黄卫星在轨.
func styleOrbit(_ ctx: CGContext) {
    setRadialBg(ctx, rgb(44, 49, 94), rgb(9, 11, 20),
                at: CGPoint(x: 512, y: 604), radius: 420)

    ctx.setLineCap(.round)
    ctx.setLineWidth(24)
    ctx.setStrokeColor(rgb(255, 255, 255, 0.30))
    ctx.addArc(center: center, radius: 300, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    ctx.strokePath()

    ctx.setLineWidth(20)
    ctx.setStrokeColor(rgb(255, 255, 255, 0.15))
    ctx.addArc(center: center, radius: 192, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    ctx.strokePath()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 40, color: rgb(150, 175, 255, 0.55))
    ctx.setFillColor(rgb(255, 255, 255, 0.97))
    ctx.fillEllipse(in: circle(center, 64))
    ctx.restoreGState()

    let angle = CGFloat.pi * 0.22
    let moon = CGPoint(x: center.x + cos(angle) * 300, y: center.y + sin(angle) * 300)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 58, color: rgb(255, 198, 92, 0.90))
    ctx.setFillColor(rgb(255, 198, 92))
    ctx.fillEllipse(in: circle(moon, 34))
    ctx.restoreGState()
}

// MARK: - 渲染

func drawStyle(_ style: Int, in ctx: CGContext) {
    switch style {
    case 1: styleTriRing(ctx)
    case 2: styleRibbon(ctx)
    case 3: styleHourglass(ctx)
    case 4: styleBars(ctx)
    case 5: styleTrend(ctx)
    case 6: styleOrbit(ctx)
    default: break
    }
}

func makeImage(style: Int, size: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    drawStyle(style, in: ctx)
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

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-lab")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

var failures = 0
for style in 1...6 {
    for size in [512, 1024] {
        guard let image = makeImage(style: style, size: size) else {
            FileHandle.standardError.write("error: 方案 \(style) 生成失败\n".data(using: .utf8)!)
            failures += 1
            continue
        }
        let name = String(format: "style-%02d-%d.png", style, size)
        if !writePNG(image, to: outDir.appendingPathComponent(name)) {
            FileHandle.standardError.write("error: 写入 \(name) 失败\n".data(using: .utf8)!)
            failures += 1
        }
    }
}

if failures > 0 { exit(1) }
print("==> 备选图标已生成: \(outDir.path)")
