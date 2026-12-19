// The window. Two skins from Mocha, each with a light and a dark palette that follows the Mac:
// chrome is metal (bands, wells, keys), ink is one folded sheet (dots divide, slots count).
// The one loud element is the slot bar: it fills while a track downloads, then becomes its waveform.
import SwiftUI

extension Color {
    init(_ h: UInt32, _ a: Double = 1) { self.init(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, opacity: a) }
}
struct Skin {
    let ink: Bool
    var ground, text, quiet, well, edge, rest, mark, pick, onPick, warm, red: Color      // rest: empty slots. mark: the part already played or loaded
    var band: [Color], bandText: Color, bandEdge: Color, key: [Color], act: [Color], light: Color, grid: Color

    static func of(_ name: String, dark: Bool) -> Skin {
        if name == "ink" {
            return dark
            ? Skin(ink: true, ground: Color(0x151515), text: Color(0xecebe6), quiet: Color(0xa3a29c), well: Color(0x1d1f21), edge: Color(0x77756e), rest: Color(0x6e747b), mark: Color(0xecebe6), pick: Color(0xecebe6), onPick: Color(0x151515), warm: Color(0x29261f), red: Color(0xf2605a), band: [Color(0x1d1f21)], bandText: Color(0xecebe6), bandEdge: .clear, key: [], act: [], light: .clear, grid: .clear)
            : Skin(ink: true, ground: Color(0xfbfbfa), text: Color(0x292927), quiet: Color(0x5a5a56), well: Color(0xeceff2), edge: Color(0x85857f), rest: Color(0xa9aeb3), mark: Color(0x292927), pick: Color(0x292927), onPick: Color(0xfbfbfa), warm: Color(0xf0ede5), red: Color(0xb3261e), band: [Color(0xeceff2)], bandText: Color(0x292927), bandEdge: .clear, key: [], act: [], light: .clear, grid: .clear)
        }
        return dark
        ? Skin(ink: false, ground: Color(0x1a212c), text: Color(0xe2ebf6), quiet: Color(0x94a5bc), well: Color(0x0a0d13), edge: Color(0x05070a), rest: Color(0x5c6b80), mark: Color(0x6ea8fe), pick: Color(0x6d819e), onPick: .white, warm: Color(0x161d27), red: Color(0xf2605a),
               band: [Color(0x56677f), Color(0x3a4a61), Color(0x243144), Color(0x374961)], bandText: .white, bandEdge: Color(0x0c1119), key: [Color(0x465367), Color(0x323d4e), Color(0x242e3c), Color(0x313c4d)], act: [Color(0x4471b5), Color(0x346bb8), Color(0x2259a8), Color(0x3a70bd)], light: Color(0xffffff, 0.14), grid: Color(0x74aef2, 0.06))
        : Skin(ink: false, ground: Color(0xe6ebf3), text: Color(0x132033), quiet: Color(0x47566b), well: .white, edge: Color(0x97a6bb), rest: Color(0x8593a8), mark: Color(0x2a5797), pick: Color(0x234a82), onPick: .white, warm: Color(0xf6f8fb), red: Color(0xb3261e),
               band: [Color(0x4b77b4), Color(0x3a68a8), Color(0x2a5797), Color(0x3f6eb0)], bandText: .white, bandEdge: Color(0x234a82), key: [.white, Color(0xeef2f7), Color(0xdbe3ee), Color(0xeef3f9)], act: [Color(0x4b77b4), Color(0x3a68a8), Color(0x2a5797), Color(0x3f6eb0)], light: Color(0xffffff, 0.9), grid: Color(0x3462a6, 0.075))
    }
    /// Polished metal: two bands with a hard split at the middle.
    static func gloss(_ c: [Color]) -> LinearGradient {
        c.count < 4 ? LinearGradient(colors: [c.first ?? .clear, c.first ?? .clear], startPoint: .top, endPoint: .bottom)
        : LinearGradient(stops: [.init(color: c[0], location: 0), .init(color: c[1], location: 0.49), .init(color: c[2], location: 0.5), .init(color: c[3], location: 1)], startPoint: .top, endPoint: .bottom)
    }
}
func sans(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .custom("Geist", size: s).weight(w) }
func mono(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .custom("Geist Mono", size: s).weight(w) }

