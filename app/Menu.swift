// The menu bar side: the icon (drop target and progress), the panel under it, the watch for a link copied twice, and notifications.
import SwiftUI
import Combine
import ServiceManagement
import UserNotifications

/// The mark. While a job runs the thread draws itself from the loose end, over a faint whole one.
let steps = 40
func threadIcon(_ lit: Int) -> NSImage {
    let i = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { r in
        guard let g = NSGraphicsContext.current?.cgContext else { return false }
        let box = r.insetBy(dx: -1.5, dy: -1.5)
        if lit < steps { drawThread(g, in: box, color: CGColor(gray: 0, alpha: 0.3), width: 9.5) }
        drawThread(g, in: box, color: CGColor(gray: 0, alpha: 1), width: 9.5, part: CGFloat(lit) / CGFloat(steps))
        return true
    }
    i.isTemplate = true; return i
}

/// Lies over the status button: a click opens the panel, a right click the menu, a drop starts a job.
final class IconView: NSView {
    var onClick: (() -> Void)?, onMenu: (() -> Void)?, onDrop: ((NSPasteboard) -> Bool)?, onHover: ((Bool) -> Void)?
    override init(frame: NSRect) { super.init(frame: frame); autoresizingMask = [.width, .height]; registerForDraggedTypes([.fileURL, .URL, .string]) }
    required init?(coder: NSCoder) { fatalError() }
    override func mouseDown(with e: NSEvent) { e.modifierFlags.contains(.control) ? onMenu?() : onClick?() }
    override func rightMouseDown(with e: NSEvent) { onMenu?() }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { onHover?(true); return .copy }
    override func draggingExited(_ s: NSDraggingInfo?) { onHover?(false) }
    override func draggingEnded(_ s: NSDraggingInfo) { onHover?(false) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { onDrop?(s.draggingPasteboard) ?? false }
}

/// Takes keys without bringing the app to the front, so the DAW stays active behind it.
final class Panel: NSPanel {
    var onKey: ((String) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command && onKey?(e.charactersIgnoringModifiers ?? "") == true || super.performKeyEquivalent(with: e)
    }
    override func cancelOperation(_ sender: Any?) { _ = onKey?("w") }
}
final class Host<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

@MainActor final class Delegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static let shared = Delegate()
    let m = Model()
    private var item: NSStatusItem!
    private let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 380), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
    private var bag: AnyCancellable?, monitors: [Any?] = [], dragCount = 0, lit = -1, copies = Copies(), seen = 0, watching: (Timer, NSObjectProtocol)?

    func applicationDidFinishLaunching(_ n: Notification) {
        // the icon
        // New icons land beside the notch, where notch apps cover them, so the first run asks for a place further right.
        if UserDefaults.standard.object(forKey: "NSStatusItem Preferred Position filos") == nil { UserDefaults.standard.set(260, forKey: "NSStatusItem Preferred Position filos") }
        item = NSStatusBar.system.statusItem(withLength: 26); item.autosaveName = "filos"
        guard let b = item.button else { return }
        let v = IconView(frame: b.bounds); b.addSubview(v)
        b.target = self; b.action = #selector(toggle); b.setAccessibilityLabel("filos"); b.toolTip = "Drop a link or an audio file here"
        v.onClick = { [unowned self] in toggle() }
        v.onMenu = { [unowned self] in menu() }
        v.onHover = { b.highlight($0) }
        v.onDrop = { [unowned self] pb in if !m.take(pb) { show() }; return true }
        bag = m.objectWillChange.receive(on: RunLoop.main).sink { [unowned self] _ in refresh() }
        refresh()
        // the panel
        panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        let host = Host(rootView: Main(m: m)); host.sizingOptions = []; panel.contentView = host
        panel.contentMinSize = NSSize(width: 400, height: 280); panel.setFrameAutosaveName("panel")
        panel.onKey = { [unowned self] k in
            switch k { case "v": m.take(.general); case "o": m.openFolder(); case "w": hide(); case "q": NSApp.terminate(nil); default: return false }
            return true
        }
        m.onPin = { [unowned self] in if !m.pinned { place() } }
        m.onGrow = { [unowned self] d in       // the options open below the list, the top edge stays
            var f = panel.frame; let h = max(panel.contentMinSize.height, f.height + d); f.origin.y -= h - f.height; f.size.height = h; panel.setFrame(f, display: true)
        }
        m.onClose = { [unowned self] in hide() }
        // a click in another app puts the panel away, unless it is pinned
        let drag = NSPasteboard(name: .drag); dragCount = drag.changeCount
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [unowned self] _ in MainActor.assumeIsolated { dragCount = drag.changeCount; if !m.pinned { hide() } } })
        // A hidden menu bar may not come out during a drag. So a link or file dragged to the top edge, near the icon, opens the panel to drop on.
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [unowned self] _ in MainActor.assumeIsolated {
            let at = NSEvent.mouseLocation
            guard !panel.isVisible, !NSMenu.menuBarVisible(), drag.changeCount != dragCount, let (mid, s) = spot(), at.y > s.frame.maxY - 6, abs(at.x - mid) < 120,
                  drag.availableType(from: [.URL, .fileURL]) != nil else { return }
            show()
        } })
        watchCopies()

        UNUserNotificationCenter.current().delegate = self
        m.onFinish = { [unowned self] in finished($0) }
        if let l = ProcessInfo.processInfo.environment["FILOS_LINKS"] {      // for tests, through the same door as a drop
            let pb = NSPasteboard(name: .init("filos-test")); pb.clearContents(); pb.setString(l, forType: .string); m.take(pb)
        }
        let login = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if !login || m.pinned { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.show() } }    // the icon gets its place in the bar first
    }
    func application(_ a: NSApplication, open urls: [URL]) { for u in urls where u.isFileURL { m.add(file: u) } }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationWillTerminate(_ n: Notification) { m.quit() }

    private func refresh() {
        let n = m.progress.map { Int($0 * Double(steps)) } ?? steps
        if n != lit { lit = n; item.button?.image = threadIcon(n); item.button?.setAccessibilityValue(n == steps ? "" : "downloading") }
    }
    @objc func toggle() { panel.isVisible ? hide() : show() }
    private func show() { if !m.pinned { place() }; panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(panel.contentView) }      // not the BPM field
    private func hide() { guard panel.isVisible else { return }; m.stop(); panel.orderOut(nil) }
    /// Where the icon is, also while the menu bar is hidden.
    private func spot() -> (CGFloat, NSScreen)? {
        if let w = item.button?.window, w.frame.height > 0, let s = w.screen { return (w.frame.midX, s) }
        return NSScreen.screens.first.map { ($0.frame.midX, $0) }
    }
    private func place() {
        guard let (mid, s) = spot() else { return }
        let f = s.visibleFrame, z = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: min(max(mid - z.width / 2, f.minX + 8), f.maxX - z.width - 8), y: f.maxY - z.height - 6))
    }
    /// A link copied twice in any app. Looks at the change count only, until a second copy comes.
    private func watchCopies() {
        if let (t, nap) = watching { t.invalidate(); ProcessInfo.processInfo.endActivity(nap); watching = nil }
        guard m.copyTwice else { return }
        seen = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.1, repeats: true) { [unowned self] _ in MainActor.assumeIsolated {
            let now = NSPasteboard.general.changeCount
            guard now != seen else { return }
            seen = now
            if copies.again(at: ProcessInfo.processInfo.systemUptime) { Task { await copiedTwice() } }
        } }
        t.tolerance = 0.03; RunLoop.main.add(t, forMode: .common)
        watching = (t, ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "waits for a link copied twice"))      // a napping app misses the second copy
    }
    private func copiedTwice() async {
        let pb = NSPasteboard.general
        // macOS can ask the user before an app reads the clipboard. So first find out, without a read, that it holds a link.
        if #available(macOS 15.4, *), pb.availableType(from: [.URL]) == nil {
            guard let found = try? await pb.detectedPatterns(for: [\.probableWebURL, \.links]), !found.isEmpty else { return }
        }
        let s = pb.string(forType: .string), u = pb.string(forType: .URL)
        if let l = onlyLink(s ?? "") ?? onlyLink(u ?? "") { m.add(l) }
        else if s == nil, u == nil { m.note = "macOS does not let filos read the clipboard"; show() }
    }

    private func menu() {
        let u = NSMenu()
        func add(_ t: String, _ a: Selector) -> NSMenuItem { let i = u.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; return i }
        _ = add("Open filos", #selector(openPanel)); _ = add("Download copied link", #selector(copied)); _ = add("Open folder", #selector(folder))
        u.addItem(.separator())
        add("Download a link copied twice", #selector(twice)).state = m.copyTwice ? .on : .off
        add("Open at login", #selector(login)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        _ = add("Quit filos", #selector(quit))
        item.menu = u; item.button?.performClick(nil); item.menu = nil
    }
    @objc private func openPanel() { show() }
    @objc private func copied() { if !m.take(.general) { show() } }
    @objc private func twice() { m.copyTwice.toggle(); watchCopies() }
    @objc private func folder() { m.openFolder() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func login() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { m.note = error.localizedDescription; show() }
    }

    private func finished(_ rows: [Row]) {
        guard !panel.isVisible, let r = rows.first else { return }
        let c = UNMutableNotificationContent(), ok = rows.filter { $0.file != nil }
        if rows.count > 1 { c.title = "\(ok.count) of \(rows.count) tracks saved"; c.body = r.title }
        else { c.title = r.title; c.body = r.error ?? ([r.key.map { $0 + (r.sure ? "" : "?") }, r.bpm.map { "\($0) BPM" }].compactMap { $0 }.joined(separator: ", ")) }
        if c.body.isEmpty { c.body = "Saved" }
        let id = r.id.uuidString
        Task {
            let center = UNUserNotificationCenter.current()
            if (try? await center.requestAuthorization(options: [.alert])) == true { try? await center.add(UNNotificationRequest(identifier: id, content: c, trigger: nil)) }
        }
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.show() } }; done()
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner]) }
}

@main enum FilosApp {
    @MainActor static func main() { let a = NSApplication.shared; a.setActivationPolicy(.accessory); a.delegate = Delegate.shared; a.run() }
}
