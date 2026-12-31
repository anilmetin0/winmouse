// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import SwiftUI

/// Daily event-driven checks and verified automatic installs, with a manual fallback.
@MainActor
final class Updater: ObservableObject {
    enum Phase: Equatable {
        case checking, current, available(UpdateManifest), downloading, installing, cancelling, failed(String)
    }
    @Published private(set) var phase: Phase = .current
    private var task: Task<Void, Never>?
    private var automaticOperation = false
    private var previousAutomatic = UserDefaults.standard.object(forKey: Settings.Key.automaticUpdates) as? Bool ?? true
    private var ready: (work: URL, release: UpdateManifest, brew: URL?, automatic: Bool)?
    var canRestartAutomatically: (@MainActor () -> Bool)?
    private let lastCheckKey = "lastUpdateCheck", attemptedKey = "automaticUpdateAttempt"
    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    var installing: Bool { phase == .installing }
    var busy: Bool { phase == .checking || phase == .downloading || phase == .installing || phase == .cancelling }
    var usesHomebrew: Bool { UpdateFiles.homebrew(for: Bundle.main.bundleURL) != nil }
    var hasPreparedUpdate: Bool { ready != nil }
    private var automaticEnabled: Bool {
        UserDefaults.standard.object(forKey: Settings.Key.automaticUpdates) as? Bool ?? true
    }

    func checkIfDue() {
        installAutomaticallyIfReady()
        guard automaticEnabled, !busy, ready == nil,
              updateCheckIsDue(last: UserDefaults.standard.object(forKey: lastCheckKey) as? Date) else { return }
        check(automatic: true)
    }

    func preferencesChanged() {
        let enabled = automaticEnabled
        guard enabled != previousAutomatic else { return }
        previousAutomatic = enabled
        if enabled { if !busy { check(automatic: true) } }
        else {
            if automaticOperation { cancel() }
            if ready?.automatic == true { discardPrepared() }
        }
    }

    func installAutomaticallyIfReady() {
        guard let ready, ready.automatic, automaticEnabled, !busy,
              canRestartAutomatically?() == true else { return }
        handOff(ready)
    }

    func discardPrepared() {
        if let ready { try? FileManager.default.removeItem(at: ready.work) }
        ready = nil
    }

    func cancelAndWait() async {
        let pending = task
        cancel()
        await pending?.value
        task = nil
    }

    func check(automatic: Bool = false) {
        guard !busy else { return }
        automaticOperation = automatic
        phase = .checking
        task = Task {
            var automaticRelease: UpdateManifest?
            defer {
                finishTask()
                if let release = automaticRelease, !Task.isCancelled, automaticEnabled {
                    install(release, automatic: true)
                }
            }
            do {
                let endpoint = URL(string: "https://github.com/anilmetin0/winmouse/releases/latest/download/update.json")!
                var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData)
                request.setValue("WinMouse/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 64 * 1024 else { throw UpdateFailure.download }
                let release = try JSONDecoder().decode(UpdateManifest.self, from: data)
                try release.validate()
                guard let installed = ReleaseVersion(Self.currentVersion), let latest = ReleaseVersion(release.version)
                else { throw UpdateFailure.invalidRelease }
                // Only an answer counts as today's check: offline at launch, or the moment between
                // a release and its update.json, is asked again at the next launch, wake or menu.
                UserDefaults.standard.set(Date(), forKey: lastCheckKey)
                phase = latest > installed ? .available(release) : .current
                if automatic, latest > installed,
                   UserDefaults.standard.string(forKey: attemptedKey) != release.version {
                    automaticRelease = release
                }
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
            }
        }
    }

    func cancel() {
        guard !installing else { return }
        if let task {
            phase = .cancelling
            task.cancel()
        } else if case .available = phase {
            // Closing the window keeps "Update to WinMouse X" in the menu.
        } else {
            phase = .current
        }
        discardPrepared()
    }

    private func finishTask() {
        if phase == .cancelling { phase = .current }
        task = nil
        automaticOperation = false
    }

