// The numbers of the shift to the project. Run by run.mjs.
import Foundation
func check(_ s: Shift, _ semis: Int?, _ cents: Int?, _ speed: Double?, _ half: Double = 1) {
    let ok = s.semis == semis && s.cents == cents && s.half == half && (s.speed == nil) == (speed == nil) && abs((s.speed ?? 0) - (speed ?? 0)) < 1e-3
    if !ok { print("FAIL", s, "expected", semis as Any, cents as Any, speed as Any, half); exit(1) }
}
check(shift(key: "Am", tuning: 12, bpm: 125, toKey: "Cm", toBPM: 140), 3, -12, 1.12)
check(shift(key: "Am", tuning: nil, bpm: nil, toKey: "C", toBPM: 140), 0, nil, nil)        // relative keys share their notes
check(shift(key: "C", tuning: 0, bpm: 70, toKey: "F#", toBPM: 140), 6, nil, 1, 2)
check(shift(key: "C", tuning: nil, bpm: 174, toKey: "G", toBPM: 90), -5, nil, 90 / 87, 0.5)
check(shift(key: "F#1", tuning: -20, bpm: nil, toKey: "Am", toBPM: 0), 3, 20, nil)         // a note goes to the root
check(shift(key: "D#-1", tuning: nil, bpm: nil, toKey: "D", toBPM: 0), -1, nil, nil)
check(shift(key: "Am", tuning: 12, bpm: 125, toKey: "", toBPM: 0), nil, nil, nil)
// Copy a link twice.
func says(_ times: [Double], _ want: [Bool]) { var c = Copies(); let got = times.map { c.again(at: $0) }; if got != want { print("FAIL copies", times, got); exit(1) } }
says([5], [false]); says([5, 5.2], [false, true]); says([5, 6.5], [false, false]); says([5, 6.5, 6.9], [false, false, true])
says([5, 5.2, 5.4, 5.6], [false, true, false, false]); says([5, 5.2, 9, 9.3], [false, true, false, true])
for (s, want) in [(" https://youtu.be/x\n", "https://youtu.be/x"), ("HTTP://a.b", "HTTP://a.b"), ("see https://a.b", nil), ("https://a.b https://c.d", nil), ("file:///etc/hosts", nil), ("hello", nil), ("", nil)] as [(String, String?)] where onlyLink(s) != want { print("FAIL link", s); exit(1) }
