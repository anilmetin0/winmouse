// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import notify
import SwiftUI

/// What the settings window shows besides the stored settings.
@MainActor
final class AppState: ObservableObject {
    @Published var needsAccessibility = false
    @Published var mice: [ConnectedMouse] = []
    @Published var rivals: [String] = []  // other mouse apps running right now
}

/// Mouse utilities that rewrite the same device settings or tap the same wheel events; running two
/// makes them undo each other (existing-apps.md, Mac Mouse Fix #1112).
private let rivalApps: Set<String> = [
    "com.lujjjh.LinearMouse", "com.nuebling.mac-mouse-fix.helper", "com.caldis.Mos", "com.naotanhaocan.BetterMouse",
    "com.theron.UnnaturalScrollWheels", "com.pilotmoon.scroll-reverser", "jp.plentycom.boa.SteerMouse",
]

/// Whether this user's session has the screen, and not another one after fast user switching.
func isOnConsole() -> Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?[kCGSessionOnConsoleKey as String] as? Bool ?? true
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    private let state = AppState()
    private let pointer = PointerController()
    private let tap = MouseTap()
    private let updater = Updater()
    private var updateWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var applied: Settings?
    private var menuOpen = false
    private var sessionActive = isOnConsole()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = menuBarIcon(needsAttention: false)
        item.menu = NSMenu()
        item.menu?.delegate = self
        statusItem = item

        pointer.onMiceChange = { [weak self] in
            guard let self else { return }
            state.mice = pointer.mice
        }
        tap.onPermissionLost = { [weak self] in self?.apply(force: true) }
        tap.onReplaced = { [weak self] in
            self?.pointer.restoreAll()  // before the new copy sets its own curve
            // The copy now on disk takes over; this one can no longer filter input safely.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }
        // Posted on whichever thread wrote, so it is hopped to main; any defaults write lands here,
        // including window frames, and `apply` ignores what isn't a setting.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.apply(force: false)
                self?.updater.preferencesChanged()
            }
        }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.addObserver(self, selector: #selector(updateRivals), name: name, object: nil)
        }
        updateRivals()
        updater.canRestartAutomatically = { [weak self] in
            guard let self else { return false }
            return !menuOpen && settingsWindow?.isVisible != true && setupWindow?.isVisible != true && updateWindow?.isVisible != true
                && tap.canRestartForUpdate && sessionActive
        }
        tap.onInputIdle = { [weak self] in self?.updater.installAutomaticallyIfReady() }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(checkAutomaticUpdates), name: name, object: nil)
        }

        // The other user's input is none of our business, as for the pointer in PointerController.
        workspace.addObserver(self, selector: #selector(sessionResigned), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sessionReturned), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)

        // tccd posts this after every change to a privacy grant, so a switch turned on in System
        // Settings starts the tap at once, with no timer while we wait for it.
        var token: Int32 = 0
        notify_register_dispatch("com.apple.tcc.access.changed", &token, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryPermission() }
        }

        apply(force: true)
        let defaults = UserDefaults.standard
        // Builds up to 0.3.3 were signed ad hoc, so after them this is a new app to macOS: the old
        // row stays switched on but no longer counts. Clearing our own rows lets the request below
        // add a fresh one. Once, whether or not the wheel is on now. Later updates keep the signature
        // and the permission. All three services, because a stale one kept Mos's tap denied even
        // after its app was added again (Mos #1107, macos-permissions.md §3).
        if defaults.bool(forKey: "launchedBefore"),
           (defaults.string(forKey: "lastLaunchedVersion").flatMap(ReleaseVersion.init)?.components ?? [0]).lexicographicallyPrecedes([0, 3, 4]) {
            for service in ["Accessibility", "PostEvent", "ListenEvent"] {
                _ = try? UpdateFiles.run("/usr/bin/tccutil", ["reset", service, UpdateFiles.bundleID], failure: .helper)
            }
        }
        if state.needsAccessibility {
            // macOS's own prompt, once per launch. macOS 27.3 may show none; the request then lists
            // WinMouse under + > Recently Requested, where the settings window sends the user.
            if #available(macOS 27.3, *) {
                AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true,
                    kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
                CGRequestPostEventAccess()
            } else {
                AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
        }
        defaults.set(Updater.currentVersion, forKey: "lastLaunchedVersion")
        // A menu bar app shows nothing when it starts, so the first launch explains itself.
        let firstLaunch = !defaults.bool(forKey: "launchedBefore")
        if firstLaunch || state.needsAccessibility {
            defaults.set(true, forKey: "launchedBefore")
            openSetup(firstLaunch: firstLaunch)
        }
        updater.checkIfDue()
    }

    @objc private func checkAutomaticUpdates() { updater.checkIfDue() }

    @objc private func sessionResigned() {
        sessionActive = false
        tap.stop()
    }

    @objc private func sessionReturned() {
        sessionActive = true
        apply(force: true)
    }

    @objc private func updateRivals() {
        let names = NSWorkspace.shared.runningApplications
            .filter { rivalApps.contains($0.bundleIdentifier ?? "") }
            .compactMap(\.localizedName)
        state.rivals = Set(names).sorted()
    }

    func applicationWillTerminate(_ notification: Notification) {
        tap.stop()
        pointer.restoreAll()
        updater.discardPrepared()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Homebrew's own download can take minutes and leaves nothing of ours to clean up.
        guard updater.busy && !updater.installing && !updater.usesHomebrew else { return .terminateNow }
        Task {
            await updater.cancelAndWait()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func apply(force: Bool) {
        let settings = Settings.load()
        guard force || settings != applied else { return }
        if applied?.enabled != settings.enabled || applied?.pointerEnabled != settings.pointerEnabled
            || applied?.pointer != settings.pointer || applied?.mouseProfiles != settings.mouseProfiles {
            pointer.apply(settings)
        }
        applied = settings
        if sessionActive { state.needsAccessibility = !tap.apply(settings) && settings.needsTap }
        statusItem?.button?.appearsDisabled = !settings.enabled
        updateMenuBarIcon()
    }

    /// Opening the app again from Finder, Launchpad or Spotlight shows the settings: the menu bar
    /// icon can sit behind the notch or a menu bar manager.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    /// Retry when the user returns from System Settings, without an idle permission timer.
    func applicationDidBecomeActive(_ notification: Notification) {
        retryPermission()
        updater.checkIfDue()
    }

    private func retryPermission() {
        guard state.needsAccessibility, sessionActive else { return }
        let settings = Settings.load()
        state.needsAccessibility = settings.needsTap && !tap.apply(settings)
        updateMenuBarIcon()
    }

    private func updateMenuBarIcon() {
        statusItem?.button?.image = menuBarIcon(needsAttention: state.needsAccessibility)
    }

    // MARK: Menu

    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        updater.checkIfDue()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        retryPermission()
        menu.removeAllItems()
        let enabled = Settings.load().enabled

        let toggle = NSMenuItem(title: String(localized: "Windows Mouse"), action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.state = enabled ? .on : .off
        menu.addItem(toggle)
        // What it applies to, as a caption under the switch.
        let mice = state.mice.isEmpty ? String(localized: "No external mouse connected.")
            : ListFormatter.localizedString(byJoining: state.mice.map(\.name))
        if enabled { menu.addItem(.sectionHeader(title: mice)) }
        if enabled && state.needsAccessibility {
            let allow = NSMenuItem(title: String(localized: "Grant Permission…"),
                                   action: #selector(openPermissionSetup), keyEquivalent: "")
            allow.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            if #available(macOS 27.0, *) { allow.preferredImageVisibility = .visible }  // hidden by default there
            menu.addItem(allow)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ","))
        let updates = if case .available(let release) = updater.phase { String(localized: "Update to WinMouse \(release.version)…") }
            else { String(localized: "Check for Updates…") }
        menu.addItem(NSMenuItem(title: updates, action: #selector(openUpdates), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Quit WinMouse"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
        updater.installAutomaticallyIfReady()
    }

    @objc private func toggleEnabled() {
        UserDefaults.standard.set(!Settings.load().enabled, forKey: Settings.Key.enabled)
    }

    @objc func openAccessibilitySettings() {
        // On macOS 27.3 this opens System & App Protection Override, where the permission now lives.
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openPermissionSetup() { openSetup(firstLaunch: false) }

    private func openSetup(firstLaunch: Bool) {
        if setupWindow == nil {
            let view = SetupView(state: state, firstLaunch: firstLaunch,
                                 openAccessibilitySettings: { [weak self] in self?.openAccessibilitySettings() },
                                 close: { [weak self] in self?.setupWindow?.close() })
            let controller = NSHostingController(rootView: view)
            controller.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: controller)
            window.title = "WinMouse"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            setupWindow = window
        }
        bringToFront(setupWindow)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let tabs = settingsTabs(state: state, openPermissionSetup: { [weak self] in self?.openPermissionSetup() },
                                    openUpdates: { [weak self] in self?.openUpdates() })
            if state.needsAccessibility { tabs.selectedTabViewItemIndex = SettingsPage.allCases.firstIndex(of: .wheel)! }
            let window = NSWindow(contentViewController: tabs)
            window.title = String(localized: "WinMouse Settings")
            window.toolbarStyle = .preference
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        bringToFront(settingsWindow)
    }

    @objc private func openUpdates() {
        if updateWindow == nil {
            let view = UpdateView(updater: updater, close: { [weak self] in self?.updateWindow?.close() })
            let controller = NSHostingController(rootView: view)
            controller.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: controller)
            window.title = String(localized: "WinMouse Updates")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            updateWindow = window
        }
        bringToFront(updateWindow)
        if !updater.busy && !updater.hasPreparedUpdate { updater.check() }
    }

    /// `NSApp.activate()` is only a request since macOS 14, and macOS turns it down for an app without a
    /// Dock icon: the window then opened behind the app in use (Apple forums 836619, still so on 27.3).
    private func bringToFront(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender !== updateWindow || !updater.installing
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === updateWindow { updater.cancel() }
        // The four SwiftUI pages hold tens of MB; a menu-bar app is mostly closed, so build the windows again on open.
        if let window = notification.object as? NSWindow {
            DispatchQueue.main.async {
                if window === self.settingsWindow { self.settingsWindow = nil }
                if window === self.updateWindow { self.updateWindow = nil }
                if window === self.setupWindow { self.setupWindow = nil }
            }
        }
        DispatchQueue.main.async { self.updater.installAutomaticallyIfReady() }
    }
}

/// The System Settings section with the event tap permission (macos-permissions.md §2).
var permissionSection: String {
    if #available(macOS 27.3, *) { return String(localized: "System & App Protection Override") }
    if #available(macOS 27.0, *) { return String(localized: "Device Control and Data Access") }
    return String(localized: "Accessibility")
}

/// Apple's mouse symbol as a template image, so macOS tints it. A dot says it needs the user.
@MainActor func menuBarIcon(needsAttention: Bool) -> NSImage? {
    guard let symbol = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "WinMouse") else { return nil }
    guard needsAttention else { return symbol }
    let size = symbol.size
    let image = NSImage(size: NSSize(width: size.width + 3, height: size.height), flipped: false) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        symbol.draw(in: NSRect(origin: .zero, size: size))
        let dot = CGRect(x: size.width - 3, y: 0, width: 6, height: 6)
        context.setBlendMode(.clear)
        context.fillEllipse(in: dot.insetBy(dx: -1.5, dy: -1.5))
        context.setBlendMode(.normal)
        context.fillEllipse(in: dot)
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "WinMouse"
    return image
}
