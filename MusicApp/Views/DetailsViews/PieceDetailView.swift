import SwiftUI

struct PieceDetailView: View {
    let piece: Piece
    let work: Work
    @Environment(DataProvider.self) private var dataProvider
    @Environment(AudioPlayerManager.self) private var audioManager
    @State private var activeTab: PieceTab = .details
    @State private var showingSectionPicker = false
    @State private var capturedTimeMs = 0

    // Inline edit mode: drafts are populated from the live piece on Edit and
    // written back on Save; Cancel just leaves edit mode.
    @State private var isEditing = false
    @State private var isSaving = false
    @State private var editError: String?
    @State private var dTitle = ""
    @State private var dPieceNumber = ""
    @State private var dLanguage = ""
    @State private var dComposer = ""
    @State private var dLibrettist = ""
    @State private var dCopyright = ""
    @State private var dModalFlavor = ""
    @State private var dDifficulty: String?
    @State private var dScene = ""
    @State private var dTimecode = ""
    @State private var dKey = ""
    @State private var dTime = ""
    @State private var dTempo = ""
    @State private var dDurMin = ""
    @State private var dDurSec = ""
    @State private var dForm = ""
    @State private var dFeel = ""

    /// Live piece from the data provider (reflects DB changes), falling back to the snapshot.
    private var livePiece: Piece {
        dataProvider.works
            .flatMap(\.pieces)
            .first(where: { $0.id == piece.id }) ?? piece
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                VStack(spacing: 8) {
                    HueArtwork(
                        hue: Theme.stableHue(for: work.title),
                        size: 72,
                        cornerRadius: 10,
                        imageURL: work.artworkURL
                    )

                    if isEditing {
                        TextField("Title", text: $dTitle)
                            .font(.serif(17, .bold))
                            .foregroundStyle(Theme.primaryText)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .editSurface()
                    } else {
                        Text(livePiece.title)
                            .font(.serif(17, .bold))
                            .foregroundStyle(Theme.primaryText)
                            .multilineTextAlignment(.center)
                    }
                    Text("\(work.artist.name) · \(work.title)")
                        .font(.sans(11))
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 8)

                if isEditing {
                    editContent
                } else {
                    // Status tracker
                    PieceStatusRow(piece: livePiece)

                    // Tab bar
                    PieceTabBar(activeTab: $activeTab)

                    // Tab content
                    Group {
                        switch activeTab {
                        case .details: detailsTab
                        case .sections: sectionsTab
                        case .analysis: analysisTab
                        case .files: filesTab
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(work.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if isEditing {
                    Button("Cancel") { isEditing = false }
                        .disabled(isSaving)
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                            .fontWeight(.semibold)
                            .disabled(dTitle.trimmed.isEmpty)
                    }
                } else {
                    Button("Edit") { beginEdit() }
                        .tint(Theme.accent)
                }
            }
        }
    }

    // MARK: - Inline editing

    /// "120" for whole tempos, "120.5" otherwise — never truncates the stored value.
    private static func formatTempo(_ bpm: Double) -> String {
        bpm.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    /// Codes of the `difficulty_level` catalog (the column is a foreign key to it); nil clears the value.
    private static let difficultyOptions: [String?] = [nil, "beginner", "intermediate", "advanced", "expert"]

    /// Edit-mode counterpart of the details tab: same 2-column card layout,
    /// but every value is a bordered field.
    private var editContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                EditField(label: "Key", text: $dKey, placeholder: "e.g. E minor")
                EditField(label: "Mode", text: $dModalFlavor, placeholder: "e.g. dorian")
                EditField(label: "Tempo (BPM)", text: $dTempo, keyboard: .decimalPad)
                EditField(label: "Time", text: $dTime, placeholder: "e.g. 4/4")
                EditField(label: "Form", text: $dForm, placeholder: "e.g. AABA")
                EditPickerField(label: "Difficulty", options: Self.difficultyOptions, selection: $dDifficulty) {
                    $0?.capitalized ?? "—"
                }
                EditField(label: "Track №", text: $dPieceNumber, keyboard: .numberPad)
                durationField
            }

            EditField(label: "Composer", text: $dComposer)
            EditField(label: "Librettist", text: $dLibrettist)
            EditField(label: "Copyright", text: $dCopyright)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                EditField(label: "Language", text: $dLanguage)
                EditField(label: "Feel", text: $dFeel)
            }

