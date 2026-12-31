import Foundation
import Testing
@testable import EnsembleCore

@MainActor @Suite struct UsageTrackerTests {
    /// A tracker on its own defaults suite and a clock the test moves.
    @MainActor final class Rig {
        var date = Date(timeIntervalSince1970: 1_792_000_000)   // 2026-10-14 in GMT
        let suite = "usage-test-" + UUID().uuidString
        let defaults: UserDefaults
        var calendar = Calendar(identifier: .gregorian)
        init() {
            calendar.timeZone = TimeZone(identifier: "GMT")!
            defaults = UserDefaults(suiteName: suite)!
        }
        func tracker(sharing: Bool = true) -> UsageTracker {
            UsageTracker(defaults: defaults, sharing: sharing, appVersion: "1.4.2", macOSVersion: "26.0", calendar: calendar, now: { self.date })
        }
        func advance(days: Double = 0, hours: Double = 0, seconds: Double = 0) {
            date = date.addingTimeInterval(days * 86_400 + hours * 3_600 + seconds)
        }
        deinit { defaults.removePersistentDomain(forName: suite) }
    }

    @Test func onlyTheFirstDayOfAnInstallIsFlaggedNew() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        rig.advance(days: 1); t.count(.launch)
        rig.advance(days: 1)
        let days = t.daysToSend()
        #expect(days.map(\.newInstall) == [true, false, false])   // the third is the day the app ran just now
    }

    /// A menu bar app left running has no launch and no camera time on the days after the first: each still reports.
    @Test func everyDayTheAppRanIsReportedEvenWithNothingCounted() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        for part in t.daysToSend() { t.markSent(part) }
        rig.advance(days: 1)                                  // nothing counted on 10-15
        _ = t.daysToSend()                                    // the app checks on 10-15: it ran that day
        rig.advance(days: 1)                                  // and on 10-16, with nothing counted either
        let days = t.daysToSend()
        #expect(days.map(\.day) == ["2026-10-15", "2026-10-16"])
        #expect(days.allSatisfy { $0.launches == 0 && $0.activeSeconds == 0 })
        let p = UsageSummary.properties(for: days[0], appVersion: "1.4.2", macOSVersion: "26.0")
        #expect(p["narrated_minutes"] == .int(0) && p["diag_schema"] == .int(1))
    }

    @Test func aSessionIsCountedOncePerDayWithoutKeepingItsId() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        t.count(.sessionUsed(key: usageSessionKey("s1"))); t.count(.sessionUsed(key: usageSessionKey("s1"))); t.count(.sessionUsed(key: usageSessionKey("s2")))
        #expect(t.todaySoFar.sessionKeys.count == 2)
        #expect(usageSessionKey("s1") == usageSessionKey("s1") && usageSessionKey("s1") != usageSessionKey("s2"))
    }

    @Test func aNewDayClosesTheOneBefore() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch); t.count(.gestureAttempted(.pinch)); t.count(.gestureSucceeded(.pinch))
        rig.advance(days: 1)
        let days = t.daysToSend()
        #expect(days.map(\.day) == ["2026-10-14", "2026-10-15"])   // the new day too: the app ran on it
        #expect(days.first?.launches == 1)
        #expect(days.first?.gesturesSucceeded["pinch"] == 1)
        #expect(t.todaySoFar.day == "2026-10-15")
    }

    @Test func nothingIsSentUntilTheNoticeHasBeenShown() {
        let rig = Rig()
        let t = UsageTracker(defaults: rig.defaults, sharing: true, disclosed: false, appVersion: "1.4.2", macOSVersion: "26.0",
                             calendar: rig.calendar, now: { rig.date })
        t.count(.launch)
        rig.advance(days: 1)
        #expect(t.daysToSend().isEmpty)           // a finished day waits for the notice
        t.setDisclosed(true)
        #expect(t.daysToSend().map(\.day) == ["2026-10-14", "2026-10-15"])
    }

    @Test func aDayWithOnlyAFocusMoveIsStillReported() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.focusMoved)
        rig.advance(days: 1)
        #expect(t.daysToSend().map(\.day) == ["2026-10-14", "2026-10-15"])
    }

    @Test func aSentDayIsNotSentAgain() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        rig.advance(days: 1)
        t.markSent(t.daysToSend()[0])
        #expect(t.daysToSend().isEmpty)
        // Counting resumes on the new day and a later day is reported; the sent one stays gone.
        t.count(.launch)
        rig.advance(days: 1)
        #expect(t.daysToSend().map(\.day) == ["2026-10-15", "2026-10-16"])
    }

    @Test func twoHourlySendsInOneDayAddUpToTheDay() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch); t.count(.gestureAttempted(.pinch)); t.count(.sessionUsed(key: 1))
        t.count(.dictated(seconds: 90, byGesture: true))
        let first = t.daysToSend()                           // today, the same day
        #expect(first.map(\.day) == ["2026-10-14"])
        t.markSent(first[0])

        t.count(.gestureSucceeded(.pinch)); t.count(.sessionUsed(key: 1)); t.count(.sessionUsed(key: 2))
        t.count(.dictated(seconds: 40, byGesture: true))
        rig.advance(seconds: UsagePolicy.sendInterval - 1)
        #expect(t.daysToSend().isEmpty)                      // at most once an hour
        rig.advance(seconds: 1)
        let second = t.daysToSend()
        #expect(second.count == 1)
        t.markSent(second[0])

        let parts = first + second
        #expect(parts.map(\.launches) == [1, 0])
        #expect(parts.map(\.newInstall) == [true, false])
        #expect(parts.map { $0.gesturesAttempted["pinch"] ?? 0 } == [1, 0])
        #expect(parts.map { $0.gesturesSucceeded["pinch"] ?? 0 } == [0, 1])
        #expect(parts.map(\.sessionKeys.count) == [1, 1])     // session 1 is counted once
        #expect(parts.map { $0.narratedSeconds / 60 } == [1, 1])   // 130 seconds are 2 minutes
        #expect(t.todaySoFar.launches == 1)                  // the day itself keeps its counts
        #expect(t.unsentToday.launches == 0)

        rig.advance(hours: 2)
        #expect(t.daysToSend().isEmpty)                      // nothing new, nothing sent
    }

    @Test func aFailedSendKeepsItsCounts() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        #expect(t.daysToSend().count == 1)                   // the send fails and nothing is marked
        t.count(.focusMoved)
        rig.advance(seconds: 60)
        #expect(t.daysToSend().isEmpty)                      // no tight retry loop, also after a relaunch
        #expect(rig.tracker().daysToSend().isEmpty)
        rig.advance(seconds: UsagePolicy.sendInterval)
        let again = rig.tracker().daysToSend()               // unsent counts go at a later launch
        #expect(again.map(\.launches) == [1])
        #expect(again.map(\.focusMoves) == [1])
        rig.advance(seconds: -7_200)
        #expect(t.daysToSend().count == 1)                   // a clock set back does not stall the checks
    }

    @Test func nothingIsCountedTwiceAcrossMidnight() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch); t.count(.focusMoved)
        t.markSent(t.daysToSend()[0])
        t.count(.focusMoved)                                 // after the send, before midnight
        rig.advance(days: 1)
        t.count(.launch)
        let parts = t.daysToSend()
        #expect(parts.map(\.day) == ["2026-10-14", "2026-10-15"])
        #expect(parts.map(\.launches) == [0, 1])
        #expect(parts.map(\.focusMoves) == [1, 0])
        #expect(parts.map(\.newInstall) == [false, false])
        parts.forEach(t.markSent)
        rig.advance(hours: 2)
        #expect(t.daysToSend().isEmpty)

        rig.advance(days: -1, hours: -2); t.count(.focusMoved)   // the clock set back to the day already sent
        rig.advance(hours: 2)
        let back = t.daysToSend()
        #expect(back.map(\.launches) == [0] && back.map(\.focusMoves) == [1])
    }

    @Test func sessionKeysAreNotKeptOnceTheirDayIsSent() throws {
        let rig = Rig(); let t = rig.tracker()
        func stored() throws -> String {
            String(decoding: try #require(rig.defaults.data(forKey: "usageLedger")), as: UTF8.self)
        }
        t.count(.launch); t.count(.sessionUsed(key: 987_654_321))
        t.markSent(t.daysToSend()[0])
        #expect(try stored().contains("987654321"))          // still today: needed to count the session once
        rig.advance(days: 1); t.count(.launch)
        _ = t.daysToSend()
        #expect(try !stored().contains("987654321"))
    }

    @Test func aClockSetBackToAnUnsentDayCarriesOnWithItsCounts() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)                                     // never sent
        rig.advance(days: 1); t.count(.launch)
        rig.advance(days: -1); t.count(.launch)
        let parts = t.daysToSend()
        #expect(parts.map(\.day) == ["2026-10-15", "2026-10-14"])
        #expect(parts.map(\.launches) == [1, 2])
    }

    @Test func aSendInTheAirWhenSharingGoesOffLeavesNothing() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        let part = t.daysToSend()[0]
        t.setSharing(false); t.setSharing(true)
        t.markSent(part)
        t.count(.launch)
        #expect(t.unsentToday.launches == 1)
    }

    @Test func aLedgerFromBeforeHourlySendsGoesOutOnce() {
        let rig = Rig()
        let old = """
        {"today":{"day":"2026-10-14","launches":2},"finished":[{"day":"2026-10-12","launches":1,"newInstall":true}],"lastSent":"2026-10-11"}
        """
        rig.defaults.set(Data(old.utf8), forKey: "usageLedger")
        let t = rig.tracker()
        let parts = t.daysToSend()
        #expect(parts.map(\.day) == ["2026-10-12", "2026-10-14"])
        #expect(parts.map(\.launches) == [1, 2])
        parts.forEach(t.markSent)
        rig.advance(hours: 2)
        #expect(rig.tracker().daysToSend().isEmpty)
    }

    @Test func eventsOfOneDayHaveTheirOwnTimestamps() throws {
        let rig = Rig(); let t = rig.tracker()
        func stamp(_ day: UsageDay) throws -> String {
            let json = try #require(JSONSerialization.jsonObject(with: t.requestBody(for: day, writeKey: "k")) as? [String: Any])
            return try #require(json["timestamp"] as? String)
        }
        t.count(.launch)
        let first = t.daysToSend()[0]
        #expect(try stamp(first) == "2026-10-14T12:00:00Z")
        t.markSent(first)
        t.count(.launch)
        #expect(try stamp(t.unsentToday) == "2026-10-14T12:00:01Z")
        t.resetInstallID()                                   // the number must not link the new id to the old
        #expect(try stamp(t.unsentToday) == "2026-10-14T12:00:00Z")
    }

    @Test func aSummaryOlderThanSevenDaysIsDropped() {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)                                     // 2026-10-14
        rig.advance(days: 8)                                 // on the 22nd the 14th is 8 days old
        #expect(t.daysToSend().map(\.day) == ["2026-10-22"])   // only the day the app runs now

        let seven = Rig(); let u = seven.tracker()
        u.count(.launch)
        seven.advance(days: 7)
        #expect(u.daysToSend().count == 2)        // exactly 7 days old is still kept, with today
    }

    @Test func offDeletesEverythingAndRecordsNothing() throws {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch)
        _ = try t.requestBody(for: t.todaySoFar, writeKey: "k")   // creates the install id
        #expect(rig.defaults.data(forKey: "usageLedger") != nil)
        #expect(rig.defaults.string(forKey: "usageInstallID") != nil)

        t.setSharing(false)
        #expect(rig.defaults.data(forKey: "usageLedger") == nil)
        #expect(rig.defaults.string(forKey: "usageInstallID") == nil)
        t.count(.launch); t.activeTick(); t.activeTick(); t.flush(); t.markSent(UsageDay(day: "2026-10-14")); t.resetInstallID()
        rig.advance(days: 1)
        #expect(t.daysToSend().isEmpty)
        #expect(rig.defaults.data(forKey: "usageLedger") == nil)
        #expect(rig.defaults.string(forKey: "usageInstallID") == nil)
        t.setSharing(false)                                  // already off: nothing changes

        t.setSharing(true)                                   // on again starts from nothing
        #expect(t.todaySoFar.launches == 0)
    }

    @Test func startingOffClearsWhatAnEarlierRunLeft() {
        let rig = Rig()
        rig.tracker().count(.launch)
        #expect(rig.defaults.data(forKey: "usageLedger") != nil)
        _ = rig.tracker(sharing: false)
        #expect(rig.defaults.data(forKey: "usageLedger") == nil)
    }

    @Test func countsSurviveARelaunch() {
        let rig = Rig()
        rig.tracker().count(.launch)
        let again = rig.tracker()
        again.count(.focusMoved)
        #expect(again.todaySoFar.launches == 1)
        #expect(again.todaySoFar.focusMoves == 1)
        again.flush()
    }

    @Test func aDamagedStoreStartsFresh() {
        let rig = Rig()
        rig.defaults.set(Data("not json".utf8), forKey: "usageLedger")
        #expect(rig.tracker().todaySoFar.launches == 0)
    }

    @Test func installIdIsMadeAtFirstSendKeptAndReset() throws {
        let rig = Rig(); let t = rig.tracker()
        func id(_ data: Data) throws -> String {
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return try #require(json["distinct_id"] as? String)
        }
        let preview = try t.requestBody(for: t.todaySoFar, writeKey: "k", preview: true)
        #expect(try id(preview) == "assigned-at-first-send")
        #expect(rig.defaults.string(forKey: "usageInstallID") == nil)

        let first = try id(t.requestBody(for: t.todaySoFar, writeKey: "k"))
        #expect(UUID(uuidString: first) != nil)
        #expect(try id(t.requestBody(for: t.todaySoFar, writeKey: "k")) == first)

        t.resetInstallID()
        let second = try id(t.requestBody(for: t.todaySoFar, writeKey: "k"))
        #expect(UUID(uuidString: second) != nil)
        #expect(second != first)
    }

    @Test func thePreviewIsTheSentBody() throws {
        let rig = Rig(); let t = rig.tracker()
        t.count(.launch); t.count(.sendRefused(.emptyDraft))
        let sent = try t.requestBody(for: t.todaySoFar, writeKey: "k")
        #expect(try t.requestBody(for: t.todaySoFar, writeKey: "k", preview: true) == sent)
    }

    @Test func activeTimeAddsWholeSecondsAndSkipsGaps() {
        let rig = Rig(); let t = rig.tracker()
        t.activeTick()                                        // the first tick only starts the clock
        for _ in 0..<120 { rig.advance(seconds: 1); t.activeTick() }
        #expect(t.todaySoFar.activeSeconds == 120)
        rig.advance(seconds: 0.2); t.activeTick()             // too soon: ignored, the clock is not moved
        #expect(t.todaySoFar.activeSeconds == 120)
        rig.advance(seconds: 30); t.activeTick()              // asleep or away: nothing added
        #expect(t.todaySoFar.activeSeconds == 120)
        rig.advance(seconds: -10); t.activeTick()             // the clock moved back: nothing added
        rig.advance(seconds: 1); t.activeTick()
        #expect(t.todaySoFar.activeSeconds == 121)
    }

    @Test func everyEventKindIsCounted() {
        let rig = Rig(); let t = rig.tracker()
        let events: [UsageEvent] = [.launch, .gestureAttempted(.peace), .gestureSucceeded(.peace), .sendRefused(.busy),
                                    .safetyStop(.noFace), .focusMoved, .cameraFormat(width: 1280, height: 720, fps: 30)]
        events.forEach(t.count)
        let d = t.todaySoFar
        #expect(d.launches == 1 && d.focusMoves == 1)
        #expect(d.gesturesAttempted == ["peace": 1] && d.gesturesSucceeded == ["peace": 1])
        #expect(d.sendsRefused == ["busy": 1] && d.safetyStops == ["no_face": 1])
        #expect((d.cameraWidth, d.cameraHeight, d.cameraFPS) == (1280, 720, 30))
    }

    @Test func ledgerAgeReadsDates() {
        #expect(UsageLedger.age(of: "2026-10-14", on: "2026-10-21") == 7)
        #expect(UsageLedger.age(of: "2026-12-30", on: "2027-01-02") == 3)
        #expect(UsageLedger.age(of: "garbage", on: "2026-10-21") == 0)
    }
}

