import Foundation

/// The anonymous fault event (docs/telemetry.md, "The fault event"): one small report when the app crashes, loops, gets
/// stuck, slows down or loses a connection. It holds a cause class and a code place and nothing else: never a message,
/// a path or a name. This file is where that is enforced.
public enum FaultPolicy {
    public static let eventName = "fault"
    public static let schemaVersion = 1
    /// At most one report for each cause class in this time.
    public static let minInterval: TimeInterval = 3600
}

public enum FaultCause: String, CaseIterable, Sendable {
    case crash, loop
    case stuckRun = "stuck_run"
    case slowdown
    case failedConnection = "failed_connection"
}

public enum FaultAllowlist {
    public static let names: Set<String> = [
        "app_version", "macos_version", "schema_version", "cause_class", "code_place",
        "$process_person_profile", "$geoip_disable",
    ]

    /// `<place>:<kind>`: two short code words (lowercase letters, digits, dot, dash, underscore) around one colon.
    /// No space, slash or capital letter fits, so a message, a path or a name cannot pass.
    public static func isPlace(_ s: String) -> Bool {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        return parts.allSatisfy { (1...24).contains($0.count) && $0.allSatisfy { $0.isASCII && (($0.isLetter && $0.isLowercase) || $0.isNumber || ".-_".contains($0)) } }
    }

    /// The first property that is off the list or whose value is not allowed, nil when all pass.
    public static func violation(in properties: [String: UsageValue]) -> String? {
        for (name, value) in properties.sorted(by: { $0.key < $1.key }) {
            if !names.contains(name) { return name }
            switch (name, value) {
            case ("cause_class", .text(let s)): if FaultCause(rawValue: s) == nil { return name }
            case ("code_place", .text(let s)): if !isPlace(s) { return name }
            case ("app_version", .text(let s)), ("macos_version", .text(let s)): if !UsageAllowlist.isShortWord(s) { return name }
            case ("schema_version", .int(let n)): if n != FaultPolicy.schemaVersion { return name }
            case ("$process_person_profile", .flag), ("$geoip_disable", .flag): break
            default: return name
            }
        }
        return nil
    }
}

/// Remembers when each cause class was last reported.
public struct FaultLimiter: Equatable, Sendable {
    private var last: [FaultCause: Date] = [:]
    public init() {}

    /// True and remembered when `cause` may be reported now.
    public mutating func allow(_ cause: FaultCause, at now: Date) -> Bool {
        if let before = last[cause], now.timeIntervalSince(before) >= 0, now.timeIntervalSince(before) < FaultPolicy.minInterval { return false }
        last[cause] = now
        return true
    }
}

public enum FaultReport {
    public struct Violation: Error, Equatable { public let property: String }

    public static func properties(cause: FaultCause, place: String, appVersion: String, macOSVersion: String) -> [String: UsageValue] {
        [
            "app_version": .text(appVersion), "macos_version": .text(macOSVersion),
            "schema_version": .int(FaultPolicy.schemaVersion),
            "cause_class": .text(cause.rawValue), "code_place": .text(place),
            "$process_person_profile": .flag(false), "$geoip_disable": .flag(true),
        ]
    }

    /// The request body. Throws, and so sends nothing, when a property is off the list.
    public static func body(properties: [String: UsageValue], at date: Date, distinctID: String, writeKey: String) throws -> Data {
        if let name = FaultAllowlist.violation(in: properties) { throw Violation(property: name) }
        struct Body: Encodable {
            let api_key: String
            let event: String
            let distinct_id: String
            let timestamp: String
            let properties: [String: UsageValue]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let stamp = ISO8601DateFormatter().string(from: date)
        return try encoder.encode(Body(api_key: writeKey, event: FaultPolicy.eventName, distinct_id: distinctID, timestamp: stamp, properties: properties))
    }
}
