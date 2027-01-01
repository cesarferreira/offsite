// Draws the Offsite app icon (1024x1024 PNG): a browser window whose page is a globe made of
// pixels, since the client only ever sees pixels of a page rendered elsewhere.
//
//   swift scripts/make-icon.swift assets/icon.png
//
// scripts/make-app.sh turns the PNG into the bundle's .icns with sips and iconutil.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Top-left origin, like the design grid.
ctx.translateBy(x: 0, y: S)
ctx.scaleBy(x: 1, y: -1)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}
func gradient(_ a: UInt32, _ b: UInt32) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: [rgb(a), rgb(b)] as CFArray, locations: [0, 1])!
}

// macOS icon grid: an 824 pt rounded square centred in 1024, with a soft drop shadow.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.35))
ctx.addPath(bodyPath)
ctx.setFillColor(rgb(0x17181b))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
ctx.drawLinearGradient(gradient(0x2a2c31, 0x111214), start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
ctx.restoreGState()

// The browser window.
let win = CGRect(x: 208, y: 250, width: 608, height: 520)
let winPath = CGPath(roundedRect: win, cornerWidth: 44, cornerHeight: 44, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: rgb(0x000000, 0.45))
ctx.addPath(winPath)
ctx.setFillColor(rgb(0x0e0f11))
ctx.fillPath()
ctx.restoreGState()
// Its title bar, with an address field.
let barH: CGFloat = 92
ctx.saveGState()
ctx.addPath(winPath)
ctx.clip()
ctx.setFillColor(rgb(0x2b2d32))
ctx.fill(CGRect(x: win.minX, y: win.minY, width: win.width, height: barH))
ctx.restoreGState()
let field = CGRect(x: win.minX + 44, y: win.minY + 28, width: win.width - 88, height: 36)
ctx.addPath(CGPath(roundedRect: field, cornerWidth: 18, cornerHeight: 18, transform: nil))
ctx.setFillColor(rgb(0x3d4047))
ctx.fillPath()
ctx.addPath(winPath)
ctx.setStrokeColor(rgb(0xffffff, 0.10))
ctx.setLineWidth(3)
ctx.strokePath()

// The page: a globe drawn as a grid of pixel tiles, brighter towards the top left.
let page = CGRect(x: win.minX, y: win.minY + barH, width: win.width, height: win.height - barH)
let centre = CGPoint(x: page.midX, y: page.midY + 4)
let radius: CGFloat = 168
let cell: CGFloat = 28
let gap: CGFloat = 4
// An odd count puts a tile on the centre, so the equator and the middle meridian are tile rows.
let cols = Int((radius * 2) / cell) + 1
let origin = CGPoint(x: centre.x - CGFloat(cols) * cell / 2, y: centre.y - CGFloat(cols) * cell / 2)
let light = CGPoint(x: centre.x - radius * 0.45, y: centre.y - radius * 0.5)
for r in 0..<cols {
    for c in 0..<cols {
        let x = origin.x + CGFloat(c) * cell
        let y = origin.y + CGFloat(r) * cell
        let mid = CGPoint(x: x + cell / 2, y: y + cell / 2)
        let dx = mid.x - centre.x, dy = mid.y - centre.y
        let d = (dx * dx + dy * dy).squareRoot()
        if d > radius + cell * 0.25 { continue }
        // Meridian and parallel lines read as a globe: tiles on them are drawn darker.
        // A line is on a tile when it passes within half a tile of the tile's middle.
        let half = cell / 2
        let onParallel = abs(dy) < half || abs(abs(dy) - cell * 3) < half
        let ny = min(1, abs(dy) / radius)
        let arc = radius * 0.62 * (1 - ny * ny).squareRoot()
        let onMeridian = abs(dx) < half || (abs(abs(dx) - arc) < half * 0.9 && abs(dy) < radius - cell)
        let lx = mid.x - light.x, ly = mid.y - light.y
        let t = min(1, (lx * lx + ly * ly).squareRoot() / (radius * 2.0))
        let tile = CGRect(x: x + gap / 2, y: y + gap / 2, width: cell - gap, height: cell - gap)
        // Blue ramp from the focus-ring accent, lit at the top left.
        let hi = (r: 0.53, g: 0.74, b: 1.0), lo = (r: 0.16, g: 0.33, b: 0.70)
        var k = (r: hi.r + (lo.r - hi.r) * t, g: hi.g + (lo.g - hi.g) * t, b: hi.b + (lo.b - hi.b) * t)
        if onParallel || onMeridian { k = (r: k.r * 0.5, g: k.g * 0.5, b: k.b * 0.6) }
        ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.setFillColor(CGColor(srgbRed: k.r, green: k.g, blue: k.b, alpha: 1))
        ctx.fillPath()
    }
}

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
