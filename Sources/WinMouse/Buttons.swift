// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit

// Side buttons and Control + wheel as on Windows (docs/research/windows-buttons.md). Windows turns
// the side buttons into Back and Forward for every window; on macOS only some apps read them, so
// the Apple apps that don't get their own Back or Forward shortcut instead.

/// The two side buttons, by CGEvent button number (windows-buttons.md §3).
enum SideButton: Sendable {
    case back, forward

    init?(_ number: Int64) {
        switch number {
        case 3: self = .back
        case 4: self = .forward
        default: return nil
        }
    }
}

/// A key press with exactly these modifiers. Codes are positions, not characters (Carbon's kVK_*),
/// which is what macOS localizes menu shortcuts to on other keyboard layouts (windows-buttons.md §4).
struct KeyStroke: Equatable, Sendable {
    let code: CGKeyCode
    let flags: CGEventFlags
}

private let leftBracket: CGKeyCode = 0x21, rightBracket: CGKeyCode = 0x1E
private let leftArrow: CGKeyCode = 0x7B, rightArrow: CGKeyCode = 0x7C
private let minus: CGKeyCode = 0x1B, equal: CGKeyCode = 0x18

/// Apps that ignore the side buttons but go back and forward with Command-[ and Command-]
/// (windows-buttons.md §3.2, §4, §8). Every other app keeps the buttons: Chrome, Edge, Firefox,
/// VS Code and JetBrains IDEs handle them, and elsewhere Command-[ often means indent.
private let bracketApps: Set<String> = [
    "com.apple.finder", "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.apple.systempreferences",
    "com.apple.AppStore", "com.apple.Music", "com.apple.TV", "com.apple.Preview",
]

/// Apps with their own Back and Forward shortcuts (windows-buttons.md §4, §8).
private let ownShortcuts: [String: (back: KeyStroke, forward: KeyStroke)] = [
    "com.apple.dt.Xcode": (KeyStroke(code: leftArrow, flags: [.maskControl, .maskCommand]),
                           KeyStroke(code: rightArrow, flags: [.maskControl, .maskCommand])),
]

/// What a side button does in the app with `bundleID`: the shortcut to press, or nil to leave the
/// button to the app.
func navigationKeys(_ button: SideButton, app bundleID: String?) -> KeyStroke? {
    guard let bundleID else { return nil }
    if let own = ownShortcuts[bundleID] { return button == .back ? own.back : own.forward }
    guard bracketApps.contains(bundleID) else { return nil }
    return KeyStroke(code: button == .back ? leftBracket : rightBracket, flags: .maskCommand)
}

/// The zoom shortcuts of macOS apps, for one Control + wheel notch (windows-buttons.md §2, §4):
/// Command-= and Command-- on a US keyboard.
struct ZoomKeys: Equatable, Sendable {
    var zoomIn = KeyStroke(code: equal, flags: .maskCommand)
    var zoomOut = KeyStroke(code: minus, flags: .maskCommand)

    /// The keys AppKit menus take for these shortcuts on the current keyboard layout. On Turkish Q
    /// the US position of = is Command-- (windows-buttons.md §4.1). Where = is in its US place it
    /// stays Command-=, because Command-Shift-= is another command in Final Cut Pro (LinearMouse #1581).
    @MainActor static func forCurrentLayout() -> ZoomKeys {
        var keys = ZoomKeys()
        if keyEvent(keys.zoomIn)?.charactersIgnoringModifiers != "=", let plus = menuKey("+") ?? menuKey("=") { keys.zoomIn = plus }
        if let dash = menuKey("-") { keys.zoomOut = dash }
        return keys
    }
}

private func keyEvent(_ keys: KeyStroke) -> NSEvent? {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: keys.code, keyDown: true)
    event?.flags = keys.flags
    return event.flatMap { NSEvent(cgEvent: $0) }
}

/// Asks a menu that is never shown which key presses its Command shortcut `character`: the approach
/// of LinearMouse (MIT, PR #1406). Typing keys only, 0x00...0x32; the keypad comes after them.
@MainActor private func menuKey(_ character: String) -> KeyStroke? {
    // The menu asks whether the matching item is enabled before it runs it. "No" keeps the menu bar
    // from flashing, which took 50 ms per match.
    final class Target: NSObject, NSMenuItemValidation {
        var hit = false
        @objc func press() {}
        func validateMenuItem(_ item: NSMenuItem) -> Bool { hit = true; return false }
    }
    let target = Target(), menu = NSMenu()
    let item = NSMenuItem(title: "", action: #selector(Target.press), keyEquivalent: character)
    item.target = target
    menu.addItem(item)
    for flags in [CGEventFlags.maskCommand, [.maskCommand, .maskShift]] {
        for code in CGKeyCode(0)...0x32 {
            let keys = KeyStroke(code: code, flags: flags)
            if let event = keyEvent(keys) { _ = menu.performKeyEquivalent(with: event) }
            if target.hit { return keys }
        }
    }
    return nil
}

/// Whether macOS's own Zoom is set to zoom the screen with Control + wheel, which then comes first
/// (windows-buttons.md §5). Read only; another app's domain is never written.
func accessibilityZoomUsesControlWheel() -> Bool {
    let access = UserDefaults(suiteName: "com.apple.universalaccess")
    guard access?.bool(forKey: "closeViewScrollWheelToggle") == true else { return false }
    // 1 << 18 is Control in NSEvent.ModifierFlags; Control is the default when the key is absent.
    let modifiers = access?.object(forKey: "closeViewScrollWheelModifiersInt") as? Int ?? 1 << 18
    return modifiers & (1 << 18) != 0
}
