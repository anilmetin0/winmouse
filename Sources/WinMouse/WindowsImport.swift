// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import Foundation

/// Windows' SmoothMouseXCurve and SmoothMouseYCurve points 1-4 (point 0 is the origin), in the
/// registry's units: X in counts per packet ÷ 3.5, Y in pixels per packet ÷ k (windows-pointer.md §1.3).
struct PointerCurve: Equatable, Sendable {
    let x: [Double]
    let y: [Double]

    /// The Windows 8/8.1/10/11 default, the registry's exact 16.16 values.
    static let windows = PointerCurve(uncheckedX: [0x6E15, 0x1_4000, 0x3_DC29, 0x28_0000].map { Double($0) / 65536 },
                                      y: [0x1_11FD, 0x4_2400, 0x12_FC00, 0x1BB_C000].map { Double($0) / 65536 })

    private init(uncheckedX x: [Double], y: [Double]) { self.x = x; self.y = y }

    /// Four points with X rising from above 0 and Y never negative, which Windows and the Apple table
    /// both need. The bounds keep every table value inside 16.16 at speed 20 and a 500 % scale.
    init?(x: [Double], y: [Double]) {
        guard x.count == 4, y.count == 4, x.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 1000 }),
              y.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 2000 }),
              zip(x, x.dropFirst()).allSatisfy({ $0 < $1 })
        else { return nil }
        self.x = x
        self.y = y
    }

    /// The 40-byte REG_BINARY values: 5 points of 8 bytes, the first 4 a little-endian 16.16 number.
    /// Point 0 must be the origin, as in every Windows default.
    init?(registryX: [UInt8], registryY: [UInt8]) {
        func values(_ bytes: [UInt8]) -> [Double]? {
            guard bytes.count == 40 else { return nil }
            return (0..<5).map { i in
                Double(bytes[i * 8..<i * 8 + 4].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }) / 65536
            }
        }
        guard let x = values(registryX), let y = values(registryY), x[0] == 0, y[0] == 0 else { return nil }
        self.init(x: Array(x.dropFirst()), y: Array(y.dropFirst()))
    }

    /// How the curve is kept in the app's defaults: "x1 x2 x3 x4;y1 y2 y3 y4".
    init?(stored: String) {
        let parts = stored.split(separator: ";", omittingEmptySubsequences: false).map { $0.split(separator: " ").map { Double($0) ?? .nan } }
        guard parts.count == 2 else { return nil }
        self.init(x: parts[0], y: parts[1])
    }

    var stored: String { x.map { "\($0)" }.joined(separator: " ") + ";" + y.map { "\($0)" }.joined(separator: " ") }
}

/// What the Windows command prints, read back into WinMouse's settings.
struct WindowsMouseSettings: Equatable {
    var speed: Int?           // MouseSensitivity 1...20
    var precision: Bool?      // MouseSpeed ≥ 1
    var curve: PointerCurve?
    var scrollLines: Int?     // WheelScrollLines; -1 (one screen) has no counterpart and is left out
    var scrollChars: Int?
    var systemScale: Int?     // AppliedDPI as a percentage of 96

    /// Reads "Name: value" pairs, as the command prints them (several may share a line, and a curve
    /// takes the rest of its line), and `reg query` lines ("Name    REG_DWORD    0xa"). Unknown names
    /// and out-of-range values are skipped.
    init(parsing text: String) {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("SmoothMouse"), let colon = line.firstIndex(of: ":") {
                values[String(line[..<colon])] = String(line[line.index(after: colon)...])
            } else if line.contains(":") {
                let parts = line.split(separator: ":", omittingEmptySubsequences: false)
                for (before, after) in zip(parts, parts.dropFirst()) {
                    if let key = before.split(whereSeparator: \.isWhitespace).last,
                       let value = after.split(whereSeparator: \.isWhitespace).first {
                        values[String(key)] = String(value)
                    }
                }
            } else {
                let fields = line.split(whereSeparator: \.isWhitespace)
                if fields.count >= 3, fields[1].hasPrefix("REG_") { values[String(fields[0])] = fields[2...].joined(separator: " ") }
            }
        }
        func integer(_ key: String) -> Int? {
            guard let text = values[key] else { return nil }
            return text.lowercased().hasPrefix("0x") ? Int(text.dropFirst(2), radix: 16) : Int(text)
        }
        func bytes(_ key: String) -> [UInt8]? {
            guard let text = values[key]?.filter({ !$0.isWhitespace }), text.count == 40 * 2,
                  text.allSatisfy(\.isHexDigit) else { return nil }
            var bytes: [UInt8] = []
            var at = text.startIndex
            while at < text.endIndex {
                let next = text.index(at, offsetBy: 2)
                guard let byte = UInt8(text[at..<next], radix: 16) else { return nil }
                bytes.append(byte)
                at = next
            }
            return bytes
        }
        speed = integer("MouseSensitivity").flatMap { (1...20).contains($0) ? $0 : nil }
        precision = integer("MouseSpeed").flatMap { $0 < 0 ? nil : $0 >= 1 }
        if let x = bytes("SmoothMouseXCurve"), let y = bytes("SmoothMouseYCurve") {
            curve = PointerCurve(registryX: x, registryY: y)
        }
        scrollLines = integer("WheelScrollLines").flatMap { (1...100).contains($0) ? $0 : nil }
        scrollChars = integer("WheelScrollChars").flatMap { (1...100).contains($0) ? $0 : nil }
        systemScale = integer("AppliedDPI").flatMap { (96...480).contains($0) ? Int((Double($0) / 96 * 100).rounded()) : nil }
    }

    var isEmpty: Bool { self == WindowsMouseSettings(parsing: "") }
}

/// The PowerShell lines that print what `WindowsMouseSettings` reads, and copy it to the clipboard.
let windowsExportCommand = #"""
$m = Get-ItemProperty 'HKCU:\Control Panel\Mouse'; $d = Get-ItemProperty 'HKCU:\Control Panel\Desktop'; $w = Get-ItemProperty 'HKCU:\Control Panel\Desktop\WindowMetrics' -ErrorAction SilentlyContinue; $s = @("MouseSensitivity: $($m.MouseSensitivity)", "MouseSpeed: $($m.MouseSpeed)", "SmoothMouseXCurve: $(($m.SmoothMouseXCurve | ForEach-Object { $_.ToString('X2') }) -join ' ')", "SmoothMouseYCurve: $(($m.SmoothMouseYCurve | ForEach-Object { $_.ToString('X2') }) -join ' ')", "WheelScrollLines: $($d.WheelScrollLines)", "WheelScrollChars: $($d.WheelScrollChars)", "AppliedDPI: $($w.AppliedDPI)") -join "`n"; $s; $s | Set-Clipboard
"""#
