// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import CoreGraphics
import Darwin

// Reading and rewriting CoreGraphics wheel events. Free functions, so the self-test can check the
// private fields against AppKit.

/// CGEvent field 137, which NSEvent.isDirectionInvertedFromDevice reads (macos-hid.md §5.3).
let directionInverted = CGEventField(rawValue: 137)!

/// Undocumented CGEvent field 87: registry ID of the HID service that sent the event, 0 for posted
/// events (macos-hid.md §5.1, §5.4).
let senderField = CGEventField(rawValue: 87)!

/// kCGScrollWheelEventRawDeltaAxis1 (field 178), the wheel delta before acceleration. Spelled by
/// number because older SDKs may not name it (macos-hid.md §5.1, availability unverified).
let rawDeltaAxis1 = CGEventField(rawValue: 178)!

/// Whether a wheel event is a classic notch from a device: trackpads, Magic Mouse and smooth-scrolling
/// mouse drivers send pixels or phases, and remappers and automation post events without a sender.
func isDeviceNotch(_ event: CGEvent) -> Bool {
    event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0
        && event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0
        && event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
        && event.getIntegerValueField(senderField) != 0
}

/// Signed notches on one axis of a discrete wheel event, in the direction macOS delivered it.
/// ponytail: DeltaAxis is already accelerated (macos-hid.md §1.1), so only its sign counts: one
/// notch per event. SDK 27's pre-acceleration RawDeltaAxis fields (§5.1) could count the two
/// notches a fast wheel packs into one report, but their units are unverified until a real wheel
/// is logged (the debug log prints them), and a wrong unit would multiply every notch.
func notches(_ event: CGEvent, _ delta: CGEventField) -> Double {
    Double(event.getIntegerValueField(delta).signum())
}

/// Whether Natural scrolling has already negated this event's deltas. Reading field 137 directly
/// keeps NSEvent out of the tap; the self-test fails if a macOS update moves it.
func isInvertedFromDevice(_ event: CGEvent) -> Bool {
    event.getIntegerValueField(directionInverted) != 0
}

/// Negates both axes of an event in place and clears its inverted mark. Writing DeltaAxis makes
/// macOS recompute PointDeltaAxis at 8 pt per line, so the point field goes last (macos-hid.md
/// §5.2, existing-apps.md §2.6).
func reverseDirection(_ event: CGEvent) {
    func negate(_ lines: CGEventField, _ fixed: CGEventField, _ points: CGEventField) {
        let l = event.getIntegerValueField(lines), f = event.getDoubleValueField(fixed)
        let p = event.getIntegerValueField(points)
        event.setIntegerValueField(lines, value: -l)
        event.setDoubleValueField(fixed, value: -f)
        event.setIntegerValueField(points, value: -p)
    }
    negate(.scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1)
    negate(.scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2)
    event.setIntegerValueField(directionInverted, value: 0)
}

/// One axis of the wheel animation and the whole points posted so far, so the sub-point rest
/// carries over from frame to frame.
struct WheelAxis {
    var animation = WheelAnimation()
    var posted = 0.0

    mutating func step(at t: Double) -> Int32 {
        let step = (animation.position(at: t) - posted).rounded()
        posted += step
        return Int32(max(min(step, 1e6), -1e6))  // a frame never moves this far; just no trap
    }
}

/// Virtual machines and remote desktops, by bundle ID prefix (scroll-compatibility.md, "Virtual
/// machines and remote desktops"). The computer inside turns notches into lines and Control + wheel
/// into zoom on its own; Command-= would reach a Windows PC as Windows-=, which opens Magnifier.
private let otherComputers = [
    "com.parallels.desktop", "com.parallels.vm", "com.parallels.winapp.", "com.vmware.", "com.utmapp.UTM",
    "org.virtualbox.app.VirtualBoxVM", "com.microsoft.rdc", "com.citrix.receiver.icaviewer",
    "com.citrix.XenAppViewer", "com.omnissa.horizon.client.mac", "com.teamviewer.TeamViewer",
    "com.philandro.anydesk", "com.carriez.rustdesk", "com.realvnc.vncviewer",
]

func showsAnotherComputer(_ bundleID: String?) -> Bool {
    guard let bundleID else { return false }
    return otherComputers.contains { bundleID.hasPrefix($0) }
}

/// The window that takes the mouse at a global point, and its app. Wheel and button events carry no
/// window yet where the tap sees them (scroll-compatibility.md, "Window under the wheel"), and
/// AppKit's own lookup is for the main thread, so this asks WindowServer the same question. Private
/// SPI, looked up at run time like the pointer's; without it nothing is known about the window.
func windowUnder(_ point: CGPoint) -> (id: UInt32, pid: pid_t)? {
    guard let windowServer else { return nil }
    var point = point, local = CGPoint.zero, id: UInt32 = 0, owner: Int32 = 0, pid: pid_t = 0
    guard windowServer.find(windowServer.connection(), 0, 1, 0, &point, &local, &id, &owner) == 0, id != 0,
          windowServer.pid(owner, &pid) == 0, pid > 0 else { return nil }
    return (id, pid)
}

