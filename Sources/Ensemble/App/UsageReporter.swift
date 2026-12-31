import AppKit
import EnsembleCore
import Foundation

/// PostHog's project token. It is write-only and PostHog documents it as safe to ship in a public app: it can add
/// events to the project and read nothing. An empty string turns the reporter off. Rotation: docs/telemetry.md.
private let usageWriteKey = "phc_BGLN5bXDwYbwdzkzci7L2tNbyWXtUfwokDRhP6TG5w2Q"

/// The one place the app sends usage. PostHog Cloud US today; moving to EU is this line and the host in
/// scripts/check-network.sh.
private let usageCaptureURL = URL(string: "https://us.i.posthog.com/i/v0/e/")!

/// Sends the anonymous usage summary (docs/telemetry.md) by plain HTTPS, with no SDK. This is the only file allowed to
/// use URLSession (scripts/check-network.sh). The payload and the key are never logged.
@MainActor
final class UsageReporter {
    static var isConfigured: Bool { !usageWriteKey.isEmpty }

    private let tracker: UsageTracker
    private var timer: Timer?
    private var sending = false
    private let session: URLSession = {
        // No cookies, no cache, no credentials stored: a request carries the body and nothing else.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    init(tracker: UsageTracker) { self.tracker = tracker }

    /// Checks at launch and then every few minutes while the app runs; the tracker holds sends to one an hour. Nothing
    /// is sent on quit: the counts stay stored and go at a later launch.
    func start() {
        check()
        let t = Timer(timeInterval: UsagePolicy.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The exact request body for what today holds unsent, for Settings.
    func previewJSON() -> String {
        var text = ""
        if let data = try? tracker.requestBody(for: tracker.unsentToday, writeKey: usageWriteKey, preview: true) {
            text = String(decoding: data, as: UTF8.self)
        } else {
            text = "Today's report was refused: a property is not on the list."
        }
        // Counts of reasons only; they are kept on this Mac and never sent.
        if !tracker.drops.isEmpty {
            text += "\n\nNot sent, by reason (a count kept on this Mac, never sent):\n"
            text += tracker.drops.sorted { $0.key < $1.key }.map { "  \($0.key): \($0.value)" }.joined(separator: "\n")
        }
        return text
    }

    /// Sends one fault report (docs/telemetry.md). The tracker refuses it while sharing is off, for a bad place and
    /// inside the hour for that class. A failed send is dropped, not kept.
    func reportFault(_ cause: FaultCause, place: String) {
        guard Self.isConfigured, let body = tracker.faultBody(cause: cause, place: place, writeKey: usageWriteKey) else { return }
        Task { _ = await post(body) }
    }

    private func check() {
        guard Self.isConfigured, !sending else { return }
        let days = tracker.daysToSend()
        guard !days.isEmpty else { return }
        sending = true
        Task { @MainActor in
            defer { self.sending = false }
            // Oldest first; the first failure stops the run and the rest wait for the next check.
            for day in days {
                guard let body = self.tracker.sendableBody(for: day, writeKey: usageWriteKey) else { return }
                if let failure = await self.post(body) {
                    self.tracker.recordDrop(failure)
                    return
                }
                self.tracker.markSent(day)
            }
        }
    }

    /// Nil when the server took it; otherwise why not.
    private func post(_ body: Data) async -> UsageDrop? {
        var request = URLRequest(url: usageCaptureURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (_, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return .noAnswer }
        return (200..<300).contains(http.statusCode) ? nil : .http(http.statusCode)
    }
}
