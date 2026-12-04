import AppKit

// Renders the app icon at 1024x1024 following the macOS icon grid:
// an 824pt rounded square centered on the canvas, with a soft shadow.
// Same recipe as the GitHub / Meilisearch / Vercel status apps: dark tile, brand glow in the upper right,
// the menu bar glyph in white, and a bar beneath it in the brand colour.
let canvas: CGFloat = 1024
let out = CommandLine.arguments[1]

guard let ctx = CGContext(data: nil, width: Int(canvas), height: Int(canvas), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("no context")
}
ctx.setAllowsAntialiasing(true)
ctx.interpolationQuality = .high

let brand = (r: CGFloat(0.45), g: CGFloat(0.76), b: CGFloat(1.0)) // GaugeStyle.brand, glacier blue

let tile: CGFloat = 824
let origin = (canvas - tile) / 2
let tileRect = CGRect(x: origin, y: origin, width: tile, height: tile)
let radius = tile * 0.2237
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

// Shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: CGColor(gray: 0, alpha: 0.45))
ctx.addPath(tilePath)
ctx.setFillColor(CGColor(gray: 0.05, alpha: 1))
ctx.fillPath()
ctx.restoreGState()

// Background gradient (deep charcoal to near-black)
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
let colors = [CGColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1), CGColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1)] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: canvas / 2, y: tileRect.maxY), end: CGPoint(x: canvas / 2, y: tileRect.minY), options: [])

// Glacier-blue glow in the upper right, echoing the menu
let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                      colors: [CGColor(red: brand.r, green: brand.g, blue: brand.b, alpha: 0.32),
                               CGColor(red: brand.r, green: brand.g, blue: brand.b, alpha: 0)] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: tileRect.maxX - 120, y: tileRect.maxY - 120), startRadius: 0,
                       endCenter: CGPoint(x: tileRect.maxX - 120, y: tileRect.maxY - 120), endRadius: 620, options: [])

// Inner highlight edge
ctx.addPath(CGPath(roundedRect: tileRect.insetBy(dx: 3, dy: 3), cornerWidth: radius - 3, cornerHeight: radius - 3, transform: nil))
ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.07))
ctx.setLineWidth(6)
ctx.strokePath()
ctx.restoreGState()

// The menu bar glyph: SF Symbols' cross-country skier, in white, optically centered above the bar.
let config = NSImage.SymbolConfiguration(pointSize: 360, weight: .medium)
    .applying(.init(paletteColors: [.white]))
guard let symbol = NSImage(systemSymbolName: "figure.skiing.crosscountry", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) else { fatalError("missing symbol") }
let maxGlyph = CGSize(width: 480, height: 400)
let scale = min(maxGlyph.width / symbol.size.width, maxGlyph.height / symbol.size.height)
let glyphSize = CGSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
let glyphRect = CGRect(x: (canvas - glyphSize.width) / 2, y: canvas / 2 - glyphSize.height / 2 + 64,
                       width: glyphSize.width, height: glyphSize.height)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: CGColor(gray: 0, alpha: 0.35))
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
symbol.draw(in: glyphRect)
NSGraphicsContext.restoreGraphicsState()
ctx.restoreGState()

// Open-terrain bar beneath the glyph: translucent track, glacier-blue fill
let barWidth: CGFloat = 430
let barHeight: CGFloat = 54
let barRect = CGRect(x: (canvas - barWidth) / 2, y: glyphRect.minY - 104, width: barWidth, height: barHeight)
ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
ctx.setFillColor(CGColor(gray: 1, alpha: 0.16))
ctx.fillPath()
let fillRect = CGRect(x: barRect.minX, y: barRect.minY, width: barWidth * 0.62, height: barHeight)
ctx.addPath(CGPath(roundedRect: fillRect, cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
ctx.setFillColor(CGColor(red: brand.r, green: brand.g, blue: brand.b, alpha: 1))
ctx.fillPath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
