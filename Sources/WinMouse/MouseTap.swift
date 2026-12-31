// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import OSLog
import QuartzCore

/// The one event tap: Chrome/Edge-on-Windows wheel scrolling (docs/research/windows-scroll.md §8),
/// Control + wheel zoom, and side buttons that go back and forward in apps that ignore them
/// (docs/research/windows-buttons.md). It sees wheel events and other-button presses and releases
/// only; trackpads, Magic Mouse and mice whose driver already scrolls smoothly pass untouched.
///
/// Threads: `apply`, `stop` and the notification handlers run on the main thread, which owns `loop`,
/// `ended` and `onPermissionLost`. Everything else belongs to the engine thread. Main writes that
/// state only while no engine thread exists (`stop` waits for it to end) and otherwise hands values
/// over with `onEngine`.
final class MouseTap: NSObject, @unchecked Sendable {
    var onPermissionLost: (@MainActor () -> Void)?
    var onInputIdle: (@MainActor () -> Void)?
    var onReplaced: (@MainActor () -> Void)?
    private let updateLock = NSLock()
    private var updateIdle = true

    @MainActor var canRestartForUpdate: Bool {
        guard loop != nil else { return true }
        updateLock.lock()
        defer { updateLock.unlock() }
        return updateIdle
    }

    private func setUpdateIdle(_ idle: Bool) {
        updateLock.lock()
        let becameIdle = idle && !updateIdle
        updateIdle = idle
        updateLock.unlock()
        if becameIdle { DispatchQueue.main.async { self.onInputIdle?() } }
    }

    private var loop: CFRunLoop?          // main: the engine thread's run loop while the tap runs
    private var ended: DispatchSemaphore? // main: signalled when that thread has finished

    // Engine thread from here on.
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var health: Timer?
    private var links: [ScreenLink] = []  // one per screen, all paused but `link`
    private var link: CADisplayLink?      // the screen the latest animation started on
    private var settings = Settings()
    private var front = FrontApp(nil)
    private var overPID: pid_t?    // whose window the last notch was over
    private var overApp: String?   // its bundle ID; the active app's when the window is unknown
    private var vertical = WheelAxis(), horizontal = WheelAxis()
    private var flags: CGEventFlags = []  // modifiers of the latest notch, for the frames it drives
    private var lastFrame = 0.0           // resume time until the first frame, then targetTimestamp
    private var sequence = WheelSequence()
    private var scrollLocation = CGPoint.zero
    private var scrollPID: pid_t?
    private var scrollWindow: UInt32?
    private var groupedScroll = false
    private var held: [Int64: (keys: KeyStroke, pid: pid_t?)] = [:]
    private var zoomKeys = ZoomKeys()
    private var zoomTaken = false         // macOS zoom already uses Control + wheel
    private var failedChecks = 0          // permission checks failed in a row
    private let executable = executableID()
    /// One source for every shortcut we post, so the events carry the HID state and keyboard type
    /// Wine and CrossOver track keys by, without a new source per event (LinearMouse #1370, #1505).
    private let keySource = CGEventSource(stateID: .hidSystemState)

