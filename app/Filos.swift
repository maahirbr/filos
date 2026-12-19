// filos jobs: takes links and audio files, runs the engine, hands the finished file back by drag.
import SwiftUI
import AVFoundation

struct Row: Identifiable {
    let id = UUID()
    let job: UUID, item: Int
    var title: String
    var state = "waiting", pct = 0.0
    var key: String?, sure = false, key2: String?, tuning: Int?, bpm: Int?, cover: NSImage?, source = "", peaks: [Double] = [], dur = 0.0, file: URL?, error: String?
    var busy: Bool { file == nil && error == nil }
}

@MainActor final class Model: ObservableObject {
    @Published var rows: [Row] = []
    @Published var playing: UUID?
    @Published var note = ""
    @Published var at = 0.0          // playhead of the playing row, 0..1
    @AppStorage("pinned") var pinned = false { didSet { onPin?() } }
    var onPin: (() -> Void)?, onClose: (() -> Void)?, onFinish: (([Row]) -> Void)?, onGrow: ((CGFloat) -> Void)?
    @AppStorage("skin") var skin = "chrome"
    @AppStorage("format") var format = "wav"
    @AppStorage("labels") var labels = "key,bpm"
    @AppStorage("cover") var cover = true
    @AppStorage("copyTwice") var copyTwice = true
    @AppStorage("projectKey") var projectKey = ""
    @AppStorage("projectBPM") var projectBPM = 0.0
    @Published var open: UUID?       // the row that shows its details
    func label(_ l: String, _ on: Bool) { let now = labels.split(separator: ",").map(String.init); labels = ["key", "bpm", "tuning", "source"].filter { $0 == l ? on : now.contains($0) }.joined(separator: ",") }
    @AppStorage("folder") var folder = NSString("~/Music/filos").expandingTildeInPath
    private var queue: [(UUID, String)] = [], running: [UUID: Process] = [:], cancelled: Set<UUID> = [], player: AVPlayer?, ended: NSObjectProtocol?, clock: Any?

    func add(_ text: String) {
        let links = text.split(whereSeparator: \.isWhitespace).map(String.init).filter { $0.lowercased().hasPrefix("http://") || $0.lowercased().hasPrefix("https://") }
        note = links.isEmpty ? "that is not a link" : ""
        links.forEach(enqueue)
    }
    func add(file: URL) {
        // dragging a finished row back onto the window is not a new job
        if !rows.contains(where: { $0.file?.standardizedFileURL == file.standardizedFileURL }) { note = ""; enqueue(file.path) }
    }
    private func enqueue(_ input: String) {
        let job = UUID()
        let name = input.hasPrefix("/") ? URL(fileURLWithPath: input).deletingPathExtension().lastPathComponent : input
        rows.insert(Row(job: job, item: 0, title: name), at: 0)
        queue.append((job, input)); pump()
    }
    private func pump() { while running.count < 3, !queue.isEmpty { let (j, i) = queue.removeFirst(); launch(j, i) } }

