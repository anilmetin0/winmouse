// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import ServiceManagement
import SwiftUI

/// One tab of the settings window, which lays the Windows mouse settings out like System Settings,
/// by their Windows names and defaults.
enum SettingsPage: CaseIterable {
    case general, pointer, wheel, buttons

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .pointer: String(localized: "Pointer")
        case .wheel: String(localized: "Wheel")
        case .buttons: String(localized: "Buttons")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .pointer: "cursorarrow.motionlines"
        case .wheel: "arrow.up.and.down"
        case .buttons: "computermouse"
        }
    }
}

struct SettingsView: View {
    let page: SettingsPage
    @ObservedObject var state: AppState
    let openAccessibilitySettings: () -> Void
    let openUpdates: () -> Void

    // Defaults match Settings.swift, which registers the same defaults at launch.
    @AppStorage(Settings.Key.enabled) private var enabled = true
    @AppStorage(Settings.Key.pointerEnabled) private var pointerEnabled = true
    @AppStorage(Settings.Key.scrollEnabled) private var scrollEnabled = true
    @AppStorage(Settings.Key.scrollLines) private var scrollLines = 3
    @AppStorage(Settings.Key.scrollChars) private var scrollChars = 3
    @AppStorage(Settings.Key.smoothScrolling) private var smoothScrolling = true
    @AppStorage(Settings.Key.naturalDirection) private var naturalDirection = false
    @AppStorage(Settings.Key.sideButtons) private var sideButtons = true
    @AppStorage(Settings.Key.controlZoom) private var controlZoom = true
    @AppStorage(Settings.Key.automaticUpdates) private var automaticUpdates = true
    @State private var openAtLogin = Self.loginItemIsOn
    @State private var importing = false
    @State private var selectedMouse = ""     // "" edits the settings for all mice
    @State private var profilesChanged = false