/// A fold in the paper: a row of punched dots.
struct Fold: View {
    let c: Color
    var body: some View { Canvas { g, s in for x in stride(from: 2.0, to: s.width, by: 10) { g.fill(Path(ellipseIn: CGRect(x: x, y: 0.7, width: 2.6, height: 2.6)), with: .color(c)) } }.frame(height: 4).accessibilityHidden(true) }
}
struct Grid: View {
    let c: Color
    var body: some View { Canvas { g, s in var p = Path()
        for x in stride(from: 0.5, to: s.width, by: 28) { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: s.height)) }
        for y in stride(from: 0.5, to: s.height, by: 28) { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: s.width, y: y)) }
        g.stroke(p, with: .color(c)) } }
}
/// Slots count. No peaks yet: how much is loaded. With peaks: the waveform, marked up to the playhead.
struct Slots: View {
    let k: Skin, peaks: [Double], fill: Double
    var body: some View {
        Canvas { g, s in
            let w = k.ink ? 3.0 : 4.0, step = 6.0, n = max(1, Int(s.width / step))
            for i in 0..<n {
                let on = Double(i) < fill * Double(n)
                var h = s.height * 0.5, ww = on ? w : 1.0
                if !peaks.isEmpty {
                    let a = i * peaks.count / n, b = max(a + 1, (i + 1) * peaks.count / n)
                    h = max(2, s.height * (peaks[a..<min(b, peaks.count)].max() ?? 0)); ww = w
                }
                g.fill(Path(CGRect(x: Double(i) * step, y: (s.height - h) / 2, width: ww, height: h)), with: .color(on ? k.mark : k.rest))
            }
        }
    }
}
/// A press that reads as metal in chrome and as a solid print in ink.
struct KeyStyle: ButtonStyle {
    let k: Skin; var on = false, act = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(k.ink ? (on ? k.onPick : k.text) : (act ? .white : k.text))
            .background {
                if k.ink { RoundedRectangle(cornerRadius: 3).fill(on ? k.pick : c.isPressed ? k.well : .clear) }
                else {
                    RoundedRectangle(cornerRadius: 3).fill(Skin.gloss(act ? k.act : k.key))
                        .overlay(alignment: .top) { Rectangle().fill(k.light).frame(height: 1).padding(1) }
                        .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(act ? k.pick : k.edge) }
                        .brightness(c.isPressed ? -0.08 : 0)
                }
            }
            .offset(y: c.isPressed && !k.ink ? 1 : 0)
    }
}
/// Warm stock with one cut corner: the sheet you are on.
struct Cut: Shape { func path(in r: CGRect) -> Path { Path { p in p.move(to: r.origin); p.addLine(to: CGPoint(x: r.maxX - 12, y: 0)); p.addLine(to: CGPoint(x: r.maxX, y: 12)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: 0, y: r.maxY)); p.closeSubpath() } } }