    private func launch(_ job: UUID, _ input: String) {
        guard let node = ["/opt/homebrew/bin/node", "/usr/local/bin/node"].first(where: FileManager.default.isExecutableFile) else { return fail(job, "node is not installed (brew install node)") }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: node)
        p.arguments = [Bundle.main.resourceURL!.appendingPathComponent("engine/filos.mjs").path, "--json", "--format", format, "--labels", labels] + (cover ? [] : ["--no-cover"]) + ["--out", folder, input]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return fail(job, error.localizedDescription) }
        running[job] = p
        Task {
            do { for try await line in out.fileHandleForReading.bytes.lines { event(job, line) } } catch {}
            running[job] = nil
            // every row of a finished job must end in a result
            for i in rows.indices where rows[i].job == job && rows[i].busy { rows[i].error = "stopped before it finished" }
            if !cancelled.contains(job) { onFinish?(rows.filter { $0.job == job }) }
            pump()
        }
    }
    private func event(_ job: UUID, _ line: String) {
        guard !cancelled.contains(job), let e = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let ev = e["ev"] as? String else { return }
        let item = e["item"] as? Int ?? 0
        if ev == "warn" { note = e["msg"] as? String ?? ""; return }
        var i = rows.firstIndex { $0.job == job && $0.item == item }
        if i == nil, ev == "title", rows.contains(where: { $0.job == job }) {
            let at = (rows.lastIndex { $0.job == job } ?? -1) + 1
            rows.insert(Row(job: job, item: item, title: ""), at: at); i = at      // next track of a playlist
        }
        guard let i else { return }
        switch ev {
        case "title": rows[i].title = e["title"] as? String ?? rows[i].title; rows[i].state = "downloading"
        case "progress": rows[i].state = "downloading"; rows[i].pct = e["pct"] as? Double ?? 0
        case "analyse": rows[i].state = "reading"; rows[i].pct = 100
        case "done":
            rows[i].key = e["key"] as? String; rows[i].sure = e["sure"] as? Bool ?? false; rows[i].bpm = e["bpm"] as? Int
            rows[i].key2 = e["key2"] as? String; rows[i].tuning = e["tuning"] as? Int; rows[i].cover = (e["cover"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap(NSImage.init(data:))
            rows[i].dur = e["dur"] as? Double ?? 0; rows[i].peaks = e["peaks"] as? [Double] ?? []; rows[i].source = e["source"] as? String ?? ""; rows[i].file = (e["file"] as? String).map { URL(fileURLWithPath: $0) }
        case "error": rows[i].error = e["msg"] as? String ?? "failed"
        default: break
        }
    }
    private func fail(_ job: UUID, _ msg: String) { for i in rows.indices where rows[i].job == job { rows[i].error = msg } }

    /// Takes the row off the list. A running job stops. The audio file stays on disk.
    func remove(_ r: Row) {
        if playing == r.id { stop() }
        if r.busy { cancelled.insert(r.job); running[r.job]?.terminate(); queue.removeAll { $0.0 == r.job }; rows.removeAll { $0.job == r.job && $0.busy } }
        else { rows.removeAll { $0.id == r.id } }
    }
    func stop() { if let clock { player?.removeTimeObserver(clock) }; clock = nil; at = 0; player?.pause(); player = nil; playing = nil; if let ended { NotificationCenter.default.removeObserver(ended) }; ended = nil }
    func toggle(_ r: Row) { if playing == r.id { stop() } else { play(r, from: 0) } }
    func play(_ r: Row, from x: Double) {
        stop()
        guard let f = r.file else { return }
        guard FileManager.default.fileExists(atPath: f.path) else { note = "the file was moved or deleted"; return }
        let item = AVPlayerItem(url: f); let p = AVPlayer(playerItem: item); player = p; playing = r.id; at = x
        if x > 0 { p.seek(to: CMTime(seconds: x * r.dur, preferredTimescale: 600)) }
        p.play()
        clock = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 15), queue: .main) { [weak self] t in MainActor.assumeIsolated { if r.dur > 0 { self?.at = min(1, t.seconds / r.dur) } } }
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in Task { @MainActor in self?.stop() } }
    }
    func quit() { running.values.forEach { $0.terminate() } }
    func openFolder() { try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true); NSWorkspace.shared.open(URL(fileURLWithPath: folder)) }
    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        if p.runModal() == .OK, let u = p.url { folder = u.path }
    }
    /// Reads links or audio files from a pasteboard: a paste, the menu, or a drop on the menu bar icon.
    @discardableResult func take(_ pb: NSPasteboard) -> Bool {
        let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? [], files = urls.filter(\.isFileURL)
        if !files.isEmpty { files.forEach { add(file: $0) }; return true }
        add(urls.isEmpty ? pb.string(forType: .string) ?? "" : urls.map(\.absoluteString).joined(separator: " "))
        return note.isEmpty
    }
    /// 0..1 over the running jobs, nil when nothing runs. A track counts as whole only when its file is there.
    var progress: Double? {
        let b = rows.filter(\.busy); return b.isEmpty ? nil : b.map { $0.pct / 100 * 0.9 }.reduce(0, +) / Double(b.count)
    }
    func drop(_ ps: [NSItemProvider]) -> Bool {
        for p in ps {
            if p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { u, _ in guard let u else { return }; Task { @MainActor in u.isFileURL ? self.add(file: u) : self.add(u.absoluteString) } }
            } else if p.canLoadObject(ofClass: String.self) {
                _ = p.loadObject(ofClass: String.self) { s, _ in guard let s else { return }; Task { @MainActor in self.add(s) } }
            }
        }
        return true
    }
}
