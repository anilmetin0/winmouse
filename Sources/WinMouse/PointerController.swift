// SPDX-FileCopyrightText: 2026 Anıl Metin and WinMouse contributors
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

import AppKit
import IOKit
import IOKit.hidsystem
import OSLog

/// The Windows pointer curve on every external mouse. Each mouse's HID service gets `appleTable` and
/// an acceleration type of its own, and hidd's IOHIDPointerScrollFilter runs the curve on every report,
/// so the app costs nothing while the mouse moves and needs no permission (docs/research/macos-hid.md
/// §1-§3). Nothing goes to preferences: the values live in the service until the mouse is unplugged or
/// the Mac restarts. What a service had before is kept here and in the service itself, so the next
/// launch can undo a run that crashed.
@MainActor
final class PointerController {
    /// The mice that have the Windows curve now.
    private(set) var mice: [ConnectedMouse] = []
    var onMiceChange: (@MainActor () -> Void)?

    private var settings = Settings(enabled: false)  // until the first `apply`
    private var sessionActive = isOnConsole()        // false while another user has the screen
    private var driven: [UInt64: (originals: Originals, mouse: ConnectedMouse)] = [:]  // by registry ID
    private var series = 0                           // the latest burst of passes; older ones stop

    init() {
        // ponytail: never unregistered, because the controller lives as long as the app.
        if let port = IONotificationPortCreate(kIOMainPortDefault) {
            IONotificationPortSetDispatchQueue(port, .main)
            let me = Unmanaged.passUnretained(self).toOpaque()
            for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                let added = IOServiceAddMatchingNotification(port, kind, mouseMatching(), { context, services in
                    drain(services)
                    let controller = Unmanaged<PointerController>.fromOpaque(context!).takeUnretainedValue()
                    MainActor.assumeIsolated { controller.rescanSoon() }
                }, me, &iterator)
                if added == KERN_SUCCESS { drain(iterator) }  // arms it; `apply` makes the first pass
            }
        }