struct RowView: View {
    @ObservedObject var m: Model; let r: Row, k: Skin
    @State private var hover = false
    private var live: Bool { m.playing == r.id }
    private var open: Bool { m.open == r.id }
    private var play: some View { Image(systemName: live ? "stop.fill" : "play.fill") }
    /// The cover is the play key. Without a cover it is a plain key.
    @ViewBuilder private var lead: some View {
        Group {
            if let c = r.cover {
                Button { m.toggle(r) } label: {
                    Image(nsImage: c).resizable().frame(width: 44, height: 44)
                        .overlay { if live || hover { Color.black.opacity(0.5); play.font(.system(size: 14)).foregroundStyle(.white) } }
                        .clipShape(RoundedRectangle(cornerRadius: 3)).overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(k.edge.opacity(0.5)) }
                }.buttonStyle(.plain)
            } else { Button { m.toggle(r) } label: { play.font(.system(size: 11)).frame(width: 28, height: 28).contentShape(Rectangle()) }.buttonStyle(KeyStyle(k: k, on: live, act: live)).frame(width: 44) }
        }.disabled(r.file == nil).opacity(r.file == nil ? 0 : 1).accessibilityLabel(live ? "Stop" : "Play")
    }
    /// What the file is, then what it needs to fit the project.
    private var detail: some View {
        let s = shift(key: r.key, tuning: r.tuning, bpm: r.bpm, toKey: m.projectKey, toBPM: m.projectBPM)
        let target = [m.projectKey, m.projectBPM > 0 ? m.projectBPM.formatted(.number.grouping(.never)) : ""].filter { !$0.isEmpty }.joined(separator: " ")
        let fit = [s.semis.map { signed($0) + " st" }, s.cents.map { signed($0) + " c" }, s.speed.map { String(format: "%.1f%% speed", $0 * 100) + (s.half == 1 ? "" : s.half == 2 ? " (double time)" : " (half time)") }].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 4) {
            line("Tuning", r.tuning.map { $0 == 0 ? "in tune" : signed($0) + " cents" } ?? "not clear")
            if let b = r.key2 { line("Next best key", b) }
            if target.isEmpty { line("To your project", "set its key and BPM in Options") }
            else { line("To \(target)", fit.isEmpty ? "no key or BPM to work from" : fit.joined(separator: "  ")) }
        }.padding(.top, 4)
    }
    private func signed(_ n: Int) -> String { n > 0 ? "+\(n)" : n < 0 ? "−\(-n)" : "0" }
    private func line(_ a: String, _ b: String) -> some View {
        HStack(spacing: 10) { Text(a).font(sans(12)).foregroundStyle(k.quiet).frame(width: 90, alignment: .leading); Text(b).font(mono(12)).foregroundStyle(k.text).textSelection(.enabled); Spacer(minLength: 0) }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    Text(r.title).font(sans(13, .medium)).foregroundStyle(k.text).lineLimit(1).truncationMode(.tail).help(r.title)
                    Spacer(minLength: 0)
                    if r.file != nil {
                        if let key = r.key { Text(key + (r.sure ? "" : "?")).foregroundStyle(r.sure ? k.text : k.quiet).help(r.sure ? "Key" : "Unsure, so it is not in the file name") }
                        if let b = r.bpm { Text(String(b)).foregroundStyle(k.text).help("BPM. Half or double is the usual wrong answer") }
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(k.quiet).rotationEffect(.degrees(open ? 180 : 0))
                    }
                }.font(mono(13, .medium)).contentShape(Rectangle())
                    .onTapGesture { if r.file != nil { m.open = open ? nil : r.id } }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Shows tuning and the shift to your project")
                if let e = r.error { Text(e).font(sans(12)).foregroundStyle(k.red).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                else {
                    HStack(spacing: 10) {
                        GeometryReader { g in
                            Slots(k: k, peaks: r.peaks, fill: r.busy ? r.pct / 100 : live ? m.at : 0).contentShape(Rectangle())
                                .onTapGesture { p in if r.file != nil { m.play(r, from: min(0.999, max(0, p.x / g.size.width))) } }
                        }.frame(height: 22).accessibilityLabel(r.busy ? "\(Int(r.pct)) percent" : "Waveform")
                        Text(r.busy ? (r.state == "downloading" ? "\(Int(r.pct))%" : r.state) : r.source).font(mono(11)).foregroundStyle(k.quiet).frame(width: 62, alignment: .trailing).help(r.busy ? "" : "Quality of the source")
                    }
                    if open, r.file != nil { detail }
                }
            }
            Button { m.remove(r) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).frame(width: 20, height: 28).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(k.quiet).accessibilityLabel(r.busy ? "Cancel" : "Remove from list")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background {
            if k.ink { if live { Cut().fill(k.warm) } }
            else { RoundedRectangle(cornerRadius: 3).fill(live ? AnyShapeStyle(k.ground) : AnyShapeStyle(k.warm)).overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(live ? k.pick : k.edge.opacity(0.45)) } }
        }
        .contentShape(Rectangle()).onHover { hover = $0 }
        .onDrag { r.file.flatMap { NSItemProvider(contentsOf: $0) } ?? NSItemProvider() }
        .contextMenu { if let f = r.file { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([f]) } } }
    }
}

