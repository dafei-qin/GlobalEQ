import AppKit
import CoreGraphics

// Minimal icon artwork (full-bleed square; make_icon.swift crops it into the macOS icon shape).
// Usage: swift draw_minimal_icon.swift <light|dark> <output.png>
let args = CommandLine.arguments
guard args.count == 3, ["light", "dark"].contains(args[1]) else {
    print("Usage: draw_minimal_icon.swift <light|dark> <output.png>")
    exit(1)
}
let dark = args[1] == "dark"
let size = 1024

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

// Background: very subtle vertical gradient
let bgTop = dark ? rgb(0x3A3A3C) : rgb(0xFFFFFF)
let bgBottom = dark ? rgb(0x1C1C1E) : rgb(0xE9E9EE)
let bg = CGGradient(colorsSpace: cs, colors: [bgBottom, bgTop] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size), options: [])

// Four sliders: track + filled part + round knob
let ink = dark ? rgb(0xF5F5F7) : rgb(0x1D1D1F)
let track = dark ? rgb(0xFFFFFF, 0.16) : rgb(0x1D1D1F, 0.12)
let accent = rgb(0x0A84FF)

let xs: [CGFloat] = [287, 437, 587, 737]
let levels: [CGFloat] = [0.38, 0.78, 0.52, 0.86]
let trackW: CGFloat = 30
let bottom: CGFloat = 262, top: CGFloat = 762
let knobD: CGFloat = 104

for (i, x) in xs.enumerated() {
    let rect = CGRect(x: x - trackW / 2, y: bottom, width: trackW, height: top - bottom)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: trackW / 2, cornerHeight: trackW / 2, transform: nil))
    ctx.setFillColor(track)
    ctx.fillPath()

    let ky = bottom + (top - bottom) * levels[i]
    let filled = CGRect(x: x - trackW / 2, y: bottom, width: trackW, height: ky - bottom)
    ctx.addPath(CGPath(roundedRect: filled, cornerWidth: trackW / 2, cornerHeight: trackW / 2, transform: nil))
    ctx.setFillColor(ink)
    ctx.fillPath()

    // Knobs: the highest one uses the accent color, the rest use the ink color
    let knob = CGRect(x: x - knobD / 2, y: ky - knobD / 2, width: knobD, height: knobD)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: rgb(0x000000, dark ? 0.5 : 0.18))
    ctx.setFillColor(i == 3 ? accent : ink)
    ctx.fillEllipse(in: knob)
    ctx.restoreGState()
}

guard let out = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: out)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("✅ \(args[2])")
