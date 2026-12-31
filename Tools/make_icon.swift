// Draws the app icon (1024 x 1024 PNG).
// Usage: swift Tools/make_icon.swift TVRemote/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let out = CommandLine.arguments[1]
let size = 1024
let s = CGFloat(size)
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

// Background
let bg = CGGradient(colorsSpace: cs, colors: [rgb(0.17, 0.19, 0.22), rgb(0.05, 0.055, 0.065)] as CFArray,
                    locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])

let c = CGPoint(x: s / 2, y: s / 2)

// Direction pad ring
let ringR: CGFloat = 340
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: rgb(0, 0, 0, 0.55))
ctx.setFillColor(rgb(0.12, 0.13, 0.15))
ctx.fillEllipse(in: CGRect(x: c.x - ringR, y: c.y - ringR, width: ringR * 2, height: ringR * 2))
ctx.setShadow(offset: .zero, blur: 0, color: nil)
ctx.setStrokeColor(rgb(1, 1, 1, 0.07))
ctx.setLineWidth(5)
ctx.strokeEllipse(in: CGRect(x: c.x - ringR + 2.5, y: c.y - ringR + 2.5, width: ringR * 2 - 5, height: ringR * 2 - 5))

// Arrows (chevrons)
ctx.setStrokeColor(rgb(0.86, 0.88, 0.92))
ctx.setLineWidth(30)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
for angle in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 2) {
    let d: CGFloat = 250
    let tip = CGPoint(x: c.x + d * cos(angle), y: c.y + d * sin(angle))
    let back: CGFloat = 42, half: CGFloat = 52
    let bx = c.x + (d - back) * cos(angle), by = c.y + (d - back) * sin(angle)
    let px = -sin(angle), py = cos(angle)
    ctx.move(to: CGPoint(x: bx + half * px, y: by + half * py))
    ctx.addLine(to: tip)
    ctx.addLine(to: CGPoint(x: bx - half * px, y: by - half * py))
    ctx.strokePath()
}

// OK button
let okR: CGFloat = 125
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - okR, y: c.y - okR, width: okR * 2, height: okR * 2))
ctx.clip()
let ok = CGGradient(colorsSpace: cs, colors: [rgb(0.36, 0.62, 1.0), rgb(0.15, 0.38, 0.88)] as CFArray,
                    locations: [0, 1])!
ctx.drawLinearGradient(ok, start: CGPoint(x: c.x, y: c.y + okR), end: CGPoint(x: c.x, y: c.y - okR), options: [])
ctx.restoreGState()

let image = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("ok")
