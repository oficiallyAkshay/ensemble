#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation

/// The anonymous usage report: what is counted, the fixed list of property names it may carry, the checksum and
/// the exact JSON that is sent. The list of names is public in docs/telemetry.md; this file is where it is enforced.
public enum UsagePolicy {
    /// Whether usage sharing starts on for an install that has not chosen. The one place to change the default.
    public static let sharingDefault = true
    public static let eventName = "daily_summary"
    public static let schemaVersion = 1
    /// The version of the fault event that goes with this report (FaultPolicy).
    public static let diagSchema = 1
    /// The least time between two sends, how often the app looks whether one is due, and how long counts that could
    /// not be sent are kept.
    public static let sendInterval: TimeInterval = 3600
    public static let checkInterval: TimeInterval = 300
    public static let keepDays = 7
}

/// A property value: a number or a short word, never free text.
public enum UsageValue: Equatable, Sendable, Encodable {
    case int(Int)
    case text(String)
    case flag(Bool)

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let n): try container.encode(n)
        case .text(let s): try container.encode(s)
        case .flag(let b): try container.encode(b)
        }
    }

    /// The text the checksum reads, so the analysis job can rebuild it from the JSON.
    var checksumText: String {
        switch self {
        case .int(let n): return String(n)
        case .text(let s): return s
        case .flag(let b): return b ? "true" : "false"
        }
    }
}

/// The counts of one local day, or the part of them that one send carries. Only counts and the camera format live here.
public struct UsageDay: Codable, Equatable, Sendable {
    /// Local calendar day, "2026-10-18".
    public var day: String
    public var launches = 0
    public var activeSeconds = 0
    public var cameraWidth = 0
    public var cameraHeight = 0
    public var cameraFPS = 0
    public var gesturesAttempted: [String: Int] = [:]
    public var gesturesSucceeded: [String: Int] = [:]
    public var focusMoves = 0
    public var sendsRefused: [String: Int] = [:]
    public var safetyStops: [String: Int] = [:]
    /// The first day this install counted anything.
    public var newInstall = false
    public var sendsBy: [String: Int] = [:]
    public var narratedSeconds = 0
    public var handsFreeSeconds = 0
    /// `usageSessionKey`s of the sessions used today; only their number is reported.
    public var sessionKeys: Set<Int> = []
    /// The app was running on this day, with or without a launch, camera time or dictation. A menu bar app left
    /// running for days has no launch and no camera time on the days after the first; such a day still gets its report.
    public var ran = false

    public init(day: String) { self.day = day }

