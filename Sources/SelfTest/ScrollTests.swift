// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit

// The wheel against docs/research/windows-scroll.md: distance and duration (§2.1-2.2) and the
// Chromium vectors A-D (§6), which the appendix's Python model reproduces as well.

func scrollTests() {
    wheelSequenceTests()
    // Two notches at the same instant must retain the previous segment's velocity.
    var burst = WheelAnimation()
    for t in [0.0, 0.05, 0.05] { burst.notch(at: t, distance: 100) }
    check(abs(burst.position(at: 0.1) - 91.4651) < 0.0001, "same-time notches lost incoming velocity")
    check(burst.position(at: 0.4) == 300, "same-time notches lost distance")
    check(inverseDeltaDuration(100) == 0.2, "Tinv(100) = \(inverseDeltaDuration(100)) s, want 0.2")
    check(abs(inverseDeltaDuration(480) - 0.1) < 1e-12, "Tinv(480) = \(inverseDeltaDuration(480)) s, want 0.1")
    // Lines and characters share the factor, so this is also 3 characters per tilt.
    check(notchDistance(3) == 100, "3 lines = \(notchDistance(3)) pt, want 100")
    check(abs(notchDistance(1) - 33.33) < 0.01, "1 line = \(notchDistance(1)) pt, want 33.33")

    // Notches of 100 pt as (time s, direction); positions as (time ms, pt); end of the animation, ms.
    let tenNotches = (0..<10).map { (Double($0) * 0.03, 1.0) }
    let vectors: [(String, [(Double, Double)], [(Double, Double)], Double)] = [
        ("A", [(0, 1)], [(25, 3.1), (50, 12.9), (75, 29.3), (100, 50), (125, 70.7), (150, 87.1), (175, 96.9), (200, 100)], 200),
        ("B", [(0, 1), (0.05, 1), (0.1, 1)], [(50, 12.9), (100, 59.5), (150, 145.1), (200, 245.9), (250, 297.1)], 266.5),
        ("C", tenNotches, [(90, 65.2), (180, 358.5), (270, 706.2), (300, 808.4), (350, 944.4), (400, 996.6)], 421.7),
        ("D", [(0, 1), (0.06, -1)], [(30, 4.5), (60, 18.7), (90, 33.5), (120, 38.3), (150, 32.9), (200, 12.4), (300, 0)], 260),
    ]
    for (name, notches, marks, end) in vectors {
        var wheel = WheelAnimation()
        var pending = notches[...]
        for (ms, want) in marks {
            while let notch = pending.first, notch.0 <= ms / 1000 {
                wheel.notch(at: notch.0, distance: notch.1 * 100)
                pending.removeFirst()
            }
            let got = wheel.position(at: ms / 1000)
            check(abs(got - want) < 0.05, "vector \(name) at \(ms) ms: \(got) pt, want \(want)")
        }
        check(!wheel.isFinished(at: (end - 0.05) / 1000) && wheel.isFinished(at: (end + 0.05) / 1000),
              "vector \(name) should end at \(end) ms")
    }

    // The tap reads Natural scrolling from CGEvent field 137, the field behind
    // NSEvent.isDirectionInvertedFromDevice (macos-hid.md §5.3). This fails if macOS moves it.
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)
    let before = event.flatMap { NSEvent(cgEvent: $0) }?.isDirectionInvertedFromDevice
    event?.setIntegerValueField(directionInverted, value: 1)
    let after = event.flatMap { NSEvent(cgEvent: $0) }?.isDirectionInvertedFromDevice
    check(before == false && after == true, "field 137 no longer sets isDirectionInvertedFromDevice")

    // Reversing negates every delta field AppKit reads and clears the mark.
    if let event {
        check(isInvertedFromDevice(event), "isInvertedFromDevice misses field 137")
        reverseDirection(event)
        let ns = NSEvent(cgEvent: event)
        check(!isInvertedFromDevice(event) && ns?.isDirectionInvertedFromDevice == false, "reverseDirection keeps the inverted mark")
        check(event.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -1 && (ns?.scrollingDeltaY ?? 0) < 0,
              "reverseDirection: delta \(event.getIntegerValueField(.scrollWheelEventDeltaAxis1)), AppKit \(ns?.scrollingDeltaY ?? 0)")
        // A posted event has no sender, so the tap leaves it alone and never sees its own output.
        check(!isDeviceNotch(event), "a posted event counts as a device notch")
    }
}

