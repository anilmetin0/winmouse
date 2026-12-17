// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit

/// The Windows pointer settings, shared by every mouse or kept for one.
struct PointerProfile: Equatable, Sendable {
    var speed = 10                 // Windows MouseSensitivity, 1...20
    var precision = true           // Windows "Enhance pointer precision"
    var systemScale = 100          // Windows' system scale in %, AppliedDPI / 96
    var screenScale = 100          // the scale of the screen used on Windows, in %
    var curve = PointerCurve.windows  // SmoothMouseXCurve/YCurve, imported or edited

    /// Read from the keys under `prefix`: "" for the shared profile, `mousePrefix(id)` for one mouse.
    static func load(prefix: String, from defaults: UserDefaults = .standard) -> PointerProfile {
        let fallback = PointerProfile()
        func int(_ key: String, _ range: ClosedRange<Int>, _ initial: Int) -> Int {
            defaults.object(forKey: prefix + key) == nil ? initial : min(max(defaults.integer(forKey: prefix + key), range.lowerBound), range.upperBound)
        }
        return PointerProfile(
            speed: int(Settings.Key.pointerSpeed, 1...20, fallback.speed),
            precision: defaults.object(forKey: prefix + Settings.Key.enhancePointerPrecision) as? Bool ?? fallback.precision,
            systemScale: int(Settings.Key.windowsScale, 100...500, fallback.systemScale),
            screenScale: int(Settings.Key.windowsScreenScale, 100...500, fallback.screenScale),
            curve: defaults.string(forKey: prefix + Settings.Key.pointerCurve).flatMap(PointerCurve.init(stored:)) ?? fallback.curve)
    }

    /// Writes every key under `prefix`, as a new per-mouse profile starts from the shared one.
    func save(prefix: String, to defaults: UserDefaults = .standard) {
        defaults.set(speed, forKey: prefix + Settings.Key.pointerSpeed)
        defaults.set(precision, forKey: prefix + Settings.Key.enhancePointerPrecision)
        defaults.set(systemScale, forKey: prefix + Settings.Key.windowsScale)
        defaults.set(screenScale, forKey: prefix + Settings.Key.windowsScreenScale)
        defaults.set(curve.stored, forKey: prefix + Settings.Key.pointerCurve)
    }

    static func remove(prefix: String, from defaults: UserDefaults = .standard) {
        for key in [Settings.Key.pointerSpeed, Settings.Key.enhancePointerPrecision, Settings.Key.windowsScale,
                    Settings.Key.windowsScreenScale, Settings.Key.pointerCurve] {
            defaults.removeObject(forKey: prefix + key)
        }
    }
}

/// A mouse as the settings know it: vendor and product ID, so the same model shares its settings.
struct ConnectedMouse: Hashable, Sendable {
    let id: String
    let name: String
}

/// Where one mouse's own pointer settings live in the app's defaults.
func mousePrefix(_ id: String) -> String { "mouse.\(id)." }

/// What the user can change, named and defaulted like the Windows settings they mirror.
/// Lives in the app's own defaults domain; nothing is ever written to the global domain.
struct Settings: Equatable, Sendable {
    var enabled = true                  // menu bar switch: off puts everything back to macOS
    var pointerEnabled = true           // off: external mice keep macOS pointer behaviour
    var pointer = PointerProfile()      // for every mouse without its own
    var mouseProfiles: [String: PointerProfile] = [:]  // by `ConnectedMouse.id`
    var scrollEnabled = true            // off: the wheel keeps macOS behaviour
    var scrollLines = 3                 // Windows "Lines to scroll at a time", 1...100
    var scrollChars = 3                 // Windows "Characters to scroll horizontally", 1...100
    var smoothScrolling = true          // Chrome/Edge animation; off jumps like classic Win32 apps
    var naturalDirection = false        // true follows macOS Natural scrolling, false is Windows' direction
    var sideButtons = true              // side buttons go back and forward in every app, as on Windows
    var controlZoom = true              // Control + wheel zooms, Windows' Ctrl + wheel

    /// The keys, shared with the settings window's @AppStorage.
    enum Key {
        static let enabled = "enabled", pointerEnabled = "pointerEnabled", pointerSpeed = "pointerSpeed"
        static let enhancePointerPrecision = "enhancePointerPrecision", windowsScale = "windowsScale"
        static let windowsScreenScale = "windowsScreenScale", pointerCurve = "pointerCurve"
        static let scrollEnabled = "scrollEnabled"
        static let scrollLines = "scrollLines", scrollChars = "scrollChars", smoothScrolling = "smoothScrolling"
        static let naturalDirection = "naturalDirection", sideButtons = "sideButtons", controlZoom = "controlZoom"
        static let automaticUpdates = "automaticUpdates"
        static let mouseProfiles = "mouseProfiles"  // the IDs of mice with their own pointer settings
        static func mouseName(_ id: String) -> String { mousePrefix(id) + "name" }
    }

    /// Whether anything needs the event tap, and so Accessibility access.
    var needsTap: Bool { enabled && (scrollEnabled || sideButtons) }

    /// Defaults registered once at launch, so the settings window and `load` agree on them.
    /// Smooth scrolling starts off under Reduce Motion, as Chrome does with Windows animations off.
    static func registerDefaults() {
        var initial = Settings()
        initial.smoothScrolling = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        UserDefaults.standard.register(defaults: [
            Key.enabled: initial.enabled,
            Key.pointerEnabled: initial.pointerEnabled,
            Key.pointerSpeed: initial.pointer.speed,
            Key.enhancePointerPrecision: initial.pointer.precision,
            Key.windowsScale: initial.pointer.systemScale,
            Key.windowsScreenScale: initial.pointer.screenScale,
            Key.pointerCurve: initial.pointer.curve.stored,
            Key.scrollEnabled: initial.scrollEnabled,
            Key.scrollLines: initial.scrollLines,
            Key.scrollChars: initial.scrollChars,
            Key.smoothScrolling: initial.smoothScrolling,
            Key.naturalDirection: initial.naturalDirection,
            Key.sideButtons: initial.sideButtons,
            Key.controlZoom: initial.controlZoom,
            Key.automaticUpdates: true,
        ])
    }

    static func load(from defaults: UserDefaults = .standard) -> Settings {
        return Settings(
            enabled: defaults.bool(forKey: Key.enabled),
            pointerEnabled: defaults.bool(forKey: Key.pointerEnabled),
            pointer: .load(prefix: "", from: defaults),
            mouseProfiles: Dictionary((defaults.stringArray(forKey: Key.mouseProfiles) ?? []).map { ($0, .load(prefix: mousePrefix($0), from: defaults)) },
                                      uniquingKeysWith: { first, _ in first }),
            scrollEnabled: defaults.bool(forKey: Key.scrollEnabled),
            scrollLines: min(max(defaults.integer(forKey: Key.scrollLines), 1), 100),
            scrollChars: min(max(defaults.integer(forKey: Key.scrollChars), 1), 100),
            smoothScrolling: defaults.bool(forKey: Key.smoothScrolling),
            naturalDirection: defaults.bool(forKey: Key.naturalDirection),
            sideButtons: defaults.bool(forKey: Key.sideButtons),
            controlZoom: defaults.bool(forKey: Key.controlZoom))
    }
}