    var body: some View {
        Form {
            if !state.rivals.isEmpty {
                Section {
                    Label(String(localized: "Another app is changing the mouse: \(ListFormatter.localizedString(byJoining: state.rivals)). Quit it so the two apps don't undo each other's settings."),
                          systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                }
            }
            if !enabled {
                Section {
                    LabeledContent("WinMouse is paused.") {
                        Button("Resume") { enabled = true }
                    }
                }
            }
            if enabled && state.needsAccessibility && page != .pointer {
                Section {
                    LabeledContent {
                        Button("Open System Settings…", action: openAccessibilitySettings)
                    } label: {
                        Label(String(localized: "The wheel and the side buttons need permission in System Settings > \(permissionSection)."), systemImage: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                    }
                }
            }
            switch page {
            case .general: general
            case .pointer: pointer
            case .wheel: wheel
            case .buttons: buttons
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $importing) { WindowsImportView(close: { importing = false }) }
    }

    // MARK: Pages

    @ViewBuilder private var general: some View {
        Section {
            Toggle("WinMouse", isOn: $enabled)
            Toggle("Start when you log in", isOn: $openAtLogin)
                .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
        } footer: {
            Text("Off puts the mouse back to macOS behaviour.").foregroundStyle(.secondary)
        }
        Section("Windows Settings") {
            LabeledContent {
                Button("Import from Windows…") { importing = true }
            } label: {
                Text("Bring your pointer speed, precision curve and wheel settings over from a Windows PC.")
            }
        }
        Section("Updates") {
            Toggle("Install updates automatically", isOn: $automaticUpdates)
            LabeledContent(String(localized: "Version \(Updater.currentVersion)")) {
                Button("Check for Updates…", action: openUpdates)
            }
        }
    }

    @ViewBuilder private var pointer: some View {
        Section {
            Toggle("Windows pointer movement", isOn: $pointerEnabled)
            if !knownMice.isEmpty {
                Picker("Settings for", selection: $selectedMouse) {
                    Text("All mice").tag("")
                    ForEach(knownMice, id: \.id) { mouse in Text(mouse.name).tag(mouse.id) }
                }
                .disabled(!pointerEnabled)
            }
        } footer: {
            if enabled && pointerEnabled {
                Text(miceSummary).foregroundStyle(.secondary)
            }
        }
        .onChange(of: knownMice) { _, mice in
            if !mice.contains(where: { $0.id == selectedMouse }) { selectedMouse = "" }
        }
        if selectedMouse.isEmpty {
            PointerProfileEditor(prefix: "").disabled(!pointerEnabled)
        } else if profileIDs.contains(selectedMouse) {
            PointerProfileEditor(prefix: mousePrefix(selectedMouse)).id(selectedMouse).disabled(!pointerEnabled)
            Section {
                Button("Use the Settings for All Mice") { setOwnProfile(false) }
            }
        } else {
            Section {
                LabeledContent {
                    Button("Use Separate Settings") { setOwnProfile(true) }
                } label: {
                    Text("This mouse uses the settings for all mice.")
                }
            }
            .disabled(!pointerEnabled)
        }
    }

    /// Connected mice first, then mice that kept their own settings while unplugged.
    private var knownMice: [ConnectedMouse] {
        let defaults = UserDefaults.standard
        let away = profileIDs.filter { id in !state.mice.contains { $0.id == id } }.map {
            ConnectedMouse(id: $0, name: defaults.string(forKey: Settings.Key.mouseName($0)) ?? $0)
        }
        return state.mice + away
    }

    private var profileIDs: [String] {
        _ = profilesChanged
        return UserDefaults.standard.stringArray(forKey: Settings.Key.mouseProfiles) ?? []
    }

    /// Gives the selected mouse a copy of the shared settings, or drops its own.
    private func setOwnProfile(_ own: Bool) {
        let defaults = UserDefaults.standard
        var ids = profileIDs.filter { $0 != selectedMouse }
        if own {
            PointerProfile.load(prefix: "").save(prefix: mousePrefix(selectedMouse))
            defaults.set(knownMice.first { $0.id == selectedMouse }?.name, forKey: Settings.Key.mouseName(selectedMouse))
            ids.append(selectedMouse)
        } else {
            PointerProfile.remove(prefix: mousePrefix(selectedMouse))
            defaults.removeObject(forKey: Settings.Key.mouseName(selectedMouse))
        }
        defaults.set(ids, forKey: Settings.Key.mouseProfiles)
        profilesChanged.toggle()
    }

    @ViewBuilder private var wheel: some View {
        Section {
            Toggle("Windows scrolling", isOn: $scrollEnabled)
            Group {
                LabeledContent("Lines to scroll at a time") {
                    NumberField(label: "Lines to scroll at a time", value: $scrollLines, range: 1...100)
                }
                LabeledContent("Characters to scroll horizontally") {
                    NumberField(label: "Characters to scroll horizontally", value: $scrollChars, range: 1...100)
                }
                Toggle("Smooth scrolling", isOn: $smoothScrolling)
                Picker("Scrolling direction", selection: $naturalDirection) {
                    Text("Down motion scrolls down").tag(false)
                    Text("Same as trackpad").tag(true)
                }
                Toggle("Control + wheel zooms", isOn: $controlZoom)
            }
            .disabled(!scrollEnabled)
        } footer: {
            Text("Only the mouse wheel changes. Trackpads and Magic Mouse keep macOS scrolling.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        Section {
            Toggle("Side buttons go back and forward", isOn: $sideButtons)
        } footer: {
            Text("Finder, Safari and other Apple apps go back and forward too. Games keep their own buttons.").foregroundStyle(.secondary)
        }
    }

    // MARK: Helpers

    private var miceSummary: String {
        state.mice.isEmpty
            ? String(localized: "No external mouse connected.")
            : String(localized: "Applies to \(ListFormatter.localizedString(byJoining: state.mice.map(\.name))).")
    }

    /// Waiting for approval in System Settings counts as on, or the switch would flip back and
    /// withdraw the request.
    private static var loginItemIsOn: Bool {
        [.enabled, .requiresApproval].contains(SMAppService.mainApp.status)
    }

    private func setOpenAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        if on {
            try? service.register()
        } else {
            try? service.unregister()
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        openAtLogin = Self.loginItemIsOn
    }
}

/// The Windows pointer settings stored under `prefix`: the shared ones, or one mouse's own.
private struct PointerProfileEditor: View {
    @AppStorage private var speed: Int
    @AppStorage private var precision: Bool
    @AppStorage private var systemScale: Int
    @AppStorage private var screenScale: Int
    @AppStorage private var curve: String

    init(prefix: String) {
        let initial = PointerProfile()
        _speed = AppStorage(wrappedValue: initial.speed, prefix + Settings.Key.pointerSpeed)
        _precision = AppStorage(wrappedValue: initial.precision, prefix + Settings.Key.enhancePointerPrecision)
        _systemScale = AppStorage(wrappedValue: initial.systemScale, prefix + Settings.Key.windowsScale)
        _screenScale = AppStorage(wrappedValue: initial.screenScale, prefix + Settings.Key.windowsScreenScale)
        _curve = AppStorage(wrappedValue: initial.curve.stored, prefix + Settings.Key.pointerCurve)
    }

    var body: some View {
        Section {
            LabeledContent("Pointer speed") {
                HStack {
                    Slider(value: sliderSpeed, in: 1...20, step: 1) {
                        Text("Pointer speed")
                    } minimumValueLabel: {
                        Text("Slow")
                    } maximumValueLabel: {
                        Text("Fast")
                    }
                    .labelsHidden()
                    NumberField(label: "Pointer speed", value: $speed, range: 1...20)
                }
            }
            Toggle("Enhance pointer precision", isOn: $precision)
        }
        if precision {
            // Windows multiplies the precision curve by its system scale (windows-pointer.md §1.9).
            Section {
                LabeledContent("Windows system scale") {
                    NumberField(label: "Windows system scale", value: $systemScale, range: 100...500, step: 25, percent: true)
                }
                LabeledContent("Windows screen scale") {
                    NumberField(label: "Windows screen scale", value: $screenScale, range: 100...500, step: 25, percent: true)
                }
            } header: {
                Text("Display Scale")
            } footer: {
                Text("Windows speeds the pointer up by the scale it signed in with. Enter that scale and the scale of the screen you used, from Windows' Display settings.")
                    .foregroundStyle(.secondary)
            }
            CurveSection(stored: $curve)
        }
    }

    /// Windows stores the speed as an integer 1...20; the slider works in Double.
    private var sliderSpeed: Binding<Double> {
        Binding(get: { Double(speed) }, set: { speed = Int($0.rounded()) })
    }
}

/// A whole number typed or stepped, kept inside `range`.
private struct NumberField: View {
    let label: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    var percent = false

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if percent {
                    TextField(label, value: clamped, format: .percent.grouping(.never))  // "%125" in Turkish
                } else {
                    TextField(label, value: clamped, format: .number.grouping(.never))
                }
            }
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: percent ? 60 : 44)
            Stepper(label, value: clamped, in: range, step: step).labelsHidden()
        }
    }