    func install(_ release: UpdateManifest, automatic: Bool = false) {
        guard case .available = phase else { return }
        if let ready, ready.release == release {
            handOff(ready)
            return
        }
        automaticOperation = automatic
        phase = .downloading
        task = Task {
            defer { finishTask() }
            var prepared: URL?
            var handedOff = false
            defer { if !handedOff, let prepared { try? FileManager.default.removeItem(at: prepared) } }
            do {
                try release.validate()
                let destination = Bundle.main.bundleURL
                let brew = UpdateFiles.homebrew(for: destination)
                if let brew {
                    // Refresh and fetch while WinMouse is still running; only the final upgrade
                    // needs the input engine to stop. Homebrew verifies its pinned checksum.
                    let fetching = Task.detached {
                        try UpdateFiles.runHomebrew(brew, ["update", "--quiet"])
                        try Task.checkCancellation()
                        try UpdateFiles.runHomebrew(brew, ["fetch", "--cask", "winmouse"])
                    }
                    _ = try await withTaskCancellationHandler(operation: { try await fetching.value },
                                                               onCancel: { fetching.cancel() })
                    try Task.checkCancellation()
                    let staging = FileManager.default.temporaryDirectory.appendingPathComponent(".WinMouse-update-\(UUID().uuidString)")
                    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                    prepared = staging
                    try Self.copyHelper(to: staging)
                } else {
                    let (image, response) = try await URLSession.shared.download(from: release.url)
                    defer { try? FileManager.default.removeItem(at: image) }
                    try Task.checkCancellation()
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateFailure.download }
                    let preparation = Task.detached { try Self.prepare(image: image, release: release, target: destination) }
                    prepared = try await withTaskCancellationHandler(operation: { try await preparation.value },
                                                                     onCancel: { preparation.cancel() })
                }
                try Task.checkCancellation()
                guard let prepared else { throw UpdateFailure.helper }
                self.ready = (prepared, release, brew, automatic)
                handedOff = true
                phase = .available(release)
                if automatic { installAutomaticallyIfReady() }
                else if let ready { handOff(ready) }
            } catch {
                if !Task.isCancelled { phase = .failed(error.localizedDescription) }
            }
        }
    }

    private func handOff(_ prepared: (work: URL, release: UpdateManifest, brew: URL?, automatic: Bool)) {
        let helper = Process()
        helper.executableURL = prepared.work.appendingPathComponent("WinMouseUpdater")
        helper.arguments = [String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path,
                            prepared.work.path, prepared.release.version, prepared.brew?.path ?? ""]
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        do { try helper.run() }
        catch {
            discardPrepared()
            phase = .failed(error.localizedDescription)
            return
        }
        if prepared.automatic { UserDefaults.standard.set(prepared.release.version, forKey: attemptedKey) }
        ready = nil
        phase = .installing
        NSApp.terminate(nil)  // normal shutdown restores HID and stops the tap
    }

    private nonisolated static func prepare(image: URL, release: UpdateManifest, target: URL) throws -> URL {
        let fm = FileManager.default
        guard target.pathExtension == "app", !target.path.hasPrefix("/Volumes/"),
              fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else { throw UpdateFailure.readOnly }
        try UpdateFiles.verifyApp(target)
        try UpdateFiles.verifyImage(image, manifest: release)
        try Task.checkCancellation()
        let staging = target.deletingLastPathComponent().appendingPathComponent(".WinMouse-update-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var succeeded = false
        defer { if !succeeded { try? fm.removeItem(at: staging) } }
        let mount = staging.appendingPathComponent("mount")
        try fm.createDirectory(at: mount, withIntermediateDirectories: false)
        try UpdateFiles.run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path], failure: .mount)
        defer { _ = try? UpdateFiles.run("/usr/bin/hdiutil", ["detach", mount.path], failure: .mount) }
        let source = mount.appendingPathComponent("WinMouse.app")
        try UpdateFiles.verifyApp(source, version: release.version)
        try Task.checkCancellation()
        let candidate = staging.appendingPathComponent("WinMouse.app")
        try UpdateFiles.run("/usr/bin/ditto", [source.path, candidate.path], failure: .copy)
        try UpdateFiles.verifyApp(candidate, version: release.version)
        try copyHelper(to: staging)
        try Task.checkCancellation()
        succeeded = true
        return staging
    }

    private nonisolated static func copyHelper(to staging: URL) throws {
        let fm = FileManager.default
        guard let executable = Bundle.main.executableURL else { throw UpdateFailure.helper }
        let helper = executable.deletingLastPathComponent().appendingPathComponent("WinMouseUpdater")
        try fm.copyItem(at: helper, to: staging.appendingPathComponent("WinMouseUpdater"))
        for language in ["en", "tr"] {
            if let resources = Bundle.main.url(forResource: language, withExtension: "lproj") {
                try fm.copyItem(at: resources, to: staging.appendingPathComponent("\(language).lproj"))
            }
        }
    }
}

struct UpdateView: View {
    @ObservedObject var updater: Updater
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    .accessibilityHidden(true)
                Text("WinMouse Updates").font(.title2.bold())
            }
            switch updater.phase {
            case .checking:
                ProgressView("Checking for updates…")
                Button("Cancel", action: close)
            case .current:
                Text("WinMouse \(Updater.currentVersion) is up to date")
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            case .available(let release):
                Text("WinMouse \(release.version) is available").font(.headline)
                Text("Installed version: \(Updater.currentVersion)").foregroundStyle(.secondary)
                Link("Release Notes", destination: release.releaseNotes)
                if updater.usesHomebrew {
                    Text("Homebrew will update this copy and restart WinMouse. You may have to give WinMouse its permission again.")
                } else {
                    Text("WinMouse will download the update, verify it, and restart. You may have to give WinMouse its permission again.")
                }
                HStack {
                    Button("Later", action: close)
                    Button("Install and Relaunch") { updater.install(release) }.keyboardShortcut(.defaultAction)
                }
            case .downloading:
                ProgressView("Downloading and verifying the update…")
                Button("Cancel", action: close)
            case .installing:
                ProgressView("Installing the update…")
            case .cancelling:
                ProgressView("Cancelling the update…")
            case .failed(let message):
                Text("Could not update WinMouse").font(.headline)
                Text(message).textSelection(.enabled)
                HStack {
                    Button("Close", action: close)
                    Button("Try Again") { updater.check() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 420, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
