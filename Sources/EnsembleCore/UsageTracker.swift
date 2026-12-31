import Foundation

/// The counts of each day and how much of them has been sent. A day's counts only grow; a send carries what they hold
/// beyond what earlier sends carried, so the sum of a day's events is the day. Pure: the tracker owns the clock and the
/// storage.
public struct UsageLedger: Codable, Equatable, Sendable {
    /// What has been sent of one day.
    private struct Sent: Codable, Equatable, Sendable {
        var counts: UsageDay
        var events = 0
    }

    public private(set) var today: UsageDay?
    /// Days that have ended and still hold something unsent.
    public private(set) var finished: [UsageDay] = []
    // Optional, so a ledger saved before sends were hourly still loads with everything in it unsent.
    private var reported: [String: Sent]?
    var lastAttempt: Date?

    public init() {}

    /// A new day closes the one before it. A clock set back to an earlier day carries on from that day's counts, so
    /// nothing already sent is counted again.
    mutating func roll(to day: String) {
        guard let current = today else {
            // The very first day of a ledger is the install's first day: it carries the `new_install` flag.
            today = UsageDay(day: day)
            today?.newInstall = true
            today?.ran = true
            return
        }
        guard current.day != day else { return }
        if current.isWorthReporting, !unsent(current).isEmpty { finished.append(current) }
        if let i = finished.firstIndex(where: { $0.day == day }) {
            today = finished.remove(at: i)
        } else {
            today = reported?[day]?.counts ?? UsageDay(day: day)
        }
        today?.ran = true
    }

    mutating func record(_ event: UsageEvent, day: String) {
        roll(to: day)
        today?.apply(event)
    }

    /// Adds seconds of active time. True when it crossed a whole minute, the point where the tracker saves.
    mutating func addActive(seconds: Int, day: String) -> Bool {
        roll(to: day)
        let before = today?.activeSeconds ?? 0
        today?.activeSeconds = before + seconds
        return (before + seconds) / 60 > before / 60
    }

    /// The part of a day's counts that no send has carried yet.
    func unsent(_ day: UsageDay) -> UsageDay { day.increment(since: reported?[day.day]?.counts) }

    /// How many events have been sent for a day.
    func eventsSent(for day: String) -> Int { reported?[day]?.events ?? 0 }

    /// What there is to send, oldest first, one entry for each day with something new. Days older than
    /// `UsagePolicy.keepDays` are dropped.
    mutating func due(on day: String) -> [UsageDay] {
        roll(to: day)
        // Asked on a day means the app ran on it, even in a ledger saved before days carried the flag.
        today?.ran = true
        finished.removeAll { Self.age(of: $0.day, on: day) > UsagePolicy.keepDays }
        reported = reported?.filter { Self.age(of: $0.key, on: day) <= UsagePolicy.keepDays }
        // Session keys are only needed while their day still has something to send or can still be counted into.
        for key in Array((reported ?? [:]).keys) where key != day && !finished.contains(where: { $0.day == key }) {
            reported?[key]?.counts.sessionKeys = []
        }
        var days = finished
        if let today, today.isWorthReporting { days.append(today) }
        return days.map(unsent).filter { !$0.isEmpty }
    }

    /// Under a new install id the events of a day are numbered from the start again, so the number links nothing.
    mutating func restartSequence() {
        for key in Array((reported ?? [:]).keys) { reported?[key]?.events = 0 }
    }

    /// `part`, as `due` returned it, reached the server.
    mutating func sent(_ part: UsageDay) {
        var entry = reported?[part.day] ?? Sent(counts: UsageDay(day: part.day))
        entry.counts.add(part)
        entry.events += 1
        reported = (reported ?? [:]).merging([part.day: entry]) { _, new in new }
        finished.removeAll { $0.day == part.day && $0.increment(since: entry.counts).isEmpty }
    }

    /// Whole days from `day` to `now`, both "yyyy-MM-dd".
    static func age(of day: String, on now: String) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        func date(_ s: String) -> Date? {
            let parts = s.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: parts[0], month: parts[1], day: parts[2]))
        }
        guard let a = date(day), let b = date(now) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

