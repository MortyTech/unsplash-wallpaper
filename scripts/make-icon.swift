// Draws the 1024x1024 app icon: a sunset over mountains. Usage: swift make-icon.swift out.png
import AppKit

let cs = CGColorSpaceCreateDeviceRGB()
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
func shape(_ ctx: CGContext, _ pts: [(CGFloat, CGFloat)], _ color: CGColor) {
    ctx.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
    for p in pts.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
    ctx.closePath()
    ctx.setFillColor(color)
    ctx.fillPath()
}

let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let path = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: c(0, 0, 0, 0.35))
ctx.addPath(path); ctx.setFillColor(c(0, 0, 0)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(path); ctx.clip()

// Sky
let sky = CGGradient(colorsSpace: cs,
                     colors: [c(0.17, 0.16, 0.48), c(0.80, 0.33, 0.55), c(1.0, 0.68, 0.40)] as CFArray,
                     locations: [0, 0.55, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 300), options: [.drawsAfterEndLocation])

// Sun
ctx.setFillColor(c(1.0, 0.92, 0.72))
ctx.fillEllipse(in: CGRect(x: 520, y: 500, width: 230, height: 230))

// Mountains
shape(ctx, [(100, 100), (100, 430), (300, 640), (430, 510), (610, 730), (924, 420), (924, 100)], c(0.45, 0.24, 0.48))
shape(ctx, [(300, 640), (360, 580), (330, 560), (300, 590), (265, 575)], c(1, 1, 1, 0.85))
shape(ctx, [(610, 730), (680, 660), (640, 640), (605, 675), (560, 650)], c(1, 1, 1, 0.85))
shape(ctx, [(100, 100), (100, 300), (260, 440), (400, 330), (570, 490), (770, 310), (924, 390), (924, 100)], c(0.16, 0.12, 0.30))
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
