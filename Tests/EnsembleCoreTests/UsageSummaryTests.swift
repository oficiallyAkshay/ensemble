import CryptoKit
import Foundation
import Testing
@testable import EnsembleCore

@Suite struct UsageSummaryTests {
    /// A day with every kind of count set, so each property name that can exist does.
    static func fullDay() -> UsageDay {
        var d = UsageDay(day: "2026-10-18")
        d.launches = 2; d.activeSeconds = 3_700; d.focusMoves = 9
        for e in [UsageEvent.cameraFormat(width: 640, height: 480, fps: 30)] { d.apply(e) }
        for g in UsageGesture.allCases { d.apply(.gestureAttempted(g)); d.apply(.gestureSucceeded(g)) }
        for r in SendRefusal.allCases { d.apply(.sendRefused(r)) }
        for s in SafetyStop.allCases { d.apply(.safetyStop(s)) }
        for m in SendMethod.allCases { d.apply(.sendCompleted(m)) }
        d.apply(.dictated(seconds: 600, byGesture: true)); d.apply(.dictated(seconds: 300, byGesture: false))
        d.apply(.sessionUsed(key: usageSessionKey("a"))); d.apply(.sessionUsed(key: usageSessionKey("b"))); d.apply(.sessionUsed(key: usageSessionKey("a")))
        d.newInstall = true
        return d
    }

    static func properties(_ day: UsageDay = fullDay()) -> [String: UsageValue] {
        UsageSummary.properties(for: day, appVersion: "1.4.2", macOSVersion: "26.0")
    }

    @Test func summaryHasTheFixedFieldsAndEveryCountEvenAtZero() {
        let p = Self.properties(UsageDay(day: "2026-10-18"))
        #expect(p["app_version"] == .text("1.4.2"))
        #expect(p["macos_version"] == .text("26.0"))
        #expect(p["schema_version"] == .int(1))
        #expect(p["launches"] == .int(0))
        #expect(p["active_minutes"] == .int(0))
        #expect(p["$process_person_profile"] == .flag(false))
        #expect(p["$geoip_disable"] == .flag(true))
        #expect(p["camera_width"] == nil)
        #expect(p["gesture_pinch_attempted"] == .int(0))
        #expect(p["chk"] != nil)
    }

    @Test func countsBecomeProperties() {
        let p = Self.properties()
        #expect(p["launches"] == .int(2))
        #expect(p["active_minutes"] == .int(61))
        #expect(p["focus_moves"] == .int(9))
        #expect(p["camera_width"] == .int(640))
        #expect(p["camera_height"] == .int(480))
        #expect(p["camera_fps"] == .int(30))
        #expect(p["gesture_thumbs_up_attempted"] == .int(1))
        #expect(p["gesture_scissors_succeeded"] == .int(1))
        #expect(p["sends_refused_not_in_front"] == .int(1))
        #expect(p["safety_stops_dead_man"] == .int(1))
    }

