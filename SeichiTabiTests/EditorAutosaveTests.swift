import Testing
@testable import SeichiTabi

@MainActor
struct EditorAutosaveTests {
    private enum Field: CaseIterable { case name, address, coordinate, favorite }
    private enum Failure: Error { case simulated }

    @Test func debounceCommitsOnlyTheLatestText() async {
        let commits = AsyncStream<String>.makeStream()
        let autosave = EditorAutosave<Field>(waitForTyping: {})
        autosave.stage(.name, timing: .afterTyping) { commits.continuation.yield("Outdated name") }
        autosave.stage(.name, timing: .afterTyping) { commits.continuation.yield("Latest name") }
        #expect(autosave.hasUnsavedChanges)

        let result = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                var iterator = commits.stream.makeAsyncIterator()
                return await iterator.next()
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        #expect(result == "Latest name" && !autosave.hasUnsavedChanges)
    }

    @Test func flushSavesLatestTextAndOnlyValidChanges() {
        let autosave = EditorAutosave<Field>()
        var saved: [String] = []
        autosave.stage(.name, timing: .afterTyping) { saved.append("Outdated name") }
        autosave.stage(.name, timing: .afterTyping) { saved.append("Latest name") }
        autosave.stage(.coordinate, timing: .deferred, save: nil)
        autosave.stage(.favorite, timing: .immediate) { saved.append("Favorite") }
        #expect(saved == ["Favorite"] && autosave.hasUnsavedChanges)
        autosave.flush()
        #expect(saved == ["Favorite", "Latest name"] && autosave.hasUnsavedChanges)
        autosave.stage(.coordinate, timing: .deferred) { saved.append("Coordinates") }
        #expect(saved == ["Favorite", "Latest name"])
        autosave.commit(.coordinate)
        #expect(saved == ["Favorite", "Latest name", "Coordinates"] && !autosave.hasUnsavedChanges)
    }

    @Test func retryOnlyReattemptsFailuresAndDiscardBlocksLateChanges() {
        let autosave = EditorAutosave<Field>()
        var attempts = 0
        var committedAddress = false
        autosave.stage(.address, timing: .afterTyping) { committedAddress = true }
        autosave.stage(.favorite, timing: .immediate) {
            attempts += 1
            if attempts == 1 { throw Failure.simulated }
        }
        #expect(attempts == 1 && autosave.errorMessage != nil)
        autosave.retryFailures()
        #expect(attempts == 2 && autosave.errorMessage == nil)
        #expect(!committedAddress && autosave.hasUnsavedChanges)
        autosave.finish()
        autosave.stage(.address, timing: .immediate) { committedAddress = true }
        autosave.flush()
        #expect(!committedAddress && !autosave.hasUnsavedChanges)
    }
}
