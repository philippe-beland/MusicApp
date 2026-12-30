import SwiftUI

// MARK: - Picker

/// The Add popover: pick a leitmotif and it is tagged at once. Typing a name that doesn't exist
/// offers to create it. A work with no universe first asks which universe it belongs to.
struct LeitmotifPicker: View {
    let work: Work
    /// Called with the chosen (or newly created) leitmotif; the caller tags it and closes the popover.
    var onPick: (MusicalPattern) -> Void
    /// Statements already tagged in the piece, so those leitmotifs come first.
    let pieceCounts: [UUID: Int]

    @Environment(DataProvider.self) private var dataProvider
    @State private var search = ""
    @State private var errorMessage: String?

    /// Live work, so the list switches from universes to leitmotifs as soon as one is chosen.
    private var liveWork: Work { dataProvider.works.first { $0.id == work.id } ?? work }
    private var universe: Universe? { dataProvider.universe(id: liveWork.universeId) }
    private var query: String? { search.trimmedOrNil }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(universe?.name ?? "Choose a universe")
                    .font(.serif(16, .bold))
                    .foregroundStyle(Theme.primaryText)
                TextField(universe == nil ? "Search or create a universe" : "Search or create a leitmotif",
                          text: $search)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submit)
            }
            .padding(14)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    if let universe { leitmotifRows(in: universe) } else { universeRows }
                    if let errorMessage {
                        Text(errorMessage).font(.sans(12)).foregroundStyle(.red).padding(14)
                    }
                }
            }
        }
        .frame(minWidth: 300, idealWidth: 340, minHeight: 240, maxHeight: 460)
    }

    // MARK: Leitmotifs

    private func matches(_ leitmotif: MusicalPattern) -> Bool {
        guard let query else { return true }
        return leitmotif.name.localizedStandardContains(query)
            || (leitmotif.associatedWith?.localizedStandardContains(query) ?? false)
    }

    /// Already in this piece first, then the most used across the library, then by name.
    private func ordered(_ list: [MusicalPattern]) -> [MusicalPattern] {
        let usage = dataProvider.leitmotifUsage()
        return list.sorted { a, b in
            let pa = pieceCounts[a.id] ?? 0, pb = pieceCounts[b.id] ?? 0
            if (pa > 0) != (pb > 0) { return pa > 0 }
            let ua = usage[a.id] ?? 0, ub = usage[b.id] ?? 0
            if ua != ub { return ua > ub }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    @ViewBuilder
    private func leitmotifRows(in universe: Universe) -> some View {
        let all = dataProvider.leitmotifs(in: universe.id)
        let shown = ordered(all.filter(matches))
        ForEach(shown) { leitmotif in
            row(title: leitmotif.name, subtitle: leitmotif.associatedWith?.trimmedOrNil,
                tint: leitmotif.tint, trailing: pieceCounts[leitmotif.id].map { "×\($0)" }) {
                onPick(leitmotif)
            }
        }
        if let query, !all.contains(where: { $0.name.caseInsensitiveCompare(query) == .orderedSame }) {
            createRow("Create “\(query)”") { createLeitmotif(named: query, in: universe) }
        }
        if all.isEmpty && query == nil {
            hint("No leitmotifs in \(universe.name) yet. Type a name to create the first one.")
        } else if shown.isEmpty && query == nil {
            hint("Nothing matches.")
        }
    }

    private func createLeitmotif(named name: String, in universe: Universe) {
        Task {
            do { onPick(try await dataProvider.createLeitmotif(name: name, universeId: universe.id)) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    // MARK: Universes (work has none yet)

    @ViewBuilder
    private var universeRows: some View {
        let all = dataProvider.universes
        let shown = all.filter { query == nil || $0.name.localizedStandardContains(query ?? "") }
        ForEach(shown) { universe in
            row(title: universe.name, subtitle: nil, tint: Theme.accent, trailing: nil) { assign(universe) }
        }
        if let query, !all.contains(where: { $0.name.caseInsensitiveCompare(query) == .orderedSame }) {
            createRow("Create universe “\(query)”") { createUniverse(named: query) }
        }
        if all.isEmpty && query == nil {
            hint("This work isn't in a universe yet. Type a name (e.g. Star Wars) to create one; its leitmotifs are shared by all its works.")
        }
    }

    private func assign(_ universe: Universe) {
        Task {
            do {
                try await dataProvider.setUniverse(workId: work.id, universeId: universe.id)
                search = ""
            } catch { errorMessage = error.localizedDescription }
        }
    }

    private func createUniverse(named name: String) {
        Task {
            do {
                let created = try await dataProvider.createUniverse(name: name)
                try await dataProvider.setUniverse(workId: work.id, universeId: created.id)
                search = ""
            } catch { errorMessage = error.localizedDescription }
        }
    }

    // MARK: Return key

    /// Return picks the only match, or creates the typed name when nothing matches.
    private func submit() {
        guard let query else { return }
        if let universe {
            let found = dataProvider.leitmotifs(in: universe.id).filter(matches)
            if found.count == 1, let only = found.first { onPick(only) }
            else if found.isEmpty { createLeitmotif(named: query, in: universe) }
        } else {
            let found = dataProvider.universes.filter { $0.name.localizedStandardContains(query) }
            if found.count == 1, let only = found.first { assign(only) }
            else if found.isEmpty { createUniverse(named: query) }
        }
    }

    // MARK: Rows

    private func row(title: String, subtitle: String?, tint: Color, trailing: String?,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle().fill(tint).frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.sans(15, .medium)).foregroundStyle(Theme.primaryText)
                    if let subtitle {
                        Text(subtitle).font(.sans(12)).foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                if let trailing { Text(trailing).font(.mono(11)).foregroundStyle(Theme.tertiaryText) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func createRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus.circle.fill")
                .font(.sans(15, .medium))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.sans(13))
            .foregroundStyle(Theme.secondaryText)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Live tagging

/// A grid of the universe's leitmotifs shown under the player while the piece is loaded:
/// tap one the moment you hear it and it is tagged at the playhead.
struct LiveTagBar: View {
    let leitmotifs: [MusicalPattern]
    /// Statements already tagged in this piece, shown as a count on each chip.
    let pieceCounts: [UUID: Int]
    var onTag: (MusicalPattern) -> Void
    var onAddOther: () -> Void

    @State private var taps = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tag while listening")
                    .font(.serif(16, .bold))
                    .foregroundStyle(Theme.primaryText)
                Spacer()
                Button(action: onAddOther) {
                    Label("Other", systemImage: "plus")
                        .font(.sans(13, .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8, alignment: .leading)],
                          alignment: .leading, spacing: 8) {
                    ForEach(leitmotifs) { leitmotif in
                        Button {
                            taps += 1
                            onTag(leitmotif)
                        } label: {
                            HStack(spacing: 6) {
                                Text(leitmotif.name).lineLimit(1)
                                if let count = pieceCounts[leitmotif.id] {
                                    Text("×\(count)").font(.mono(10))
                                }
                            }
                            .font(.sans(14, .semibold))
                            .foregroundStyle(leitmotif.tint)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(leitmotif.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Tag \(leitmotif.name) now")
                    }
                }
            }
            .frame(maxHeight: 190)
        }
        .padding(14)
        .cardSurface(cornerRadius: 14)
        .sensoryFeedback(.impact, trigger: taps)
    }
}

// MARK: - Undo message

/// What was just tagged, shown briefly at the bottom of the piece page with an Undo button.
struct TagToast: Identifiable {
    let id = UUID()
    let occurrence: PieceLeitmotif
    let message: String
}

struct TagToastView: View {
    let toast: TagToast
    var onUndo: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Label(toast.message, systemImage: "checkmark.circle.fill")
                .font(.sans(14, .medium))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
            Button("Undo", action: onUndo)
                .font(.sans(14, .semibold))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }
}
