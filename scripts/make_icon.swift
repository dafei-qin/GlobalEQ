import AppKit
import CoreGraphics

// Crops square artwork into the standard macOS icon shape: 1024 canvas, 824 body,
// continuous-corner squircle + drop shadow + thin highlight stroke.
let args = CommandLine.arguments
guard args.count == 3, let src = NSImage(contentsOfFile: args[1]),
      let srcCG = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("Usage: make_icon.swift <source> <output.png>")
    exit(1)
}

let size = 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)

/// Superellipse (|x|^n + |y|^n = 1), close to Apple's continuous icon corners.
func squircle(in r: CGRect, n: Double = 5.0, steps: Int = 720) -> CGPath {
    let p = CGMutablePath()
    let a = r.width / 2, b = r.height / 2
    let cx = r.midX, cy = r.midY
    for i in 0...steps {
        let t = Double(i) / Double(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
    }
    p.closeSubpath()
    return p
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.interpolationQuality = .high
let shape = squircle(in: body)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
ctx.addPath(shape)
ctx.setFillColor(CGColor(gray: 0.1, alpha: 1))
ctx.fillPath()
ctx.restoreGState()

// Body: clip the artwork into the shape (slightly enlarged to trim edge artifacts)
ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
let inset: CGFloat = -24
ctx.draw(srcCG, in: body.insetBy(dx: inset, dy: inset))
ctx.restoreGState()

// Thin highlight stroke for a subtle glassy edge
ctx.saveGState()
ctx.addPath(squircle(in: body.insetBy(dx: 1.5, dy: 1.5)))
ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.18))
ctx.setLineWidth(3)
ctx.strokePath()
ctx.restoreGState()

guard let out = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: out)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("✅ \(args[2])")
