// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import Foundation

// The pointer curve against docs/research/windows-pointer.md (§1.5 steady state, §2 slider), and
// our Apple table run through a re-implementation of the filter's table code (macos-hid.md §1.4).

func pointerTests() {
    // §1.5: points per report at speed 10; with EPP on the slider scales the output by speed/10 (§2).
    let row: [(counts: Double, points: Double)] = [
        (1, 0.569), (2, 1.280), (3, 2.136), (4, 2.992), (5, 4.125), (6, 5.425), (8, 8.025), (10, 10.625),
        (12, 13.225), (14, 16.504), (16, 21.877), (20, 32.623), (24, 43.369), (32, 64.860), (48, 107.844),
        (64, 150.828), (100, 247.541), (140, 355.000),
    ]
    for speed in [1, 10, 20] {
        for (counts, points) in row {
            let got = windowsPoints(counts, speed: speed, epp: true)
            check(abs(got * 10 / Double(speed) - points) < 0.0005,
                  "EPP on, speed \(speed), \(counts) counts: \(got) pt, want \(points * Double(speed) / 10)")
        }
    }

    // §2: the slider with EPP off, a plain factor.
    let factors: [Double] = [1 / 32, 1 / 16, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1,
                             1.25, 1.5, 1.75, 2, 2.25, 2.5, 2.75, 3, 3.25, 3.5]
    for (i, factor) in factors.enumerated() {
        check(eppOffFactor(i + 1) == factor, "EPP off, speed \(i + 1): factor \(eppOffFactor(i + 1)), want \(factor)")
        check(windowsPoints(7, speed: i + 1, epp: false) == 7 * factor, "EPP off, speed \(i + 1): 7 counts")
    }

    // §1.4, §1.9: Windows' system scale multiplies the precision curve (k = DPI/120), never EPP off.
    // On a screen at its own scale, logical pixels are physical ones ÷ that scale.
    for (system, screen) in [(1.25, 1.0), (1.5, 1.25), (1.0, 1.25), (3.5, 1.0)] {
        let scale = max(1, system) / screen
        for (counts, points) in row {
            let got = windowsPoints(counts, speed: 10, epp: true, systemScale: system, screenScale: screen)
            check(abs(got - points * scale) < 0.0005 * scale, "EPP on, scale \(system)/\(screen), \(counts) counts: \(got) pt")
        }
        check(windowsPoints(7, speed: 10, epp: false, systemScale: system, screenScale: screen) == 7,
              "EPP off, scale \(system)/\(screen): 7 counts")
        let curves = appleTable(speed: 20, epp: true, systemScale: system, screenScale: screen, resolution: 400).flatMap(parseAppleTable)
        let worst = (1...400).map { v in
            abs(appleOutput(curves?[0].points ?? [], Double(v), resolution: 400)
                - windowsPoints(Double(v), speed: 20, epp: true, systemScale: system, screenScale: screen))
        }.max() ?? .infinity
        check(worst < 1e-3, "scale \(system)/\(screen), speed 20: table is off by \(worst) pt")
    }

    // The parser reads Apple's own table as macos-hid.md §1.4 decodes it, so the layout it checks is real.
    let apple = parseAppleTable(appleDefaultTable)
    check(apple?.count == 2 && apple?[0].index == 0 && apple?[1].index == 1 && apple?[1].points.count == 9
          && apple?[1].points.last?.x == 40 && apple?[1].points.last?.y == 150,
          "Apple's default table does not parse as its two curves")

    // Our table through the filter's evaluation is the Windows function. The filter floors speed to
    // whole counts, so whole counts are all it ever looks up.
    for resolution in [400.0, 1000, 1600] {
        for epp in [true, false] {
            for speed in 1...20 {
                let what = "\(Int(resolution)) dpi, speed \(speed), EPP \(epp ? "on" : "off")"
                guard let curves = appleTable(speed: speed, epp: epp, resolution: resolution).flatMap(parseAppleTable),
                      curves.count == 1, curves[0].index == 1
                else {
                    check(false, "\(what): table is not one curve at index 1")
                    continue
                }
                let worst = (1...400).map { v in
                    abs(appleOutput(curves[0].points, Double(v), resolution: resolution)
                        - windowsPoints(Double(v), speed: speed, epp: epp))
                }.max() ?? .infinity
                check(worst < 1e-3, "\(what): table is off by \(worst) pt")
            }
        }
    }
}