/// What goes in the file name, the cover, and the project that tracks must fit.
struct Options: View {
    @ObservedObject var m: Model; let k: Skin
    private let all = [("key", "Key", "Am"), ("bpm", "BPM", "125"), ("tuning", "Tuning", "+12c"), ("source", "Quality", "opus 134k")]
    var body: some View {
        let on = m.labels.split(separator: ",").map(String.init), tag = all.filter { on.contains($0.0) }.map(\.2).joined(separator: " ")
        VStack(alignment: .leading, spacing: 10) {
            row("File name") {
                HStack(spacing: k.ink ? 4 : 5) { ForEach(all, id: \.0) { l in
                    let is1 = on.contains(l.0)
                    Button { m.label(l.0, !is1) } label: { Text(l.1).padding(.horizontal, 9).frame(height: 24).contentShape(Rectangle()) }
                        .buttonStyle(KeyStyle(k: k, on: is1, act: is1)).accessibilityAddTraits(is1 ? .isSelected : [])
                } }
            }
            row("") { Text("Title" + (tag.isEmpty ? "" : " [\(tag)]") + (m.format == "mp3" ? ".mp3" : m.format == "wav" ? ".wav" : ".opus")).font(mono(12)).foregroundStyle(k.quiet) }
            row("Cover") {
                HStack(spacing: 10) {
                    Button { m.cover.toggle() } label: { Text(m.cover ? "On" : "Off").frame(width: 40, height: 24).contentShape(Rectangle()) }.buttonStyle(KeyStyle(k: k, on: m.cover, act: m.cover)).accessibilityLabel("Cover").accessibilityValue(m.cover ? "on" : "off")
                    if m.cover, m.format == "wav" { Text("WAV cannot hold one, so it shows here only").font(sans(12)).foregroundStyle(k.quiet) }
                }
            }
            row("Your project") {
                HStack(spacing: 8) {
                    Menu { Button("No key") { m.projectKey = "" }; Divider(); ForEach(notes, id: \.self) { n in Button(n + " major") { m.projectKey = n } }; Divider(); ForEach(notes, id: \.self) { n in Button(n + " minor") { m.projectKey = n + "m" } } }
                        label: { Text(m.projectKey.isEmpty ? "Key" : m.projectKey).font(mono(12, .medium)).foregroundStyle(m.projectKey.isEmpty ? k.quiet : k.text) }
                        .menuStyle(.button).buttonStyle(.plain).frame(width: 52, height: 24).background { field }.accessibilityLabel("Project key")
                    TextField("BPM", text: $bpm).textFieldStyle(.plain).font(mono(12, .medium)).foregroundStyle(k.text).multilineTextAlignment(.center).frame(width: 62, height: 24).background { field }.accessibilityLabel("Project BPM")
                        .onChange(of: bpm) { _, t in let v = Double(t.replacingOccurrences(of: ",", with: ".")) ?? 0; m.projectBPM = (20...400).contains(v) ? v : 0 }
                    Text("Click a track to see its shift").font(sans(12)).foregroundStyle(k.quiet)
                }
            }
        }.font(sans(12, .medium)).frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { bpm = m.projectBPM > 0 ? m.projectBPM.formatted(.number.grouping(.never)) : "" }
    }
    @State private var bpm = ""
    private var field: some View { RoundedRectangle(cornerRadius: 3).fill(k.well).overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(k.edge) } }
    private func row<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { HStack(spacing: 10) { Text(t).foregroundStyle(k.quiet).frame(width: 80, alignment: .leading); c() } }
}

