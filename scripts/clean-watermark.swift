#!/usr/bin/env swift
// 去掉图片右下角的 AI 生成水印: 定位亮色文字包围盒, 用远处上下参考行做垂直插值填补.
// 用法: swift clean-watermark.swift <输入.png> <输出.png>
//
// 该区域背景是平滑渐变, 逐列取包围盒外侧的像素线性插值即可无缝.
// 参考行必须离文字足够远, 否则会把抗锯齿的亮边带进填充, 出现一块偏亮的矩形.

import Foundation
import CoreGraphics
import ImageIO

func loadImage(_ path: String) -> (UnsafeMutableRawPointer, Int, Int) {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("无法读取图片: \(path)")
    }
    let w = img.width, h = img.height
    let data = UnsafeMutableRawPointer.allocate(byteCount: w * 4 * h, alignment: 64)
    guard let ctx = CGContext(data: data, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("无法创建上下文")
    }
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (data, w, h)
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write("用法: clean-watermark.swift <输入.png> <输出.png>\n".data(using: .utf8)!)
    exit(2)
}
let (data, width, height) = loadImage(args[1])
let outPath = args[2]
let buf = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

/// 坐标以左上角为原点, CGContext 的位图数据本身就是从顶部逐行存放.
func px(_ x: Int, _ y: Int) -> (Int, Int, Int) {
    let o = y * width * 4 + x * 4
    return (Int(buf[o]), Int(buf[o + 1]), Int(buf[o + 2]))
}

func setPx(_ x: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int) {
    let o = y * width * 4 + x * 4
    buf[o] = UInt8(max(0, min(255, r)))
    buf[o + 1] = UInt8(max(0, min(255, g)))
    buf[o + 2] = UInt8(max(0, min(255, b)))
    buf[o + 3] = 255
}

func luminance(_ x: Int, _ y: Int) -> Double {
    let (r, g, b) = px(x, y)
    return 0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)
}

// MARK: - 定位: 先用高阈值找到文字主体, 再在其邻域用低阈值收紧包围盒

func boundingBox(xRange: Range<Int>, yRange: Range<Int>, threshold: Double) -> (Int, Int, Int, Int, Int) {
    var minX = width, minY = height, maxX = 0, maxY = 0, hits = 0
    for y in yRange {
        for x in xRange where luminance(x, y) > threshold {
            hits += 1
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
    return (minX, minY, maxX, maxY, hits)
}

let corner = boundingBox(xRange: (width * 3 / 4)..<width,
                         yRange: (height * 3 / 4)..<height,
                         threshold: 145)
guard corner.4 > 40 else {
    print("==> 右下角未检测到水印 (命中 \(corner.4) 像素), 原样输出")
    exit(0)
}

// 在锚点周围的窗口里用较低阈值精化, 把抗锯齿的浅边也圈进来
let margin = 60
let winX = max(0, corner.0 - margin)..<min(width, corner.2 + margin)
let winY = max(0, corner.1 - margin)..<min(height, corner.3 + margin)
let refined = boundingBox(xRange: winX, yRange: winY, threshold: 112)
let (minX, minY, maxX, maxY) = (refined.0, refined.1, refined.2, refined.3)
print("水印包围盒: x \(minX)..\(maxX), y \(minY)..\(maxY), 命中 \(refined.4) 像素")

// MARK: - 填补: 逐列在上下两条远处参考行之间插值

let pad = 13
let lx = max(0, minX - pad), rx = min(width - 1, maxX + pad)
let ty = max(0, minY - pad), by = min(height - 1, maxY + pad)
let refTop = max(0, minY - 27)
let refBottom = min(height - 1, maxY + 27)

func refRow(_ x: Int, _ base: Int, _ dir: Int) -> (Double, Double, Double) {
    var acc = (0.0, 0.0, 0.0), n = 0.0
    for k in 0..<5 {
        let y = max(0, min(height - 1, base + dir * k))
        let c = px(x, y)
        acc = (acc.0 + Double(c.0), acc.1 + Double(c.1), acc.2 + Double(c.2))
        n += 1
    }
    return (acc.0 / n, acc.1 / n, acc.2 / n)
}

let planeW = rx - lx + 1, planeH = by - ty + 1
var plane = [Double](repeating: 0, count: planeW * planeH * 3)
for yy in 0..<planeH {
    let t = Double(yy) / Double(max(1, planeH - 1))
    for xx in 0..<planeW {
        let x = lx + xx
        let a = refRow(x, refTop, -1)
        let b = refRow(x, refBottom, 1)
        let i = (yy * planeW + xx) * 3
        plane[i] = a.0 + (b.0 - a.0) * t
        plane[i + 1] = a.1 + (b.1 - a.1) * t
        plane[i + 2] = a.2 + (b.2 - a.2) * t
    }
}

// 两次 3x3 平滑, 去掉参考行残留的噪点
for _ in 0..<2 {
    var next = plane
    for yy in 0..<planeH {
        for xx in 0..<planeW {
            for c in 0..<3 {
                var sum = 0.0, n = 0.0
                for dy in -1...1 {
                    let ny = yy + dy
                    if ny < 0 || ny >= planeH { continue }
                    for dx in -1...1 {
                        let nx = xx + dx
                        if nx < 0 || nx >= planeW { continue }
                        sum += plane[(ny * planeW + nx) * 3 + c]
                        n += 1
                    }
                }
                next[(yy * planeW + xx) * 3 + c] = sum / n
            }
        }
    }
    plane = next
}

for yy in 0..<planeH {
    for xx in 0..<planeW {
        let i = (yy * planeW + xx) * 3
        setPx(lx + xx, ty + yy,
              Int(plane[i].rounded()), Int(plane[i + 1].rounded()), Int(plane[i + 2].rounded()))
    }
}

// MARK: - 复核: 填补区亮度应与参考行基本一致

var leftover = 0
var maxDiff = 0.0
for y in ty...by {
    for x in lx...rx {
        let diff = luminance(x, y) - refRow(x, refTop, -1).0
        if diff > 14 { leftover += 1 }
        if diff > maxDiff { maxDiff = diff }
    }
}
print("复核: 异常亮像素 \(leftover) 个, 与参考行最大亮度差 \(String(format: "%.1f", maxDiff))")

// MARK: - 写出

guard let ctx = CGContext(data: data, width: width, height: height, bitsPerComponent: 8,
                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let out = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL,
                                                 "public.png" as CFString, 1, nil) else {
    fatalError("写出失败")
}
CGImageDestinationAddImage(dest, out, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("写出失败") }

print("==> 已输出: \(outPath)")
