// How far a track is from the project: semitones, cents and speed.
import Foundation

struct Shift: Equatable { var semis: Int?, cents: Int?, speed: Double?, half = 1.0 }     // half: 0.5 or 2 when the track fits at half or double its BPM

let notes = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
/// The pitch class a key shares with its relative: Am and C are both C. A single note ("F#1") counts as its root.
private func home(_ key: String, relative: Bool) -> Int? {
    let name = key.prefix { !$0.isNumber && $0 != "m" && $0 != "-" }
    return notes.firstIndex(of: String(name)).map { ($0 + (relative && key.hasSuffix("m") ? 3 : 0)) % 12 }
}
func shift(key: String?, tuning: Int?, bpm: Int?, toKey: String, toBPM: Double) -> Shift {
    var s = Shift()
    if let key, let a = home(key, relative: true), let b = home(toKey, relative: !(key.last?.isNumber ?? false)) { s.semis = (b - a + 17) % 12 - 5 }   // -5...6
    if !toKey.isEmpty, let tuning, tuning != 0 { s.cents = -tuning }
    if let bpm, bpm > 0, toBPM > 0 {
        let r = toBPM / Double(bpm)
        s.half = [1, 0.5, 2].min { abs(log(r / $0)) < abs(log(r / $1)) }!
        s.speed = r / s.half
    }
    return s
}