            // Screen-music fields (soundtrack works)
            if work.workType.showsFilmFields {
                EditField(label: "Scene", text: $dScene, multiline: true)
                EditField(label: "Time Code", text: $dTimecode, placeholder: "e.g. 01:23:45")
            }

            if let editError {
                Text(editError)
                    .font(.sans(12))
                    .foregroundStyle(.red)
            }
        }
    }

    private var durationField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("DURATION")
                .font(.mono(10, .medium))
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 4) {
                TextField("min", text: $dDurMin)
                    .keyboardType(.numberPad)
                Text(":")
                    .foregroundStyle(Theme.tertiaryText)
                TextField("sec", text: $dDurSec)
                    .keyboardType(.numberPad)
            }
            .font(.sans(14))
            .foregroundStyle(Theme.primaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .editSurface()
    }

    private func beginEdit() {
        let p = livePiece
        dTitle = p.title
        dPieceNumber = p.pieceNumber.map(String.init) ?? ""
        dLanguage = p.language ?? ""
        dComposer = p.composer ?? ""
        dLibrettist = p.librettist ?? ""
        dCopyright = p.copyright ?? ""
        dModalFlavor = p.modalFlavor ?? ""
        dDifficulty = p.difficultyLevel
        dScene = p.sceneDescription ?? ""
        dTimecode = p.timecode ?? ""
        dKey = p.keySignature ?? ""
        dTime = p.timeSignature ?? ""
        dTempo = p.tempoBPM.map(Self.formatTempo) ?? ""
        let totalSeconds = (p.durationMS ?? 0) / 1000
        dDurMin = p.durationMS == nil ? "" : String(totalSeconds / 60)
        dDurSec = p.durationMS == nil ? "" : String(totalSeconds % 60)
        dForm = p.form ?? ""
        dFeel = p.feel ?? ""
        editError = nil
        isEditing = true
    }

    /// Combined duration in milliseconds, or nil when both fields are blank.
    private var draftDurationMS: Int? {
        let total = (Int(dDurMin.trimmed) ?? 0) * 60 + (Int(dDurSec.trimmed) ?? 0)
        return total > 0 ? total * 1000 : nil
    }

    private func save() {
        isSaving = true
        editError = nil
        Task {
            do {
                let update = PieceUpdate(
                    title: dTitle.trimmed,
                    piece_number: Int(dPieceNumber.trimmed),
                    language: dLanguage.trimmedOrNil,
                    composer: dComposer.trimmedOrNil,
                    librettist: dLibrettist.trimmedOrNil,
                    copyright: dCopyright.trimmedOrNil,
                    key_signature: dKey.trimmedOrNil,
                    modal_flavor: dModalFlavor.trimmedOrNil,
                    time_signature: dTime.trimmedOrNil,
                    tempo_bpm: Double(dTempo.trimmed.replacingOccurrences(of: ",", with: ".")),
                    duration_ms: draftDurationMS,
                    difficulty_level: dDifficulty,
                    feel: dFeel.trimmedOrNil,
                    form: dForm.trimmedOrNil,
                    scene_description: dScene.trimmedOrNil,
                    time_code: dTimecode.trimmedOrNil
                )
                try await dataProvider.updatePieceFields(id: livePiece.id, update: update)
                isEditing = false
            } catch {
                editError = error.localizedDescription
            }
            isSaving = false
        }
    }

    // MARK: - Details tab

    /// The specific genre with its root category, e.g. "Thrash Metal · Rock".
    private var genreText: String? {
        guard let name = livePiece.genreName else { return livePiece.genre?.displayName }
        if let root = livePiece.genre, root.displayName.caseInsensitiveCompare(name) != .orderedSame {
            return "\(name) · \(root.displayName)"
        }
        return name
    }

    private var detailsTab: some View {
        // Every editable field is shown, nil values as "—", so gaps are visible.
        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                DetailCard(label: "Key", value: livePiece.keySignature)
                DetailCard(label: "Mode", value: livePiece.modalFlavor)
                DetailCard(label: "Tempo", value: livePiece.tempoBPM.map { "\(Self.formatTempo($0)) BPM" })
                DetailCard(label: "Time", value: livePiece.timeSignature)
                DetailCard(label: "Form", value: livePiece.form)
                DetailCard(label: "Difficulty", value: livePiece.difficultyLevel)
                DetailCard(label: "Track №", value: livePiece.pieceNumber.map(String.init))
                DetailCard(label: "Duration", value: livePiece.durationMS.map {
                    String(format: "%d:%02d", $0 / 1000 / 60, $0 / 1000 % 60)
                })
            }

            // Credits (composer / librettist / copyright)
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderLabel(title: "Credits")
                MetadataRow(label: "Composer", value: livePiece.composer)
                MetadataRow(label: "Librettist", value: livePiece.librettist)
                MetadataRow(label: "Copyright", value: livePiece.copyright)
                ForEach(livePiece.credits ?? []) { credit in
                    MetadataRow(
                        label: [credit.role.capitalized, credit.instrument?.name].compactMap { $0 }.joined(separator: " · "),
                        value: credit.displayName
                    )
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderLabel(title: "Details")
                MetadataRow(label: "Genre", value: genreText)
                MetadataRow(label: "Language", value: livePiece.language)
                MetadataRow(label: "Feel", value: livePiece.feel)
            }

            // Screen-music fields (soundtrack works, or whenever data exists)
            if work.workType.showsFilmFields || livePiece.sceneDescription != nil || livePiece.timecode != nil {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderLabel(title: "Film")
                    MetadataRow(label: "Scene", value: livePiece.sceneDescription)
                    MetadataRow(label: "Time Code", value: livePiece.timecode)
                }
            }
        }
    }

    // MARK: - Sections tab

    private var sectionsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Add-section button — captures the current playback position when
            // this piece is the one playing, otherwise starts at 0:00.
            HStack {
                Spacer()
                Button {
                    capturedTimeMs = (audioManager.nowPlayingPiece?.id == livePiece.id)
                        ? Int(audioManager.currentTime * 1000)
                        : 0
                    showingSectionPicker = true
                } label: {
                    Label("Add Section", systemImage: "plus")
                        .font(.sans(12, .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingSectionPicker) {
                    SectionTypePicker(genre: work.genre) { type in
                        showingSectionPicker = false
                        addSection(type: type, timeMs: capturedTimeMs)
                    }
                }
            }

            if let sections = livePiece.sections, !sections.isEmpty {
                VStack(spacing: 6) {
                    ForEach(sections) { section in
                        SectionRowView(section: section, depth: 0, onDelete: { sectionId in
                            Task {
                                do {
                                    try await deleteSection(id: sectionId)
                                } catch {
                                    dataProvider.report(error, while: "delete the section")
                                }
                                await dataProvider.loadAll()
                            }
                        }, onSeek: { ms in
                            seekToMs(ms)
                        })
                    }
                }
            } else {
                PieceEmptyState(text: "No sections yet.")
            }
        }
    }

    private func addSection(type: SectionType, timeMs: Int) {
        Task { @MainActor in
            do {
                try await insertSection(SectionInsert(
                    piece_id: livePiece.id,
                    section_type: type.rawValue,
                    start_time_ms: timeMs
                ))
                await dataProvider.loadAll()
            } catch {
                dataProvider.report(error, while: "add the section")
            }
        }
    }

    // MARK: - Analysis tab

    private var analysisTab: some View {
        NavigationLink {
            AnalysisMatrixView(piece: livePiece)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.3x3.topleft.filled")
                    .font(.system(size: 20))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Analysis Matrix")
                        .font(.serif(15, .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text("Sections × instruments, patterns and chords")
                        .font(.sans(11))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(14)
            .cardSurface(cornerRadius: 8)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Files tab

    @ViewBuilder
    private var filesTab: some View {
        if let files = livePiece.files, !files.isEmpty {
            FileListSection(files: files, piece: livePiece, work: work)
        } else {
            PieceEmptyState(text: "No files yet.")
        }
    }

    private func seekToMs(_ ms: Double) {
        // Load piece audio if not already playing this piece
        if audioManager.nowPlayingPiece?.id != livePiece.id {
            audioManager.play(piece: livePiece, work: work)
        }
        guard audioManager.duration > 0 else { return }
        let fraction = (ms / 1000.0) / audioManager.duration
        audioManager.seek(to: min(max(fraction, 0), 1))
    }
}

// MARK: - Piece tab bar

enum PieceTab: String, CaseIterable, Identifiable {
    case details = "Details"
    case sections = "Sections"
    case analysis = "Analysis"
    case files = "Files"

    var id: String { rawValue }
}

struct PieceTabBar: View {
    @Binding var activeTab: PieceTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PieceTab.allCases) { tab in
                let isActive = tab == activeTab
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { activeTab = tab }
                } label: {
                    VStack(spacing: 6) {
                        Text(tab.rawValue)
                            .font(.sans(13, isActive ? .semibold : .regular))
                            .foregroundStyle(isActive ? Theme.primaryText : Theme.secondaryText)
                        Rectangle()
                            .fill(isActive ? Theme.accent : Color.clear)
                            .frame(height: 2)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.divider)
                .frame(height: 1)
        }
    }
}

// MARK: - Empty state

struct PieceEmptyState: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.sans(13))
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
    }
}

