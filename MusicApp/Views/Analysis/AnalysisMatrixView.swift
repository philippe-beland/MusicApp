import SwiftUI

/// A 2D analysis grid for a piece: rows = sections, columns = parts (instruments).
/// Each cell holds the `PartSection`s describing what that instrument plays in that section.
/// A per-section chord bar sits above each row of cells.
struct AnalysisMatrixView: View {
    let piece: Piece

    @State private var parts: [SubPart] = []
    @State private var patterns: [MusicalPattern] = []
    @State private var partSections: [PartSection] = []
    @State private var chords: [ChordAnnotation] = []

    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var editTarget: PartSectionEditTarget?
    @State private var chordEditTarget: ChordEditTarget?
    @State private var chordInput = ""
    @State private var showingAddPart = false
    @State private var newPartName = ""

    // Layout
    private let rowHeaderWidth: CGFloat = 150
    private let colWidth: CGFloat = 130
    private let cellSpacing: CGFloat = 1

    // MARK: - Derived data

    /// Sections flattened depth-first so nested sections each get their own row.
    private var sections: [Section] { flatten(piece.sections ?? []) }
    private var sectionIds: [UUID] { sections.map(\.id) }
    private var patternsById: [UUID: MusicalPattern] {
        Dictionary(uniqueKeysWithValues: patterns.map { ($0.id, $0) })
    }
    private var partsRowWidth: CGFloat {
        guard !parts.isEmpty else { return 360 }
        return CGFloat(parts.count) * colWidth + CGFloat(parts.count - 1) * cellSpacing
    }

    private func flatten(_ secs: [Section]) -> [Section] {
        secs.flatMap { [$0] + flatten($0.children) }
    }

    // MARK: - Body