private func wheelSequenceTests() {
    for hz in [60, 120, 144] {
        for direction in [-1.0, 1.0] {
            var axis = WheelAxis(), sequence = WheelSequence()
            var events: [CGEvent] = []
            axis.animation.notch(at: 0, distance: direction * notchDistance(3))
            check(sequence.event(dy: 0, dx: 0, grouped: true) == nil && !sequence.active,
                  "a rounded zero frame must not begin a gesture")
            for frame in 1...hz {
                let delta = axis.step(at: Double(frame) / Double(hz))
                if let event = sequence.event(dy: delta, dx: 0, grouped: true) { events.append(event) }
            }
            if let end = sequence.end() { events.append(end) }
            let phases = events.map { $0.getIntegerValueField(.scrollWheelEventScrollPhase) }
            check(phases.first == 1 && phases.last == 4 && phases.dropFirst().dropLast().allSatisfy { $0 == 2 },
                  "\(hz) Hz: one Begin/Changed/End sequence per animation, got \(phases)")
            check(events.reduce(Int64(0)) { $0 + $1.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) } == Int64(direction * 100),
                  "\(hz) Hz: phase framing must preserve exactly 100 points")
            check(events.reduce(Int64(0)) { $0 + $1.getIntegerValueField(.scrollWheelEventDeltaAxis1) } == Int64(direction * 10),
                  "\(hz) Hz: one notch must stay 10 whole lines")
            check(abs(events.reduce(0) { $0 + (NSEvent(cgEvent: $1)?.scrollingDeltaY ?? 0) } - direction * 100) < 0.01,
                  "\(hz) Hz: AppKit must still see 100 points")
            check(events.allSatisfy { $0.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 && !isDeviceNotch($0) },
                  "no synthetic momentum and no feedback into the wheel tap")
            check(events.first.flatMap { NSEvent(cgEvent: $0) }?.phase == .began
                  && events.last.flatMap { NSEvent(cgEvent: $0) }?.phase == .ended,
                  "CG phases must reach AppKit as Begin and End")
            check(sequence.end() == nil && !sequence.active, "no duplicate End while idle")
        }
    }
    var sequence = WheelSequence()
    _ = sequence.event(dy: 0, dx: 7, grouped: true)
    let cancelled = sequence.end(cancelled: true)
    check(cancelled.flatMap { NSEvent(cgEvent: $0) }?.phase == .cancelled && !sequence.active,
          "interrupting a horizontal gesture must send Cancelled")
    let next = sequence.event(dy: -10, dx: 0, grouped: true)
    check(next?.getIntegerValueField(.scrollWheelEventScrollPhase) == 1, "the next gesture starts fresh")
    _ = sequence.end()
    let native = sequence.event(dy: 100, dx: 0, grouped: false)
    check(native?.getIntegerValueField(.scrollWheelEventScrollPhase) == 0 && sequence.end() == nil,
          "native apps and unsmoothed scrolling retain phase-free output")
    check(groupsWheelFrames(in: "com.apple.Safari") && groupsWheelFrames(in: "org.mozilla.firefox")
          && !groupsWheelFrames(in: "com.google.Chrome") && !groupsWheelFrames(in: "com.apple.finder")
          && !groupsWheelFrames(in: nil), "only Safari and Firefox get explicit wheel phases")
    check(animatesWheelNotches(in: "com.google.Chrome") && !animatesWheelNotches(in: "com.apple.Safari")
          && !animatesWheelNotches(in: nil), "Chromium browsers get notches")
    for (dy, dx) in [(-100.0, 0.0), (100, 0), (0, -100), (-notchDistance(1), 0), (notchDistance(100), 0)] {
        let notch = chromiumNotch(dy: dy, dx: dx).flatMap { NSEvent(cgEvent: $0) }
        check(notch.map { !$0.hasPreciseScrollingDeltas && abs($0.deltaY * 40 - dy) < 0.01 && abs($0.deltaX * 40 - dx) < 0.01 } == true
              && notch?.cgEvent?.getIntegerValueField(.scrollWheelEventDeltaAxis1) == Int64(dy.sign == .minus ? -1 : dy == 0 ? 0 : 1),
              "a Chromium notch of \(dy), \(dx) must scroll exactly that far and count once")
    }
    check(showsAnotherComputer("com.microsoft.rdc.macos") && showsAnotherComputer("com.parallels.desktop.console")
          && !showsAnotherComputer("com.apple.Safari") && !showsAnotherComputer(nil),
          "virtual machines and remote desktops keep the raw wheel")
}
