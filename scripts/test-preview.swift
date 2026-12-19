import Foundation

@main
struct TestPreview {
    static func main() {
        let panel = PreviewWindow(pid: 42, id: 71)
        let otherTab = PreviewWindow(pid: 42, id: 72)
        let reusedID = PreviewWindow(pid: 99, id: 71)
        let title = PreviewWindow.liveTitle
        precondition(PreviewWindow.shouldExclude(title: title, window: panel, selected: nil))
        precondition(PreviewWindow.shouldExclude(title: "Work • \(title) — Safari", window: panel, selected: nil))
        precondition(!PreviewWindow.shouldExclude(title: "Skydive Remote", window: panel, selected: nil))
        precondition(!PreviewWindow.shouldExclude(title: "Skydive Remote - Live expired", window: panel, selected: nil))
        precondition(!PreviewWindow.shouldExclude(title: nil, window: nil, selected: nil))
        precondition(PreviewWindow.shouldExclude(title: nil, window: panel, selected: panel))
        precondition(!PreviewWindow.shouldExclude(title: "Notes", window: otherTab, selected: panel))
        precondition(!PreviewWindow.shouldExclude(title: nil, window: reusedID, selected: panel))
        precondition(!PreviewWindow.shouldExclude(title: nil, window: panel, selected: nil))
        print("Live preview title, tab switch, panel identity and reset checks passed.")
    }
}
