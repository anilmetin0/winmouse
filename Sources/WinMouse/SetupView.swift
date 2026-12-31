// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import SwiftUI

/// The first launch, and any later launch without the permission: what already works, how to allow
/// the rest, and the two things most people set once.
struct SetupView: View {
    @ObservedObject var state: AppState
    let firstLaunch: Bool
    let openAccessibilitySettings: () -> Void
    let close: () -> Void
    @State private var importing = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 88, height: 88).accessibilityHidden(true)
                Text(firstLaunch ? "Welcome to WinMouse" : "WinMouse Needs Its Permission").font(.title.bold())
                Text(state.mice.isEmpty ? "Connect a mouse and the pointer moves as it does on Windows." : "Your pointer already moves as it does on Windows.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            Form {
                Section("Wheel and Side Buttons") {
                    if state.needsAccessibility {
                        ForEach(Array(permissionSteps.enumerated()), id: \.offset) { index, step in
                            Label { Text(step) } icon: { Image(systemName: "\(index + 1).circle.fill").foregroundStyle(.white, .tint) }
                        }
                        HStack {
                            Spacer()
                            Button("Open System Settings…", action: openAccessibilitySettings).keyboardShortcut(.defaultAction)
                        }
                    } else {
                        Label { Text("Ready to use") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                }
                if firstLaunch {
                    Section {
                        LabeledContent("Settings from your Windows PC") {
                            Button("Import from Windows…") { importing = true }
                        }
                        LoginToggle()
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Label("WinMouse stays in the menu bar", systemImage: "computermouse").foregroundStyle(.secondary)
                Spacer()
                if state.needsAccessibility {
                    Button("Later", action: close)
                } else {
                    Button("Done", action: close).keyboardShortcut(.defaultAction)
                }
            }
            .padding([.bottom, .horizontal], 20)
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $importing) { WindowsImportView(close: { importing = false }) }
    }
}

/// How to give the permission on this macOS (macos-permissions.md §1-§2).
private var permissionSteps: [String] {
    if #available(macOS 27.3, *) {
        return [String(localized: "Open System & App Protection Override and click +"),
                String(localized: "Choose WinMouse, then Override System Protections, not Choose Apps"),
                String(localized: "Confirm the warnings")]
    }
    return [String(localized: "Open \(permissionSection)"), String(localized: "Turn on WinMouse")]
}