/// Apple's table layout (IOHIDAccelerationTable.hpp:27-89): big-endian 16.16 scale, signature "@200"
/// or "USB*", curve count, then per curve its index, point count and (x, y) pairs.
private func parseAppleTable(_ data: Data) -> [(index: Double, points: [(x: Double, y: Double)])]? {
    let bytes = [UInt8](data)
    var at = 0
    func read(_ n: Int) -> UInt32? {
        guard at + n <= bytes.count else { return nil }
        defer { at += n }
        return bytes[at..<at + n].reduce(0) { $0 << 8 | UInt32($1) }
    }
    func fixed() -> Double? { read(4).map { Double(Int32(bitPattern: $0)) / 65536 } }

    guard read(4) != nil, let signature = read(4), signature == 0x4032_3030 || signature == 0x5553_422A,
          let count = read(2)
    else { return nil }
    var curves: [(index: Double, points: [(x: Double, y: Double)])] = []
    for _ in 0..<count {
        guard let index = fixed(), let n = read(2) else { return nil }
        var points: [(x: Double, y: Double)] = []
        for _ in 0..<n {
            guard let x = fixed(), let y = fixed() else { return nil }
            points.append((x, y))
        }
        curves.append((index, points))
    }
    return at == bytes.count ? curves : nil
}

/// IOHIDTableAcceleration for one curve used at its own index (IOHIDAccelerationAlgorithm.cpp:386-400,
/// 539-551): points mapped to (x · resolution / 67, y · 96 / 67), segments joined from the origin,
/// and the first segment that ends at or past `v` evaluated, else the last one.
private func appleOutput(_ points: [(x: Double, y: Double)], _ v: Double, resolution: Double) -> Double {
    var segments: [(m: Double, b: Double, end: Double)] = []
    var p0 = (x: 0.0, y: 0.0)
    for point in points.sorted(by: { $0.x < $1.x }) {
        let p1 = (x: point.x * (resolution / 67), y: point.y * (96.0 / 67))
        let m = (p1.y - p0.y) / (p1.x - p0.x)
        segments.append((m, p1.y - m * p1.x, p1.x))
        p0 = p1
    }
    guard let segment = segments.first(where: { !(v > $0.end) }) ?? segments.last else { return 0 }
    return segment.m * v + segment.b
}

