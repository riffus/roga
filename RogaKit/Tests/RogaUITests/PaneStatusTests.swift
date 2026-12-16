import Testing
@testable import RogaUI

/// What the strip over the pane says, which is one thing at a time.
@Suite
struct PaneStatusTests {
    typealias Shown = PaneStatus.Shown

    @Test func whatRogaIsDoingComesBeforeEverythingElse() {
        #expect(Shown.first(hasActivity: true, isCheckingOut: true, agentWaits: true, changesWait: true) == .activity)
    }

    @Test func anAgentThatWaitsComesBeforeTheChanges() {
        #expect(Shown.first(hasActivity: false, isCheckingOut: true, agentWaits: true, changesWait: true) == .checkout)
        #expect(Shown.first(hasActivity: false, isCheckingOut: false, agentWaits: true, changesWait: true) == .agent)
    }

    @Test func theChangesWaitWhileNothingElseDoes() {
        #expect(Shown.first(hasActivity: false, isCheckingOut: false, agentWaits: false, changesWait: true) == .waiting)
        #expect(Shown.first(hasActivity: false, isCheckingOut: false, agentWaits: false, changesWait: false) == nil)
    }

    @Test func itCountsTheFiles() {
        #expect(RepositoryModel.filesTitle(1) == "1 changed file")
        #expect(RepositoryModel.filesTitle(3) == "3 changed files")
        #expect(RepositoryModel.filesTitle(0) == "No changes")
    }
}