private typealias FindWindow = @convention(c) (Int32, Int32, Int32, Int32, UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<CGPoint>,
                                               UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<Int32>) -> Int32
private typealias MainConnection = @convention(c) () -> Int32
private typealias ConnectionPID = @convention(c) (Int32, UnsafeMutablePointer<pid_t>) -> Int32

private let windowServer: (find: FindWindow, connection: MainConnection, pid: ConnectionPID)? = {
    let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    guard let library, let find = dlsym(library, "SLSFindWindowAndOwner"), let connection = dlsym(library, "SLSMainConnectionID"),
          let pid = dlsym(library, "SLSConnectionGetPID") else { return nil }
    return (unsafeBitCast(find, to: FindWindow.self), unsafeBitCast(connection, to: MainConnection.self),
            unsafeBitCast(pid, to: ConnectionPID.self))
}()

/// Safari and Firefox need an explicit scroll sequence for snapping feeds. Native apps keep
/// phase-free pixels to avoid their trackpad rubber-banding (scroll-compatibility.md).
func groupsWheelFrames(in bundleID: String?) -> Bool {
    guard let bundleID else { return false }
    return ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox",
            "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"].contains(bundleID)
}

/// Chromium browsers run the very animation WinMouse copies, when they get a notch instead of
/// pixels. Only then does one notch move a snapping feed on, as on Windows
/// (scroll-compatibility.md, "Chromium animates by itself").
func animatesWheelNotches(in bundleID: String?) -> Bool {
    guard let bundleID else { return false }
    return ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
            "org.chromium.Chromium", "com.microsoft.edgemac", "com.microsoft.edgemac.Beta",
            "com.microsoft.edgemac.Dev", "com.brave.Browser", "com.vivaldi.Vivaldi",
            "com.operasoftware.Opera", "company.thebrowser.Browser"].contains(bundleID)
}

/// A wheel notch that Chromium scrolls by exactly dy and dx points: it multiplies the fractional
/// lines by 40 and reports the whole ones to pages as notches (web_input_event_builders_mac.mm).
func chromiumNotch(dy: Double, dx: Double) -> CGEvent? {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                        wheel1: dy > 0 ? 1 : dy < 0 ? -1 : 0, wheel2: dx > 0 ? 1 : dx < 0 ? -1 : 0, wheel3: 0)
    event?.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: dy / 40)
    event?.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: dx / 40)
    return event
}

/// The event construction used by the tap and tested through AppKit. CG scroll phases
/// are 1/2/4/8, distinct from NSEventPhase's bits (macos-hid.md §5.2).
struct WheelSequence {
    private(set) var active = false
    private var restY = 0.0, restX = 0.0  // points not yet counted as whole lines

    mutating func event(dy: Int32, dx: Int32, grouped: Bool) -> CGEvent? {
        guard dy != 0 || dx != 0,
              let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                  wheel1: dy, wheel2: dx, wheel3: 0) else { return nil }
        // macOS counts at least one line per pixel event, so a smooth notch would be 12 to 27 lines
        // instead of 10 for apps that read whole lines (scroll-compatibility.md, "Whole lines").
        Self.countLines(event, &restY, dy, .scrollWheelEventDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventPointDeltaAxis1)
        Self.countLines(event, &restX, dx, .scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2)
        if grouped {
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: active ? 2 : 1)
            active = true
        }
        return event
    }

    /// Writing the line field makes macOS recompute the other two, so they go back in afterwards.
    private static func countLines(_ event: CGEvent, _ rest: inout Double, _ points: Int32,
                            _ lines: CGEventField, _ fixed: CGEventField, _ point: CGEventField) {
        rest += Double(points)
        let whole = (rest / 10).rounded(.towardZero)  // CoreGraphics' 10 points per line
        rest -= whole * 10
        let f = event.getDoubleValueField(fixed), p = event.getIntegerValueField(point)
        event.setIntegerValueField(lines, value: Int64(whole))
        event.setDoubleValueField(fixed, value: f)
        event.setIntegerValueField(point, value: p)
    }

    mutating func end(cancelled: Bool = false) -> CGEvent? {
        guard active else { return nil }
        active = false
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                            wheel1: 0, wheel2: 0, wheel3: 0)
        event?.setIntegerValueField(.scrollWheelEventScrollPhase, value: cancelled ? 8 : 4)
        return event
    }
}
