import Foundation
import CoreGraphics

/// Identify individual windows, never every window belonging to a browser.
struct PreviewWindow: Hashable {
    let pid: pid_t
    let id: CGWindowID

    // Public, per-launch label for the active tab. Never use the pairing key here.
    static let liveTitle = "Skydive Remote - Live " + UUID().uuidString.prefix(8)

    static func shouldExclude(title: String?, window: PreviewWindow?, selected: PreviewWindow?) -> Bool {
        if let selected, window == selected { return true }
        // Browser chrome can add a profile prefix or a browser name suffix.
        return title?.contains(liveTitle) == true
    }
}
