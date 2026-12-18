import AgentEngine
import AppKit
import GitCore
import GitRunner
import RepositoryEngine
import SwiftUI
import TestSupport
import Testing
@testable import RogaUI

/// The row of buttons under the message (decision 180): what its count says,
/// how it gives up words when it's short of room, and that each button is as
/// wide as the row thinks it is.
@Suite(.timeLimit(.minutes(1)), .removesTemporaryFolders)
struct CommitBoxRowTests {
    private func width(_ view: some View) -> CGFloat {
        NSHostingView(rootView: view.buttonStyle(BoxToolStyle()).font(.system(size: BoxRow.fontSize))).fittingSize.width
    }

    private func composer() async throws -> CommitComposer {
        let path = try makeTemporaryFolder()
        let git = try await TestGit.make()
        _ = try await git.text(GitCommand(["init", "--quiet"], in: path))
        let session = try await RepositorySession.open(containing: path, git: git)
        return RepositoryModel(session: session, worktree: path, keepsCommitGraphCurrent: { false }).composer
    }

    // MARK: The count

    /// The row over the files says how many are staged after the lines, only
    /// once some are, and all staged rather than the number again (decision 197).
    @Test func saysHowManyAreStaged() {
        let count = ChangeCount(files: 4, added: 38, removed: 5)
        #expect(count.stagedWords(0) == nil)
        #expect(count.stagedWords(1) == "1 staged")
        #expect(count.stagedWords(2) == "2 staged")
        #expect(count.stagedWords(4) == "all staged")
        #expect(ChangeCount(files: 1204, added: 0, removed: 0).stagedWords(1100) == "1,100 staged")
    }

    @Test func countsEachFileOnceAndTheLinesOfAll() throws {
        func file(_ path: String, _ added: Int, _ removed: Int) -> DiffFile {
            DiffFile(status: .modified, path: path, oldMode: 0o100644, newMode: 0o100644, lines: .init(added: added, removed: removed))
        }
        let changes = WorktreeChanges(fileCount: 3, unstaged: [file("a", 20, 4), file("b", 5, 0)], untracked: [], staged: [file("a", 6, 2), file("c", 0, 0)])
        let count = try #require(ChangeCount(changes))
        #expect(count == ChangeCount(files: 3, added: 31, removed: 6))
        #expect(count.filesWords == "3 files")
        #expect(count.spoken == "3 files, 31 lines added and 6 removed")
        #expect(ChangeCount(WorktreeChanges()) == nil)
        // A picture has no lines to count.
        let picture = ChangeCount(files: 1, added: 0, removed: 0)
        #expect(!picture.hasLines)
        #expect(picture.spoken == "1 file")
    }

    // MARK: Room

    @Test func givesUpWordsOneStepAtATime() {
        let steps = BoxRowFit.widestFirst
        #expect(steps.first == BoxRowFit())
        // Commit's count goes first of what shows every time, since the
        // message's place says it.
        #expect(steps[2] == BoxRowFit(isUndoIcon: true, isCommitShort: true))
        // The agent's icon goes last, since it's the only button a step takes
        // away.
        #expect(steps.dropLast().allSatisfy { !$0.isGenerateShort })
        #expect(steps.last?.isGenerateShort == true)
        #expect(steps.allSatisfy { !$0.isStacked })
    }

    /// With Describe and Commit on a line of their own, each line says as much
    /// as it has room for, whatever the other one gave up.
    @Test func describeAndCommitTakeALineOfTheirOwnLast() {
        func fit(_ room: CGFloat) -> BoxRowFit {
            BoxRowFit.widest(in: room, leading: { [$0.isCountShort ? 60 : 120, $0.isKindIcon ? 30 : 80] }, trailing: { [$0.isGenerateShort ? 60 : 90, $0.isCommitShort ? 90 : 140] })
        }
        let shortest: CGFloat = (60 + 3 + 30) + 6 + (60 + 6 + 90)
        #expect(fit(shortest) == BoxRowFit.widestFirst.last)
        #expect(fit(shortest - 1) == BoxRowFit(isStacked: true))
        // Commit's count goes, and the agent's icon still fits beside it.
        #expect(fit(200) == BoxRowFit(isUndoIcon: true, isCommitShort: true, isCountPlain: true, isKindShort: true, isCountShort: true, isStacked: true))
        #expect(fit(160).isGenerateShort && fit(160).isCommitShort && fit(160).isCountShort && !fit(160).isKindIcon)
    }