    var body: some View {
        content
            .navigationTitle("Analysis")
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .sheet(item: $editTarget) { target in
                PartSectionEditView(
                    sectionId: target.section.id,
                    subPartId: target.part.id,
                    partName: target.part.displayName,
                    sectionLabel: sectionLabel(target.section),
                    sectionStartMeasure: target.section.startMeasure,
                    sectionEndMeasure: target.section.endMeasure,
                    existing: target.existing,
                    patterns: patterns,
                    onChange: { await reloadAfterEdit() }
                )
                .presentationDetents([.medium, .large])
            }
            .alert("Add Part", isPresented: $showingAddPart) {
                TextField("Instrument (e.g. Guitar)", text: $newPartName)
                Button("Add") { addPart(newPartName) }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Name the instrument for this column.")
            }
            .alert(
                "Chord",
                isPresented: Binding(
                    get: { chordEditTarget != nil },
                    set: { if !$0 { chordEditTarget = nil } }
                ),
                presenting: chordEditTarget
            ) { target in
                TextField("e.g. Am, Cmaj7, bVII", text: $chordInput)
                Button("Save") { saveChord(target) }
                if target.existing != nil {
                    Button("Delete", role: .destructive) { deleteChord(target) }
                }
                Button("Cancel", role: .cancel) { }
            } message: { target in
                Text("Measure \(target.measure) · \(sectionLabel(target.section))")
            }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage {
            ContentUnavailableView {
                Label("Couldn’t load analysis", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Retry") { Task { await load() } }
            }
        } else if sections.isEmpty {
            ContentUnavailableView(
                "No sections",
                systemImage: "square.grid.2x2",
                description: Text("Add sections to this piece to build the analysis grid.")
            )
        } else {
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: cellSpacing) {
                    headerRow
                    ForEach(sections) { section in
                        sectionBlock(section)
                    }
                }
                .padding(cellSpacing)
            }
        }
    }

    // MARK: - Header row

    private var headerRow: some View {
        HStack(alignment: .bottom, spacing: cellSpacing) {
            Text("Section \\ Part")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(6)
                .frame(width: rowHeaderWidth, height: 48, alignment: .bottomLeading)
                .background(.fill.tertiary)

            ForEach(parts) { part in
                partHeader(part)
            }

            addPartButton
        }
    }

    private func partHeader(_ part: SubPart) -> some View {
        VStack(spacing: 2) {
            Image(systemName: "music.note")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(part.displayName)
                .font(.caption2.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(width: colWidth, height: 48)
        .background(.fill.tertiary)
        .contextMenu {
            Button(role: .destructive) {
                removePart(part)
            } label: {
                Label("Remove Instrument", systemImage: "trash")
            }
        }
    }

    private var addPartButton: some View {
        Button {
            newPartName = ""
            showingAddPart = true
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "plus")
                Text("Add Part").font(.caption2)
            }
            .foregroundStyle(.tint)
            .frame(width: colWidth, height: 48)
            .background(.fill.quaternary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section block

    private func sectionBlock(_ section: Section) -> some View {
        HStack(alignment: .top, spacing: cellSpacing) {
            sectionHeader(section)
            VStack(alignment: .leading, spacing: cellSpacing) {
                chordBar(section)
                if !parts.isEmpty {
                    HStack(alignment: .top, spacing: cellSpacing) {
                        ForEach(parts) { part in
                            matrixCell(section, part)
                        }
                    }
                }
            }
        }
    }

    private func sectionHeader(_ section: Section) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(section.sectionType.displayName)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.fill.secondary)
                .clipShape(Capsule())
            if let label = section.label, !label.isEmpty {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let s = section.startMeasure, let e = section.endMeasure {
                Text("m.\(s)–\(e)")
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(6)
        .frame(width: rowHeaderWidth, alignment: .leading)
        .background(.fill.tertiary)
    }

    // MARK: - Chord bar

    @ViewBuilder
    private func chordBar(_ section: Section) -> some View {
        if let start = section.startMeasure, let end = section.endMeasure, end >= start {
            HStack(spacing: cellSpacing) {
                ForEach(start...end, id: \.self) { measure in
                    chordSlot(section, measure)
                }
            }
            .frame(width: partsRowWidth, alignment: .leading)
        } else {
            Text("Set section measures to annotate chords")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .frame(width: partsRowWidth, height: 24, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private func chordSlot(_ section: Section, _ measure: Int) -> some View {
        let chord = chords
            .filter { $0.sectionId == section.id && $0.measureNumber == measure }
            .sorted { $0.beat < $1.beat }
            .first
        return Button {
            chordInput = chord?.displaySymbol ?? ""
            chordEditTarget = ChordEditTarget(section: section, measure: measure, existing: chord)
        } label: {
            Text(chord?.displaySymbol ?? "·")
                .font(.system(size: 10, weight: chord == nil ? .regular : .semibold))
                .foregroundStyle(chord == nil ? Color.secondary : Color.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(chord == nil ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(Color.accentColor.opacity(0.18)))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Matrix cell

    private func matrixCell(_ section: Section, _ part: SubPart) -> some View {
        let cellPS = partSections
            .filter { $0.sectionId == section.id && $0.subPartId == part.id }
            .sorted { ($0.startMeasure ?? 0, $0.id.uuidString) < ($1.startMeasure ?? 0, $1.id.uuidString) }

        return VStack(spacing: 3) {
            if cellPS.isEmpty {
                Button {
                    openCreate(section, part)
                } label: {
                    Image(systemName: "plus")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.plain)
            } else {
                ForEach(cellPS) { ps in
                    chip(ps)
                }
                Button {
                    openCreate(section, part)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .frame(width: colWidth, alignment: .top)
        .frame(minHeight: 56)
        .background(.fill.quaternary)
    }

    private func chip(_ ps: PartSection) -> some View {
        let role = ps.role ?? .other
        let label = ps.patternId.flatMap { patternsById[$0]?.name } ?? role.displayName
        return Button {
            openEdit(ps)
        } label: {
            HStack(spacing: 3) {
                if ps.patternId != nil {
                    Image(systemName: "link").font(.system(size: 8))
                }
                Text(label)
                    .font(.caption2)
                    .lineLimit(1)
                if ps.transformationType != nil {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 8))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(role.color.opacity(0.22))
            .foregroundStyle(role.color)
            .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func sectionLabel(_ section: Section) -> String {
        if let label = section.label, !label.isEmpty { return label }
        return section.sectionType.displayName
    }

    private func openCreate(_ section: Section, _ part: SubPart) {
        editTarget = PartSectionEditTarget(section: section, part: part, existing: nil)
    }

    private func openEdit(_ ps: PartSection) {
        guard let section = sections.first(where: { $0.id == ps.sectionId }),
              let part = parts.first(where: { $0.id == ps.subPartId }) else { return }
        editTarget = PartSectionEditTarget(section: section, part: part, existing: ps)
    }

    // MARK: - Data

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            async let p = fetchSubParts(pieceId: piece.id)
            async let pat = fetchMusicalPatterns()
            async let ps = fetchPartSections(sectionIds: sectionIds)
            async let ch = fetchChordAnnotations(sectionIds: sectionIds)
            parts = try await p
            patterns = try await pat
            partSections = try await ps
            chords = try await ch
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func reloadParts() async {
        do { parts = try await fetchSubParts(pieceId: piece.id) }
        catch { errorMessage = error.localizedDescription }
    }

    private func reloadAnnotations() async {
        do {
            partSections = try await fetchPartSections(sectionIds: sectionIds)
            chords = try await fetchChordAnnotations(sectionIds: sectionIds)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadAfterEdit() async {
        do { patterns = try await fetchMusicalPatterns() }
        catch { errorMessage = error.localizedDescription }
        await reloadAnnotations()
    }

    private func addPart(_ instrument: String) {
        guard let name = instrument.trimmedOrNil else { return }
        Task {
            do {
                guard let workId = try await fetchWorkId(pieceId: piece.id) else {
                    errorMessage = "This piece isn’t linked to a work."
                    return
                }
                // Link the Work-level Part to a known instrument when the name matches one.
                let instrumentId = try await fetchInstruments().first { $0.matches(name) }?.id
                let part = try await findOrCreatePart(workId: workId, name: name, instrumentId: instrumentId)
                try await insertSubPart(SubPartInsert(
                    part_id: part.id,
                    piece_id: piece.id,
                    name: name,
                    order_index: (parts.map(\.orderIndex).max() ?? -1) + 1
                ))
                await reloadParts()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func removePart(_ part: SubPart) {
        Task {
            do {
                try await deleteSubPart(id: part.id)
                await reloadParts()
                await reloadAnnotations()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func saveChord(_ target: ChordEditTarget) {
        let symbol = chordInput.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                if let existing = target.existing {
                    try await deleteChordAnnotation(id: existing.id)
                }
                if !symbol.isEmpty {
                    try await insertChordAnnotation(
                        makeChordInsert(sectionId: target.section.id, measure: target.measure, symbol: symbol)
                    )
                }
                await reloadAnnotations()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func deleteChord(_ target: ChordEditTarget) {
        guard let existing = target.existing else { return }
        Task {
            do {
                try await deleteChordAnnotation(id: existing.id)
                await reloadAnnotations()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Sheet / alert targets

private struct PartSectionEditTarget: Identifiable {
    let id = UUID()
    let section: Section
    let part: SubPart
    let existing: PartSection?
}

private struct ChordEditTarget: Identifiable {
    let id = UUID()
    let section: Section
    let measure: Int
    let existing: ChordAnnotation?
}

// MARK: - Role colors

extension PartRole {
    var color: Color {
        switch self {
        case .melody: .blue
        case .harmony: .purple
        case .bass: .brown
        case .rhythm: .orange
        case .countermelody: .teal
        case .texture: .indigo
        case .silence: Color(white: 0.55)
        case .other: .gray
        }
    }
}
