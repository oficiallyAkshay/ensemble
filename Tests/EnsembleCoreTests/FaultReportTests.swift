import Foundation
import Testing
@testable import EnsembleCore

@Suite struct FaultReportTests {
    static func good() -> [String: UsageValue] {
        FaultReport.properties(cause: .stuckRun, place: "camera.start:timeout", appVersion: "1.4.2", macOSVersion: "26.0")
    }

    @Test func aFaultWithOnlyTheListedFieldsPasses() {
        #expect(FaultAllowlist.violation(in: Self.good()) == nil)
        #expect(Set(Self.good().keys) == FaultAllowlist.names)
    }

    @Test func aFieldOutsideTheListIsRefused() throws {
        for extra in ["message", "path", "window_title", "user_name"] {
            var p = Self.good()
            p[extra] = .text("x")
            #expect(FaultAllowlist.violation(in: p) == extra)
            #expect(throws: FaultReport.Violation(property: extra)) {
                try FaultReport.body(properties: p, at: Date(), distinctID: "id", writeKey: "k")
            }
        }
    }

    @Test func aMessageAPathOrANameIsNotAPlace() {
        for bad in ["Failed to open the file", "var/log:crash", "camera:Sam", "no colon", "a:b:c", ":kind", "place:", "Camera:crash",
                    "this-place-name-is-far-too-long-x:crash"] {
            #expect(!FaultAllowlist.isPlace(bad), "\(bad)")
            var p = Self.good()
            p["code_place"] = .text(bad)
            #expect(FaultAllowlist.violation(in: p) == "code_place")
        }
        #expect(FaultAllowlist.isPlace("tracker.restart:loop"))
        var p = Self.good()
        p["cause_class"] = .text("it broke because of a thing")
        #expect(FaultAllowlist.violation(in: p) == "cause_class")
    }

    @Test func aClassIsReportedAtMostOnceAnHour() {
        var limiter = FaultLimiter()
        let t = Date(timeIntervalSince1970: 1_000_000)
        let first = limiter.allow(.crash, at: t)
        let again = limiter.allow(.crash, at: t.addingTimeInterval(3599))
        let other = limiter.allow(.loop, at: t.addingTimeInterval(10))
        let later = limiter.allow(.crash, at: t.addingTimeInterval(3600))
        #expect(first)
        #expect(!again)
        #expect(other)
        #expect(later)
    }

    @MainActor @Test func offSendsNothingAndTheTrackerLimitsTheHour() throws {
        let defaults = try #require(UserDefaults(suiteName: "fault-\(UUID().uuidString)"))
        var clock = Date(timeIntervalSince1970: 2_000_000)
        let tracker = UsageTracker(defaults: defaults, sharing: true, disclosed: true, appVersion: "1.4.2", macOSVersion: "26.0", now: { clock })
        #expect(tracker.faultBody(cause: .crash, place: "a.b:c", writeKey: "k") != nil)
        #expect(tracker.faultBody(cause: .crash, place: "a.b:c", writeKey: "k") == nil)
        #expect(tracker.faultBody(cause: .loop, place: "bad place", writeKey: "k") == nil)
        clock = clock.addingTimeInterval(3600)
        #expect(tracker.faultBody(cause: .crash, place: "a.b:c", writeKey: "k") != nil)
        tracker.setSharing(false)
        clock = clock.addingTimeInterval(7200)
        #expect(tracker.faultBody(cause: .crash, place: "a.b:c", writeKey: "k") == nil)
    }

    /// The page lists the fault event, each of its fields and `diag_schema`, and each cause class.
    @Test func theTelemetryPageListsTheFaultEventAndDiagSchema() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/telemetry.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let start = try #require(text.range(of: "## The fault event"))
        let end = try #require(text.range(of: "\n## ", range: start.upperBound..<text.endIndex))
        let section = String(text[start.upperBound..<end.lowerBound])
        #expect(section.contains("`\(FaultPolicy.eventName)`"))
        for name in FaultAllowlist.names { #expect(section.contains("`\(name)`"), "\(name)") }
        for cause in FaultCause.allCases { #expect(section.contains("`\(cause.rawValue)`"), "\(cause.rawValue)") }
        #expect(UsageAllowlist.names.contains("diag_schema"))
        #expect(text.contains("| `diag_schema` | \(UsagePolicy.diagSchema)"))
        #expect(UsagePolicy.diagSchema == FaultPolicy.schemaVersion)
    }
}
