// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import SwiftUI

/// Shows the PowerShell command, reads the code it answers with, and shows what will change.
struct WindowsImportView: View {
    let close: () -> Void
    @State var text = ""
    @State private var copied = false
    @State private var refused = false
    @State private var target = ""            // a mouse with its own settings, or "" for the shared ones
    @State private var chosenScreenScale: Int?
    @FocusState private var codeFocused: Bool

    var body: some View {
        let found = self.found
        VStack(alignment: .leading, spacing: 12) {
            Text("Import from Windows").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("1. On your Windows PC, open PowerShell from the Start menu, paste this command and press Enter. You can also copy it there from github.com/anilmetin0/winmouse.")
                .fixedSize(horizontal: false, vertical: true)  // wraps; a sheet's Text truncates otherwise
            HStack {
                Text(windowsExportCommand).font(.system(.caption, design: .monospaced)).lineLimit(1)
                    .accessibilityHidden(true)  // the button next to it copies it
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    .help(windowsExportCommand)
                Button(copied ? "Copied" : "Copy Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(windowsExportCommand, forType: .string)
                    copied = true
                }
            }
            Text("The command only reads your mouse and display settings. It changes nothing and sends nothing.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("2. Type or paste the code it shows:").padding(.top, 6)
            TextField("Code from the Windows PC", text: $text, prompt: Text(verbatim: "WinMouse 10-1-96-3-3-1-0-42"), axis: .vertical)
                .lineLimit(1...4)  // a custom curve makes the code longer
                .labelsHidden()
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($codeFocused)
                .onChange(of: text) { refused = false }
            if refused {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !found.isEmpty {
                preview(found)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Import") { importOrExplain(found) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.isEmpty)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 520)
        .onAppear { codeFocused = true }
    }

    // MARK: What will change

    @ViewBuilder private func preview(_ found: WindowsMouseSettings) -> some View {
        let changes = changes(found)
        let asksScreenScale = found.screenScale != nil && found.precision == true  // only precision uses it
        let owners = ownProfiles
        if !owners.isEmpty {
            Picker("Settings for", selection: $target) {
                Text("All other mice").tag("")
                ForEach(owners, id: \.id) { mouse in Text(mouse.name).tag(mouse.id) }
            }
            .fixedSize()
        }
        if changes.isEmpty {
            Text("WinMouse already has these settings").foregroundStyle(.secondary)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(changes.filter { !asksScreenScale || $0.name != screenScaleName }, id: \.name) { change in
                    GridRow {
                        Text(change.name)
                        HStack(spacing: 6) {
                            Text(change.old).foregroundStyle(.secondary)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary).imageScale(.small)
                            Text(change.new).bold()
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(change.name)
                    .accessibilityValue(String(localized: "\(change.new), was \(change.old)"))
                }
            }
            .monospacedDigit()
        }
        if asksScreenScale, let scale = found.screenScale {
            Picker("Scale of the screen you used on Windows", selection: Binding(get: { scale }, set: { chosenScreenScale = $0 })) {
                ForEach(Set(stride(from: 100, through: 500, by: 25)).union([scale]).sorted(), id: \.self) { percent in
                    Text(percent, format: .percent)
                }
            }
            .fixedSize()
        }
    }

    /// The settings in the text, fitted to this Mac.
    private var found: WindowsMouseSettings {
        var found = WindowsMouseSettings(parsing: text)
        if let scale = found.systemScale {
            // Only the user knows which screen they used. On a PC with one screen it has the system scale.
            let current = PointerProfile.load(prefix: prefix)
            found.screenScale = chosenScreenScale ?? (current.systemScale == scale ? current.screenScale : scale)
        }
        // WinMouse's reversed direction follows macOS Natural scrolling, so it needs that switched on.
        let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
        if found.reversedDirection == true && !natural { found.reversedDirection = nil }
        return found
    }

    private func changes(_ found: WindowsMouseSettings) -> [(name: String, old: String, new: String)] {
        let current = Settings.load(), pointer = PointerProfile.load(prefix: prefix)
        var changes: [(name: String, old: String, new: String)] = []
        func compare<T: Equatable>(_ name: String, _ old: T, _ new: T?, _ describe: (T) -> String) {
            if let new, new != old { changes.append((name, describe(old), describe(new))) }
        }
        let number = { (value: Int) in value.formatted() }
        let percent = { (value: Int) in value.formatted(.percent) }
        let onOff = { (on: Bool) in on ? String(localized: "On") : String(localized: "Off") }
        compare(String(localized: "Pointer speed"), pointer.speed, found.speed, number)
        compare(String(localized: "Enhance pointer precision"), pointer.precision, found.precision, onOff)
        compare(String(localized: "Windows system scale"), pointer.systemScale, found.systemScale, percent)
        compare(screenScaleName, pointer.screenScale, found.screenScale, percent)
        compare(String(localized: "Acceleration curve"), pointer.curve, found.curve) {
            $0 == .windows ? String(localized: "Windows default")
                : $0 == found.curve ? String(localized: "The PC's own curve") : String(localized: "Custom curve")
        }
        compare(String(localized: "Lines to scroll at a time"), current.scrollLines, found.scrollLines, number)
        compare(String(localized: "Characters to scroll horizontally"), current.scrollChars, found.scrollChars, number)
        compare(String(localized: "Smooth scrolling"), current.smoothScrolling, found.smoothScrolling, onOff)
        compare(String(localized: "Scrolling direction"), current.naturalDirection, found.reversedDirection) {
            $0 ? String(localized: "Same as trackpad") : String(localized: "Down motion scrolls down")
        }
        return changes
    }

    private var screenScaleName: String { String(localized: "Windows screen scale") }

    /// Mice that don't follow the shared settings.
    private var ownProfiles: [ConnectedMouse] {
        let defaults = UserDefaults.standard
        return (defaults.stringArray(forKey: Settings.Key.mouseProfiles) ?? []).map {
            ConnectedMouse(id: $0, name: defaults.string(forKey: Settings.Key.mouseName($0)) ?? $0)
        }
    }

    private var prefix: String { target.isEmpty ? "" : mousePrefix(target) }

    // MARK: Import

    private var errorText: String {
        String(localized: "The code is incomplete or has a typo. Compare it with the line on the PC that starts with WinMouse.")
    }

    private func importOrExplain(_ found: WindowsMouseSettings) {
        if found.isEmpty {
            refused = true
            codeFocused = true
            AccessibilityNotification.Announcement(errorText).post()
        } else {
            found.save(prefix: prefix)
            close()
        }
    }
}