// MARK: - Detail Card

struct DetailCard: View {
    let label: String
    let value: String?

    var body: some View {
        VStack(spacing: 4) {
            Text(value ?? "—")
                .font(.serif(16, .bold))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.sans(11))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .cardSurface(cornerRadius: 8)
    }
}

// MARK: - Section Row View

struct SectionRowView: View {
    let section: Section
    let depth: Int
    var onDelete: ((UUID) -> Void)?
    var onSeek: ((Double) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                // Section type badge
                Text(section.sectionType.displayName.uppercased())
                    .font(.mono(9, .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(sectionColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(sectionColor)

                // Label
                Text(section.label?.isEmpty == false ? section.label! : section.sectionType.displayName)
                    .font(.serif(13, .semibold))
                    .foregroundStyle(Theme.primaryText)

                Spacer()

                // Time range (tap to seek)
                if let start = section.startTimeMs {
                    Button {
                        let seekMs = Double(max(0, start - 2000))
                        onSeek?(seekMs)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.circle")
                                .font(.system(size: 11))
                            Text(timeString(Double(start)) + (section.endTimeMs.map { " – " + timeString(Double($0)) } ?? ""))
                                .font(.mono(10))
                        }
                        .foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Children (indented)
            if !section.children.isEmpty {
                ForEach(section.children) { child in
                    SectionRowView(section: child, depth: depth + 1, onDelete: onDelete, onSeek: onSeek)
                        .padding(.leading, 16)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .padding(.leading, CGFloat(depth) * 16)
        .background(
            depth == 0 ? AnyShapeStyle(Theme.surface) : AnyShapeStyle(Color.clear),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            if depth == 0 {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            }
        }
        .contextMenu {
            if onDelete != nil {
                Button(role: .destructive) {
                    onDelete?(section.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func timeString(_ ms: Double) -> String {
        let totalSeconds = Int(ms / 1000)
        let min = totalSeconds / 60
        let sec = totalSeconds % 60
        return String(format: "%d:%02d", min, sec)
    }

    private var sectionColor: Color {
        switch section.sectionType {
        case .intro, .outro: .blue
        case .verse: .green
        case .chorus: .orange
        case .bridge, .transition: .purple
        case .solo: .red
        case .preChorus: .yellow
        case .interlude: .teal
        case .exposition, .development, .recapitulation: .indigo
        case .coda: .mint
        case .theme, .variation: .cyan
        case .scene: .pink
        case .other: .secondary
        }
    }
}

// MARK: - Piece Status Row

struct PieceStatusRow: View {
    let piece: Piece
    @Environment(DataProvider.self) private var dataProvider

    private struct StatusItem {
        let label: String
        let icon: String
        let color: Color
        let isOn: Bool
        let keyPath: WritableKeyPath<Piece, Bool>
    }

    private var items: [StatusItem] {
        [
            StatusItem(label: "Listened", icon: "ear", color: .blue, isOn: piece.listened, keyPath: \.listened),
            StatusItem(label: "Score", icon: "book", color: .orange, isOn: piece.scoreRead, keyPath: \.scoreRead),
            StatusItem(label: "Transcribed", icon: "list.clipboard", color: .green, isOn: piece.transcribed, keyPath: \.transcribed),
            StatusItem(label: "Analyzed", icon: "chart.bar.doc.horizontal", color: .purple, isOn: piece.analyzed, keyPath: \.analyzed),
            StatusItem(label: "Played", icon: "guitars", color: .red, isOn: piece.played, keyPath: \.played),
        ]
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.label) { item in
                Button {
                    toggle(item.keyPath)
                } label: {
                    VStack(spacing: 6) {
                        Circle()
                            .fill(item.isOn ? Theme.accent : Color.clear)
                            .frame(width: 11, height: 11)
                            .overlay(
                                Circle()
                                    .stroke(item.isOn ? Color.clear : Theme.tertiaryText.opacity(0.5), lineWidth: 1.5)
                            )
                        Text(item.label)
                            .font(.sans(10))
                            .foregroundStyle(item.isOn ? Theme.primaryText : Theme.tertiaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.label)
                .accessibilityValue(item.isOn ? "Done" : "Not done")
            }
        }
        .padding(.vertical, 12)
        .cardSurface(cornerRadius: 12)
    }

    private func toggle(_ keyPath: WritableKeyPath<Piece, Bool>) {
        var updated = piece
        updated[keyPath: keyPath].toggle()
        Task {
            do {
                try await dataProvider.savePiece(updated)
            } catch {
                // savePiece has already rolled the change back.
                dataProvider.report(error, while: "update the piece")
            }
        }
    }
}

// MARK: - Status Filter Bar

struct StatusFilterBar: View {
    @Environment(DataProvider.self) private var dataProvider

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Selecting a status HIDES pieces that already have it, leaving what's still to do.
            Text(dataProvider.isFiltering ? "Hiding pieces already…" : "Hide pieces already…")
                .font(.sans(11))
                .foregroundStyle(Theme.secondaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PieceStatusFilter.allCases, id: \.self) { filter in
                        let isActive = dataProvider.activeFilters.contains(filter)
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if isActive {
                                    dataProvider.activeFilters.remove(filter)
                                } else {
                                    dataProvider.activeFilters.insert(filter)
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: filter.icon)
                                    .font(.body)
                                Text(filter.label)
                                    .font(.caption.weight(.medium))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(isActive ? AnyShapeStyle(filter.color.opacity(0.15)) : AnyShapeStyle(.fill.quaternary))
                            .foregroundStyle(isActive ? filter.color : .secondary)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                    }
                }
            }
        }
    }
}

struct StatusFilterToolbar: ToolbarContent {
    @Environment(DataProvider.self) private var dataProvider
    @Binding var showingFilters: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation { showingFilters.toggle() }
            } label: {
                Image(systemName: dataProvider.isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .foregroundStyle(dataProvider.isFiltering ? Color.accentColor : .secondary)
            }
        }
    }
}
