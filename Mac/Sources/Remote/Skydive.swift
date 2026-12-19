import AppKit
import ApplicationServices

private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &result) == .success else { return nil }
        return result
    }

    func string(_ key: String) -> String? { attribute(key) as? String }
    func matches(_ role: String, _ name: String) -> Bool {
        string(kAXRoleAttribute) == role &&
            (string(kAXDescriptionAttribute) == name || string(kAXTitleAttribute) == name)
    }

    func find(depth: Int = 0, _ predicate: (AXUIElement) -> Bool) -> AXUIElement? {
        if predicate(self) { return self }
        guard depth < 10, let children = attribute(kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for child in children {
            if let hit = child.find(depth: depth + 1, predicate) { return hit }
        }
        return nil
    }
}

@MainActor
struct Skydive {
    static var unlocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session["kCGSSessionOnConsoleKey"] as? Bool == true else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool != true
    }

    var process: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.sky.dive").first
    }

    private func launcher(_ pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        let windows = app.attribute(kAXWindowsAttribute) as? [AXUIElement] ?? []
        return windows.first { $0.string(kAXTitleAttribute) == "Skydive Launcher" }
    }

    private func editor(_ pid: pid_t) -> AXUIElement? {
        launcher(pid)?.find { $0.matches(kAXTextAreaRole, "Instructions") || $0.matches(kAXTextFieldRole, "Instructions") }
    }

    var status: String {
        guard let process else { return "Open Skydive in ChatGPT on your Mac. Use Voice for audio or Typing for text." }
        guard AXIsProcessTrusted() else { return "Auto Voice, text and Stop need Mac access. Enable Skydive Remote under Privacy & Security → Device Control and Data Access or Accessibility." }
        guard let field = editor(process.processIdentifier) else { return "Hold to talk starts Voice. For text, open Skydive and switch to Typing (⌘D)." }
        return field.string(kAXValueAttribute) == "" ? "Ready for instructions." : "Check the draft on your Mac."
    }

    func stop() -> Reply {
        guard AXIsProcessTrusted(), let process else { return Reply(.conflict, status) }
        let pid = process.processIdentifier
        let button = launcher(pid)?.find { $0.matches(kAXButtonRole, "Stop Skydive") }
        if let button, AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
            return Reply(.ok, "Pressed Stop in Skydive.")
        }
        let app = AXUIElementCreateApplication(pid)
        if let bar = app.attribute(kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
           let item = (bar as! AXUIElement).find({ $0.matches(kAXMenuItemRole, "Stop Skydive") }),
           AXUIElementPerformAction(item, kAXPressAction as CFString) == .success {
            return Reply(.ok, "Selected Stop Skydive.")
        }
        return Reply(.conflict, "Could not verify Stop. Check your Mac.")
    }

    // Send only to Skydive's PID. Never paste through the system clipboard or
    // type into whichever window happens to be frontmost.
    private func key(_ code: CGKeyCode, pid: pid_t, text: String? = nil, flags: CGEventFlags = []) -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return false }
        down.flags = flags; up.flags = flags
        if let text {
            let chars = Array(text.utf16)
            down.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
        }
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    func submit(_ instruction: String, allowed: () -> Bool) async -> Reply {
        guard AXIsProcessTrusted(), let process else { return Reply(.conflict, status) }
        let pid = process.processIdentifier
        guard let field = editor(pid), field.string(kAXValueAttribute) == "" else {
            return Reply(.conflict, status)
        }
        let app = AXUIElementCreateApplication(pid)
        func focused() -> Bool {
            guard allowed(), Self.unlocked, !process.isTerminated,
                  let focus = app.attribute(kAXFocusedUIElementAttribute) else { return false }
            return CFEqual(focus, field)
        }
        let cancelled = Reply(.conflict, "Submission interrupted. Check the draft on your Mac.")
        process.activate(options: [])
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        for _ in 0..<12 where !focused() { try? await Task.sleep(for: .milliseconds(50)) }
        guard focused(), field.string(kAXValueAttribute) == "" else { return cancelled }

        var chunk = ""
        for scalar in instruction.unicodeScalars {
            chunk.unicodeScalars.append(scalar)
            if chunk.utf16.count >= 16 {
                guard focused(), key(0, pid: pid, text: chunk) else { return cancelled }
                chunk = ""
                await Task.yield()
            }
        }
        if !chunk.isEmpty {
            guard focused(), key(0, pid: pid, text: chunk) else { return cancelled }
        }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(50))
            guard focused() else { return cancelled }
            if field.string(kAXValueAttribute) == instruction {
                guard key(36, pid: pid) else { return cancelled }
                return Reply(.ok, "Sent to Skydive.")
            }
        }
        return cancelled
    }
}

extension Skydive {
    @MainActor
    struct Microphone: VoiceTarget {
        private let app: NSRunningApplication
        private let sky = Skydive()
        private var pid: pid_t { app.processIdentifier }

        init() throws {
            guard let running = Skydive().process else {
                throw VoiceOutput.Failure("Open Skydive in ChatGPT on your Mac, then hold again.")
            }
            app = running
        }

        func route() throws -> MicRoute {
            guard !app.isTerminated, Skydive.unlocked else {
                throw VoiceOutput.Failure("Skydive closed or the Mac locked.")
            }
            return try MicRoute.read(pid: pid)
        }

        private func button(_ name: String) -> AXUIElement? {
            sky.launcher(pid)?.find { $0.matches(kAXButtonRole, name) }
        }

        private func press(_ element: AXUIElement) -> Bool {
            AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
        }

        func startListening() async throws {
            guard AXIsProcessTrusted() else {
                throw VoiceOutput.Failure("Allow Skydive Remote in Mac Accessibility or Device Control and Data Access, or turn on Voice in Skydive yourself.")
            }
            if sky.launcher(pid) == nil {
                app.activate(options: [])
                let ax = AXUIElementCreateApplication(pid)
                if let bar = ax.attribute(kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
                   let show = (bar as! AXUIElement).find({
                       $0.matches(kAXMenuItemRole, "Show Skydive") || $0.matches(kAXMenuItemRole, "Open Skydive")
                   }) { _ = press(show) }
            }
            var expanded = false
            for _ in 0..<15 {
                try Task.checkCancellation()
                guard try route() == .idle else {
                    throw VoiceOutput.Failure("Skydive’s input changed. Hold again.")
                }
                let field = sky.editor(pid)
                if let field, field.string(kAXValueAttribute) != "" {
                    throw VoiceOutput.Failure("Finish the draft in Skydive before using voice.")
                }
                if let unmute = button("Unmute microphone") {
                    guard press(unmute) else { break }
                    return
                }
                if let expand = button("Expand voice input"), !expanded {
                    expanded = press(expand)
                } else if field != nil, button("Mute microphone") == nil {
                    // Only toggle from a known empty Typing launcher. Never post a global shortcut.
                    if app.isActive, let window = sky.launcher(pid),
                       let focused = AXUIElementCreateApplication(pid).attribute(kAXFocusedWindowAttribute),
                       CFEqual(window, focused) {
                        guard sky.key(2, pid: pid, flags: .maskCommand) else { break }
                        return
                    }
                    app.activate(options: [])
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw VoiceOutput.Failure("Open the Skydive launcher on your Mac and check its microphone button, then hold again.")
        }

        func muteIfListening() -> Bool {
            guard !app.isTerminated else { return true }
            if let mute = button("Mute microphone") { return press(mute) }
            return button("Unmute microphone") != nil
        }
    }
}