    // A ledger saved before these counts existed still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        launches = try c.decodeIfPresent(Int.self, forKey: .launches) ?? 0
        activeSeconds = try c.decodeIfPresent(Int.self, forKey: .activeSeconds) ?? 0
        cameraWidth = try c.decodeIfPresent(Int.self, forKey: .cameraWidth) ?? 0
        cameraHeight = try c.decodeIfPresent(Int.self, forKey: .cameraHeight) ?? 0
        cameraFPS = try c.decodeIfPresent(Int.self, forKey: .cameraFPS) ?? 0
        gesturesAttempted = try c.decodeIfPresent([String: Int].self, forKey: .gesturesAttempted) ?? [:]
        gesturesSucceeded = try c.decodeIfPresent([String: Int].self, forKey: .gesturesSucceeded) ?? [:]
        focusMoves = try c.decodeIfPresent(Int.self, forKey: .focusMoves) ?? 0
        sendsRefused = try c.decodeIfPresent([String: Int].self, forKey: .sendsRefused) ?? [:]
        safetyStops = try c.decodeIfPresent([String: Int].self, forKey: .safetyStops) ?? [:]
        newInstall = try c.decodeIfPresent(Bool.self, forKey: .newInstall) ?? false
        sendsBy = try c.decodeIfPresent([String: Int].self, forKey: .sendsBy) ?? [:]
        narratedSeconds = try c.decodeIfPresent(Int.self, forKey: .narratedSeconds) ?? 0
        handsFreeSeconds = try c.decodeIfPresent(Int.self, forKey: .handsFreeSeconds) ?? 0
        sessionKeys = try c.decodeIfPresent(Set<Int>.self, forKey: .sessionKeys) ?? []
        ran = try c.decodeIfPresent(Bool.self, forKey: .ran) ?? false
    }

    /// A day with no launch and no active time is not worth a report.
    var isWorthReporting: Bool { ran || launches > 0 || activeSeconds > 0 }

    /// Nothing to add up. The camera format is a state, not a count, and alone is no reason to send.
    var isEmpty: Bool {
        launches == 0 && activeSeconds == 0 && focusMoves == 0 && narratedSeconds == 0 && handsFreeSeconds == 0
            && gesturesAttempted.isEmpty && gesturesSucceeded.isEmpty && sendsRefused.isEmpty && safetyStops.isEmpty
            && sendsBy.isEmpty && sessionKeys.isEmpty && !newInstall && !ran
    }

    /// What this day holds beyond `sent`. Times are cut to whole minutes first, because the report is in minutes: the
    /// seconds left over wait for the minute to fill, so the parts add up to the day.
    func increment(since sent: UsageDay?) -> UsageDay {
        let old = sent ?? UsageDay(day: day)
        func minutes(_ now: Int, _ then: Int) -> Int { max(0, now / 60 * 60 - then) }
        func counts(_ now: [String: Int], _ then: [String: Int]) -> [String: Int] {
            now.reduce(into: [:]) { out, entry in
                let n = entry.value - (then[entry.key] ?? 0)
                if n > 0 { out[entry.key] = n }
            }
        }
        var part = self
        part.launches = max(0, launches - old.launches)
        part.activeSeconds = minutes(activeSeconds, old.activeSeconds)
        part.gesturesAttempted = counts(gesturesAttempted, old.gesturesAttempted)
        part.gesturesSucceeded = counts(gesturesSucceeded, old.gesturesSucceeded)
        part.focusMoves = max(0, focusMoves - old.focusMoves)
        part.sendsRefused = counts(sendsRefused, old.sendsRefused)
        part.safetyStops = counts(safetyStops, old.safetyStops)
        part.newInstall = newInstall && !old.newInstall
        part.sendsBy = counts(sendsBy, old.sendsBy)
        part.narratedSeconds = minutes(narratedSeconds, old.narratedSeconds)
        part.handsFreeSeconds = minutes(handsFreeSeconds, old.handsFreeSeconds)
        part.sessionKeys = sessionKeys.subtracting(old.sessionKeys)
        part.ran = ran && !old.ran
        return part
    }

    /// Adds a part that was sent to what was sent before it.
    mutating func add(_ part: UsageDay) {
        launches += part.launches
        activeSeconds += part.activeSeconds
        cameraWidth = part.cameraWidth
        cameraHeight = part.cameraHeight
        cameraFPS = part.cameraFPS
        gesturesAttempted.merge(part.gesturesAttempted, uniquingKeysWith: +)
        gesturesSucceeded.merge(part.gesturesSucceeded, uniquingKeysWith: +)
        focusMoves += part.focusMoves
        sendsRefused.merge(part.sendsRefused, uniquingKeysWith: +)
        safetyStops.merge(part.safetyStops, uniquingKeysWith: +)
        newInstall = newInstall || part.newInstall
        sendsBy.merge(part.sendsBy, uniquingKeysWith: +)
        narratedSeconds += part.narratedSeconds
        handsFreeSeconds += part.handsFreeSeconds
        sessionKeys.formUnion(part.sessionKeys)
        ran = ran || part.ran
    }

    mutating func apply(_ event: UsageEvent) {
        switch event {
        case .launch: launches += 1
        case .gestureAttempted(let g): gesturesAttempted[g.rawValue, default: 0] += 1
        case .gestureSucceeded(let g): gesturesSucceeded[g.rawValue, default: 0] += 1
        case .sendRefused(let r): sendsRefused[r.rawValue, default: 0] += 1
        case .safetyStop(let s): safetyStops[s.rawValue, default: 0] += 1
        case .focusMoved: focusMoves += 1
        case .cameraFormat(let w, let h, let fps): cameraWidth = w; cameraHeight = h; cameraFPS = fps
        case .sendCompleted(let m): sendsBy[m.rawValue, default: 0] += 1
        case .dictated(let seconds, let byGesture):
            narratedSeconds += max(0, seconds)
            if byGesture { handsFreeSeconds += max(0, seconds) }
        case .sessionUsed(let key): sessionKeys.insert(key)
        }
    }
}

/// Which names may be sent, and what their values may look like.
public enum UsageAllowlist {
    static let fixed: Set<String> = [
        "app_version", "macos_version", "schema_version", "launches", "active_minutes", "focus_moves",
        "camera_width", "camera_height", "camera_fps", "chk", "new_install", "narrated_minutes", "hands_free_minutes",
        "sessions_used", "diag_schema", "$process_person_profile", "$geoip_disable",
    ]

    /// Every name a summary can carry: the fixed ones, and one count for each gesture, send refusal and safety stop.
    public static var names: Set<String> {
        var all = fixed
        for g in UsageGesture.allCases { all.insert("gesture_\(g.rawValue)_attempted"); all.insert("gesture_\(g.rawValue)_succeeded") }
        for r in SendRefusal.allCases { all.insert("sends_refused_\(r.rawValue)") }
        for s in SafetyStop.allCases { all.insert("safety_stops_\(s.rawValue)") }
        for m in SendMethod.allCases { all.insert("sends_by_\(m.rawValue)") }
        return all
    }

    /// Words only: letters, digits, dot, dash, underscore, at most 32 of them. A version like "1.4.2" or "26.0.1" fits;
    /// a name, a path, a title or a sentence does not.
    static func isShortWord(_ s: String) -> Bool {
        (1...32).contains(s.count) && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_".contains($0)) }
    }