    private var clamped: Binding<Int> {
        Binding(get: { value }, set: { value = min(max($0, range.lowerBound), range.upperBound) })
    }
}

/// The four points of Windows' SmoothMouseXCurve and SmoothMouseYCurve, as decimals.
private struct CurveSection: View {
    @Binding var stored: String
    @State private var expanded = false

    var body: some View {
        Section {
            DisclosureGroup("Acceleration curve", isExpanded: $expanded) {
                Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("Point").foregroundStyle(.secondary).gridColumnAlignment(.leading)
                        Text("Speed (X)").foregroundStyle(.secondary)
                        Text("Pointer (Y)").foregroundStyle(.secondary)
                    }
                    ForEach(0..<4, id: \.self) { i in
                        GridRow {
                            Text("\(i + 1)").monospacedDigit()
                            field(\.x, i)
                            field(\.y, i)
                        }
                    }
                }
                HStack {
                    Text(curve == .windows ? "Windows default" : "Custom curve").foregroundStyle(.secondary)
                    Spacer()
                    Button("Use Windows Default") { stored = PointerCurve.windows.stored }
                        .disabled(curve == .windows)
                }
            }
        } footer: {
            Text("The values Windows keeps as SmoothMouseXCurve and SmoothMouseYCurve. Each X must be larger than the one before it.")
                .foregroundStyle(.secondary)
        }
    }

    private var curve: PointerCurve { PointerCurve(stored: stored) ?? .windows }

    /// A point's coordinate; a value that would break the curve is not kept.
    private func field(_ axis: KeyPath<PointerCurve, [Double]>, _ i: Int) -> some View {
        let binding = Binding<Double>(
            get: { curve[keyPath: axis][i] },
            set: { value in
                var x = curve.x, y = curve.y
                if axis == \PointerCurve.x { x[i] = value } else { y[i] = value }
                if let next = PointerCurve(x: x, y: y) { stored = next.stored }
            })
        return TextField("", value: binding, format: .number.precision(.fractionLength(0...6)).grouping(.never))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 110)
    }
}

