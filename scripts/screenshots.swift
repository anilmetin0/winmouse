// Draws the app's windows into PNG files for the README and the website; see screenshots.sh.
import AppKit
import SwiftUI

final class ActiveApplication: NSApplication {
    override var isActive: Bool { true }
}

/// Looks like the active window without taking the focus from the person at the Mac.
final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    // AppKit asks these, not the ones above, when it draws the frame and the controls.
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasKeyAppearance() -> Bool { true }
    @objc func hasKeyAppearance() -> Bool { true }
    @objc func hasMainAppearance() -> Bool { true }
    @objc func _hasActiveControls() -> Bool { true }
}

@main @MainActor struct Screenshots {
    static func main() {
        let app = ActiveApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        Settings.registerDefaults()
        let folder = CommandLine.arguments[1]
        app.applicationIconImage = NSImage(contentsOfFile: CommandLine.arguments[2])
        let ready = AppState(), new = AppState()
        ready.mice = [ConnectedMouse(id: "1-1", name: "USB Optical Mouse")]
        new.mice = ready.mice
        new.needsAccessibility = true

        let tabs = settingsTabs(state: ready, openPermissionSetup: {}, openUpdates: {})
        let settings = window(tabs, [.titled, .closable])
        settings.toolbarStyle = .preference
        for (index, name) in ["general", "pointer", "wheel", "buttons"].enumerated() {
            tabs.selectedTabViewItemIndex = index
            save(settings, folder + "/" + name)
        }
        for (name, view) in [("welcome", AnyView(SetupView(state: new, firstLaunch: true, openAccessibilitySettings: {}, close: {}))),
                             ("import", AnyView(WindowsImportView(close: {}, text: "WinMouse 12-1-120-5-3-1-0-27")))] {
            let controller = NSHostingController(rootView: view)
            controller.sizingOptions = .preferredContentSize
            let window = window(controller, [.titled, .closable, .fullSizeContentView])
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            if name == "import" { for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isHidden = true } }
            save(window, folder + "/" + name)
        }
    }

    static func window(_ controller: NSViewController, _ style: NSWindow.StyleMask) -> NSWindow {
        let window = ActiveWindow(contentViewController: controller)
        window.styleMask = style
        window.setFrameOrigin(NSPoint(x: -4000, y: 0))
        window.orderBack(nil)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] { NotificationCenter.default.post(name: name, object: window) }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        return window
    }

    static func save(_ window: NSWindow, _ path: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        (window.fieldEditor(false, for: nil) as? NSTextView)?.setSelectedRange(NSRange(location: 99, length: 0))
        window.makeFirstResponder(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        // WindowServer's own picture: real glass and real corners, without the shadow.
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", path + ".png"]
        try! capture.run()
        while capture.isRunning { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
}
