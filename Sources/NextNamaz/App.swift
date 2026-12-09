import AppKit

@main
enum NextNamazApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        // NSApplication holds its delegate weakly; this local lives as long as run() does.
        let delegate = AppDelegate()
        app.delegate = delegate
        // A menu bar app: no Dock icon, no menu bar of its own (Info.plist also says LSUIElement).
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
