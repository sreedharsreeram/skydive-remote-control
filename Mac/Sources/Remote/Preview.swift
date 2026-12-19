import AppKit
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers

enum Preview {
    enum Failure: Error { case unavailable }

    private static func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.unavailable }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.64] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failure.unavailable }
        return data as Data
    }

    static func frame(hiding selected: PreviewWindow?) async throws -> Data {
        guard CGPreflightScreenCaptureAccess() else { throw Failure.unavailable }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw Failure.unavailable
        }
        // Resolve again each frame so switching tabs restores that window immediately.
        let excluded = content.windows.filter { window in
            let identity = window.owningApplication.map {
                PreviewWindow(pid: $0.processID, id: window.windowID)
            }
            return PreviewWindow.shouldExclude(title: window.title, window: identity, selected: selected)
        }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        let config = SCStreamConfiguration()
        config.width = min(display.width, 1280)
        config.height = display.height * config.width / display.width
        config.showsCursor = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return try jpeg(image)
    }

    // Demo never queries the real display.
    static let sample: Data = {
        let ctx = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for i in 0..<10 {
            ctx.setFillColor(red: 0.08, green: 0.2 + CGFloat(i) / 15, blue: 0.65, alpha: 1)
            ctx.fill(CGRect(x: i * 64, y: 0, width: 64, height: 360))
        }
        return try! jpeg(ctx.makeImage()!)
    }()
}
