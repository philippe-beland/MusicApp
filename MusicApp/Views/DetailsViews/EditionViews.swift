import SwiftUI

// MARK: - Editions section (inside the work edit sheet)

/// Lists a work's editions with add / edit / delete. Changes are saved right away, not with the work's Save.
struct EditionsEditSection: View {
    let workId: UUID
    @Environment(DataProvider.self) private var dataProvider
    @State private var editing: WorkEdition?
    @State private var showingNew = false

    private var work: Work? { dataProvider.works.first { $0.id == workId } }

    var body: some View {
        SwiftUI.Section {
            ForEach(work?.editions ?? []) { edition in
                Button { editing = edition } label: {
                    HStack {
                        Text(edition.displayTitle).foregroundStyle(Theme.primaryText)
                        Spacer()
                        Text("\(work?.pieces(in: edition.id).count ?? 0)")
                            .font(.mono(12))
                            .foregroundStyle(Theme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.tertiaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button("Add Edition…") { showingNew = true }
        } header: {
            Text("Editions")
        } footer: {
            Text("Each edition has its own tracks, e.g. the commercial album and the complete cues.")
        }
        .sheet(item: $editing) { EditionEditSheet(edition: $0) }
        .sheet(isPresented: $showingNew) {
            if let work { NewEditionSheet(work: work) }
        }
    }
}

// MARK: - Related pieces (album track ↔ cue)

/// A piece's loose links to pieces of the work's other editions, with an Add button.
/// The link is permissive on purpose: a track is often an edit or merge of several cues, so it only
/// says "related", with a free-text note.
struct PieceLinksSection: View {
    let piece: Piece
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @State private var showingPicker = false

    private var links: [PieceLink] { piece.links ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Related")
                    .font(.serif(20, .bold))
                    .foregroundStyle(Theme.primaryText)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showingPicker = true } label: {
                    Label("Add", systemImage: "plus")
                        .font(.sans(14, .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            if links.isEmpty {
                PieceEmptyState(text: "Link the cues or album tracks this piece was made from, or became.")
            } else {
                VStack(spacing: 0) {
                    ForEach(links) { link in
                        row(for: link)
                        if link.id != links.last?.id { Divider() }
                    }
                }
                .cardSurface(cornerRadius: 14)
            }
        }
        .sheet(isPresented: $showingPicker) { PieceLinkPicker(piece: piece, work: work) }
    }

    @ViewBuilder
    private func row(for link: PieceLink) -> some View {
        let otherId = link.pieceId == piece.id ? link.relatedPieceId : link.pieceId
        if let other = dataProvider.works.lazy.flatMap(\.pieces).first(where: { $0.id == otherId }) {
            let otherWork = dataProvider.works.first { $0.id == other.workId } ?? work
            let edition = otherWork.editions.first { $0.id == other.editionId }
            HStack {
                NavigationLink {
                    PieceDetailView(piece: other, work: otherWork)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(other.title)
                            .font(.sans(15))
                            .foregroundStyle(Theme.primaryText)
                        Text([edition?.displayTitle, link.note].compactMap { $0?.trimmedOrNil }.joined(separator: " · "))
                            .font(.sans(12))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button(role: .destructive) {
                    Task {
                        do { try await dataProvider.removeLink(link) }
                        catch { dataProvider.report(error, while: "remove the link") }
                    }
                } label: {
                    Image(systemName: "link.badge.minus")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove link to \(other.title)")
            }
            .padding(12)
        }
    }
}

/// Picks a piece from the work's other editions to link to, with an optional note.
private struct PieceLinkPicker: View {
    let piece: Piece
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var errorMessage: String?

    private var linkedIds: Set<UUID> {
        Set((piece.links ?? []).flatMap { [$0.pieceId, $0.relatedPieceId] })
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    TextField("Note (e.g. cues 2M3 + 2M4)", text: $note)
                } footer: {
                    Text("The note is saved with the link you pick below.")
                }
                ForEach(work.editions.filter { $0.id != piece.editionId }) { edition in
                    SwiftUI.Section(edition.displayTitle) {
                        ForEach(work.pieces(in: edition.id)) { other in
                            Button {
                                link(to: other)
                            } label: {
                                HStack {
                                    Text(other.title).foregroundStyle(Theme.primaryText)
                                    Spacer()
                                    if linkedIds.contains(other.id) {
                                        Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(linkedIds.contains(other.id))
                        }
                    }
                }
                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .themedForm()
            .navigationTitle("Link Piece")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func link(to other: Piece) {
        Task {
            do {
                try await dataProvider.addLink(from: piece, to: other, note: note)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - New edition

struct NewEditionSheet: View {
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var type: EditionType
    @State private var subtitle = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(work: Work) {
        self.work = work
        // Suggest a type the work doesn't have yet (complete cues beside an album, for instance).
        let used = Set(work.editions.map(\.editionType))
        let preferred: [EditionType] = [.completeScore, .expanded, .live, .demos, .album, .other]
        _type = State(initialValue: preferred.first { !used.contains($0) } ?? .other)
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    Picker("Type", selection: $type) {
                        ForEach(EditionType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    TextField("Subtitle (e.g. 2021 Intrada 3CD)", text: $subtitle)
                } footer: {
                    Text("A subtitle tells apart two editions of the same type.")
                }
                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .themedForm()
            .navigationTitle("New Edition")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else { Button("Add") { create() } }
                }
            }
        }
    }

    private func create() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await dataProvider.createEdition(workId: work.id, type: type, subtitle: subtitle)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

// MARK: - Edit edition

struct EditionEditSheet: View {
    let edition: WorkEdition
    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var type: EditionType
    @State private var subtitle: String
    @State private var hasReleaseDate: Bool
    @State private var releaseDate: Date
    @State private var recordLabel: String
    @State private var catalogNumber: String
    @State private var notes: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var deletion: DeletionTarget?

    init(edition: WorkEdition) {
        self.edition = edition
        _type = State(initialValue: edition.editionType)
        _subtitle = State(initialValue: edition.subtitle ?? "")
        _hasReleaseDate = State(initialValue: edition.releaseDate != nil)
        _releaseDate = State(initialValue: edition.releaseDate ?? Date())
        _recordLabel = State(initialValue: edition.recordLabel ?? "")
        _catalogNumber = State(initialValue: edition.catalogNumber ?? "")
        _notes = State(initialValue: edition.notes ?? "")
    }

    private var isLastEdition: Bool {
        (dataProvider.works.first { $0.id == edition.workId }?.editions.count ?? 1) <= 1
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("Edition") {
                    Picker("Type", selection: $type) {
                        ForEach(EditionType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    TextField("Subtitle", text: $subtitle)
                }
                SwiftUI.Section {
                    Toggle("Release date", isOn: $hasReleaseDate)
                    if hasReleaseDate {
                        DatePicker("Date", selection: $releaseDate, displayedComponents: .date)
                    }
                    TextField("Label", text: $recordLabel)
                    TextField("Catalogue number", text: $catalogNumber)
                } header: {
                    Text("Release")
                } footer: {
                    Text("Left empty, the work's own values are shown.")
                }
                SwiftUI.Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                }
                SwiftUI.Section {
                    Button("Delete Edition", role: .destructive) { deletion = .edition(edition) }
                        .disabled(isLastEdition)
                } footer: {
                    if isLastEdition { Text("A work needs at least one edition.") }
                }
                if let errorMessage {
                    SwiftUI.Section { Text(errorMessage).foregroundStyle(.red) }
                }
            }
            .themedForm()
            .navigationTitle(edition.displayTitle)
            .toolbarTitleDisplayMode(.inline)
            .confirmDeletion($deletion) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else { Button("Save") { save() }.fontWeight(.semibold) }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                var updated = edition
                updated.editionType = type
                updated.subtitle = subtitle.trimmedOrNil
                updated.releaseDate = hasReleaseDate ? releaseDate : nil
                updated.recordLabel = recordLabel.trimmedOrNil
                updated.catalogNumber = catalogNumber.trimmedOrNil
                updated.notes = notes.trimmedOrNil
                try await dataProvider.saveEdition(updated)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