    /// The first property that is not on the list or whose value is not a number or a short word, nil when all pass.
    public static func violation(in properties: [String: UsageValue]) -> String? {
        let allowed = names
        for (name, value) in properties.sorted(by: { $0.key < $1.key }) {
            if !allowed.contains(name) { return name }
            switch value {
            case .int(let n) where !(0...10_000_000).contains(n): return name
            case .text(let s) where !isShortWord(s): return name
            default: break
            }
        }
        return nil
    }
}

#if canImport(CryptoKit)
public enum UsageChecksum {
    /// Public on purpose. The checksum only stops a casual copy-paste of an event into the project; anyone who reads
    /// this file can forge it (docs/telemetry.md).
    static let salt = "ensemble-usage-1"

    /// First 8 hex digits of SHA-256 over the salt and the sorted `name=value` lines of every property that is not
    /// `chk` and does not start with `$`.
    public static func value(for properties: [String: UsageValue]) -> String {
        let lines = properties.filter { $0.key != "chk" && !$0.key.hasPrefix("$") }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.checksumText)" }
        let digest = SHA256.hash(data: Data(([salt] + lines).joined(separator: "\n").utf8))
        return digest.prefix(4).map { String(format: "%02x", $0) }.joined()
    }
}

public enum UsageSummary {
    public struct Violation: Error, Equatable { public let property: String }

    /// The properties for one day's part. Every count is present, a zero as 0; the camera format is left out until a
    /// camera has run.
    public static func properties(for day: UsageDay, appVersion: String, macOSVersion: String) -> [String: UsageValue] {
        var p: [String: UsageValue] = [
            "app_version": .text(appVersion),
            "macos_version": .text(macOSVersion),
            "schema_version": .int(UsagePolicy.schemaVersion),
            "diag_schema": .int(UsagePolicy.diagSchema),
            "launches": .int(day.launches),
            "active_minutes": .int(day.activeSeconds / 60),
            "$process_person_profile": .flag(false),
            "$geoip_disable": .flag(true),
        ]
        // Every number is always present, a zero as 0: a day without dictation still carries the whole list, so the
        // analysis never has to tell a missing count from a zero. The camera format is a state, left out until a
        // camera has run.
        func put(_ name: String, _ n: Int) { p[name] = .int(n) }
        func putState(_ name: String, _ n: Int) { if n > 0 { p[name] = .int(n) } }
        put("focus_moves", day.focusMoves)
        putState("camera_width", day.cameraWidth)
        putState("camera_height", day.cameraHeight)
        putState("camera_fps", day.cameraFPS)
        for g in UsageGesture.allCases {
            put("gesture_\(g.rawValue)_attempted", day.gesturesAttempted[g.rawValue] ?? 0)
            put("gesture_\(g.rawValue)_succeeded", day.gesturesSucceeded[g.rawValue] ?? 0)
        }
        for r in SendRefusal.allCases { put("sends_refused_\(r.rawValue)", day.sendsRefused[r.rawValue] ?? 0) }
        for s in SafetyStop.allCases { put("safety_stops_\(s.rawValue)", day.safetyStops[s.rawValue] ?? 0) }
        for m in SendMethod.allCases { put("sends_by_\(m.rawValue)", day.sendsBy[m.rawValue] ?? 0) }
        put("narrated_minutes", day.narratedSeconds / 60)
        put("hands_free_minutes", day.handsFreeSeconds / 60)
        put("sessions_used", day.sessionKeys.count)
        if day.newInstall { p["new_install"] = .flag(true) }
        p["chk"] = .text(UsageChecksum.value(for: p))
        return p
    }

    /// The request body, byte for byte. The sender and "Show what would be sent" both come here, so the display cannot
    /// drift from what goes out. Throws, and so sends nothing, when a property is not on the allowlist.
    public static func body(properties: [String: UsageValue], day: String, sequence: Int = 0, distinctID: String,
                            writeKey: String) throws -> Data {
        if let name = UsageAllowlist.violation(in: properties) { throw Violation(property: name) }
        struct Body: Encodable {
            let api_key: String
            let event: String
            let distinct_id: String
            let timestamp: String
            let properties: [String: UsageValue]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(Body(api_key: writeKey, event: UsagePolicy.eventName, distinct_id: distinctID,
                                       timestamp: timestamp(ofDay: day, sequence: sequence), properties: properties))
    }

    /// Noon UTC on the day's date, so the event lands on that calendar date in any time zone, plus one second for each
    /// event already sent for that day, so two events of one day never share a timestamp. It does not say when in the
    /// day anything happened.
    static func timestamp(ofDay day: String, sequence: Int) -> String {
        day + String(format: "T12:%02d:%02dZ", sequence / 60 % 60, sequence % 60)
    }
}
#endif
