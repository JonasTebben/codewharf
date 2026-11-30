// Cuts the rounded app tile out of Resources/icon-source.jpg (a JPG with a plain background),
// masks it to the macOS icon shape and centers it on a transparent 1024×1024 canvas.
// usage: swift scripts/make-icon.swift out.png   (scripts/make-icns.sh turns it into AppIcon.icns)
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let src = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "Resources/icon-source.jpg")))!
let w = src.pixelsWide, h = src.pixelsHigh

// The background is neutral (white/grey); the tile is blue. Find the tile's bounding box from blue pixels.
func isTile(_ x: Int, _ y: Int) -> Bool {
    guard let c = src.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
    return c.blueComponent - max(c.redComponent, c.greenComponent) > 0.12
}
let rows = (0..<h).filter { y in (0..<w).filter { isTile($0, y) }.count > w / 4 }
let cols = (0..<w).filter { x in (0..<h).filter { isTile(x, $0) }.count > h / 4 }
let minX = cols.first!, maxX = cols.last!, minY = rows.first!, maxY = rows.last! // y from the top
print("tile:", minX, minY, maxX, maxY)

// Inset a little so the painted rim and background remnants at the edge are cut away.
let inset = 4
let crop = CGRect(x: minX + inset, y: minY + inset, width: maxX - minX - 2 * inset, height: maxY - minY - 2 * inset)
let tile = src.cgImage!.cropping(to: crop)!

let size = 1024
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let rect = CGRect(x: 100, y: 100, width: 824, height: 824) // macOS icon grid
let shape = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft drop shadow like system icons
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: CGColor(gray: 0, alpha: 0.35))
ctx.addPath(shape)
ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.15, blue: 0.3, alpha: 1))
ctx.fillPath()
ctx.restoreGState()

ctx.addPath(shape)
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(tile, in: rect)

try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: out))
