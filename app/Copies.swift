// Copy a link twice to download it: the counting, without the clipboard.
import Foundation

/// Says yes on the second copy in a row. More copies in the same row start nothing new.
struct Copies {
    static let gap = 1.0
    private var last = -Double.infinity, row = 0
    mutating func again(at t: Double) -> Bool { row = t - last <= Self.gap ? row + 1 : 1; last = t; return row == 2 }
}
/// The link, when the text is one link and nothing else.
func onlyLink(_ s: String) -> String? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines), l = t.lowercased()
    return (l.hasPrefix("http://") || l.hasPrefix("https://")) && !t.contains(where: \.isWhitespace) ? t : nil
}
