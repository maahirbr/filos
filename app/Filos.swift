// filos window: takes links and audio files, runs the engine, hands the finished file back by drag.
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

struct Row: Identifiable {
    let id = UUID()
    let job: UUID, item: Int
    var title: String
    var state = "waiting", pct = 0.0
    var key: String?, sure = false, bpm: Int?, source = "", peaks: [Double] = [], dur = 0.0, file: URL?, error: String?
    var busy: Bool { file == nil && error == nil }
}

@MainActor final class Model: ObservableObject {
    @Published var rows: [Row] = []
    @Published var playing: UUID?
    @Published var note = ""
    @Published var at = 0.0          // playhead of the playing row, 0..1
    @AppStorage("skin") var skin = "chrome"
    @AppStorage("format") var format = "wav"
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
        p.arguments = [Bundle.main.resourceURL!.appendingPathComponent("engine/filos.mjs").path, "--json", "--format", format, "--out", folder, input]
        p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return fail(job, error.localizedDescription) }
        running[job] = p
        Task {
            do { for try await line in out.fileHandleForReading.bytes.lines { event(job, line) } } catch {}
            running[job] = nil
            // every row of a finished job must end in a result
            for i in rows.indices where rows[i].job == job && rows[i].busy { rows[i].error = "stopped before it finished" }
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
    func paste() {
        let pb = NSPasteboard.general
        if let f = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !f.isEmpty { f.forEach { add(file: $0) } }
        else { add(pb.string(forType: .string) ?? pb.string(forType: .URL) ?? "") }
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

final class Delegate: NSObject, NSApplicationDelegate {
    @MainActor static let model = Model()
    func application(_ a: NSApplication, open urls: [URL]) { for u in urls where u.isFileURL { Self.model.add(file: u) } }
    func applicationDidFinishLaunching(_ n: Notification) { if let l = ProcessInfo.processInfo.environment["FILOS_LINKS"] { Self.model.add(l) } }   // for tests. Links as plain arguments stop SwiftUI from opening the window
    func applicationWillTerminate(_ n: Notification) { Self.model.quit() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}

@main struct FilosApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var d
    var body: some Scene {
        Window("filos", id: "main") { Main(m: Delegate.model) }.defaultSize(width: 480, height: 420).windowStyle(.hiddenTitleBar).windowLevel(.floating)
            .commands {
                CommandGroup(replacing: .pasteboard) { Button("Paste link") { Delegate.model.paste() }.keyboardShortcut("v") }
                CommandGroup(after: .newItem) { Button("Open folder") { Delegate.model.openFolder() }.keyboardShortcut("o"); Button("Change folder…") { Delegate.model.chooseFolder() } }
            }
    }
}