/// Windows' own export, read back (the owner's Windows 11 26H2 output, 2026-12-17).
func importTests() {
    let owner = """
        MouseSensitivity: 10
        MouseSpeed: 1  Threshold1: 6  Threshold2: 10
        SmoothMouseXCurve: 00 00 00 00 00 00 00 00 15 6E 00 00 00 00 00 00 00 40 01 00 00 00 00 00 29 DC 03 00 00 00 00 00 00 00 28 00 00 00 00 00
        SmoothMouseYCurve: 00 00 00 00 00 00 00 00 FD 11 01 00 00 00 00 00 00 24 04 00 00 00 00 00 00 FC 12 00 00 00 00 00 00 C0 BB 01 00 00 00 00
        WheelScrollLines: 3  WheelScrollChars: 3  MouseWheelRouting: 2
        LogPixels: (kayıt yok)  AppliedDPI: 120
        """
    var got = WindowsMouseSettings(parsing: owner)
    check(got.speed == 10 && got.precision == true && got.curve == .windows && got.scrollLines == 3
          && got.scrollChars == 3 && got.systemScale == 125, "import of the owner's first export: \(got)")
    let command = """
        MouseSensitivity: 14
        MouseSpeed: 0
        SmoothMouseXCurve: 00 00 00 00 00 00 00 00 15 6E 00 00 00 00 00 00 00 40 01 00 00 00 00 00 29 DC 03 00 00 00 00 00 00 00 28 00 00 00 00 00
        SmoothMouseYCurve: 000000000000000000E000000000000000C001000000000000A00200000000000080030000000000
        WheelScrollLines: -1
        WheelScrollChars: 5
        AppliedDPI: 144
        """
    got = WindowsMouseSettings(parsing: command)
    check(got.speed == 14 && got.precision == false && got.scrollLines == nil && got.scrollChars == 5 && got.systemScale == 150,
          "import of the command's output: \(got)")
    check(got.curve == PointerCurve(x: PointerCurve.windows.x, y: [0.875, 1.75, 2.625, 3.5]), "MarkC-style curve: \(String(describing: got.curve))")
    got = WindowsMouseSettings(parsing: "    MouseSensitivity    REG_SZ    12\n    WheelScrollLines    REG_SZ    7")
    check(got.speed == 12 && got.scrollLines == 7, "reg query output: \(got)")
    check(WindowsMouseSettings(parsing: "hello").isEmpty, "unrelated text imports nothing")
    codeTests()
    check(PointerCurve(x: [1, 1, 2, 3], y: [1, 2, 3, 4]) == nil && PointerCurve(x: [1, 2, 3, 4], y: [1, -2, 3, 4]) == nil,
          "a curve whose X does not rise, or with a negative Y, is refused")
    check(PointerCurve(stored: PointerCurve.windows.stored) == .windows, "the stored curve reads back")
    check(WindowsMouseSettings(parsing: "NotMouseSpeed: 1 MouseSpeed: -1").isEmpty, "ignore unrelated and negative settings")
    check(PointerCurve(stored: "1 2 bad 3 4;1 2 3 4") == nil, "reject malformed stored points")
    let tiny = PointerCurve(x: [1 / 65536, 2, 3, 4], y: [1, 2, 3, 4])!
    check(appleTable(speed: 10, epp: true, curve: tiny, resolution: 1600) == nil, "reject X rounded to zero")
    // An imported curve reaches the table exactly, far knot included.
    let steep = PointerCurve(x: [1, 2, 300, 900], y: [1, 4, 1000, 2000])!
    for (system, speed) in [(1.0, 10), (5.0, 20)] {
        let table = appleTable(speed: speed, epp: true, systemScale: system, curve: steep, resolution: 1600)
        check(table?.count == 4 + 4 + 2 + 4 + 2 + 5 * 8, "steep curve, scale \(system): \(table?.count ?? 0) bytes")
    }
}

