import Testing
@testable import EnsembleCore

@Suite struct CameraNeedTests {
    @Test func offWhileClaudeIsClosed() {
        #expect(!CameraNeed.wanted(away: false, claudeRunning: false, calibrating: false, tourOpen: false))
        #expect(CameraNeed.wanted(away: false, claudeRunning: true, calibrating: false, tourOpen: false))
    }

    @Test func calibrationAndTourKeepItWithClaudeClosed() {
        #expect(CameraNeed.wanted(away: false, claudeRunning: false, calibrating: true, tourOpen: false))
        #expect(CameraNeed.wanted(away: false, claudeRunning: false, calibrating: false, tourOpen: true))
    }

    @Test func awayWinsOverEverything() {
        #expect(!CameraNeed.wanted(away: true, claudeRunning: true, calibrating: true, tourOpen: true))
    }
}
