import AppKit
import NIOCore

@main
@MainActor
final class Companion: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private let router = Router(demo: CommandLine.arguments.contains("--demo"))
    private let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    private var server: Channel?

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
        } catch {
            if router.demo { exit(1) }
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { router.voice.cancel() }

    private func refresh() {
        item.button?.title = !router.enabled ? "Remote • Paused" : (router.sharing ? "Remote • Screen" : "Remote")
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector?) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
        }
        add("Skydive Remote  ·  127.0.0.1:8787", nil)
        add("Copy Pairing Key", #selector(copyKey))
        add("Allow Accessibility…", #selector(access))
        add(router.sharing ? "Stop Sharing Main Display" : "Share Main Display", #selector(share))
        menu.addItem(.separator())
        add(router.enabled ? "Pause Remote" : "Resume Remote", #selector(toggle))
        add("Quit and Revoke Key", #selector(quit))
        item.menu = menu
    }

    @objc private func access() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }
    @objc private func share() {
        router.sharing = !router.sharing && router.enabled &&
            (CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess())
        refresh()
    }
    @objc private func toggle() {
        router.generation += 1
        router.enabled.toggle()
        router.voice.cancel()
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
