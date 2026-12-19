import SwiftUI
import Combine

@MainActor
struct SetupView: View {
    let router: Router
    let access: () -> Void
    let share: () -> Void
    let resume: () -> Void
    let copy: () -> Void

    private final class Status: ObservableObject {
        @Published var trusted = false
        @Published var recording = false
        @Published var sharing = false
        @Published var enabled = true
        @Published var running = false
        @Published var busy = false
        @Published var devices = [MacInput]()
        @Published var input: MacInput?
        @Published var failed = false
        @Published var copiedAt = Date.distantPast
    }
    @StateObject private var status = Status()
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    private func check() {
        status.trusted = AXIsProcessTrusted()
        status.recording = CGPreflightScreenCaptureAccess()
        status.sharing = router.sharing
        status.enabled = router.enabled
        status.running = router.sky.process != nil
        status.busy = router.voice.busy
        status.devices = MacInput.available
        let id = MacInput.currentID
        status.input = status.devices.first { $0.id == id }
        if status.copiedAt != .distantPast && Date().timeIntervalSince(status.copiedAt) > 4 { status.copiedAt = .distantPast }
    }

    private func row<Actions: View>(_ symbol: String, _ title: String, _ detail: String,
                                    ready: Bool, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 14) {
            Image(systemName: ready ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(ready ? Color.green : Color.indigo)
                .frame(width: 36, height: 36)
                .background((ready ? Color.green : Color.indigo).opacity(0.1), in: .rect(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            actions()
        }
        .padding(.vertical, 13)
    }

    @ViewBuilder private var inputMenu: some View {
        if status.devices.contains(where: { $0.isLoopback }) {
            Menu("Choose input") {
                ForEach(status.devices) { device in
                    Button {
                        guard !router.voice.busy else { return }
                        status.failed = !device.select()
                        check()
                    } label: {
                        if device == status.input { Label(device.name, systemImage: "checkmark") }
                        else { Text(device.name) }
                    }
                }
            }
            .fixedSize()
            .disabled(status.busy)
        } else {
            Link("Get BlackHole", destination: URL(string: "https://existential.audio/blackhole/")!)
        }
    }

    private var inputHint: String {
        if status.failed { return "Couldn’t switch inputs. Try System Settings → Sound → Input." }
        if status.busy { return "Mute your phone before switching inputs." }
        if status.input?.isLoopback == true { return "Reopen Skydive after switching. Restore your usual mic here when done." }
        return "Select BlackHole 2ch for phone audio. This changes the microphone for all apps using the default input."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "iphone").font(.largeTitle).foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Set up your Mac").font(.title.bold())
                    Text("Choose the features you want to use on your iPhone.").foregroundStyle(.secondary)
                }
                Spacer()
                if !status.enabled { Button("Resume Remote") { resume(); check() } }
            }
            VStack(spacing: 0) {
                row("display", "Main display", status.sharing ? "Your paired phone can view the entire screen, including notifications." :
                    (status.recording ? "Screen Recording allowed. Sharing is off." : "Allow Screen Recording to preview your main display."),
                    ready: status.sharing && status.recording) {
                    Button(status.sharing ? "Stop sharing" : (status.recording ? "Share display" : "Allow & share")) {
                        share()
                        check()
                    }.disabled(!status.enabled)
                }
                Divider()
                row("hand.tap", "Accessibility", status.trusted ? "Remote can start voice and press Stop." :
                    "Let Remote start voice and press Stop in Skydive.", ready: status.trusted) {
                    if !status.trusted { Button("Allow access", action: access) }
                }
                Divider()
                row("mic", status.input?.name ?? "Mac input", inputHint, ready: status.input?.isLoopback == true) {
                    inputMenu
                }
                Divider()
                row("waveform", "Skydive", status.running ? "Running. Keep the launcher open with an empty draft." :
                    "Open Skydive in ChatGPT and allow its microphone when asked.", ready: status.running) {
                    if !status.running, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") {
                        Button("Open ChatGPT") { NSWorkspace.shared.open(url) }
                    }
                }
            }
            .padding(.horizontal, 16)
            .background(.background, in: .rect(cornerRadius: 16))
            if !status.trusted || !status.recording {
                HStack {
                    Text("Already allowed? Check the app in Settings and reopen Remote.")
                    Spacer()
                    Button("Show app in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }.buttonStyle(.link)
                }.font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Connect your iPhone").font(.headline)
                    Text("Paste the key at your Remote URL in Safari. Allow the phone mic on your first tap.")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button {
                    copy()
                    status.copiedAt = Date()
                } label: {
                    Text(status.copiedAt == .distantPast ? "Copy Pairing Key" : "Key copied ✓")
                        .fontWeight(.semibold).foregroundStyle(.white)
                        .frame(width: 146, height: 36)
                        .background(Color(red: 0.31, green: 0.29, blue: 0.82), in: .capsule)
                }.buttonStyle(.plain).disabled(!status.enabled)
            }
        }
        .padding(24)
        .frame(width: 560)
        .fixedSize()
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear(perform: check)
        .onReceive(timer) { _ in if NSApp.keyWindow != nil { check() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }
}