    /// In any width from the narrowest panel up, what the row chooses fits.
    @Test func whatItChoosesFits() {
        let count = ChangeCount(files: 12, added: 1204, removed: 356)
        func leading(_ fit: BoxRowFit) -> [CGFloat] {
            [ChangeCountMenu.width(count, fit: fit), CommitKindMenu.width(.new, fit: fit), CommitSigningButton.width(nil)]
        }
        func trailing(_ fit: BoxRowFit) -> [CGFloat] {
            [
                GenerateButton<EmptyView>.width(agent: .claude, rewrites: false, isCompact: fit.isGenerateShort, describesAll: true),
                CommitButton.width(title: fit.isCommitShort ? "Commit All" : "Stage All and Commit", hasMenu: true),
            ]
        }
        var last: Int?
        for room in stride(from: CGFloat(700), through: 220, by: -1) {
            let fit = BoxRowFit.widest(in: room, leading: leading, trailing: trailing)
            let start = leading(fit).reduce(0, +) + 2 * BoxRow.spacing
            let end = trailing(fit).reduce(0, +) + BoxRow.gap
            if fit.isStacked {
                #expect(max(start, end) <= room)
            } else {
                #expect(start + end < room)
            }
            // It only ever gives up more as the room shrinks.
            if let step = BoxRowFit.widestFirst.firstIndex(of: fit) {
                if let last { #expect(step >= last) }
                last = step
            }
        }
        // With history as wide as it gets by itself, 500 points, every button
        // but Commit says all it can, or nearly: New commit says New, since
        // Describe has the agent's icon and a chevron (decision 197).
        let usual = BoxRowFit.widest(in: 500 - 24 - 13, leading: { fit in
            [ChangeCountMenu.width(ChangeCount(files: 3, added: 31, removed: 6), fit: fit)] + leading(fit).dropFirst()
        }, trailing: { fit in
            [GenerateButton<EmptyView>.width(agent: .claude, rewrites: false, isCompact: fit.isGenerateShort), CommitButton.width(title: fit.isCommitShort ? "Commit" : "Commit 2 Files", hasMenu: true)]
        })
        #expect(!usual.isKindIcon && !usual.isGenerateShort && !usual.isCountShort)
    }

    // MARK: Widths

    /// The row chooses by measuring words rather than views, so the two have
    /// to agree.
    @Test func eachButtonIsAsWideAsTheRowThinks() async throws {
        let composer = try await composer()
        func check(_ measured: CGFloat, _ expected: CGFloat, _ name: String) {
            #expect(abs(measured - expected) <= 3, "\(name) is \(measured) wide, and the row thinks \(expected)")
        }
        for count in [ChangeCount(files: 1, added: 0, removed: 0), ChangeCount(files: 3, added: 31, removed: 6), ChangeCount(files: 1204, added: 15320, removed: 8809)] {
            for fit in [BoxRowFit(), BoxRowFit(isCountPlain: true), BoxRowFit(isCountPlain: true, isCountShort: true)] {
                check(width(ChangeCountMenu(count: count, composer: composer, fit: fit)), ChangeCountMenu.width(count, fit: fit), "\(count)")
            }
        }
        for kind in [CommitComposer.Kind.new, .first, .amend("80027bbe")] {
            for fit in [BoxRowFit(), BoxRowFit(isKindShort: true), BoxRowFit(isKindShort: true, isKindIcon: true)] {
                check(width(CommitKindMenu(kind: kind, composer: composer, fit: fit)), CommitKindMenu.width(kind, fit: fit), "\(kind)")
            }
        }
        let ollama = NamedAgent(id: .custom(UUID()), name: "Ollama", shortName: "Ollama")
        for agent in [NamedAgent.claude, ollama] {
            for (rewrites, all) in [(false, false), (false, true), (true, false)] {
                for isCompact in [false, true] {
                    let button = GenerateButton(agent: agent, rewrites: rewrites, isCompact: isCompact, describesAll: all, readiness: .ready, isChoosing: .constant(false), generate: {}, choices: { EmptyView() })
                    check(width(button), GenerateButton<EmptyView>.width(agent: agent, rewrites: rewrites, isCompact: isCompact, describesAll: all), "Describe")
                }
            }
        }
        for isShort in [false, true] {
            let action = composer.action
            check(width(CommitButton(composer: composer, isShort: isShort)), CommitButton.width(title: isShort ? action.shortTitle : action.title, hasMenu: composer.hasMoreWaysToCommit), "Commit")
        }
    }
}
