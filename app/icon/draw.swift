// Draws the app icon: the slot bars of the window, cut so they make a down arrow, on the chrome band.
// swift app/icon/draw.swift out.iconset
import AppKit
let dir = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
func c(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
func draw(_ px: Int) -> Data {
    let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(px) / 1024; g.scaleBy(x: s, y: s)
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 24 * s, color: c(0, 0.35)); g.addPath(shape); g.setFillColor(c(0x2a5797)); g.fillPath(); g.restoreGState()
    g.saveGState(); g.addPath(shape); g.clip()
    let gloss = CGGradient(colorsSpace: nil, colors: [c(0x6c98d6), c(0x4375bb), c(0x24508f), c(0x3a6cb4)] as CFArray, locations: [0, 0.495, 0.5, 1])!
    g.drawLinearGradient(gloss, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    g.addPath(shape); g.setStrokeColor(c(0xffffff, 0.45)); g.setLineWidth(10); g.strokePath()      // lit edge
    g.restoreGState()
    // seven slots: the middle three are the shaft, all seven make the head
    let w: CGFloat = 56, step: CGFloat = 84
    for i in -3...3 {
        let d = CGFloat(abs(i)), top: CGFloat = d <= 1 ? 760 : 530, bottom = 262 + d * 70
        g.setFillColor(c(0xffffff)); g.fill(CGRect(x: 512 + CGFloat(i) * step - w / 2, y: bottom, width: w, height: top - bottom))
    }
    return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
}
for p in [16, 32, 128, 256, 512] { for m in [1, 2] { try! draw(p * m).write(to: URL(fileURLWithPath: "\(dir)/icon_\(p)x\(p)\(m == 2 ? "@2x" : "").png")) } }
