import SwiftUI

/// What the edit sheet is opened for: an existing statement. New ones are tagged in one tap
/// (see `LeitmotifPicker` and `LiveTagBar`) and refined here afterwards.
struct OccurrenceEditTarget: Identifiable {
    let id = UUID()
    var existing: PieceLeitmotif?
}

/// The statements of leitmotifs tagged in one piece, in playing order. Tapping one edits it.
struct PieceLeitmotifsContent: View {
    let piece: Piece
    let work: Work
    @Binding var editing: OccurrenceEditTarget?
    var onSeek: (Int) -> Void

    @Environment(DataProvider.self) private var dataProvider
    @State private var deleting: PieceLeitmotif?

    var body: some View {
        let tagged = piece.leitmotifs ?? []
        if tagged.isEmpty {
            PieceEmptyState(text: work.universeId == nil
                ? "No leitmotifs tagged yet. Tap Add to choose a universe and tag your first one."
                : "No leitmotifs tagged yet. Tap Add, or play the piece and tap a leitmotif as you hear it.")
        } else {
            VStack(spacing: 8) {
                ForEach(tagged) { occurrence in
                    Button { editing = OccurrenceEditTarget(existing: occurrence) } label: {
                        OccurrenceRow(
                            occurrence: occurrence,
                            leitmotif: dataProvider.leitmotif(id: occurrence.patternId),
                            onSeek: onSeek
                        )
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { deleting = occurrence } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .confirmationDialog(
                "Remove this statement?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { occurrence in
                Button("Remove", role: .destructive) {
                    Task {
                        do { try await dataProvider.deleteOccurrence(occurrence) }
                        catch { dataProvider.report(error, while: "remove the statement") }
                    }
                }
            } message: { occurrence in
                Text("\(dataProvider.leitmotif(id: occurrence.patternId)?.name ?? "The leitmotif") stays in the universe; only this tag is removed.")
            }
        }
    }
}

// MARK: - Edit sheet

/// Adds or edits one statement of a leitmotif in a piece: which motif, where, in what key,
/// how it varies, who plays it, and what is happening in the drama.
struct OccurrenceEditSheet: View {
    let piece: Piece
    let work: Work
    let target: OccurrenceEditTarget

    @Environment(DataProvider.self) private var dataProvider
    @Environment(\.dismiss) private var dismiss

    @State private var patternId: UUID?
    @State private var start: String
    @State private var end: String
    @State private var startMeasure: String
    @State private var endMeasure: String
    @State private var key: String
    @State private var mode: String
    @State private var transformation: TransformationType?
    @State private var variationLabel: String
    @State private var isFirst: Bool
    @State private var instrumentation: String
    @State private var role: PartRole?
    @State private var narrativeFunction: NarrativeFunction?
    @State private var context: String
    @State private var notes: String

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showingNewLeitmotif = false
    @State private var newName = ""
    @State private var confirmingDelete = false
    /// Everything beyond leitmotif, time and key; opened by default when the statement already has some.
    @State private var showingMore: Bool

    init(piece: Piece, work: Work, target: OccurrenceEditTarget) {
        self.piece = piece
        self.work = work
        self.target = target
        let o = target.existing
        _patternId = State(initialValue: o?.patternId)
        _start = State(initialValue: o?.startTimeMs.map(LeitmotifTime.format) ?? "")
        _end = State(initialValue: o?.endTimeMs.map(LeitmotifTime.format) ?? "")
        _startMeasure = State(initialValue: o?.startMeasure.map(String.init) ?? "")
        _endMeasure = State(initialValue: o?.endMeasure.map(String.init) ?? "")
        _key = State(initialValue: o?.keySignature ?? "")
        _mode = State(initialValue: o?.modalFlavor ?? "")
        _transformation = State(initialValue: o?.transformationType)
        _variationLabel = State(initialValue: o?.variationLabel ?? "")
        _isFirst = State(initialValue: o?.isFirstStatement ?? false)
        _instrumentation = State(initialValue: o?.instrumentation ?? "")
        _role = State(initialValue: o?.role)
        _narrativeFunction = State(initialValue: o?.narrativeFunction)
        _context = State(initialValue: o?.dramaticContext ?? "")
        _notes = State(initialValue: o?.notes ?? "")
        let hasDetails = o.map {
            $0.modalFlavor != nil || $0.transformationType != nil || $0.variationLabel != nil || $0.isFirstStatement
                || $0.startMeasure != nil || $0.endMeasure != nil || $0.instrumentation != nil
                || $0.role != nil || $0.narrativeFunction != nil || $0.dramaticContext != nil || $0.notes != nil
        } ?? false
        _showingMore = State(initialValue: hasDetails)
    }

    private var isNew: Bool { target.existing == nil }

    private var universeLeitmotifs: [MusicalPattern] {
        guard let id = work.universeId else { return [] }
        return dataProvider.leitmotifs(in: id)
    }

    /// Leitmotifs of other universes (or none), in case a theme crosses over.
    private var otherLeitmotifs: [MusicalPattern] {
        dataProvider.leitmotifs
            .filter { $0.universeId != work.universeId }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var startMs: Int? { LeitmotifTime.parse(start) }
    private var endMs: Int? { LeitmotifTime.parse(end) }

    /// Why the form can't be saved yet, shown under the fields.
    private var problem: String? {
        if patternId == nil { return "Choose a leitmotif." }
        if !start.trimmed.isEmpty, startMs == nil { return "Start time should look like 1:42." }
        if !end.trimmed.isEmpty, endMs == nil { return "End time should look like 2:10." }
        if let startMs, let endMs, endMs < startMs { return "The end comes before the start." }
        if let s = Int(startMeasure.trimmed), let e = Int(endMeasure.trimmed), e < s {
            return "The end measure comes before the start."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    Picker("Leitmotif", selection: $patternId) {
                        Text("Choose…").tag(UUID?.none)
                        ForEach(universeLeitmotifs) { Text($0.name).tag(UUID?.some($0.id)) }
                        if !otherLeitmotifs.isEmpty {
                            SwiftUI.Section("Other") {
                                ForEach(otherLeitmotifs) { Text($0.name).tag(UUID?.some($0.id)) }
                            }
                        }
                    }
                    Button("New Leitmotif…") { newName = ""; showingNewLeitmotif = true }
                } footer: {
                    if work.universeId == nil {
                        Text("This work has no universe yet, so a new leitmotif won't belong to one. Set it in Edit Work.")
                    }
                }

                SwiftUI.Section("When") {
                    TextField("Start (m:ss)", text: $start)
                    TextField("End (m:ss)", text: $end)
                    TextField("Key (e.g. F minor)", text: $key)
                }

                SwiftUI.Section {
                    DisclosureGroup("More details", isExpanded: $showingMore) {
                        TextField("Mode (e.g. dorian)", text: $mode)
                        Picker("Relation to original", selection: $transformation) {
                            Text("Original form").tag(TransformationType?.none)
                            ForEach(TransformationType.allCases, id: \.self) {
                                Text(humanized($0.rawValue)).tag(TransformationType?.some($0))
                            }
                        }
                        TextField("Variation (e.g. slow, solo horn)", text: $variationLabel)
                        Toggle("First statement in the universe", isOn: $isFirst)
                        TextField("Start measure", text: $startMeasure).inputKeyboard(.numberPad)
                        TextField("End measure", text: $endMeasure).inputKeyboard(.numberPad)
                        TextField("Instrumentation", text: $instrumentation)
                        Picker("Role", selection: $role) {
                            Text("—").tag(PartRole?.none)
                            ForEach(PartRole.allCases, id: \.self) { Text($0.displayName).tag(PartRole?.some($0)) }
                        }
                        Picker("Dramatic function", selection: $narrativeFunction) {
                            Text("—").tag(NarrativeFunction?.none)
                            ForEach(NarrativeFunction.allCases, id: \.self) {
                                Text(humanized($0.rawValue)).tag(NarrativeFunction?.some($0))
                            }
                        }
                        TextField("What is on screen (e.g. Vader enters)", text: $context, axis: .vertical)
                            .lineLimit(1...4)
                        TextField("Notes", text: $notes, axis: .vertical)
                            .lineLimit(2...8)
                    }
                }

                if let message = errorMessage ?? problem {
                    SwiftUI.Section { Text(message).foregroundStyle(errorMessage == nil ? Theme.secondaryText : .red) }
                }

                if !isNew {
                    SwiftUI.Section {
                        Button("Remove Statement", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(isNew ? "Add Leitmotif" : "Edit Statement")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }.fontWeight(.semibold).disabled(problem != nil)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
            .alert("New Leitmotif", isPresented: $showingNewLeitmotif) {
                TextField("Name (e.g. The Imperial March)", text: $newName)
                Button("Create") { createLeitmotif() }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Remove this statement?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { remove() }
            }
        }
    }

    private func createLeitmotif() {
        guard let name = newName.trimmedOrNil else { return }
        Task {
            do {
                let created = try await dataProvider.createLeitmotif(name: name, universeId: work.universeId)
                patternId = created.id
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func save() {
        guard let patternId else { return }
        isSaving = true
        errorMessage = nil
        var occurrence = target.existing ?? PieceLeitmotif(pieceId: piece.id, patternId: patternId)
        occurrence.patternId = patternId
        occurrence.startTimeMs = startMs
        occurrence.endTimeMs = endMs
        occurrence.startMeasure = Int(startMeasure.trimmed)
        occurrence.endMeasure = Int(endMeasure.trimmed)
        occurrence.keySignature = key.trimmedOrNil
        occurrence.modalFlavor = mode.trimmedOrNil
        occurrence.transformationType = transformation
        occurrence.variationLabel = variationLabel.trimmedOrNil
        occurrence.isFirstStatement = isFirst
        occurrence.instrumentation = instrumentation.trimmedOrNil
        occurrence.role = role
        occurrence.narrativeFunction = narrativeFunction
        occurrence.dramaticContext = context.trimmedOrNil
        occurrence.notes = notes.trimmedOrNil
        Task {
            do {
                try await dataProvider.saveOccurrence(occurrence)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func remove() {
        guard let existing = target.existing else { return }
        isSaving = true
        Task {
            do {
                try await dataProvider.deleteOccurrence(existing)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
