import SwiftUI

// MARK: - List

/// Every universe, with how many works and leitmotifs it holds.
struct UniverseListView: View {
    @Environment(DataProvider.self) private var dataProvider
    @State private var showingNew = false
    @State private var newName = ""

    var body: some View {
        Group {
            if dataProvider.universes.isEmpty {
                ContentUnavailableView(
                    "No universes yet",
                    systemImage: "film.stack",
                    description: Text("A universe groups the works of one film series, game or opera and owns its leitmotifs. Tap + to create one.")
                )
            } else {
                List(dataProvider.universes) { universe in
                    NavigationLink {
                        UniverseDetailView(universe: universe)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(universe.name)
                                .font(.serif(16, .semibold))
                                .foregroundStyle(Theme.primaryText)
                            Text(summary(of: universe))
                                .font(.sans(12))
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Universes")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { newName = ""; showingNew = true } label: { Label("New Universe", systemImage: "plus") }
            }
        }
        .alert("New Universe", isPresented: $showingNew) {
            TextField("Name (e.g. Star Wars)", text: $newName)
            Button("Create") {
                guard let name = newName.trimmedOrNil else { return }
                Task {
                    do { try await dataProvider.createUniverse(name: name) }
                    catch { dataProvider.report(error, while: "create the universe") }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func summary(of universe: Universe) -> String {
        let works = dataProvider.works(in: universe.id).count
        let motifs = dataProvider.leitmotifs(in: universe.id).count
        return "\(works) \(works == 1 ? "work" : "works") · \(motifs) \(motifs == 1 ? "leitmotif" : "leitmotifs")"
    }
}

// MARK: - Universe page

/// One universe: its leitmotifs (with where they play) or its pieces (with the leitmotifs in them).
struct UniverseDetailView: View {
    let universe: Universe
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case leitmotifs = "Leitmotifs", pieces = "Pieces"
        var id: Self { self }
    }

    @State private var mode: Mode = .leitmotifs
    @State private var showingEdit = false
    @State private var showingNewLeitmotif = false
    @State private var newName = ""
    @State private var newAssociation = ""
    @State private var confirmingDelete = false

    /// Live copy, so edits show while this screen is open.
    private var live: Universe { dataProvider.universe(id: universe.id) ?? universe }
    private var leitmotifs: [MusicalPattern] { dataProvider.leitmotifs(in: universe.id) }
    private var works: [Work] { dataProvider.works(in: universe.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch mode {
                case .leitmotifs: leitmotifList
                case .pieces: pieceList
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(live.name)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { newName = ""; newAssociation = ""; showingNewLeitmotif = true } label: {
                    Label("Add Leitmotif", systemImage: "plus")
                }
                Button("Edit") { showingEdit = true }
                Menu {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Label("Delete Universe", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showingEdit) { UniverseEditSheet(universe: live) }
        .alert("New Leitmotif", isPresented: $showingNewLeitmotif) {
            TextField("Name (e.g. The Imperial March)", text: $newName)
            TextField("Stands for (optional)", text: $newAssociation)
            Button("Create") {
                guard let name = newName.trimmedOrNil else { return }
                Task {
                    do {
                        try await dataProvider.createLeitmotif(
                            name: name, universeId: universe.id, associatedWith: newAssociation
                        )
                    } catch {
                        dataProvider.report(error, while: "create the leitmotif")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(live.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Universe", role: .destructive) {
                Task {
                    do {
                        try await dataProvider.deleteUniverse(live)
                        dismiss()
                    } catch {
                        dataProvider.report(error, while: "delete the universe")
                    }
                }
            }
        } message: {
            Text("Its works and leitmotifs are kept; they just stop belonging to a universe.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(live.name)
                .font(.serif(28, .bold))
                .foregroundStyle(Theme.primaryText)
            Text("\(works.count) \(works.count == 1 ? "work" : "works") · \(leitmotifs.count) \(leitmotifs.count == 1 ? "leitmotif" : "leitmotifs")")
                .font(.sans(13))
                .foregroundStyle(Theme.secondaryText)
            if let description = live.description?.trimmedOrNil {
                Text(description)
                    .font(.sans(14))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.top, 2)
            }
        }
    }

    // MARK: Leitmotifs mode

    @ViewBuilder
    private var leitmotifList: some View {
        if leitmotifs.isEmpty {
            PieceEmptyState(text: "No leitmotifs yet. Tap + to add one, or create it while tagging a piece.")
        } else {
            VStack(spacing: 8) {
                ForEach(leitmotifs) { leitmotif in
                    let found = dataProvider.occurrences(of: leitmotif.id)
                    NavigationLink {
                        LeitmotifDetailView(leitmotif: leitmotif)
                    } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 2).fill(leitmotif.tint).frame(width: 4)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(leitmotif.name)
                                    .font(.serif(16, .semibold))
                                    .foregroundStyle(Theme.primaryText)
                                if let stands = leitmotif.associatedWith?.trimmedOrNil {
                                    Text(stands).font(.sans(12)).foregroundStyle(Theme.secondaryText)
                                }
                            }
                            Spacer()
                            Text(countText(statements: found.count, pieces: Set(found.map(\.piece.id)).count))
                                .font(.mono(11))
                                .foregroundStyle(Theme.tertiaryText)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.tertiaryText)
                        }
                        .padding(12)
                        .cardSurface(cornerRadius: 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func countText(statements: Int, pieces: Int) -> String {
        statements == 0 ? "not tagged yet" : "\(statements)× in \(pieces) \(pieces == 1 ? "piece" : "pieces")"
    }

    // MARK: Pieces mode

    @ViewBuilder
    private var pieceList: some View {
        let tagged = works.map { work in (work: work, pieces: work.pieces.filter { !($0.leitmotifs ?? []).isEmpty }) }
            .filter { !$0.pieces.isEmpty }
        if tagged.isEmpty {
            PieceEmptyState(text: works.isEmpty
                ? "No works yet. Set this universe in a work's Edit Work screen."
                : "No pieces have leitmotifs tagged yet.")
        } else {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(tagged, id: \.work.id) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(entry.work.title)
                            .font(.mono(11, .medium))
                            .foregroundStyle(Theme.tertiaryText)
                        ForEach(entry.pieces) { piece in
                            NavigationLink {
                                PieceDetailView(piece: piece, work: entry.work)
                            } label: {
                                pieceCard(piece)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func pieceCard(_ piece: Piece) -> some View {
        let counts = Dictionary(grouping: piece.leitmotifs ?? [], by: \.patternId).mapValues(\.count)
        let motifs = counts.keys
            .compactMap { dataProvider.leitmotif(id: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            Text(piece.title)
                .font(.serif(15, .semibold))
                .foregroundStyle(Theme.primaryText)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6, alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(motifs) { LeitmotifChip(leitmotif: $0, count: counts[$0.id]) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 10)
        .contentShape(Rectangle())
    }
}

// MARK: - Leitmotif page

/// One leitmotif and every place it plays: grouped by work, each statement with its time,
/// key and variation. Tap a statement to open its piece.
struct LeitmotifDetailView: View {
    let leitmotif: MusicalPattern
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss
    @State private var showingEdit = false
    @State private var confirmingDelete = false

    private var live: MusicalPattern { dataProvider.leitmotif(id: leitmotif.id) ?? leitmotif }
    private var found: [(occurrence: PieceLeitmotif, piece: Piece, work: Work)] {
        dataProvider.occurrences(of: leitmotif.id)
    }

    var body: some View {
        let found = found
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(statements: found.count, pieces: Set(found.map(\.piece.id)).count)

                if found.isEmpty {
                    PieceEmptyState(text: "Not tagged in any piece yet. Open a piece and tap Add in its Leitmotifs section.")
                } else {
                    ForEach(groupedByWork(found), id: \.work.id) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.work.title)
                                .font(.mono(11, .medium))
                                .foregroundStyle(Theme.tertiaryText)
                            ForEach(group.pieces, id: \.piece.id) { entry in
                                pieceGroup(entry, work: group.work)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(live.name)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Edit") { showingEdit = true }
                Menu {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Label("Delete Leitmotif", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showingEdit) { LeitmotifEditSheet(leitmotif: live) }
        .confirmationDialog("Delete \(live.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Leitmotif", role: .destructive) {
                Task {
                    do {
                        try await dataProvider.deleteLeitmotif(live)
                        dismiss()
                    } catch {
                        dataProvider.report(error, while: "delete the leitmotif")
                    }
                }
            }
        } message: {
            Text(found.isEmpty
                 ? "This can't be undone."
                 : "Its \(found.count) tagged \(found.count == 1 ? "statement" : "statements") will be removed too. This can't be undone.")
        }
    }

    private func header(statements: Int, pieces: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3).fill(live.tint).frame(width: 6, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(live.name)
                        .font(.serif(28, .bold))
                        .foregroundStyle(Theme.primaryText)
                    if let universe = dataProvider.universe(id: live.universeId) {
                        Text(universe.name).font(.sans(13)).foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            if let stands = live.associatedWith?.trimmedOrNil {
                Label(stands, systemImage: "person.fill.questionmark")
                    .font(.sans(14))
                    .foregroundStyle(Theme.secondaryText)
            }
            HStack(spacing: 6) {
                FactChip(text: statements == 0 ? "not tagged yet" : "\(statements)× in \(pieces) \(pieces == 1 ? "piece" : "pieces")")
                if let key = live.canonicalKey?.trimmedOrNil { FactChip(text: "Original: \(key)") }
            }
            if let description = live.description?.trimmedOrNil {
                Text(description).font(.sans(14)).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private struct PieceGroup { let piece: Piece; let occurrences: [PieceLeitmotif] }
    private struct WorkGroup { let work: Work; let pieces: [PieceGroup] }

    /// Works in library order, each with its pieces in work order and statements in playing order.
    private func groupedByWork(_ found: [(occurrence: PieceLeitmotif, piece: Piece, work: Work)]) -> [WorkGroup] {
        let byWork = Dictionary(grouping: found, by: \.work.id)
        return dataProvider.works.compactMap { work in
            guard let inWork = byWork[work.id] else { return nil }
            let byPiece = Dictionary(grouping: inWork, by: \.piece.id)
            let pieces = work.pieces.compactMap { piece -> PieceGroup? in
                guard let items = byPiece[piece.id] else { return nil }
                return PieceGroup(piece: piece, occurrences: items.map(\.occurrence).sorted(by: PieceLeitmotif.isInPieceOrder))
            }
            return WorkGroup(work: work, pieces: pieces)
        }
    }

    private func pieceGroup(_ entry: PieceGroup, work: Work) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink {
                PieceDetailView(piece: entry.piece, work: work)
            } label: {
                HStack {
                    Text(entry.piece.title)
                        .font(.serif(15, .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ForEach(entry.occurrences) { occurrence in
                OccurrenceRow(occurrence: occurrence, leitmotif: live, showsName: false)
            }
        }
    }
}

// MARK: - Edit sheets

struct UniverseEditSheet: View {
    let universe: Universe
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var details: String
    @State private var notes: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(universe: Universe) {
        self.universe = universe
        _name = State(initialValue: universe.name)
        _details = State(initialValue: universe.description ?? "")
        _notes = State(initialValue: universe.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("General") {
                    TextField("Name", text: $name)
                    TextField("Description", text: $details, axis: .vertical).lineLimit(2...6)
                }
                SwiftUI.Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                }
                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit Universe")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }.fontWeight(.semibold).disabled(name.trimmed.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        var updated = universe
        updated.name = name.trimmed
        updated.description = details.trimmedOrNil
        updated.notes = notes.trimmedOrNil
        Task {
            do {
                try await dataProvider.saveUniverse(updated)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

struct LeitmotifEditSheet: View {
    let leitmotif: MusicalPattern
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var associatedWith: String
    @State private var canonicalKey: String
    @State private var details: String
    @State private var universeId: UUID?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(leitmotif: MusicalPattern) {
        self.leitmotif = leitmotif
        _name = State(initialValue: leitmotif.name)
        _associatedWith = State(initialValue: leitmotif.associatedWith ?? "")
        _canonicalKey = State(initialValue: leitmotif.canonicalKey ?? "")
        _details = State(initialValue: leitmotif.description ?? "")
        _universeId = State(initialValue: leitmotif.universeId)
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("General") {
                    TextField("Name", text: $name)
                    TextField("Stands for (character, place, idea)", text: $associatedWith)
                    TextField("Original key (e.g. G minor)", text: $canonicalKey)
                    Picker("Universe", selection: $universeId) {
                        Text("None").tag(UUID?.none)
                        ForEach(dataProvider.universes) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                }
                SwiftUI.Section("Description") {
                    TextField("Description", text: $details, axis: .vertical).lineLimit(3...8)
                }
                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit Leitmotif")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }.fontWeight(.semibold).disabled(name.trimmed.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        var updated = leitmotif
        updated.name = name.trimmed
        updated.associatedWith = associatedWith.trimmedOrNil
        updated.canonicalKey = canonicalKey.trimmedOrNil
        updated.description = details.trimmedOrNil
        updated.universeId = universeId
        Task {
            do {
                try await dataProvider.saveLeitmotif(updated)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