struct Main: View {
    @ObservedObject var m: Model
    @State private var over = false
    @AppStorage("options") private var options = false
    @Environment(\.colorScheme) private var scheme
    private let formats = [("best", "Best", "The best audio the site has, saved exactly as it is"), ("wav", "WAV", "The same best audio as a 24-bit WAV. Opens everywhere"), ("mp3", "MP3 320", "Smaller, and loses a little quality")]
    var body: some View {
        let k = Skin.of(m.skin, dark: scheme == .dark)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                if m.pinned { icon("xmark", "Close") { m.onClose?() } }
                icon(m.pinned ? "pin.fill" : "pin", m.pinned ? "Put back under the menu bar icon" : "Keep on top") { m.pinned.toggle() }
                Spacer()
                ForEach(["chrome", "ink"], id: \.self) { s in
                    Button { m.skin = s } label: { Text(s.capitalized).padding(.horizontal, 7).frame(height: 24).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(k.bandText).opacity(m.skin == s ? 1 : 0.72).underline(m.skin == s).accessibilityAddTraits(m.skin == s ? .isSelected : [])
                }
            }
            .font(sans(12)).foregroundStyle(k.bandText).padding(.horizontal, 9).frame(height: 32)
            .overlay { Text("filos").font(sans(13, .semibold)).foregroundStyle(k.bandText).accessibilityAddTraits(.isHeader).allowsHitTesting(false) }
            .background(Skin.gloss(k.band).gesture(WindowDragGesture(), isEnabled: m.pinned)).overlay(alignment: .bottom) { k.ink ? AnyView(Fold(c: k.rest).offset(y: 2)) : AnyView(Rectangle().fill(k.bandEdge).frame(height: 1)) }

            list(k)

            if !m.note.isEmpty { Text(m.note).font(sans(12)).foregroundStyle(k.red).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.top, 8) }
            if options { Options(m: m, k: k).padding(.horizontal, 14).padding(.top, 12) }
            HStack(spacing: k.ink ? 4 : -1) {
                ForEach(formats, id: \.0) { f in
                    let on = m.format == f.0
                    Button { m.format = f.0 } label: { Text(f.1).padding(.horizontal, 11).frame(height: 26).contentShape(Rectangle()) }
                        .buttonStyle(KeyStyle(k: k, on: on, act: on)).zIndex(on ? 1 : 0).help(f.2).accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer(minLength: 8)
                Button { options.toggle(); m.onGrow?(options ? 152 : -152) } label: { Text("Options").padding(.horizontal, 10).frame(height: 26).contentShape(Rectangle()) }
                    .buttonStyle(KeyStyle(k: k, on: options, act: options)).help("File name, cover and your project").accessibilityAddTraits(options ? .isSelected : []).padding(.trailing, k.ink ? 0 : 7)
                Button { m.openFolder() } label: { Label((m.folder as NSString).lastPathComponent, systemImage: "folder").lineLimit(1).padding(.horizontal, 10).frame(height: 26).contentShape(Rectangle()) }
                    .buttonStyle(KeyStyle(k: k)).help(m.folder).contextMenu { Button("Change folder…") { m.chooseFolder() } }
            }.font(sans(12, .medium)).padding(12)
        }
        .background(k.ground).clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(k.ink ? k.edge.opacity(0.5) : k.bandEdge).allowsHitTesting(false) }
        .frame(minWidth: 400, minHeight: 280)
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $over) { m.drop($0) }
    }
    private func icon(_ name: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: name).font(.system(size: 11, weight: .medium)).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
    @ViewBuilder private func list(_ k: Skin) -> some View {
        ZStack {
            if !k.ink { k.well; Grid(c: k.grid) }
            if m.rows.isEmpty {
                VStack(spacing: 5) { Text("Drop a link or an audio file").font(sans(17, .medium)).foregroundStyle(k.text); Text(m.copyTwice ? "or paste with ⌘V, or copy a link twice in any app" : "or paste with ⌘V").font(sans(13)).foregroundStyle(k.quiet) }
            } else {
                ScrollView { LazyVStack(spacing: k.ink ? 0 : 6) { ForEach(m.rows) { r in
                    if k.ink, r.id != m.rows.first?.id { Fold(c: k.rest).padding(.horizontal, 12) }
                    RowView(m: m, r: r, k: k)
                } }.padding(k.ink ? 4 : 7).padding(.top, k.ink ? 4 : 0) }
            }
        }
        .overlay {
            if over { RoundedRectangle(cornerRadius: 3).strokeBorder(k.mark, style: StrokeStyle(lineWidth: k.ink ? 3 : 2, lineCap: .round, dash: k.ink ? [0.1, 9] : [])).padding(k.ink ? 8 : 0) }
            else if !k.ink { RoundedRectangle(cornerRadius: 3).strokeBorder(k.edge) }
        }
        .clipShape(RoundedRectangle(cornerRadius: k.ink ? 0 : 3))
        .padding(k.ink ? 0 : 12).padding(.bottom, k.ink ? 0 : -12)
        .frame(maxHeight: .infinity)
    }
}