    override init() {
        super.init()
        let workspace = NSWorkspace.shared.notificationCenter
        _ = workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [self] note in
            guard loop != nil else { return }
            let app = FrontApp(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            onEngine { self.cancelScroll(); self.front = app }
        }
        _ = workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [self] _ in
            replaceLink()
        }
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [self] _ in
            replaceLink()
        }
        // Posted when the keyboard layout changes (kTISNotifySelectedKeyboardInputSourceChanged).
        _ = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged"), object: nil, queue: .main) { [self] _ in
            guard loop != nil else { return }
            let keys = MainActor.assumeIsolated { ZoomKeys.forCurrentLayout() }
            onEngine { self.zoomKeys = keys }
        }
    }

    /// Main thread. Starts, updates or stops the tap; false when it is wanted but can't run.
    @MainActor @discardableResult func apply(_ settings: Settings) -> Bool {
        guard settings.needsTap else {
            stop()
            return false
        }
        guard loop == nil else {
            let taken = settings.controlZoom && accessibilityZoomUsesControlWheel()
            onEngine {
                if self.settings != settings { self.cancelScroll() }
                self.settings = settings; self.zoomTaken = taken
            }
            return true
        }
        return start(settings)
    }

    func stop() {
        guard let ended else { return }
        onEngine { self.shutDown() }
        loop = nil
        ended.wait()  // so the next `start` never shares state with a thread that is still ending
        self.ended = nil
    }

    @MainActor private func start(_ settings: Settings) -> Bool {
        let mask = [CGEventType.scrollWheel, .otherMouseDown, .otherMouseUp]
            .reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        zoomKeys = .forCurrentLayout()  // takes a few ms, and from tapCreate on the wheel waits for us
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            // @Sendable: a closure made in a @MainActor method belongs to the main actor, and Swift stops the
            // app when WindowServer then calls it on the engine thread.
            callback: { @Sendable _, type, event, engine in
                autoreleasepool { Unmanaged<MouseTap>.fromOpaque(engine!).takeUnretainedValue().handle(type, event) }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        guard !isLimitedToChosenApps() else {
            CFMachPortInvalidate(tap)
            return false
        }
        self.tap = tap
        failedChecks = 0
        self.settings = settings
        front = FrontApp(NSWorkspace.shared.frontmostApplication)
        vertical = WheelAxis()  // forget what a stopped animation never posted
        horizontal = WheelAxis()
        sequence = WheelSequence()
        lastFrame = 0
        held = [:]
        setUpdateIdle(true)
        zoomTaken = settings.controlZoom && accessibilityZoomUsesControlWheel()
        let started = DispatchSemaphore(value: 0), ended = DispatchSemaphore(value: 0)
        let thread = Thread { self.run(started, ended) }
        thread.name = "WinMouse tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        started.wait()
        self.ended = ended
        replaceLink()
        return true
    }

    /// The engine thread: the tap and the health check on its own run loop until `shutDown`.
    private func run(_ started: DispatchSemaphore, _ ended: DispatchSemaphore) {
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        let health = Timer(timeInterval: 5, repeats: true) { _ in autoreleasepool { self.checkHealth() } }
        health.tolerance = 1  // lets macOS join this wake-up with others
        RunLoop.current.add(health, forMode: .common)
        self.health = health
        loop = CFRunLoopGetCurrent()  // main reads it once `started` fires
        started.signal()
        CFRunLoopRun()
        ended.signal()
    }

    /// Main thread: runs `work` on the engine thread, if it is running.
    private func onEngine(_ work: @escaping @Sendable () -> Void) {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(loop)
    }

    /// Engine thread, every 5 s: re-enables a tap macOS switched off without an event (macos-hid.md
    /// §6), and removes the tap when Accessibility is revoked, because a tap left running without it
    /// froze all input in Mos (existing-apps.md §3.4). Two failed checks in a row, so one slow answer
    /// from WindowServer doesn't switch the wheel off (Mos #1100).
    private func checkHealth() {
        guard let tap else { return }
        // macOS can refuse everything the tap returns once another build is in the app's place, which
        // blocks all input for minutes (Scroll Reverser #220). A missing file is only an app that moved.
        if let now = executableID(), now != executable {
            shutDown()
            DispatchQueue.main.async {
                self.stop()
                self.onReplaced?()
            }
            return
        }
        failedChecks = canFilterInput() ? 0 : failedChecks + 1
        if failedChecks >= 2 {
            failedChecks = 0
            shutDown()
            DispatchQueue.main.async {
                self.stop()
                self.onPermissionLost?()
            }
        } else if failedChecks == 0 {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            // macOS Zoom has no change notification; its setting matters only while we zoom.
            if settings.controlZoom { zoomTaken = accessibilityZoomUsesControlWheel() }
        }
    }

    /// Engine thread: removes the tap and the frame driver, then ends the thread.
    private func shutDown() {
        cancelScroll()
        if let tap {
            // Disabled is not enough: WindowServer keeps a valid tap, which slowed all input in Mos
            // (#970, existing-apps.md §2.4).
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes) }
        for screen in links { screen.link.invalidate() }
        health?.invalidate()
        tap = nil
        source = nil
        links = []
        link = nil
        health = nil
        CFRunLoopStop(CFRunLoopGetCurrent())
    }

    /// Main thread: new display links from AppKit, which the engine thread adds to its own run loop.
    /// One per screen, so a 60 Hz monitor next to a 120 Hz MacBook gets its own pace. Replaced after
    /// screen changes and wake, when the old ones can be tied to a display that is gone or to a stale
    /// refresh rate (Mos #958, existing-apps.md §3.2).
    private func replaceLink() {
        guard loop != nil else { return }
        let links = NSScreen.screens.compactMap { screen -> ScreenLink? in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            return ScreenLink(bounds: CGDisplayBounds(id), link: screen.displayLink(target: self, selector: #selector(frame)))
        }
        onEngine { self.use(links) }
    }

    /// Engine thread.
    private func use(_ newLinks: [ScreenLink]) {
        for screen in links { screen.link.invalidate() }
        links = newLinks
        link = screenLink(at: scrollLocation)
        lastFrame = max(lastFrame, CACurrentMediaTime())
        let finished = link == nil || idle(at: lastFrame)
        if finished {
            post(at: .infinity)  // no remaining frame to deliver the tail
            setUpdateIdle(held.isEmpty)
        }
        for screen in links {
            screen.link.isPaused = finished || screen.link !== link
            screen.link.add(to: .current, forMode: .common)
        }
    }

    /// Engine thread: the link of the screen at a global point, or the first one between screens.
    private func screenLink(at point: CGPoint) -> CADisplayLink? {
        (links.first { $0.bounds.contains(point) } ?? links.first)?.link
    }

    /// Engine thread, inside the tap: stays short, because macOS disables a tap that answers slowly.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            cancelScroll()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            held = [:]  // releases may have gone by unseen
            setUpdateIdle(true)
            return Unmanaged.passUnretained(event)
        case .scrollWheel:
            return wheel(event) ? nil : Unmanaged.passUnretained(event)
        case .otherMouseDown, .otherMouseUp:
            return button(event, down: type == .otherMouseDown) ? nil : Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: Wheel

    /// Engine thread: true when the event was taken over and must not reach the app.
    private func wheel(_ event: CGEvent) -> Bool {
        guard settings.scrollEnabled, isDeviceNotch(event) else {
            if link?.isPaused == false { cancelScroll() }
            return false
        }
        let up = notches(event, .scrollWheelEventDeltaAxis1)
        let left = notches(event, .scrollWheelEventDeltaAxis2)
        // Debug level: costs nothing unless someone streams it (`log stream --level debug ...`).
        log.debug("""
            wheel lines \(event.getIntegerValueField(.scrollWheelEventDeltaAxis1)) \
            raw \(event.getDoubleValueField(rawDeltaAxis1)) \
            inverted \(isInvertedFromDevice(event)) sender \(event.getIntegerValueField(senderField)) -> notches \(up), \(left)
            """)
        guard up != 0 || left != 0 else { return false }
        let inverted = isInvertedFromDevice(event)
        let reverse = !settings.naturalDirection && inverted
        let flags = event.flags

        // A game has the pointer to itself; for anything else the window under the pointer decides.
        let under = windowUnder(event.location)
        if under?.pid != overPID || under == nil {
            overPID = under?.pid
            overApp = under.flatMap { NSRunningApplication(processIdentifier: $0.pid) }?.bundleIdentifier
                ?? (under == nil ? front.bundleID : nil)
        }
        if front.isGame || showsAnotherComputer(overApp) {
            cancelScroll()
            // Games keep macOS behaviour apart from the direction: smoothed pixel events break
            // weapon and hotbar wheels (existing-apps.md §3.3). A Windows PC in a window scrolls
            // and zooms by itself (scroll-compatibility.md, "Virtual machines and remote desktops").
            if reverse { reverseDirection(event) }
            return false
        }
        if settings.controlZoom, up != 0, isControlOnly(flags), !zoomTaken, front.bundleID != nil {
            cancelScroll()
            guard under == nil || front.pid == nil || under?.pid == front.pid else {
                if reverse { reverseDirection(event) }
                return false
            }
            // Ctrl + wheel away from the user zooms in (windows-scroll.md §1), one step per notch.
            postKeys((inverted ? -up : up) > 0 ? zoomKeys.zoomIn : zoomKeys.zoomOut)
            return true
        }
        if !flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate]) {
            cancelScroll()
            if reverse { reverseDirection(event) }
            return false
        }

        let lines = notchDistance(settings.scrollLines)
        var dy = up * lines, dx = left * notchDistance(settings.scrollChars)
        if flags.contains(.maskShift) && (up == 0 || left == 0) {
            // Chrome scrolls Shift + wheel sideways by the vertical distance (windows-scroll.md §5).
            // A notch macOS has already moved to x gets the lines distance as well.
            dx = (up + left) * lines
            dy = 0
        }
        if reverse {
            dx = -dx
            dy = -dy
        }
        let outputFlags = flags.subtracting(.maskShift)
        let time = CACurrentMediaTime()
        let now = max(time, lastFrame)
        if self.flags != outputFlags || scrollPID != under?.pid || scrollWindow != under?.id { cancelScroll() }
        if idle(at: now) {
            post(at: now)
            scrollWindow = under?.id
            scrollLocation = event.location
            scrollPID = under?.pid
            let screen = screenLink(at: event.location)
            if link !== screen {
                link?.isPaused = true
                link = screen
            }
            groupedScroll = groupsWheelFrames(in: overApp)
        }
        self.flags = outputFlags  // so no app turns our events sideways again

        if settings.smoothScrolling, animatesWheelNotches(in: overApp), let notch = chromiumNotch(dy: dy, dx: dx) {
            deliver(notch)
            return true
        }
        if settings.smoothScrolling, let link {
            // Start the stall clock on resume, even if the link never sends its first frame.
            if link.isPaused {
                lastFrame = now
            } else if time - lastFrame > 0.25 {
                lastFrame = now
                DispatchQueue.main.async { self.replaceLink() }
            }
            if dy != 0 { vertical.animation.notch(at: now, distance: dy) }
            if dx != 0 { horizontal.animation.notch(at: now, distance: dx) }
            link.isPaused = false
            setUpdateIdle(false)
        } else {
            if dy != 0 { vertical.animation.jump(at: now, distance: dy) }
            if dx != 0 { horizontal.animation.jump(at: now, distance: dx) }
            post(at: now)
        }
        return true
    }

    /// Engine thread, once per display frame while an animation runs.
    @objc private func frame(_ link: CADisplayLink) {
        lastFrame = link.targetTimestamp
        post(at: lastFrame)
        link.isPaused = idle(at: lastFrame)
        setUpdateIdle(link.isPaused && held.isEmpty)
    }

    /// Engine thread: posts how far the animations moved since the last post, in whole points.
    /// Browser frames share one phase sequence. No momentum or companion gesture events.
    private func post(at t: Double) {
        let dy = vertical.step(at: t), dx = horizontal.step(at: t)
        if let event = sequence.event(dy: dy, dx: dx, grouped: groupedScroll && settings.smoothScrolling) {
            deliver(event)
        }
        if idle(at: t), let end = sequence.end() { deliver(end) }
    }

    private func deliver(_ event: CGEvent) {
        event.flags = flags
        event.location = scrollLocation
        // New pixel events have no window annotation. Posting straight to a PID bypasses
        // WindowServer's routing and can silently drop scrolling in a fresh app/window (#3).
        // The frozen notch location keeps the tail in place while the session annotates it.
        event.post(tap: .cgSessionEventTap)
    }

    /// Don't let a setting change, another app or native trackpad input inherit a wheel tail.
    private func cancelScroll() {
        if let end = sequence.end(cancelled: true) { deliver(end) }
        vertical = WheelAxis()
        horizontal = WheelAxis()
        link?.isPaused = true
        setUpdateIdle(held.isEmpty)
    }

    private func idle(at t: Double) -> Bool {
        vertical.animation.isFinished(at: t) && horizontal.animation.isFinished(at: t)
    }

    // MARK: Buttons

    /// Engine thread: true when the event was taken over. Windows navigates on release
    /// (windows-buttons.md §1.1), so the press is held back and the shortcut goes out with the
    /// release, whatever the settings say by then, so no app sees half a click.
    private func button(_ event: CGEvent, down: Bool) -> Bool {
        let number = event.getIntegerValueField(.mouseEventButtonNumber)
        guard let side = SideButton(number) else { return false }
        guard down else {
            guard let press = held.removeValue(forKey: number) else {
                setUpdateIdle(idle(at: CACurrentMediaTime()) && held.isEmpty)
                return false
            }
            if press.pid == front.pid { postKeys(press.keys) }
            setUpdateIdle(idle(at: CACurrentMediaTime()) && held.isEmpty)
            return true
        }
        held[number] = nil  // a release the tap missed must not fire later
        guard settings.sideButtons, !front.isGame, !showsAnotherComputer(front.bundleID),
              event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift]),
              let keys = navigationKeys(side, app: front.bundleID),
              // The shortcut goes to the active app; over another app's window the button stays a
              // button, which Windows would send to that window (windows-buttons.md §7 item 2).
              isOverFrontApp(event)
        else {
            setUpdateIdle(idle(at: CACurrentMediaTime()) && held.isEmpty)
            return false
        }
        held[number] = (keys, front.pid)
        setUpdateIdle(false)
        return true
    }

    /// Engine thread: whether the window under the pointer belongs to the active app. Unknown
    /// windows count as yes, so the menu bar and desktop behave like the app itself.
    private func isOverFrontApp(_ event: CGEvent) -> Bool {
        guard let owner = windowUnder(event.location)?.pid, let front = front.pid else { return true }
        return owner == front
    }

    /// Engine thread: a key press and release with exactly `keys.flags` held, so the user's own
    /// modifiers can't turn it into another shortcut.
    private func postKeys(_ keys: KeyStroke) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: keySource, virtualKey: keys.code, keyDown: down) else { return }
            event.flags = keys.flags
            event.post(tap: .cgSessionEventTap)
        }
    }
}