@Suite struct UsageClassifierTests {
    @Test func sendRefusalsMapFromTheRealRules() {
        #expect(SendRefusal.classify(SendRules.refusal(spokenAgo: nil, inputAge: 100)!) == .nothingDictated)
        #expect(SendRefusal.classify(SendRules.frontRefusal(claudeInFront: false)!) == .notInFront)
        #expect(SendRefusal.classify(SendRules.typedRefusal(spokenAgo: 10, inputAge: 1)!) == .typedOrClicked)
    }

    @Test func sendRefusalsMapFromTheNoticesTheAppShows() {
        let notices: [(String, SendRefusal)] = [
            ("Not sent: You just typed or clicked", .typedOrClicked),
            ("Not sent: The draft is empty", .emptyDraft),
            ("Not sent: Could not read the dictated session's message box", .claudeNotReady),
            ("Not sent: Claude is still generating", .claudeNotReady),
            ("Not sent: Send button is disabled", .claudeNotReady),
            ("Not sent: the dictated session is no longer where it was", .claudeNotReady),
            ("Not sent: the draft changed after the countdown started", .claudeNotReady),
            ("Not sent: composer not found", .claudeNotReady),
            ("Not sent: Another app is using a microphone", .otherMicrophone),
            ("Send ignored: busy (still listening)", .busy),
            ("Send dropped: something else started", .busy),
            ("Send ignored: a step is still in flight", .busy),
            ("Not sent: No face in view", .noFace),
            ("Not sent: Camera is covered", .cameraCovered),
            ("Not sent: The screen is locked", .screenLocked),
            ("Not sent: the stop was not confirmed", .stopUnconfirmed),
            ("Not sent: Ensemble is off", .turnedOff),
            ("Send is off in Settings", .turnedOff),
            ("Not sent: something unforeseen", .other),
        ]
        for (notice, reason) in notices { #expect(SendRefusal.classify(notice) == reason, "\(notice)") }
    }
}

#if canImport(CryptoKit)
/// The released app's path from the shipped defaults to a body PostHog takes (docs/telemetry.md).
@MainActor @Suite struct ShippedUsageReportTests {
    private func documentedNames() throws -> Set<String> {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/telemetry.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let values: [String: [String]] = [
            "<g>": UsageGesture.allCases.map(\.rawValue), "<r>": SendRefusal.allCases.map(\.rawValue),
            "<s>": SafetyStop.allCases.map(\.rawValue), "<m>": SendMethod.allCases.map(\.rawValue),
        ]
        var listed: Set<String> = []
        for row in text.split(separator: "\n") where row.hasPrefix("| `") {
            let first = row.split(separator: "|", omittingEmptySubsequences: true)[0]
            for token in first.split(separator: "`").enumerated().filter({ $0.offset % 2 == 1 }).map(\.element) {
                let name = String(token).split(separator: " ")[0].replacingOccurrences(of: ",", with: "")
                if let marker = values.keys.first(where: { name.contains($0) }) {
                    for v in values[marker]! { listed.insert(name.replacingOccurrences(of: marker, with: v)) }
                } else { listed.insert(name) }
            }
        }
        return listed
    }

