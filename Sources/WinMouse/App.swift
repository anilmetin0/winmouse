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
private let rivalApps: Set<String> = ["com.lujjjh.LinearMouse", "com.nuebling.mac-mouse-fix.helper", "com.caldis.Mos"]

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
    private var applied: Settings?
    private var menuOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menuIcon = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "WinMouse")
        menuIcon?.size = NSSize(width: 18, height: 18)
        menuIcon?.isTemplate = true
        item.button?.image = menuIcon
        item.menu = NSMenu()
        item.menu?.delegate = self
        statusItem = item

        pointer.onMiceChange = { [weak self] in
            guard let self else { return }
            state.mice = pointer.mice
        }
        tap.onPermissionLost = { [weak self] in self?.apply(force: true) }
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
            return !menuOpen && settingsWindow?.isVisible != true && updateWindow?.isVisible != true
                && tap.canRestartForUpdate
        }
        tap.onInputIdle = { [weak self] in self?.updater.installAutomaticallyIfReady() }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(checkAutomaticUpdates), name: name, object: nil)
        }

        // tccd posts this after every change to a privacy grant, so a switch turned on in System
        // Settings starts the tap at once, with no timer while we wait for it.
        var token: Int32 = 0
        notify_register_dispatch("com.apple.tcc.access.changed", &token, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryPermission() }
        }

        apply(force: true)
        let defaults = UserDefaults.standard
        if state.needsAccessibility {
            // Release builds are signed ad hoc, so every update is a new app to macOS: its old row
            // stays switched on but no longer counts. Clearing our own row lets the prompt add a
            // fresh one, which the user only has to switch on.
            if defaults.bool(forKey: "launchedBefore"), defaults.string(forKey: "lastLaunchedVersion") != Updater.currentVersion {
                _ = try? UpdateFiles.run("/usr/bin/tccutil", ["reset", "Accessibility", UpdateFiles.bundleID], failure: .helper)
            }
            // Shows macOS's own "would like to control this computer" prompt, once per launch.
            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        defaults.set(Updater.currentVersion, forKey: "lastLaunchedVersion")
        // A menu bar app shows nothing when it starts, so the first launch opens the settings.
        if !defaults.bool(forKey: "launchedBefore") || state.needsAccessibility {
            defaults.set(true, forKey: "launchedBefore")
            openSettings()
        }
        updater.checkIfDue()
    }

    @objc private func checkAutomaticUpdates() { updater.checkIfDue() }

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
        guard updater.busy && !updater.installing else { return .terminateNow }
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
        let tapping = tap.apply(settings)
        state.needsAccessibility = settings.needsTap && !tapping
        statusItem?.button?.appearsDisabled = !settings.enabled
    }

    /// Retry when the user returns from System Settings, without an idle permission timer.
    /// Opening the app again from Finder, Launchpad or Spotlight shows the settings: the menu bar
    /// icon can sit behind the notch or a menu bar manager.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        retryPermission()
        updater.checkIfDue()
    }

    private func retryPermission() {
        guard state.needsAccessibility else { return }
        let settings = Settings.load()
        state.needsAccessibility = settings.needsTap && !tap.apply(settings)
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
                                   action: #selector(openAccessibilitySettings), keyEquivalent: "")
            allow.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(allow)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: String(localized: "Check for Updates…"), action: #selector(openUpdates), keyEquivalent: ""))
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

    @objc private func openSettings() {
        if settingsWindow == nil {
            // The macOS settings layout: one toolbar tab per page, the window as tall as the page.
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            for page in SettingsPage.allCases {
                let view = SettingsView(page: page, state: state,
                                        openAccessibilitySettings: { [weak self] in self?.openAccessibilitySettings() },
                                        openUpdates: { [weak self] in self?.openUpdates() })
                let controller = NSHostingController(rootView: view)
                controller.sizingOptions = .preferredContentSize
                controller.title = page.title  // the window shows the page's name, as System Settings does
                let item = NSTabViewItem(viewController: controller)
                item.label = page.title
                item.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
                tabs.addTabViewItem(item)
            }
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
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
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
        NSApp.activate()
        updateWindow?.makeKeyAndOrderFront(nil)
        if !updater.busy && !updater.hasPreparedUpdate { updater.check() }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender !== updateWindow || !updater.installing
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === updateWindow { updater.cancel() }
        // The four SwiftUI pages hold tens of MB; a menu-bar app is mostly closed, so build them again on open.
        if let window = notification.object as? NSWindow, window === settingsWindow {
            DispatchQueue.main.async { self.settingsWindow = nil }
        }
        DispatchQueue.main.async { self.updater.installAutomaticallyIfReady() }
    }
}

/// The System Settings section that holds the event tap permission: macOS 27.3 moved it from
/// Accessibility to System & App Protection Override.
var permissionSection: String {
    ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
        ? String(localized: "System & App Protection Override") : String(localized: "Accessibility")
}