/// Shows the PowerShell command, then reads what it printed.
private struct WindowsImportView: View {
    let close: () -> Void
    @State private var text = ""
    @State private var copied = false

    var body: some View {
        let found = WindowsMouseSettings(parsing: text)
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from Windows").font(.title2.bold())
            Text("1. On the Windows PC, open PowerShell, paste this command and press Enter. It prints your mouse settings and copies them.")
                .fixedSize(horizontal: false, vertical: true)  // wraps; a sheet's Text truncates otherwise
            ScrollView(.horizontal) {
                Text(windowsExportCommand).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .padding(8)
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            Button(copied ? "Copied" : "Copy Command") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(windowsExportCommand, forType: .string)
                copied = true
            }
            Text("2. Bring what it printed to this Mac and paste it here.")
                .fixedSize(horizontal: false, vertical: true)  // wraps; a sheet's Text truncates otherwise
            TextEditor(text: $text)
                .font(.system(.body, design: .monospaced))
                .frame(height: 140)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            if !text.isEmpty {
                Text(found.isEmpty ? String(localized: "No Windows mouse settings found in this text.") : summary(found))
                    .foregroundStyle(found.isEmpty ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Import") { apply(found); close() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(found.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func summary(_ found: WindowsMouseSettings) -> String {
        var parts: [String] = []
        if let speed = found.speed { parts.append(String(localized: "pointer speed \(speed)")) }
        if let precision = found.precision {
            parts.append(precision ? String(localized: "precision on") : String(localized: "precision off"))
        }
        if let curve = found.curve { parts.append(curve == .windows ? String(localized: "default curve") : String(localized: "custom curve")) }
        if let scale = found.systemScale { parts.append(String(localized: "system scale \(scale) %")) }
        if let lines = found.scrollLines { parts.append(String(localized: "\(lines) lines")) }
        if let chars = found.scrollChars { parts.append(String(localized: "\(chars) characters")) }
        return String(localized: "Found: \(ListFormatter.localizedString(byJoining: parts)).")
    }

    private func apply(_ found: WindowsMouseSettings) {
        let defaults = UserDefaults.standard
        if let speed = found.speed { defaults.set(speed, forKey: Settings.Key.pointerSpeed) }
        if let precision = found.precision { defaults.set(precision, forKey: Settings.Key.enhancePointerPrecision) }
        if let curve = found.curve { defaults.set(curve.stored, forKey: Settings.Key.pointerCurve) }
        if let scale = found.systemScale { defaults.set(scale, forKey: Settings.Key.windowsScale) }
        if let lines = found.scrollLines { defaults.set(lines, forKey: Settings.Key.scrollLines) }
        if let chars = found.scrollChars { defaults.set(chars, forKey: Settings.Key.scrollChars) }
    }
}