/// Whether macOS lets this process filter input, which needs Accessibility. AXIsProcessTrusted
/// answers from a cache that can keep an old answer either way after the switch changes (Mos
/// d99705b, LinearMouse #1442), so this creates a tap, which fails without the permission. It
/// is never scheduled on a run loop, so it never sees input.
func canFilterInput() -> Bool {
    guard !isLimitedToChosenApps() else { return false }
    guard let probe = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .tailAppendEventTap, options: .defaultTap,
        eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
        callback: { _, _, event, _ in Unmanaged.passUnretained(event) }, userInfo: nil)
    else { return false }
    CFMachPortInvalidate(probe)
    return true
}

/// macOS 27.3 lets the user allow only chosen apps. A tap needs the whole Mac, and with the narrow
/// grant it can be created and stay silent (macos-permissions.md §1). Both answers come from the
/// same call, so a cached "not trusted" leaves the decision to the trial tap.
private func isLimitedToChosenApps() -> Bool {
    guard #available(macOS 27.3, *) else { return false }
    let everything = [kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary
    return AXIsProcessTrusted() && !AXIsProcessTrustedWithOptions(everything)
}

/// A display link and its screen's place in global coordinates, as CGEvent locations use them.
private struct ScreenLink: @unchecked Sendable {
    let bounds: CGRect
    let link: CADisplayLink
}

/// Device and inode of the app's executable on disk; nil when it isn't there.
private func executableID() -> [UInt64]? {
    var info = stat()
    guard let path = Bundle.main.executablePath, stat(path, &info) == 0 else { return nil }
    return [UInt64(UInt32(bitPattern: info.st_dev)), info.st_ino]
}

/// What the tap needs to know about the active app, read on the main thread.
private struct FrontApp {
    let bundleID: String?
    let pid: pid_t?
    let isGame: Bool  // by its Info.plist

    init(_ app: NSRunningApplication?) {
        bundleID = app?.bundleIdentifier
        pid = app?.processIdentifier
        let category = app?.bundleURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") } as? String
        isGame = category?.contains("games") ?? false
    }
}

private func isControlOnly(_ flags: CGEventFlags) -> Bool {
    flags.contains(.maskControl) && flags.isDisjoint(with: [.maskCommand, .maskAlternate, .maskShift])
}

private let log = Logger(subsystem: "io.github.anilmetin0.winmouse", category: "tap")