/// Why a summary was not sent. Only the reason is kept, as a local count; nothing about it is ever sent.
public enum UsageDrop: Equatable, Sendable {
    /// A property was not on the allowlist, so the body was never built.
    case refusedProperty
    /// The first-run notice has not been shown.
    case noNotice
    case sharingOff
    /// The server answered with something other than 2xx.
    case http(Int)
    /// No answer at all (offline, timeout, refused connection).
    case noAnswer

    public var key: String {
        switch self {
        case .refusedProperty: return "refused_property"
        case .noNotice: return "no_notice"
        case .sharingOff: return "sharing_off"
        case .http(let status): return "http_\(status)"
        case .noAnswer: return "no_answer"
        }
    }
}

extension UsagePolicy {
    /// The notice counts as shown when the panel has shown it, or when the person already dismissed it: a version
    /// before the shown flag existed let them dismiss it without ever setting the flag, and such an install would
    /// otherwise never send.
    public static func noticeShown(shown: Bool, dismissed: Bool) -> Bool { shown || dismissed }
}

/// Counts what the app does and keeps each local day's counts until they have been sent. Everything is on the main
/// actor and nothing here touches the network. While sharing is off it records nothing and stores nothing: turning it
/// off deletes the counters and the install id.
@MainActor
public final class UsageTracker: UsageCounting {
    private enum Key {
        static let ledger = "usageLedger"
        static let installID = "usageInstallID"
        static let drops = "usageDrops"
    }

    public private(set) var sharing: Bool
    /// The first-run notice has been shown to this user. Nothing is sent until it has: on by default must not mean unseen.
    public private(set) var disclosed: Bool
    private let defaults: UserDefaults
    private let appVersion: String
    private let macOSVersion: String
    private let calendar: Calendar
    private let now: () -> Date
    private var ledger = UsageLedger()
    private var lastActive: Date?
    /// The parts handed to the sender and not yet confirmed. Turning sharing off empties it, so a send that was in the
    /// air then leaves no trace in the next ledger.
    private var handedOut: [UsageDay] = []
    private var faultLimiter = FaultLimiter()
    /// How often a send was dropped, by reason (`UsageDrop.key`). Counts only, kept on this Mac, never sent.
    public private(set) var drops: [String: Int]

    public init(defaults: UserDefaults, sharing: Bool, disclosed: Bool = true, appVersion: String, macOSVersion: String,
                calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.sharing = sharing
        self.disclosed = disclosed
        self.appVersion = appVersion
        self.macOSVersion = macOSVersion
        self.calendar = calendar
        self.now = now
        drops = defaults.dictionary(forKey: Key.drops) as? [String: Int] ?? [:]
        if sharing, let data = defaults.data(forKey: Key.ledger), let saved = try? JSONDecoder().decode(UsageLedger.self, from: data) {
            ledger = saved
        } else if !sharing {
            erase()
        }
    }

    /// Off deletes everything this tracker stored; on starts from nothing.
    public func setSharing(_ on: Bool) {
        guard on != sharing else { return }
        sharing = on
        if !on { erase() }
    }

    /// Notes that a send was dropped, for "Show what would be sent".
    public func recordDrop(_ reason: UsageDrop) {
        drops[reason.key, default: 0] += 1
        defaults.set(drops, forKey: Key.drops)
    }

    public func setDisclosed(_ shown: Bool) { disclosed = shown }

    private func erase() {
        ledger = UsageLedger()
        lastActive = nil
        handedOut = []
        drops = [:]
        defaults.removeObject(forKey: Key.drops)
        defaults.removeObject(forKey: Key.ledger)
        defaults.removeObject(forKey: Key.installID)
    }

    private var dayString: String {
        let c = calendar.dateComponents([.year, .month, .day], from: now())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(ledger) { defaults.set(data, forKey: Key.ledger) }
    }

    public func count(_ event: UsageEvent) {
        guard sharing else { return }
        ledger.record(event, day: dayString)
        save()
    }

