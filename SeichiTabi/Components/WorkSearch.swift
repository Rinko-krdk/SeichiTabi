import SwiftUI

/// Home map work search. The typed query and the selected work are separate
/// states: typing only updates the result list, and the map filter changes
/// only when a work (or recent work) is chosen.
struct WorkSearch: View {
    let model: AtlasViewModel
    let onSelectWork: (AtlasWork) -> Void

    @State private var query = ""
    @FocusState private var isSearchFocused: Bool
    @State private var recentIDs = RecentWorkSearches.load()

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedWork: AtlasWork? {
        guard let workID = model.filter.workID else { return nil }
        return model.index?.worksByID[workID]
    }

    private var recentWorks: [AtlasWork] {
        guard let index = model.index else { return [] }
        return recentIDs.compactMap { index.worksByID[$0] }
    }

    private var results: [AtlasWork] {
        guard let index = model.index else { return [] }
        return AtlasFilter().search(index.works, query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            searchField
            if let selectedWork {
                selectedWorkIndicator(selectedWork)
            }
            if isSearchFocused {
                resultsPanel
            }
        }
        .frame(maxWidth: 520, alignment: .leading)
        .onChange(of: model.index?.revision, initial: true) { _, _ in
            guard let index = model.index, !index.works.isEmpty else { return }
            recentIDs = RecentWorkSearches.prune(available: Set(index.works.map(\.id)))
        }
    }

    // MARK: - Search field

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search Work", text: $query)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .onSubmit { isSearchFocused = false }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, query.isEmpty ? 14 : 2)
        .frame(minHeight: 44)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
    }

    // MARK: - Selected work

    private func selectedWorkIndicator(_ work: AtlasWork) -> some View {
        HStack(spacing: 8) {
            WorkCoverIcon(workID: work.id, media: model.media, covers: model.covers,
                          size: CGSize(width: 20, height: 26), cornerRadius: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(work.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Text(work.points.count == 1 ? "1 location" : "\(work.points.count) locations")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button {
                model.filter.workID = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Clear selected work")
        }
        .padding(.leading, 12)
        .padding(.trailing, 2)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.06)))
    }

    // MARK: - Results panel

    private var resultsPanel: some View {
        VStack(spacing: 0) {
            panelHeader
            Divider()
            panelList
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.06)))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var panelHeader: some View {
        HStack(spacing: 8) {
            Text(trimmedQuery.isEmpty ? "Recent Searches" : "Works")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            if trimmedQuery.isEmpty {
                if !recentWorks.isEmpty {
                    Button("Clear All") {
                        recentIDs = RecentWorkSearches.clear()
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            } else if model.index != nil {
                Text("\(results.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var panelList: some View {
        List {
            if model.index == nil {
                cataloguePlaceholder
            } else if trimmedQuery.isEmpty {
                if recentWorks.isEmpty {
                    Text("No recent searches")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(recentWorks) { work in
                        resultButton(work)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Remove", systemImage: "trash", role: .destructive) {
                                    recentIDs = RecentWorkSearches.remove(work.id)
                                }
                            }
                    }
                }
            } else if results.isEmpty {
                Text("No matching works")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(results) { work in
                    resultButton(work)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .listRowBackground(Color.clear)
        .frame(height: listHeight)
    }

    @ViewBuilder
    private var cataloguePlaceholder: some View {
        if model.isLoading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading catalogue").foregroundStyle(.secondary)
            }
        } else {
            Text("Catalogue unavailable")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var listHeight: CGFloat {
        let rows: Int
        if model.index == nil {
            rows = 1
        } else if trimmedQuery.isEmpty {
            rows = max(recentWorks.count, 1)
        } else {
            rows = max(results.count, 1)
        }
        return min(CGFloat(rows) * 58 + 4, 280)
    }

    private func resultButton(_ work: AtlasWork) -> some View {
        Button {
            select(work)
        } label: {
            HStack(spacing: 10) {
                WorkCoverIcon(workID: work.id, media: model.media, covers: model.covers,
                              size: CGSize(width: 36, height: 48), cornerRadius: 5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(work.title)
                        .lineLimit(1)
                    if let localized = work.localizedTitle, localized != work.title {
                        Text(localized)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text("\(work.points.count) locations")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func select(_ work: AtlasWork) {
        model.filter.workID = work.id
        onSelectWork(work)
        query = ""
        recentIDs = RecentWorkSearches.record(work.id)
        isSearchFocused = false
    }
}
