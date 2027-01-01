// Draws the Offsite app icon (1024x1024 PNG) in the style of the macOS app icons: a glossy blue
// planet on a white tile, its right half breaking up into square pixels of its own colour, since
// the client only ever sees pixels of a web rendered elsewhere.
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

typealias RGB = (CGFloat, CGFloat, CGFloat)
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}
func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map { rgb($0.0, $0.1) } as CFArray, locations: stops.map { $0.2 })!
}
func mix(_ a: RGB, _ b: RGB, _ t: CGFloat) -> RGB {
    (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
}

// The tile: macOS's 824 pt rounded square centred in 1024, white to pale grey, with a drop shadow
// and a glassy rim that is brightest along the top.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.30))
ctx.addPath(bodyPath)
ctx.setFillColor(rgb(0xffffff))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
ctx.drawLinearGradient(gradient([(0xffffff, 1, 0), (0xe9edf5, 1, 1)]),
                       start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 2.5, dy: 2.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setLineWidth(5)
ctx.replacePathWithStrokedPath()
ctx.clip()
ctx.drawLinearGradient(gradient([(0xffffff, 0.8, 0), (0xffffff, 0.15, 0.5), (0xffffff, 0.35, 1)]),
                       start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
ctx.restoreGState()

// The planet: a sphere lit from the top left, deep indigo in shadow to sky blue in the light, with
// a cool rim light at the bottom right and a specular highlight.
let centre = CGPoint(x: 512, y: 512)
let radius: CGFloat = 300
let deep: RGB = (0.10, 0.13, 0.55), mid: RGB = (0.15, 0.45, 0.98), light: RGB = (0.55, 0.85, 1.0)
func planet(_ p: CGPoint) -> RGB? {
    let x = (p.x - centre.x) / radius, y = (p.y - centre.y) / radius
    let d2 = x * x + y * y
    if d2 > 1 { return nil }
    let z = (1 - d2).squareRoot()
    let lit = max(0, x * -0.45 + y * -0.6 + z * 0.66)
    var c = lit < 0.5 ? mix(deep, mid, lit * 2) : mix(mid, light, (lit - 0.5) * 2)
    c = mix(c, (0.75, 0.9, 1.0), min(1, pow(1 - z, 3) * max(0, x * 0.6 + y * 0.8) * 1.4))
    let hx = x + 0.38, hy = y + 0.45
    return mix(c, (1, 1, 1), max(0, 1 - (hx * hx + hy * hy) / 0.05) * 0.9)
}

// Left of `cut` the planet is smooth; right of it, tiles sampled from it, spreading apart.
let cell: CGFloat = 50
let cut: CGFloat = centre.x + 20
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 26), blur: 50, color: rgb(0x1a2a80, 0.40))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
// The smooth half, rasterised pixel by pixel with an antialiased edge.
let n = Int(radius * 2)
let raster = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let px = raster.data!.bindMemory(to: UInt8.self, capacity: raster.bytesPerRow * n)
for j in 0..<n {
    for i in 0..<n {
        let p = CGPoint(x: centre.x - radius + CGFloat(i) + 0.5, y: centre.y - radius + CGFloat(j) + 0.5)
        if p.x > cut { continue }
        guard let c = planet(p) else { continue }
        let dx = p.x - centre.x, dy = p.y - centre.y
        let a = min(1, max(0, radius - (dx * dx + dy * dy).squareRoot() + 0.5))
        let o = j * raster.bytesPerRow + i * 4
        px[o] = UInt8(c.0 * 255 * a)
        px[o + 1] = UInt8(c.1 * 255 * a)
        px[o + 2] = UInt8(c.2 * 255 * a)
        px[o + 3] = UInt8(a * 255)
    }
}
ctx.saveGState()
ctx.translateBy(x: centre.x - radius, y: centre.y + radius)
ctx.scaleBy(x: 1, y: -1)
ctx.draw(raster.makeImage()!, in: CGRect(x: 0, y: 0, width: CGFloat(n), height: CGFloat(n)))
ctx.restoreGState()
// The pixel half.
for j in -7...7 {
    for i in 0...7 {
        let x0 = cut + CGFloat(i) * cell, y0 = centre.y + CGFloat(j) * cell - cell / 2
        guard let c = planet(CGPoint(x: x0 + cell / 2, y: y0 + cell / 2)) else { continue }
        let gap: CGFloat = 4 + CGFloat(i) / 7 * 10
        let tile = CGRect(x: x0 + gap / 2, y: y0 + gap / 2, width: cell - gap, height: cell - gap)
        ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
        ctx.fillPath()
    }
}
ctx.endTransparencyLayer()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
