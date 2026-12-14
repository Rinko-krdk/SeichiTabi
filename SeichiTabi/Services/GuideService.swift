import Foundation
import SwiftData

struct GuideDraft {
    var name = ""
    var note = ""

    init(name: String = "", note: String = "") {
        self.name = name
        self.note = note
    }

    init(guide: Guide) {
        name = guide.name
        note = guide.note ?? ""
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { !trimmedName.isEmpty }
}

enum GuideEdit {
    case name(String)
    case note(String)
}

enum GuideError: LocalizedError, Equatable {
    case invalidName
    case unavailable

    var errorDescription: String? {
        switch self {
        case .invalidName: return "Enter a guide name."
        case .unavailable: return "This guide is no longer available. Close the screen and try again."
        }
    }
}

@MainActor
struct GuideService {
    private let persist: (ModelContext) throws -> Void

    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.persist = persist
    }

    @discardableResult
    func create(name: String, note: String = "", in context: ModelContext) throws -> Guide {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw GuideError.invalidName }
        let guide = Guide(name: value, note: note.isEmpty ? nil : note)
        context.insert(guide)
        do {
            try persist(context)
        } catch {
            context.delete(guide)
            throw error
        }
        return guide
    }

    func update(_ guide: Guide, change: GuideEdit, in context: ModelContext) throws {
        guard guide.modelContext === context, !guide.isDeleted else { throw GuideError.unavailable }
        switch change {
        case .name(let name):
            let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw GuideError.invalidName }
            try saveField(on: guide, at: \.name, value: value, in: context, persist: persist)
        case .note(let note):
            try saveField(on: guide, at: \.note, value: note.isEmpty ? nil : note, in: context, persist: persist)
        }
    }

    /// Returns false when the place is already in the guide.
    @discardableResult
    func add(_ place: SavedPlace, to guide: Guide, in context: ModelContext) throws -> Bool {
        guard guide.modelContext === context, !guide.isDeleted,
              place.modelContext === context, !place.isDeleted else { throw GuideError.unavailable }
        guard !guide.entries.contains(where: { $0.place.id == place.id }) else { return false }

        let position = (guide.entries.map(\.position).max() ?? -1) + 1
        let entry = GuidePlace(guide: guide, place: place, position: position)
        context.insert(entry)
        if !guide.entries.contains(where: { $0 === entry }) { guide.entries.append(entry) }
        if !place.guideEntries.contains(where: { $0 === entry }) { place.guideEntries.append(entry) }
        do {
            try persist(context)
        } catch {
            guide.entries.removeAll { $0 === entry }
            place.guideEntries.removeAll { $0 === entry }
            context.delete(entry)
            throw error
        }
        return true
    }

    func remove(_ entry: GuidePlace, in context: ModelContext) throws {
        let guide = entry.guide
        let place = entry.place
        guide.entries.removeAll { $0 === entry }
        place.guideEntries.removeAll { $0 === entry }
        context.delete(entry)
        do {
            try persist(context)
        } catch {
            context.insert(entry)
            entry.guide = guide
            entry.place = place
            if !guide.entries.contains(where: { $0 === entry }) { guide.entries.append(entry) }
            if !place.guideEntries.contains(where: { $0 === entry }) { place.guideEntries.append(entry) }
            throw error
        }
    }

    func reorder(_ guide: Guide, entries: [GuidePlace], in context: ModelContext) throws {
        guard guide.modelContext === context, !guide.isDeleted else { throw GuideError.unavailable }
        let original = guide.entries.map { ($0, $0.position) }
        for (index, entry) in entries.enumerated() { entry.position = index }
        do {
            try persist(context)
        } catch {
            for (entry, position) in original { entry.position = position }
            throw error
        }
    }

    /// Deletes only the guide and its connections. Saved places and visit logs are untouched.
    func delete(_ guide: Guide, in context: ModelContext) throws {
        guard guide.modelContext === context, !guide.isDeleted else { throw GuideError.unavailable }
        try context.save()
        context.delete(guide)
        do {
            try persist(context)
        } catch {
            context.rollback()
            throw error
        }
    }
}
