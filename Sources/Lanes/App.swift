import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        LaneStore.shared.bootstrap()
        ImageStore.install()
        MainMenu.install(target: self)
        Theme.watchSystem()
        NotificationCenter.default.addObserver(
            forName: Theme.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.applyTheme() }
        }
        // Coming back to Lanes after editing a file elsewhere shows the edit.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LaneStore.shared.refreshFromDisk() }
        }
        showWindow()
        // LANES_EXPORT_DAY=<MM/DD/YYYY|YYYY-MM-DD|today> LANES_EXPORT_OUT=<path.pdf>
        // exports and exits — the headless path the harness drives.
        let env = ProcessInfo.processInfo.environment
        if let day = env["LANES_EXPORT_DAY"], let out = env["LANES_EXPORT_OUT"], !out.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                MainActor.assumeIsolated {
                    guard let date = DayReport.parse(day) else { print("FAIL  bad date \(day)"); exit(1) }
                    self.exportDay(date, to: URL(fileURLWithPath: (out as NSString).expandingTildeInPath)) { ok in
                        print(ok ? "wrote \(out)" : "FAIL  export produced nothing")
                        exit(ok ? 0 : 1)
                    }
                }
            }
        }
        if ProcessInfo.processInfo.environment["LANES_WINTEST"] == "1" { WindowCheck.schedule() }
        if ProcessInfo.processInfo.environment["LANES_RENAMETEST"] == "1" { WindowCheck.scheduleRenameTest() }
        if let path = ProcessInfo.processInfo.environment["LANES_SNAPSHOT"], !path.isEmpty {
            WindowCheck.scheduleSnapshot(to: path)
        }
    }

    private func showWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 720),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Lanes"
            w.minSize = NSSize(width: 480, height: 360)
            w.isReleasedWhenClosed = false
            w.center()
            w.setFrameAutosaveName("LanesBoard")
            let host = NSHostingView(rootView: LanesBoard())
            // Without this the hosting view publishes the content's minimum
            // size as the window's, and an NSHostingView's idea of "minimum"
            // has inflated a window past the screen before (Frontier).
            host.sizingOptions = []
            w.contentView = host
            w.delegate = self
            window = w
        }
        applyTheme()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func applyTheme() {
        window?.appearance = Theme.nsAppearance
        window?.backgroundColor = Theme.paper(.grey)
    }

    /// Dock click with the window closed: bring the board back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) { LaneStore.shared.flushAll() }
    func applicationWillTerminate(_ notification: Notification) { LaneStore.shared.flushAll() }

    @objc func menuNew() { showWindow(); LaneStore.shared.add() }

    /// `#### 09/23/2026` at the top of the column you are in — the day's entry
    /// starts there, newest first, which is how the lanes are written. If
    /// today's heading is already the first line, the caret just goes under it.
    @objc func menuInsertDate() {
        guard let view = NSApp.keyWindow?.firstResponder as? JotTextView else { NSSound.beep(); return }
        let heading = DayReport.heading(for: Date())
        let text = view.string
        if text.hasPrefix(heading) {
            view.setSelectedRange(NSRange(location: min((heading as NSString).length + 1, (text as NSString).length), length: 0))
            return
        }
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText(heading + "\n\n", replacementRange: NSRange(location: 0, length: 0))
        view.setSelectedRange(NSRange(location: (heading as NSString).length + 1, length: 0))
    }

    /// Asks for a date, then where to put the PDF, then writes the day's
    /// report across every lane and shows the file.
    @objc func menuExportDay() {
        let alert = NSAlert()
        alert.messageText = "Export a day as PDF"
        alert.informativeText = "Everything written under that day's #### heading, across every lane."
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 0, width: 140, height: 24))
        picker.datePickerStyle = .textField
        picker.datePickerElements = .yearMonthDay
        picker.dateValue = Date()
        alert.accessoryView = picker
        alert.addButton(withTitle: "Export…")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let date = picker.dateValue
        let label = DayReport.label(for: date)
        guard DayReport.markdown(for: label, lanes: LaneStore.shared.lanes) != nil else {
            let none = NSAlert()
            none.messageText = "Nothing written on \(label)"
            none.informativeText = "No lane has a #### \(label) heading."
            none.runModal()
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Lanes \(label.replacingOccurrences(of: "/", with: "-")).pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportDay(date, to: url) { ok in
            if ok { NSWorkspace.shared.activateFileViewerSelecting([url]) } else { NSSound.beep() }
        }
    }

    func exportDay(_ date: Date, to url: URL, completion: @escaping (Bool) -> Void) {
        let label = DayReport.label(for: date)
        guard let markdown = DayReport.markdown(for: label, lanes: LaneStore.shared.lanes) else {
            completion(false); return
        }
        PDFExport.export(markdown: markdown, to: url, completion: completion)
    }
    @objc func menuVaultFolder() {
        try? FileManager.default.createDirectory(at: LaneStore.vault, withIntermediateDirectories: true)
        NSWorkspace.shared.open(LaneStore.vault)
    }

    /// The Restore from Vault submenu: one item per vaulted lane or project.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let names = LaneStore.shared.vaulted()
        if names.isEmpty {
            let empty = menu.addItem(withTitle: "Nothing in the vault", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            return
        }
        for name in names {
            let item = menu.addItem(withTitle: name.hasSuffix("/") ? String(name.dropLast()) + " (project)" : name,
                                    action: #selector(menuRestore(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = name
        }
    }

    @objc func menuRestore(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        showWindow()
        LaneStore.shared.restore(name)
    }
    @objc func menuFolder() { NSWorkspace.shared.open(LaneStore.root) }
    @objc func menuQuit() { NSApp.terminate(nil) }
    @objc func menuToggleTheme() { Theme.toggle() }
}

@main
enum LanesMain {
    static var delegate: AppDelegate?

    static func main() {
        if CommandLine.arguments.contains("--selftest") {
            MainActor.assumeIsolated { SelfTest.run() }
        }
        let app = NSApplication.shared
        let d = MainActor.assumeIsolated { AppDelegate() }
        delegate = d
        app.delegate = d
        // A regular app: this is a board you sit in front of, not a note that
        // floats over your work, so it gets a Dock tile and an app-switcher
        // entry like any document window.
        app.setActivationPolicy(.regular)
        app.run()
    }
}
