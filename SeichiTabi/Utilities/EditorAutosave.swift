import Foundation
import Observation

@MainActor
@Observable
final class EditorAutosave<Field: CaseIterable & Hashable> {
    enum Timing {
        case immediate
        case afterTyping
        case deferred
    }

    private enum Change {
        case invalid
        case ready(() throws -> Void)
    }

    private var changes: [Field: Change] = [:]
    private var failures: [Field: String] = [:]
    @ObservationIgnored private var timers: [Field: Task<Void, Never>] = [:]
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private let waitForTyping: () async throws -> Void

    init(waitForTyping: @escaping () async throws -> Void = { try await Task.sleep(for: .milliseconds(500)) }) {
        self.waitForTyping = waitForTyping
    }

    var hasUnsavedChanges: Bool { !changes.isEmpty }
    var errorMessage: String? { Field.allCases.compactMap { failures[$0] }.first }

    func stage(_ field: Field, timing: Timing, save: (() throws -> Void)?) {
        guard !isClosed else { return }
        timers.removeValue(forKey: field)?.cancel()
        failures[field] = nil
        guard let save else {
            changes[field] = .invalid
            return
        }
        changes[field] = .ready(save)
        switch timing {
        case .immediate:
            commit(field)
        case .afterTyping:
            timers[field] = Task { [weak self, waitForTyping] in
                do {
                    try await waitForTyping()
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                self?.commit(field)
            }
        case .deferred:
            break
        }
    }

    func commit(_ field: Field) {
        timers.removeValue(forKey: field)?.cancel()
        guard case .ready(let save) = changes[field] else { return }
        do {
            try save()
            changes[field] = nil
            failures[field] = nil
        } catch {
            failures[field] = error.localizedDescription
        }
    }

    func flush() {
        for field in Field.allCases { commit(field) }
    }

    func retryFailures() {
        for field in Field.allCases where failures[field] != nil { commit(field) }
    }

    func finish() {
        isClosed = true
        for timer in timers.values { timer.cancel() }
        timers.removeAll()
        changes.removeAll()
        failures.removeAll()
    }
}
