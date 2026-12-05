import SwiftUI

/// Side drawer for creating or editing a single `PartSection`
/// (what one instrument plays in one section).
struct PartSectionEditView: View {
    // Context
    let sectionId: UUID
    let partId: UUID
    let partName: String
    let sectionLabel: String
    let sectionStartMeasure: Int?
    let sectionEndMeasure: Int?
    let existing: PartSection?

    /// Called after a successful save/delete so the parent can reload.
    let onChange: () async -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var role: PartRole
    @State private var startMeasure: String
    @State private var endMeasure: String
    @State private var selectedPatternId: UUID?
    @State private var transformationType: TransformationType?
    @State private var transformationDetail: String
    @State private var isCanonical: Bool
    @State private var notes: String

    @State private var patterns: [MusicalPattern]
    @State private var patternSearch = ""
    @State private var showingNewPattern = false
    @State private var newPatternName = ""
    @State private var newPatternType: PatternType = .motif
    @State private var isCreatingPattern = false

    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        sectionId: UUID,
        partId: UUID,
        partName: String,
        sectionLabel: String,
        sectionStartMeasure: Int?,
        sectionEndMeasure: Int?,
        existing: PartSection?,
        patterns: [MusicalPattern],
        onChange: @escaping () async -> Void
    ) {
        self.sectionId = sectionId
        self.partId = partId
        self.partName = partName
        self.sectionLabel = sectionLabel
        self.sectionStartMeasure = sectionStartMeasure
        self.sectionEndMeasure = sectionEndMeasure
        self.existing = existing
        self.onChange = onChange

        _role = State(initialValue: existing?.role ?? .melody)
        _startMeasure = State(initialValue: (existing?.startMeasure ?? sectionStartMeasure).map(String.init) ?? "")
        _endMeasure = State(initialValue: (existing?.endMeasure ?? sectionEndMeasure).map(String.init) ?? "")
        _selectedPatternId = State(initialValue: existing?.patternId)
        _transformationType = State(initialValue: existing?.transformationType)
        _transformationDetail = State(initialValue: existing?.transformationDetail ?? "")
        _isCanonical = State(initialValue: existing?.isCanonical ?? false)
        _notes = State(initialValue: existing?.notes ?? "")
        _patterns = State(initialValue: patterns)
    }

    private var selectedPattern: MusicalPattern? {
        patterns.first { $0.id == selectedPatternId }
    }

    private var filteredPatterns: [MusicalPattern] {
        guard !patternSearch.isEmpty else { return patterns }
        return patterns.filter { $0.name.localizedCaseInsensitiveContains(patternSearch) }
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    Picker("Role", selection: $role) {
                        ForEach(PartRole.allCases, id: \.self) { role in
                            Text(role.displayName).tag(role)
                        }
                    }
                } header: {
                    FormSectionHeader(title: "Role")
                } footer: {
                    Text("\(partName) · \(sectionLabel)")
                }

                SwiftUI.Section(header: FormSectionHeader(title: "Position")) {
                    HStack {
                        Text("Start measure")
                        Spacer()
                        TextField("start", text: $startMeasure)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .frame(width: 80)
                    }
                    HStack {
                        Text("End measure")
                        Spacer()
                        TextField("end", text: $endMeasure)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .frame(width: 80)
                    }
                }

                patternSection

                if selectedPattern != nil {
                    SwiftUI.Section(header: FormSectionHeader(title: "Transformation")) {
                        Picker("Type", selection: $transformationType) {
                            Text("None (canonical form)").tag(TransformationType?.none)
                            ForEach(TransformationType.allCases, id: \.self) { type in
                                Text(type.rawValue.capitalized).tag(TransformationType?.some(type))
                            }
                        }
                        TextField("Detail (e.g. up a 3rd, palm muted)", text: $transformationDetail)
                        Toggle("Canonical occurrence", isOn: $isCanonical)
                    }
                }

                SwiftUI.Section(header: FormSectionHeader(title: "Notes")) {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let errorMessage {
                    SwiftUI.Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                if existing != nil {
                    SwiftUI.Section {
                        Button("Delete", role: .destructive) { delete() }
                            .frame(maxWidth: .infinity)
                            .disabled(isSaving)
                    }
                }
            }
            .themedForm()
            .navigationTitle(existing == nil ? "New Passage" : "Edit Passage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving)
                }
            }
        }
    }

    // MARK: - Pattern picker

    @ViewBuilder
    private var patternSection: some View {
        SwiftUI.Section(header: FormSectionHeader(title: "Pattern")) {
            Picker("Pattern", selection: $selectedPatternId) {
                Text("None").tag(UUID?.none)
                ForEach(filteredPatterns) { pattern in
                    Text(pattern.name).tag(UUID?.some(pattern.id))
                }
            }

            if patterns.count > 8 {
                TextField("Search patterns", text: $patternSearch)
            }

            if showingNewPattern {
                TextField("New pattern name", text: $newPatternName)
                Picker("Pattern type", selection: $newPatternType) {
                    ForEach(PatternType.allCases, id: \.self) { type in
                        Text(type.rawValue.replacingOccurrences(of: "_", with: " ").capitalized).tag(type)
                    }
                }
                HStack {
                    Button("Cancel") {
                        showingNewPattern = false
                        newPatternName = ""
                    }
                    Spacer()
                    Button("Create") { createPattern() }
                        .disabled(newPatternName.trimmingCharacters(in: .whitespaces).isEmpty || isCreatingPattern)
                }
            } else {
                Button {
                    showingNewPattern = true
                } label: {
                    Label("New pattern…", systemImage: "plus.circle")
                }
            }
        }
    }

    // MARK: - Actions

    private func createPattern() {
        isCreatingPattern = true
        errorMessage = nil
        Task {
            do {
                let created = try await insertMusicalPattern(
                    MusicalPatternInsert(
                        name: newPatternName.trimmingCharacters(in: .whitespaces),
                        pattern_type: newPatternType.rawValue,
                        description: nil
                    )
                )
                patterns.append(created)
                patterns.sort { $0.name < $1.name }
                selectedPatternId = created.id
                showingNewPattern = false
                newPatternName = ""
                await onChange()
            } catch {
                errorMessage = error.localizedDescription
            }
            isCreatingPattern = false
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil

        let patternId = selectedPatternId
        // Transformation fields only make sense when a pattern is linked.
        let transformation = patternId != nil ? transformationType?.rawValue : nil
        let detail = (patternId != nil && !transformationDetail.trimmingCharacters(in: .whitespaces).isEmpty)
            ? transformationDetail : nil
        let canonical = patternId != nil ? isCanonical : false
        let cleanNotes = notes.trimmingCharacters(in: .whitespaces).isEmpty ? nil : notes

        Task {
            do {
                if let existing {
                    try await updatePartSection(id: existing.id, update: PartSectionUpdate(
                        role: role.rawValue,
                        start_measure: Int(startMeasure),
                        end_measure: Int(endMeasure),
                        pattern_id: patternId,
                        transformation_type: transformation,
                        transformation_detail: detail,
                        is_canonical: canonical,
                        narrative_function: existing.narrativeFunction?.rawValue,
                        notes: cleanNotes
                    ))
                } else {
                    try await insertPartSection(PartSectionInsert(
                        section_id: sectionId,
                        part_id: partId,
                        role: role.rawValue,
                        start_measure: Int(startMeasure),
                        end_measure: Int(endMeasure),
                        pattern_id: patternId,
                        transformation_type: transformation,
                        transformation_detail: detail,
                        is_canonical: canonical,
                        narrative_function: nil,
                        notes: cleanNotes
                    ))
                }
                await onChange()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }

    private func delete() {
        guard let existing else { return }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await deletePartSection(id: existing.id)
                await onChange()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