        let events: [(Notification.Name, @MainActor @Sendable (PointerController) -> Void)] = [
            (NSWorkspace.didWakeNotification, { $0.rescanSoon() }),
            // Fast user switching: the services are shared, so the other user gets macOS behaviour.
            (NSWorkspace.sessionDidResignActiveNotification, { $0.sessionActive = false; $0.restoreAll() }),
            (NSWorkspace.sessionDidBecomeActiveNotification, { $0.sessionActive = true; $0.rescanSoon() }),
        ]
        for (name, action) in events {
            _ = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
        }
    }

    func apply(_ settings: Settings) {
        self.settings = settings
        rescanSoon()  // a burst, so a mouse that hidd is still building at launch gets the curve too
    }

    func restoreAll() {
        series += 1  // pending passes would put the curve back
        var remaining = driven
        if let lookup = serviceLookup() {
            for (id, entry) in driven {
                if let service = lookup(id), isExternalMouse(service) {
                    if restore(service, entry.originals) { remaining[id] = nil }
                }
            }
        }
        driven = remaining
        publish()
    }

    /// Five passes over 2.5 s: a new service is in IOKit before hidd has built its filter, and after
    /// wake the mice come back one by one. Passes are idempotent, and nothing runs between bursts.
    private func rescanSoon() {
        series += 1
        let current = series
        for delay in [0, 0.25, 0.75, 1.5, 2.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.series == current else { return }
                    self.rescan()
                }
            }
        }
    }

    /// One pass: undo what a crashed run left, then give each mouse the curve or its own values back.
    private func rescan() {
        // In a session in the background, another user's WinMouse owns the mice: its backups would
        // look like a crashed run of ours and get undone.
        guard sessionActive, let lookup = serviceLookup() else { return }
        guard let ids = mouseServiceIDs() else { return }
        let wanted = settings.enabled && settings.pointerEnabled
        driven = driven.filter { ids.contains($0.key) }
        for id in ids {
            guard let service = lookup(id), isExternalMouse(service) else { continue }
            let previous = driven[id]
            if previous == nil, let leftover = Originals(leftOn: service), !restore(service, leftover) {
                driven[id] = (leftover, connectedMouse(service))
                continue
            }
            guard wanted else {
                if let previous, restore(service, previous.originals) { driven[id] = nil }
                continue
            }
            let entry = previous ?? (originals: Originals(service), mouse: connectedMouse(service))
            let profile = settings.mouseProfiles[entry.mouse.id] ?? settings.pointer
            switch drive(service, entry.originals, profile) {
            case .applied: driven[id] = entry
            case .unchanged: log.error("Could not prepare the Windows curve for \(entry.mouse.name, privacy: .public)")
            case .writeFailed:
                log.error("\(entry.mouse.name, privacy: .public): hidd refused the Windows curve")
                driven[id] = restore(service, entry.originals) ? nil : entry
            }
        }
        publish()
    }

    private enum DriveResult { case applied, unchanged, writeFailed }

    private func drive(_ service: IOHIDServiceClient, _ originals: Originals, _ profile: PointerProfile) -> DriveResult {
        // The filter falls back to 400 dpi as well (IOHIDPointerScrollFilter.cpp:804-812).
        let fixed = (property(service, "HIDPointerResolution") as? NSNumber)?.int32Value ?? 0
        let resolution = fixed > 0 ? Double(fixed) / 65536 : 400
        guard let table = appleTable(speed: profile.speed, epp: profile.precision,
                               systemScale: Double(profile.systemScale) / 100, screenScale: Double(profile.screenScale) / 100,
                               curve: profile.curve, resolution: resolution) else { return .unchanged }
        if property(service, typeKey) as? String == indexKey,
           property(service, tableKey) as? Data == table,
           (property(service, indexKey) as? NSNumber)?.int32Value == appleTableIndex,
           (property(service, algorithmKey) as? NSNumber)?.int32Value == 0,
           (property(service, rateKey) as? NSNumber)?.int32Value ?? 0 == 0,
           (property(service, multiplierKey) as? NSNumber)?.int32Value ?? unitMultiplier == unitMultiplier {
            return .applied
        }
        log.info("\(property(service, "Product") as? String ?? "?", privacy: .public): Windows curve, speed \(profile.speed), precision \(profile.precision), scale \(profile.systemScale) % on \(profile.screenScale) %, \(resolution) dpi")
        // The backup first, so a crash after any later write can be undone. The index before the
        // type that points the filter at it, and the algorithm last, because setting it rebuilds the
        // filter's curve from everything else. A report rate or a speed multiplier would scale the
        // speed the table looks up, which Windows never does (macos-hid.md §1.3).
        guard set(service, backupKey, originals.backup) else { return .unchanged }
        guard set(service, rateKey, NSNumber(value: Int32(0))),
              set(service, multiplierKey, NSNumber(value: unitMultiplier)),
              set(service, indexKey, NSNumber(value: appleTableIndex)),
              set(service, tableKey, table as CFData),
              set(service, typeKey, indexKey as CFString),
              set(service, algorithmKey, NSNumber(value: Int32(0)))  // table
        else { return .writeFailed }
        return .applied
    }

    /// Puts back what `drive` changed (macos-hid.md §3). A key can't be removed from a service, so a
    /// missing table comes back as Apple's built-in one and a missing algorithm as 2 (default), which
    /// the filter treats like absent ones. Our index key stays behind, read by nothing.
    private func restore(_ service: IOHIDServiceClient, _ originals: Originals) -> Bool {
        guard set(service, tableKey, (originals.table ?? appleDefaultTable) as CFData),
              set(service, typeKey, mouseType as CFString),
              set(service, algorithmKey, NSNumber(value: originals.algorithm ?? 2)),
              set(service, rateKey, NSNumber(value: originals.rate ?? 0)),               // 0 acts as absent
              set(service, multiplierKey, NSNumber(value: originals.multiplier ?? 0)) else {
            log.error("Could not restore the mouse's HID properties; keeping the recovery backup")
            return false
        }
        // A partial restoration must never erase the only copy of the mouse's old values.
        return set(service, backupKey, NSDictionary())
    }

    private func publish() {
        // Two of the same model share an ID, and so one entry and one set of settings.
        let connected = Dictionary(driven.values.map { ($0.mouse.id, $0.mouse) },
                                   uniquingKeysWith: { $0.name < $1.name ? $0 : $1 }).values.sorted { $0.name < $1.name }
        guard connected != mice else { return }
        mice = connected
        onMiceChange?()
    }
}