    @Test func aDayTheAppRanBuildsAcceptedBodyFromShippedDefaults() throws {
        let rig = UsageTrackerTests.Rig()
        // Sharing from the shipped default; the notice was shown once, as the menu panel does.
        let t = UsageTracker(defaults: rig.defaults, sharing: UsagePolicy.sharingDefault, disclosed: false, appVersion: "0.2.69",
                             macOSVersion: "15.2", calendar: rig.calendar, now: { rig.date })
        t.setDisclosed(UsagePolicy.noticeShown(shown: true, dismissed: false))
        t.count(.launch)
        let days = t.daysToSend()
        #expect(days.map(\.day) == ["2026-10-14"])
        let body = try t.requestBody(for: try #require(days.first), writeKey: "test-key")
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let properties = try #require(json["properties"] as? [String: Any])
        #expect(properties["diag_schema"] as? Int == 1)
        let documented = try documentedNames()
        #expect(Set(properties.keys).subtracting(documented).isEmpty, "not in docs/telemetry.md: \(Set(properties.keys).subtracting(documented).sorted())")
    }

    @Test func anInstallThatDismissedTheNoticeBeforeTheShownFlagStillSends() {
        #expect(UsagePolicy.noticeShown(shown: false, dismissed: true))
        #expect(!UsagePolicy.noticeShown(shown: false, dismissed: false))
    }

    @Test func aDroppedSendLeavesACountOfItsReason() {
        let rig = UsageTrackerTests.Rig()
        let t = UsageTracker(defaults: rig.defaults, sharing: true, disclosed: false, appVersion: "0.2.69", macOSVersion: "15.2",
                             calendar: rig.calendar, now: { rig.date })
        t.count(.launch)
        #expect(t.daysToSend().isEmpty)
        #expect(t.drops["no_notice"] == 1)
        t.recordDrop(.http(503)); t.recordDrop(.http(503)); t.recordDrop(.refusedProperty)
        #expect(t.drops["http_503"] == 2 && t.drops["refused_property"] == 1)
        t.setSharing(false)
        #expect(t.daysToSend().isEmpty)
        #expect(t.drops == ["sharing_off": 1])
    }

    @Test func theSenderBodyCountsARefusedPropertyAndSharingOff() throws {
        let rig = UsageTrackerTests.Rig()
        let good = UsageTracker(defaults: rig.defaults, sharing: true, appVersion: "0.2.69", macOSVersion: "15.2", calendar: rig.calendar, now: { rig.date })
        good.count(.launch)
        let day = try #require(good.daysToSend().first)
        #expect(good.sendableBody(for: day, writeKey: "k") != nil && good.drops.isEmpty)
        let bad = UsageTracker(defaults: UserDefaults(suiteName: "usage-test-" + UUID().uuidString)!, sharing: true,
                               appVersion: "not a word!", macOSVersion: "15.2", calendar: rig.calendar, now: { rig.date })
        #expect(bad.sendableBody(for: day, writeKey: "k") == nil && bad.drops["refused_property"] == 1)
        bad.setSharing(false)
        #expect(bad.sendableBody(for: day, writeKey: "k") == nil && bad.drops["sharing_off"] == 1)
    }
}
#endif