    @Test func installUseAndImpactNumbersAreReported() {
        let p = Self.properties()
        #expect(p["new_install"] == .flag(true))
        #expect(p["sends_by_thumbs_up"] == .int(1))
        #expect(p["sends_by_headphone"] == .int(1))
        #expect(p["sends_by_return_key"] == .int(1))
        #expect(p["hands_free_minutes"] == .int(10))
        #expect(p["narrated_minutes"] == .int(15))
        #expect(p["sessions_used"] == .int(2))
        let empty = Self.properties(UsageDay(day: "2026-10-18"))
        #expect(empty["new_install"] == nil)
        for name in ["hands_free_minutes", "narrated_minutes", "sessions_used", "sends_by_thumbs_up"] { #expect(empty[name] == .int(0)) }
    }

    /// A day the app ran with no dictation still carries every number on the page, as zero, and diag_schema 1.
    @Test func aDayWithNoDictationCarriesEveryNumberOnThePage() throws {
        var day = UsageDay(day: "2026-10-18")
        day.ran = true
        let p = Self.properties(day)
        #expect(p["diag_schema"] == .int(1))
        let state: Set<String> = ["camera_width", "camera_height", "camera_fps", "new_install"]
        #expect(Set(p.keys) == UsageAllowlist.names.subtracting(state))
        for (name, value) in p where !name.hasPrefix("$") && name != "chk" && name != "app_version" && name != "macos_version" {
            #expect(value == .int(name == "schema_version" || name == "diag_schema" ? 1 : 0), "\(name)")
        }
        let body = try UsageSummary.body(properties: p, day: day.day, distinctID: "id", writeKey: "k")
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let sent = try #require(json["properties"] as? [String: Any])
        #expect(sent["diag_schema"] as? Int == 1 && sent["narrated_minutes"] as? Int == 0 && sent["sends_by_thumbs_up"] as? Int == 0)
    }

    @Test func aLedgerSavedBeforeTheNewCountsStillLoads() throws {
        let old = #"{"day":"2026-10-18","launches":1,"activeSeconds":60,"cameraWidth":0,"cameraHeight":0,"cameraFPS":0,"gesturesAttempted":{},"gesturesSucceeded":{},"focusMoves":0,"sendsRefused":{},"safetyStops":{}}"#
        let day = try JSONDecoder().decode(UsageDay.self, from: Data(old.utf8))
        #expect(day.launches == 1 && day.sessionKeys.isEmpty && !day.newInstall)
    }

    /// The page lists every name the report can carry, and nothing else: each row's name, with its placeholder
    /// replaced by every value of its list, must give exactly the allowlist.
    @Test func theTelemetryPageListsExactlyTheNamesTheCodeSends() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/telemetry.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let start = try #require(text.range(of: "## What is sent"))
        let end = try #require(text.range(of: "Never sent:", range: start.upperBound..<text.endIndex))
        let section = text[start.upperBound..<end.lowerBound]
        let values: [String: [String]] = [
            "<g>": UsageGesture.allCases.map(\.rawValue), "<r>": SendRefusal.allCases.map(\.rawValue),
            "<s>": SafetyStop.allCases.map(\.rawValue), "<m>": SendMethod.allCases.map(\.rawValue),
        ]
        var listed: Set<String> = []
        for row in section.split(separator: "\n") where row.hasPrefix("| `") {
            let first = row.split(separator: "|", omittingEmptySubsequences: true)[0]
            for token in first.split(separator: "`").enumerated().filter({ $0.offset % 2 == 1 }).map(\.element) {
                let name = String(token).split(separator: " ")[0].replacingOccurrences(of: ",", with: "")
                if let marker = values.keys.first(where: { name.contains($0) }) {
                    for v in values[marker]! { listed.insert(name.replacingOccurrences(of: marker, with: v)) }
                } else { listed.insert(name) }
            }
        }
        #expect(listed.symmetricDifference(UsageAllowlist.names).sorted().isEmpty,
                "docs/telemetry.md and the code differ on \(listed.symmetricDifference(UsageAllowlist.names).sorted())")
    }

    @Test func everyPropertyThatCanExistIsAllowed() {
        let p = Self.properties()
        #expect(Set(p.keys) == UsageAllowlist.names)
        #expect(UsageAllowlist.violation(in: p) == nil)
    }

    @Test func unknownPropertiesAreRejected() throws {
        var p = Self.properties()
        p["window_title"] = .int(1)
        #expect(UsageAllowlist.violation(in: p) == "window_title")
        #expect(throws: UsageSummary.Violation(property: "window_title")) {
            try UsageSummary.body(properties: p, day: "2026-10-18", distinctID: "id", writeKey: "k")
        }
    }

    @Test func valuesMustBeNumbersOrShortWords() {
        for bad: UsageValue in [.text("a sentence with spaces"), .text("/tmp/example"), .text(""), .text(String(repeating: "a", count: 33)),
                                .text("caf\u{e9}"), .int(-1), .int(10_000_001)] {
            var p = Self.properties()
            p["app_version"] = bad
            #expect(UsageAllowlist.violation(in: p) == "app_version")
        }
    }

    @Test func noPropertyNameCanCarryPersonalData() {
        for name in UsageAllowlist.names {
            for word in ["name", "email", "path", "title", "host", "user", "text", "transcript", "image", "ip"] {
                // "ip" would also match "pinch" etc., so it is compared as a whole word below.
                if word != "ip" { #expect(!name.contains(word), "\(name) contains \(word)") }
            }
            #expect(!name.split(separator: "_").contains("ip"))
        }
    }

    /// The usage triage script keeps no list of its own: it loads this file, so a name the app can send and the file
    /// lacks would have every report that carries it thrown away.
    @Test func theTriageScriptsNamesFileMatchesTheApp() throws {
        struct Shared: Decodable { let names: [String]; let schema_version: Int; let salt: String }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/usage-names.json")
        let shared = try JSONDecoder().decode(Shared.self, from: Data(contentsOf: file))
        let differing = Set(shared.names).symmetricDifference(UsageAllowlist.names).sorted()
        #expect(differing.isEmpty, "update scripts/usage-names.json: \(differing) is on one side only")
        #expect(shared.schema_version == UsagePolicy.schemaVersion)
        #expect(shared.salt == UsageChecksum.salt)
    }

    // MARK: Checksum

    @Test func checksumIsTheDocumentedHash() {
        let p: [String: UsageValue] = ["b": .text("x"), "a": .int(1), "$geoip_disable": .flag(true), "chk": .text("ignored")]
        let digest = SHA256.hash(data: Data("ensemble-usage-1\na=1\nb=x".utf8))
        let expected = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        #expect(UsageChecksum.value(for: p) == expected)
        #expect(expected.count == 8)
    }

    @Test func checksumSeesEveryValue() {
        let p = Self.properties()
        var changed = p
        changed["launches"] = .int(3)
        #expect(UsageChecksum.value(for: changed) != p["chk"].map { v -> String in if case .text(let s) = v { return s } else { return "" } })
        #expect(UsageChecksum.value(for: p) == { if case .text(let s)? = p["chk"] { return s } else { return "" } }())
        #expect(UsageValue.flag(false).checksumText == "false")
    }

    // MARK: JSON

    @Test func bodyHasTheCaptureShape() throws {
        let day = Self.fullDay()
        let data = try UsageSummary.body(properties: Self.properties(day), day: day.day, distinctID: "11111111-2222-3333-4444-555555555555",
                                         writeKey: "write-key-placeholder")
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["api_key", "event", "distinct_id", "timestamp", "properties"])
        #expect(json["api_key"] as? String == "write-key-placeholder")
        #expect(json["event"] as? String == "daily_summary")
        #expect(json["distinct_id"] as? String == "11111111-2222-3333-4444-555555555555")
        #expect(json["timestamp"] as? String == "2026-10-18T12:00:00Z")
        let properties = try #require(json["properties"] as? [String: Any])
        #expect(properties["schema_version"] as? Int == 1)
        #expect(properties["$process_person_profile"] as? Bool == false)
        #expect(properties["$geoip_disable"] as? Bool == true)
        #expect(properties["app_version"] as? String == "1.4.2")
        #expect(properties["chk"] as? String == UsageChecksum.value(for: Self.properties(day)))
    }

    @Test func bodyCarriesNothingPersonal() throws {
        let day = Self.fullDay()
        let data = try UsageSummary.body(properties: Self.properties(day), day: day.day, distinctID: UUID().uuidString, writeKey: "write-key-placeholder")
        let text = String(decoding: data, as: UTF8.self)
        for personal in [NSUserName(), NSFullUserName(), ProcessInfo.processInfo.hostName, NSHomeDirectory(), "/" + "Users/", "@"] where !personal.isEmpty {
            #expect(!text.contains(personal), "the body contains \(personal)")
        }
    }
}