private let log = Logger(subsystem: "io.github.anilmetin0.winmouse", category: "pointer")

private let typeKey = "HIDPointerAccelerationType"
private let mouseType = "HIDMouseAcceleration"
private let tableKey = "HIDPointerAccelerationTable"
private let algorithmKey = "HIDPointerAccelerationAlgorithm"  // 0 table, 1 parametric, 2 default (IOHIDKeys.h)
private let rateKey = "HIDPointerReportRate"                   // integer Hz; 0 or absent: no time scaling
private let multiplierKey = "HIDPointerAccelerationMultiplier" // 16.16; 0 or absent: 1.0
private let unitMultiplier: Int32 = 0x1_0000
/// Keep the original HID keys across the app rename so a prior installation's backup can be restored.
/// With the type pointing here, System Settings' tracking speed and its "Pointer
/// acceleration" switch, which act on HIDMouseAcceleration, no longer reach the mouse (macos-hid.md §2.3).
private let indexKey = "NewMouseAcceleration"
/// A service's values from before `drive`, kept in the service so the next launch can undo a crashed run.
private let backupKey = "NewMouseOriginal"

/// What `drive` changes on a service, as it was before (macos-hid.md §1.3, §3). The acceleration type
/// isn't kept: only services of type HIDMouseAcceleration are driven.
private struct Originals {
    var table: Data?       // nil: none, so the filter used Apple's built-in table
    var algorithm: Int32?  // nil: no override
    var rate: Int32?       // nil: none
    var multiplier: Int32? // nil: none

    /// As `service` has them now.
    init(_ service: IOHIDServiceClient) {
        table = validTable(property(service, tableKey))
        algorithm = validAlgorithm(property(service, algorithmKey))
        rate = validNumber(property(service, rateKey))
        multiplier = validNumber(property(service, multiplierKey))
    }

    /// What a crashed run left on `service`: its backup, or Apple's defaults if only our type is there.
    /// Nil when the service isn't ours.
    init?(leftOn service: IOHIDServiceClient) {
        if let backup = property(service, backupKey) as? [String: Any], backup[typeKey] as? String == mouseType {
            table = validTable(backup[tableKey])
            algorithm = validAlgorithm(backup[algorithmKey])
            // A backup from before 0.3.2 has no rate or multiplier: the service still has its own.
            rate = validNumber(backup[rateKey] ?? property(service, rateKey))
            multiplier = validNumber(backup[multiplierKey] ?? property(service, multiplierKey))
        } else if property(service, typeKey) as? String == indexKey {
            table = nil
            algorithm = nil
            rate = validNumber(property(service, rateKey))
            multiplier = validNumber(property(service, multiplierKey))
        } else {
            return nil
        }
    }

    /// The backup for the service. Its type entry keeps it non-empty; an empty one means "not ours".
    var backup: CFDictionary {
        var backup: [String: Any] = [typeKey: mouseType]
        backup[tableKey] = table
        backup[algorithmKey] = algorithm
        backup[rateKey] = rate
        backup[multiplierKey] = multiplier
        return backup as CFDictionary
    }
}

/// `value` if it is a table the filter accepts (macos-hid.md §1.4), else nil.
private func validTable(_ value: Any?) -> Data? {
    guard let table = value as? Data, table.count > 10,
          [[0x40, 0x32, 0x30, 0x30], [0x55, 0x53, 0x42, 0x2A]].contains([UInt8](table.dropFirst(4).prefix(4)))
    else { return nil }
    return table
}

/// `value` if it is a CFNumber naming an algorithm the filter knows, else nil.
private func validAlgorithm(_ value: Any?) -> Int32? {
    validNumber(value).flatMap { (0...2).contains($0) ? $0 : nil }
}

/// `value` if it is a CFNumber, else nil.
private func validNumber(_ value: Any?) -> Int32? {
    guard let number = value as? NSNumber, CFGetTypeID(number) == CFNumberGetTypeID() else { return nil }
    return number.int32Value
}