/// The command's code; the check numbers were computed by a separate Python script (windows-import.md §3).
private func codeTests() {
    let usual = "WinMouse 10-1-120-3-3-1-0-17"
    let got = WindowsMouseSettings(parsing: usual)
    check(got.speed == 10 && got.precision == true && got.curve == .windows && got.systemScale == 125 && got.scrollLines == 3
          && got.scrollChars == 3 && got.smoothScrolling == true && got.reversedDirection == false && got.screenScale == nil,
          "a usual code: \(got)")
    // As typed, and as mail, chat, a UTF-16 file, a quoted reply and the whole PowerShell window bring it.
    for text in ["10-1-120-3-3-1-0-17", " winmouse 10 1 120 3 3 1 0 17\r\n", "WinMouse 10–1–120—3−3‑1-0-17", "WinMouse 10-1-120-3-\n> 3-1-0-17",
                 "\u{FEFF}WinMouse 10-1-\u{200B}120-3-3-1-0-17", usual.map { "\($0)\0" }.joined(),
                 "PS C:\\Users\\a> \(windowsExportCommand)\r\n\(usual)\r\nPS C:\\Users\\a> "] {
        check(WindowsMouseSettings(parsing: text) == got, "the same code from \(text.debugDescription.suffix(60))")
    }
    // Wrong digit, swapped numbers, cut short, cut long, speed out of range with a right check number, the command itself.
    for text in ["11-1-120-3-3-1-0-17", "1-10-120-3-3-1-0-17", "10-1-120-3-3-1-0", "10-1-120-3-3-1-0-1", "10-1-120-3-3-1-0-17-5",
                 "21-1-120-3-3-1-0-28", "99999999999999999999-1-120-3-3-1-0-17", windowsExportCommand] {
        check(WindowsMouseSettings(parsing: text).isEmpty, "refuse \(text.prefix(40))")
    }
    let page = WindowsMouseSettings(parsing: "14-0-144-0-5-0-1-90")
    check(page.precision == false && page.systemScale == 150 && page.scrollLines == nil && page.scrollChars == 5
          && page.smoothScrolling == false && page.reversedDirection == true, "one screen at a time leaves the lines alone: \(page)")
    let curve = WindowsMouseSettings(parsing: "WinMouse 10-1-120-3-3-1-0-28181-81920-252969-2621440-57344-114688-172032-229376-70").curve
    check(curve == PointerCurve(x: PointerCurve.windows.x, y: [0.875, 1.75, 2.625, 3.5]), "a code with a curve: \(String(describing: curve))")

    // One line under 5 KiB, or Windows Terminal warns about the paste; the default curve is the registry's.
    check(!windowsExportCommand.contains("\n") && windowsExportCommand.utf8.count < 5 * 1024, "the command pastes without a warning")
    check(windowsExportCommand.contains("-ne '28181 81920 252969 2621440 70141 271360 1244160 29081600'"), "the command knows the default curve")
    check((try? String(contentsOfFile: "README.md", encoding: .utf8))?.contains("   \(windowsExportCommand)\n") == true,
          "README.md shows the app's command")

    let suite = "io.github.anilmetin0.winmouse.selftest.import.\(getpid())"
    guard let defaults = UserDefaults(suiteName: suite) else { return check(false, "test defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(7, forKey: Settings.Key.scrollLines)
    var chosen = page
    chosen.screenScale = 125
    chosen.save(prefix: mousePrefix("1-2"), to: defaults)
    let own = PointerProfile.load(prefix: mousePrefix("1-2"), from: defaults), saved = Settings.load(from: defaults)
    check(own == PointerProfile(speed: 14, precision: false, systemScale: 150, screenScale: 125) && saved.pointer == PointerProfile(),
          "one mouse's import leaves the others alone: \(own)")
    check(saved.scrollLines == 7 && saved.scrollChars == 5 && saved.naturalDirection, "the wheel is shared, and missing values stay")
}

/// Per-mouse pointer settings are kept under their own keys and come back after a restart.
func profileTests() {
    let suite = "io.github.anilmetin0.winmouse.selftest.\(getpid())"
    guard let defaults = UserDefaults(suiteName: suite) else { return check(false, "test defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }

    check(Settings.load(from: defaults).pointer == PointerProfile(), "missing keys read as the Windows defaults")
    check(Settings.load(from: defaults).mouseProfiles.isEmpty, "no mouse has its own settings at first")

    var shared = PointerProfile()
    shared.speed = 12
    shared.save(prefix: "", to: defaults)
    var own = PointerProfile(speed: 7, precision: false, systemScale: 125, screenScale: 100,
                             curve: PointerCurve(x: [1, 2, 3, 40], y: [1, 4, 19, 450])!)
    own.save(prefix: mousePrefix("2821-6772"), to: defaults)
    defaults.set(["2821-6772"], forKey: Settings.Key.mouseProfiles)

    let loaded = Settings.load(from: defaults)
    check(loaded.pointer.speed == 12, "the shared profile reads back: \(loaded.pointer)")
    check(loaded.mouseProfiles["2821-6772"] == own, "a mouse's own profile reads back: \(String(describing: loaded.mouseProfiles["2821-6772"]))")
    check(loaded.mouseProfiles["1-1"] == nil, "another mouse uses the shared profile")

    defaults.set(99, forKey: mousePrefix("2821-6772") + Settings.Key.pointerSpeed)
    defaults.set("broken", forKey: mousePrefix("2821-6772") + Settings.Key.pointerCurve)
    own = Settings.load(from: defaults).mouseProfiles["2821-6772"]!
    check(own.speed == 20 && own.curve == .windows, "out-of-range values are clamped and a broken curve falls back")

    PointerProfile.remove(prefix: mousePrefix("2821-6772"), from: defaults)
    defaults.set([String](), forKey: Settings.Key.mouseProfiles)
    check(Settings.load(from: defaults).mouseProfiles.isEmpty
          && defaults.object(forKey: mousePrefix("2821-6772") + Settings.Key.pointerSpeed) == nil,
          "dropping a mouse's own settings removes its keys")
}
