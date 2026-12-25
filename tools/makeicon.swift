// File: tools/makeicon.swift
// SMBClientCopy - generate AppIcon.icns assets (original artwork, no system symbol fonts or SF Symbols used)
// Copyright (C) 2026 heinsega
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 生成 AppIcon.icns 素材：蓝底渐变圆角方 + 自绘双页纸图形（低透明度背景）+ 居中文字「SMB / CLIENT COPY」
// 说明：图标完全由本脚本用 NSBezierPath / NSGradient 绘制，不嵌入任何 Apple SF Symbols 或第三方素材
// （Apple SF Symbols License 不允许把 SF Symbols 用于 App 图标 / Logo；菜单栏里的运行时图标仍由系统 SF Symbols 提供，仅运行时使用）。
// 用法：swift tools/makeicon.swift /tmp/AppIcon.iconset && iconutil -c icns /tmp/AppIcon.iconset -o AppIcon.icns
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: outDir)
try! FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let entries: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

/// 在矩形内水平居中绘制一行文字
func drawCentered(_ text: String, in rect: NSRect, centerY: CGFloat, attributes: [NSAttributedString.Key: Any]) {
    let str = text as NSString
    let size = str.size(withAttributes: attributes)
    str.draw(at: NSPoint(x: rect.midX - size.width / 2, y: centerY - size.height / 2), withAttributes: attributes)
}

/// 自绘「双页文档」背景图形：两张叠放的圆角纸张（无任何系统符号 / 字体依赖）
func drawDocumentGlyph(center: NSPoint, size: CGFloat, alpha: CGFloat) {
    let w = size * 0.72
    let h = size * 0.90
    let corner = w * 0.14

    let backRect = NSRect(x: center.x - w * 0.30, y: center.y - h * 0.42, width: w, height: h)
    let frontRect = NSRect(x: center.x - w * 0.56, y: center.y - h * 0.54, width: w, height: h)

    NSColor.white.withAlphaComponent(alpha * 0.55).setFill()
    NSBezierPath(roundedRect: backRect, xRadius: corner, yRadius: corner).fill()

    NSColor.white.withAlphaComponent(alpha).setFill()
    let front = NSBezierPath(roundedRect: frontRect, xRadius: corner, yRadius: corner)
    front.fill()

    // 前页上的三条横线，表示文本内容
    NSColor(calibratedRed: 0.14, green: 0.44, blue: 0.72, alpha: alpha * 0.62).setFill()
    let lineH = h * 0.075
    let lineX = frontRect.minX + w * 0.20
    let lineW = w * 0.60
    for i in 0..<3 {
        let y = frontRect.minY + h * (0.56 - CGFloat(i) * 0.17)
        let rect = NSRect(x: lineX, y: y, width: i == 2 ? lineW * 0.68 : lineW, height: lineH)
        NSBezierPath(roundedRect: rect, xRadius: lineH / 2, yRadius: lineH / 2).fill()
    }
}

for (name, px) in entries {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    NSGraphicsContext.saveGraphicsState()
    let gctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = gctx
    gctx.imageInterpolation = .high
    let S = CGFloat(px)

    // macOS 图标网格：四周留边，圆角方形
    let margin = S * 0.095
    let rect = NSRect(x: margin, y: margin, width: S - margin * 2, height: S - margin * 2)
    let radius = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // 轻微底部阴影（仅在 >=64 像素绘制，避免小尺寸脏边）
    if px >= 64 {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = S * 0.035
        shadow.shadowOffset = NSSize(width: 0, height: -S * 0.02)
        shadow.set()
        NSColor(calibratedRed: 0.13, green: 0.42, blue: 0.68, alpha: 1).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // 蓝色渐变底（上方偏亮青蓝，下方偏深蓝）
    let gradient = NSGradient(starting: NSColor(calibratedRed: 0.25, green: 0.62, blue: 0.92, alpha: 1),
                              ending: NSColor(calibratedRed: 0.10, green: 0.36, blue: 0.64, alpha: 1))!
    gradient.draw(in: path, angle: -90)

    // 顶部高光
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let sheen = NSGradient(starting: NSColor.white.withAlphaComponent(0.22),
                           ending: NSColor.white.withAlphaComponent(0.0))!
    sheen.draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // 背景：自绘双页文档图形，放大后以低透明度垫在文字后面
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    drawDocumentGlyph(center: NSPoint(x: rect.midX, y: rect.midY - rect.height * 0.01),
                      size: rect.width * 0.92,
                      alpha: 0.20)
    NSGraphicsContext.restoreGraphicsState()

    // 主题文字：SMB / CLIENT COPY 居中放大显示，带轻微阴影与背景图形区分
    let showText = px >= 64
    if showText {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = S * 0.018
        shadow.shadowOffset = NSSize(width: 0, height: -S * 0.008)
        let smbAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: S * 0.255, weight: .heavy),
            .foregroundColor: NSColor.white,
            .kern: S * 0.010,
            .paragraphStyle: para,
            .shadow: shadow
        ]
        let hasSub = px >= 128
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: S * 0.088, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.96),
            .kern: S * 0.010,
            .paragraphStyle: para,
            .shadow: shadow
        ]
        if hasSub {
            drawCentered("SMB", in: rect, centerY: rect.minY + rect.height * 0.585, attributes: smbAttrs)
            drawCentered("CLIENT COPY", in: rect, centerY: rect.minY + rect.height * 0.335, attributes: subAttrs)
        } else {
            drawCentered("SMB", in: rect, centerY: rect.midY, attributes: smbAttrs)
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    let png = rep.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: outDir + "/" + name + ".png"))
}
print("iconset ok:", outDir)