    /// Called about once a second while the camera runs. A longer gap (sleep, a lock) adds nothing.
    public func activeTick() {
        guard sharing else { return }
        let at = now()
        guard let last = lastActive else { lastActive = at; return }
        let gap = at.timeIntervalSince(last)
        if (0..<0.5).contains(gap) { return }
        lastActive = at
        guard (0.5...5).contains(gap) else { return }
        if ledger.addActive(seconds: Int(gap.rounded()), day: dayString) { save() }
    }

    /// Writes the counters now (the quit path).
    public func flush() {
        if sharing { save() }
    }

    // MARK: Sending

    /// The counts to send now, oldest day first: each entry holds what its day has gained since the last send. Nothing
    /// while sharing is off or before the notice has been shown, when there is nothing new, or within
    /// `UsagePolicy.sendInterval` of the last attempt, which is remembered across launches. A failed send keeps its
    /// counts and is asked for again after that interval.
    public func daysToSend() -> [UsageDay] {
        guard sharing else { recordDrop(.sharingOff); return [] }
        guard disclosed else { recordDrop(.noNotice); return [] }
        let at = now()
        if let last = ledger.lastAttempt, at.timeIntervalSince(last) >= 0, at.timeIntervalSince(last) < UsagePolicy.sendInterval { return [] }
        handedOut = ledger.due(on: dayString)
        if !handedOut.isEmpty { ledger.lastAttempt = at }
        save()
        return handedOut
    }

    public func markSent(_ part: UsageDay) {
        guard sharing, let i = handedOut.firstIndex(of: part) else { return }
        handedOut.remove(at: i)
        ledger.sent(part)
        save()
    }

    /// The current day so far, for "Show what would be sent".
    public var todaySoFar: UsageDay {
        if let today = ledger.today, today.day == dayString { return today }
        return UsageDay(day: dayString)
    }

    /// What the next send would carry for the current day, for "Show what would be sent".
    public var unsentToday: UsageDay { ledger.unsent(todaySoFar) }

    /// The install id, made on first use. Only the sender asks for it, so an install that never sends has none.
    private func installID() -> String {
        if let id = defaults.string(forKey: Key.installID) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: Key.installID)
        return id
    }

    /// A fresh random id; the old one is forgotten and nothing links the two.
    public func resetInstallID() {
        guard sharing else { return }
        defaults.set(UUID().uuidString, forKey: Key.installID)
        ledger.restartSequence()
        save()
    }

    /// The request body for `day`. The sender and the preview both come here. The preview passes `preview: true`: it
    /// shows a stand-in rather than make an id.
#if canImport(CryptoKit)
    public func requestBody(for day: UsageDay, writeKey: String, preview: Bool = false) throws -> Data {
        let properties = UsageSummary.properties(for: day, appVersion: appVersion, macOSVersion: macOSVersion)
        let id = preview ? (defaults.string(forKey: Key.installID) ?? "assigned-at-first-send") : installID()
        return try UsageSummary.body(properties: properties, day: day.day, sequence: ledger.eventsSent(for: day.day),
                                     distinctID: id, writeKey: writeKey)
    }

    /// `requestBody` for the sender: a refused property is counted as a drop instead of vanishing.
    public func sendableBody(for day: UsageDay, writeKey: String) -> Data? {
        guard sharing else { recordDrop(.sharingOff); return nil }
        do { return try requestBody(for: day, writeKey: writeKey) } catch {
            recordDrop(.refusedProperty)
            return nil
        }
    }

    /// The body of a fault report, or nil: nothing while sharing is off or before the notice has been shown, nothing
    /// for a place that is not `<place>:<kind>`, and nothing for a cause class already reported within the hour.
    public func faultBody(cause: FaultCause, place: String, writeKey: String) -> Data? {
        guard sharing, disclosed, FaultAllowlist.isPlace(place), faultLimiter.allow(cause, at: now()) else { return nil }
        let properties = FaultReport.properties(cause: cause, place: place, appVersion: appVersion, macOSVersion: macOSVersion)
        return try? FaultReport.body(properties: properties, at: now(), distinctID: installID(), writeKey: writeKey)
    }
#endif
}
