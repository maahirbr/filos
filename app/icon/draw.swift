// Draws the app icon: the thread on a dark tile.
// cat app/Thread.swift app/icon/draw.swift > /tmp/icon.swift && swift /tmp/icon.swift out.iconset && iconutil -c icns out.iconset -o app/icon/filos.icns
let dir = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
func c(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func draw(_ px: Int) -> Data {
    let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(px) / 1024; g.scaleBy(x: s, y: s)
    let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 24 * s, color: c(0, 0.35)); g.addPath(shape); g.setFillColor(c(0x17181c)); g.fillPath(); g.restoreGState()
    // the mark is 67 x 64 units, so it is moved to sit in the middle; small sizes get a thicker line
    drawThread(g, in: CGRect(x: 177, y: 165, width: 720, height: 720), color: c(0x4d74ff), width: px <= 32 ? 11.5 : 9.5)
    return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
}
for p in [16, 32, 128, 256, 512] { for m in [1, 2] { try! draw(p * m).write(to: URL(fileURLWithPath: "\(dir)/icon_\(p)x\(p)\(m == 2 ? "@2x" : "").png")) } }
