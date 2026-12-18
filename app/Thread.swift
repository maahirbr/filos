// The mark: one thread comes in as a wave, dips into the file and becomes the file. The app icon and the menu bar icon both draw it.
import AppKit

/// In a 100 unit square, y down. It starts at the loose end, so a part of it can be drawn as progress.
let thread: CGPath = {
    let p = CGMutablePath(), at = { (x: CGFloat, y: CGFloat) in CGPoint(x: x, y: y) }
    p.move(to: at(13, 37))
    p.addCurve(to: at(28, 19), control1: at(16, 26), control2: at(21, 19)); p.addCurve(to: at(50, 62), control1: at(41, 19), control2: at(38, 62))
    p.addCurve(to: at(70, 19), control1: at(62, 62), control2: at(59, 19)); p.addCurve(to: at(80, 34), control1: at(77, 19), control2: at(80, 26))
    p.addArc(tangent1End: at(80, 83), tangent2End: at(20, 83), radius: 11); p.addArc(tangent1End: at(20, 83), tangent2End: at(20, 56), radius: 11)
    p.addLine(to: at(20, 56))
    return p
}()
private let length: CGFloat = {       // dashes of 1 on and 1 off, counted
    var n: CGFloat = 0
    thread.copy(dashingWithPhase: 0, lengths: [1, 1]).applyWithBlock { if $0.pointee.type == .moveToPoint { n += 2 } }
    return n
}()
/// Draws the mark in a y-up box. `part` is how much of the thread is there, 0...1.
func drawThread(_ g: CGContext, in r: CGRect, color: CGColor, width: CGFloat, part: CGFloat = 1) {
    guard part > 0 else { return }
    g.saveGState(); g.translateBy(x: r.minX, y: r.maxY); g.scaleBy(x: r.width / 100, y: -r.height / 100)
    g.addPath(thread); g.setStrokeColor(color); g.setLineWidth(width); g.setLineCap(.round); g.setLineJoin(.round)
    if part < 1 { g.setLineDash(phase: 0, lengths: [length * part, 1000]) }
    g.strokePath(); g.restoreGState()
}