/// The service's mouse, identified by vendor and product so its settings survive reconnecting.
private func connectedMouse(_ service: IOHIDServiceClient) -> ConnectedMouse {
    let vendor = (property(service, "VendorID") as? NSNumber)?.intValue ?? 0
    let product = (property(service, "ProductID") as? NSNumber)?.intValue ?? 0
    return ConnectedMouse(id: "\(vendor)-\(product)", name: property(service, "Product") as? String ?? String(localized: "Mouse"))
}

/// External mice only, judged as hidd sees the service: a Generic Desktop / Mouse usage, as the filter
/// itself matches; the built-in trackpad reports one too but is Built-In; trackpads use their own
/// acceleration type (macos-hid.md §1.1, §4).
private func isExternalMouse(_ service: IOHIDServiceClient) -> Bool {
    guard IOHIDServiceClientConformsTo(service, 1, 2) != 0,
          (property(service, "Built-In") as? NSNumber)?.boolValue != true else { return false }
    let type = property(service, typeKey) as? String
    return type == mouseType || type == indexKey  // a crash can leave our own type installed
}

private func property(_ service: IOHIDServiceClient, _ key: String) -> CFTypeRef? {
    IOHIDServiceClientCopyProperty(service, key as CFString)
}

/// Writes one property after checking its CF type, because a value of the wrong type can crash hidd
/// or WindowServer (macos-hid.md §2.3).
private func set(_ service: IOHIDServiceClient, _ key: String, _ value: CFTypeRef) -> Bool {
    let expected = switch key {
    case typeKey: CFStringGetTypeID()
    case tableKey: CFDataGetTypeID()
    case backupKey: CFDictionaryGetTypeID()
    default: CFNumberGetTypeID()  // the algorithm, the rate, the multiplier and our index
    }
    return CFGetTypeID(value) == expected && IOHIDServiceClientSetProperty(service, key as CFString, value)
}

/// HID event services with a Generic Desktop / Mouse usage pair, which IOHIDEventService matches
/// against its DeviceUsagePairs (IOHIDFamilyPrivate.cpp, CompareDeviceUsage). The built-in trackpad
/// is among them; `isExternalMouse` leaves it out.
private func mouseMatching() -> CFDictionary {
    ["IOProviderClass": "IOHIDEventService", "DeviceUsagePage": 1, "DeviceUsage": 2] as NSDictionary
}

/// Registry IDs of those services; hidd's service for a device carries the same ID.
private func mouseServiceIDs() -> Set<UInt64>? {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, mouseMatching(), &iterator) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    var ids = Set<UInt64>()
    while case let entry = IOIteratorNext(iterator), entry != 0 {
        var id: UInt64 = 0
        let result = IORegistryEntryGetRegistryEntryID(entry, &id)
        IOObjectRelease(entry)
        guard result == KERN_SUCCESS else { return nil }
        ids.insert(id)
    }
    return ids
}

/// Empties an IOKit notification iterator, which arms the notification again.
private func drain(_ iterator: io_iterator_t) {
    while case let entry = IOIteratorNext(iterator), entry != 0 { IOObjectRelease(entry) }
}

private typealias CreateClient = @convention(c) (CFAllocator?, Int32, CFDictionary?) -> Unmanaged<IOHIDEventSystemClient>?
private typealias CopyService = @convention(c) (IOHIDEventSystemClient, UInt64) -> Unmanaged<IOHIDServiceClient>?

/// Finds hidd's service for a registry ID. Private SPI, looked up at run time so a macOS without it
/// leaves the mice alone. Client type 2 (passive) is what System Settings' Mouse pane and IOKit's own
/// IOHIDSetParameter create; the public simple client may not set tables (macos-hid.md §2.2). A fresh
/// client per pass, because hidd may have restarted since the last one.
private func serviceLookup() -> ((UInt64) -> IOHIDServiceClient?)? {
    let everywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
    guard let create = dlsym(everywhere, "IOHIDEventSystemClientCreateWithType").map({ unsafeBitCast($0, to: CreateClient.self) }),
          let copy = dlsym(everywhere, "IOHIDEventSystemClientCopyServiceForRegistryID").map({ unsafeBitCast($0, to: CopyService.self) }),
          let client = create(kCFAllocatorDefault, 2, nil)?.takeRetainedValue()
    else { return nil }
    return { copy(client, $0)?.takeRetainedValue() }
}
