import AppKit
import SwiftUI
import NIOCore

@main
@MainActor
final class Companion: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private let router = Router(demo: CommandLine.arguments.contains("--demo"))
    private let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    private var server: Channel?
    private var setupWindow: NSWindow?

    static func main() {
        let delegate = Companion()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let serverKey = router.demo ? "demo" : token
            server = try listen(token: serverKey, router: router, port: router.demo ? 0 : 8787)
            if router.demo {
                print("\(server!.localAddress!.port!) \(serverKey)")
                fflush(stdout)
                return
            }
            item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            refresh()
            if !UserDefaults.standard.bool(forKey: "hasShownSetup") {
                setup()
            }
        } catch {
            if router.demo { exit(1) }
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { router.voice.reset() }

    private func refresh() {
        item.button?.title = !router.enabled ? "Remote • Paused" : (router.sharing ? "Remote • Screen" : "Remote")
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector?) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
        }
        add("Skydive Remote  ·  127.0.0.1:8787", nil)
        add("Set Up Remote…", #selector(setup))
        add("Copy Pairing Key", #selector(copyKey))
        add("Allow Accessibility…", #selector(access))
        add(router.sharing ? "Stop Sharing Main Display" : "Share Main Display", #selector(share))
        if router.sharing {
            let picker = NSMenu(title: "Hide Window from Preview")
            picker.delegate = self
            menu.addItem(withTitle: picker.title, action: nil, keyEquivalent: "").submenu = picker
        }
        menu.addItem(.separator())
        add(router.enabled ? "Pause Remote" : "Resume Remote", #selector(toggle))
        add("Quit and Revoke Key", #selector(quit))
        item.menu = menu
    }

    // Some embedded web views keep their own window title. Offer a local,
    // session-only override without sending the window list to the phone.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func choice(_ label: String, _ window: PreviewWindow?) {
            let row = menu.addItem(withTitle: label, action: #selector(hideWindow(_:)), keyEquivalent: "")
            row.target = self
            row.representedObject = window
            row.state = router.hiddenWindow == window ? .on : .off
        }
        choice("Automatic only", nil)
        guard router.sharing,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return }
        menu.addItem(.separator())
        for info in windows {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pid != ProcessInfo.processInfo.processIdentifier,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let app = info[kCGWindowOwnerName as String] as? String,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 150, rect.height >= 100,
                  rect.intersects(CGDisplayBounds(CGMainDisplayID())) else { continue }
            let title = info[kCGWindowName as String] as? String ?? ""
            let detail = title.isEmpty ? "\(Int(rect.width)) × \(Int(rect.height))" : String(title.prefix(52))
            choice("\(app) — \(detail)", PreviewWindow(pid: pid, id: id))
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        // The menu action still needs the selected item while AppKit dispatches it.
        DispatchQueue.main.async { menu.removeAllItems() }
    }

    @objc private func hideWindow(_ sender: NSMenuItem) {
        guard router.sharing else { return }
        router.hiddenWindow = sender.representedObject as? PreviewWindow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !router.demo { setup() }
        return true
    }

    @objc private func setup() {
        if setupWindow == nil {
            let view = SetupView(router: router, access: access, share: share, resume: { [weak self] in
                if self?.router.enabled == false { self?.toggle() }
            }, copy: copyKey)
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Skydive Remote"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            setupWindow = window
            UserDefaults.standard.set(true, forKey: "hasShownSetup")
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func access() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }
    @objc private func share() {
        guard router.enabled else { setup(); return }
        if router.sharing {
            router.sharing = false
        } else if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() {
            router.sharing = true
        } else {
            setup()
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        refresh()
    }
    @objc private func toggle() {
        router.generation += 1
        router.enabled.toggle()
        router.voice.reset()
        router.sharing = false
        refresh()
    }
    @objc private func copyKey() {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(token, forType: .string)
        let change = board.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
            if board.changeCount == change { board.clearContents() }
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
